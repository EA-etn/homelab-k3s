# Ansible: el homelab con un comando

La carpeta [`ansible/`](../ansible) describe cómo se montan las máquinas y el clúster. Con ella, el
homelab se puede **reconstruir desde cero** con un comando, o **comprobar** que sigue como debe.

## Qué hace cada capa

| Capa | Quién la monta |
|---|---|
| Ubuntu en la Pi, las VPS y el PC | A mano (grabar la imagen y activar SSH): es lo único que no se automatiza |
| Paquetes, cgroups de la Pi, tapa del portátil | Ansible · rol `common` |
| Firewall de las VPS | Ansible · rol `firewall` ([wireguard.md](wireguard.md)) |
| SSH solo con llave y fail2ban en las VPS | Ansible · rol `hardening` ([abajo](#ssh-y-fail2ban)) |
| Parches de seguridad automáticos en las VPS | Ansible · rol `security_updates` ([abajo](#parches-de-seguridad-automáticos)) |
| Red privada WireGuard entre la Pi, las VPS y el PC | Ansible · rol `wireguard` ([wireguard.md](wireguard.md)) |
| Vigilante de red en la Pi y las VPS | Ansible · rol `netwatch` ([abajo](#vigilante-de-red-netwatch)) |
| k3s: servidor en la Pi y agente en `vps-lab`, por la VPN | Ansible · roles `k3s_server` y `k3s_agent` |
| Secrets del clúster (Telegram, healthchecks.io, Grafana) | Ansible · rol `cluster_secrets`, desde el vault cifrado |
| ArgoCD y la Application raíz | Ansible · rol `argocd` |
| demo-api, monitoring, Descheduler, SLOs, dashboards… | **ArgoCD**, desde Git (`apps/`) |
| `/etc/hosts` y `kubectl` en el PC | Ansible · rol `workstation` |
| Los 30 días de métricas de Prometheus | Nadie: se pierden al reconstruir (son datos, no configuración) |

```
site.yml
 1. common          → todas las máquinas
    firewall        → las VPS
    hardening       → las VPS
    security_updates → las VPS
    wireguard       → la Pi, las VPS y el PC
    netwatch        → la Pi y las VPS
 2. k3s_server      → la Pi
 3. k3s_agent       → vps-lab
 4. cluster_secrets → la Pi (crea los Secrets antes de que ArgoCD despliegue monitoring)
    argocd          → la Pi (instala ArgoCD y aplica bootstrap/root-app.yaml)
 5. workstation     → el PC
```

Cada tarea comprueba antes de actuar: si k3s ya está en la versión de
[`group_vars/all/main.yml`](../ansible/group_vars/all/main.yml) o ArgoCD ya existe, no hace nada.
Por eso el playbook se puede ejecutar **siempre**, sobre máquinas nuevas o sobre el clúster actual
(idempotencia).

## Los secretos: Ansible Vault

Los secretos van en `ansible/group_vars/all/vault.yml`, **cifrado** con `ansible-vault` (AES-256). Se
sube a Git cifrado: sin la contraseña del vault es ilegible. La contraseña la guardas tú, en tu
gestor de contraseñas, y **nunca** va en Git ni en un chat.

### La contraseña del vault

El archivo cifrado es público para siempre: alguien podría intentar adivinar la contraseña probando
millones de combinaciones en su ordenador, sin límite de intentos. Por eso tiene que ser **larga y
aleatoria**:

- 5 o 6 palabras al azar (por ejemplo, generadas por tu gestor de contraseñas), o
- 20 caracteres o más, generados al azar.

Nunca una contraseña que uses en otro sitio. Guárdala en tu gestor de contraseñas: sin ella no se
puede reconstruir el homelab.

### Dos controles para no subirlo en claro

| Control | Cuándo actúa |
|---|---|
| **Hook de Git** (`.githooks/pre-commit`) | **Antes** del commit, en tu PC: si el vault no está cifrado, el commit no se hace |
| **CI** (job Ansible, paso "El vault está cifrado") | En el PR. Si salta, el secreto ya está en GitHub y hay que cambiarlo |

El hook se activa una vez en cada clon del repo:

```bash
git config core.hooksPath .githooks
```

### Si se filtra la contraseña del vault

Git guarda todas las versiones del archivo, así que cambiar la contraseña (`ansible-vault rekey`)
**no basta**: con la vieja se pueden descifrar las versiones antiguas. Hay que cambiar **los secretos
de dentro**: crear un token nuevo del bot en @BotFather, un check nuevo en healthchecks.io, otra
contraseña de Grafana… y actualizar el vault.

## Puesta en marcha (en el PC)

**1. Instalar Ansible:**

```bash
sudo apt install -y ansible
```

**2. Acceso por SSH a la Pi con clave** (si ya entras sin contraseña, sáltatelo):

```bash
ssh-keygen -t ed25519            # solo si no tienes clave
ssh-copy-id antonio@10.9.8.100   # tu usuario de la Pi
```

Si tu usuario en la Pi no es `antonio`, cámbialo en [`ansible/inventory.yml`](../ansible/inventory.yml).

**3. Activar el control del vault** (una vez):

```bash
git config core.hooksPath .githooks
```

**4. Crear el vault** (con una contraseña larga: ver "La contraseña del vault"):

```bash
cd ansible
cp vault.example.yml group_vars/all/vault.yml
nano group_vars/all/vault.yml           # rellena los valores reales
ansible-vault encrypt group_vars/all/vault.yml
```

Las contraseñas de `sudo` de la Pi y del PC son distintas: la de la Pi va en el vault
(`vault_become_password_pi`, la usa [`host_vars/devops-lab.yml`](../ansible/host_vars/devops-lab.yml)),
y la del PC se escribe al ejecutar el playbook (`--ask-become-pass`).

`vault_k3s_token` es una cadena larga y aleatoria inventada por ti (`openssl rand -hex 32`). **No**
copies el contenido de `/var/lib/rancher/k3s/server/node-token`: empieza por `K10<hash>::server:`, y
ese hash identifica la CA de *ese* clúster. Funciona mientras el clúster existe, pero al reconstruirlo
se crea una CA nueva y el agente se niega a unirse.

## Usarlo

**Simulación** (no cambia nada; muestra qué cambiaría):

```bash
cd ansible
ansible-playbook site.yml --ask-become-pass --ask-vault-pass --check --diff
```

`--ask-become-pass` pide tu contraseña de `sudo` **del PC** (la de la Pi sale del vault), y
`--ask-vault-pass`, la del vault. En modo
simulación, las tareas que hablan con el clúster (`kubectl`) se saltan: solo se comprueba la parte de
las máquinas.

**De verdad:**

```bash
ansible-playbook site.yml --ask-become-pass --ask-vault-pass
```

Sobre el clúster actual, lo normal es que casi todo salga `ok` (ya estaba bien) y nada `changed`.

## SSH y fail2ban

Las VPS reciben intentos de entrada sin parar (al pasar a código: 138 fallos y 8 IPs bloqueadas en
`vps-estable`, 297 y 33 en `vps-lab`). El rol `hardening` deja igual en todas:

| Qué | Cómo |
|---|---|
| SSH solo con llave, sin root, 3 intentos por conexión, sin X11 | `/etc/ssh/sshd_config.d/00-homelab.conf`, validado con `sshd -t` antes de escribirlo |
| Sin archivos que lo contradigan | Borra `99-ctrl.conf`, que deja el panel de RackNerd con `PermitRootLogin yes` y `PasswordAuthentication yes` |
| fail2ban: 3 fallos en 10 min → 1 h de bloqueo, que se dobla cada vez que la IP vuelve (máx. 1 semana) | `/etc/fail2ban/jail.d/homelab.local`. Nunca bloquea las redes WireGuard |
| Comprobación | Al final lee la configuración **en vigor** (`sshd -T`) y falla si SSH acepta contraseñas o root |

`sshd` aplica la **primera** vez que ve cada opción, y los archivos de `sshd_config.d/` se leen por
orden alfabético: por eso el del homelab empieza por `00`. Antes estaba hecho a mano; `99-ctrl.conf`
no hacía daño solo porque el archivo manual iba antes. Si alguien lo borraba, root volvía a poder
entrar con contraseña.

Ver qué bloquea fail2ban:

```bash
ssh -t antonio@107.175.134.57 sudo fail2ban-client status sshd
```

## Parches de seguridad automáticos

Las VPS tienen IP pública, así que llevan **unattended-upgrades** (rol `security_updates`): cada día
apt instala solo los parches del repositorio de seguridad de Ubuntu y borra los kernels viejos. k3s
no entra: se actualiza con su instalador, cambiando la versión en `group_vars`.

**No reinician solas** (`security_updates_auto_reboot: false`): reiniciar `vps-estable` corta la VPN
y reiniciar `vps-lab` saca sus pods del nodo. Cuando un parche (casi siempre el kernel) pide reinicio,
se hace a mano, en un momento tranquilo:

```bash
ssh antonio@107.175.134.57 cat /var/run/reboot-required.pkgs   # qué paquetes lo piden (si no existe, no hace falta)
ssh antonio@107.175.134.57 sudo reboot
```

Lo que se ha instalado queda en `/var/log/unattended-upgrades/unattended-upgrades.log`.

**Horario**, en la hora de casa (`America/La_Paz`, sin importar la zona horaria de la VPS), con hasta
15 min de margen aleatorio. Las VPS van **escalonadas**: primero el worker, una hora después el hub.
Si un parche rompe algo, se ve en `vps-lab` (demo-api sigue en la Pi) antes de llegar a la VPN:

| VPS | Lista de paquetes (`apt-daily.timer`) | Parches (`apt-daily-upgrade.timer`) |
|---|---|---|
| `vps-lab` (worker) | 04:00 | **04:30** |
| `vps-estable` (hub) | 05:00 | **05:30** |

Se cambia en `roles/security_updates/defaults/main.yml` (el de `vps-estable`, en su `host_vars`). Ansible lo pone con un *drop-in* de systemd
(`/etc/systemd/system/apt-daily*.timer.d/override.conf`), sin tocar los archivos de Ubuntu. Para verlo:

```bash
ssh antonio@107.175.134.57 systemctl list-timers 'apt-daily*'
```

## Vigilante de red (netwatch)

La Pi y las dos VPS llevan **netwatch** (rol `netwatch`): un servicio que cada minuto hace ping a cada
tramo del camino y deja en el journal de la propia máquina **cuándo cae y cuándo vuelve cada uno**.
Solo escribe cuando algo cambia, así que el registro está vacío mientras todo va bien. Nació del
[corte del 9 de diciembre](postmortems/2026-12-09-corte-vpn.md): la VPN estuvo cortada 2 h 18 min y
no se pudo saber qué tramo falló.

El registro queda en el disco de cada máquina: sobrevive aunque la red esté cortada y Prometheus no
pueda leerla. Al caer un destino público guarda además un `mtr` (en qué salto se pierde); al caer uno
de la VPN, el último contacto de cada vecino de WireGuard (nunca las claves).

| Máquina | Destinos (`host_vars`) |
|---|---|
| `devops-lab` (Pi) | router, internet (1.1.1.1), hub y vps-lab por IP pública, hub y vps-lab por la VPN |
| `vps-lab` | internet, hub por IP pública y por la VPN, la Pi por la VPN |
| `vps-estable` (hub) | internet, vps-lab por IP pública, la Pi y vps-lab por la VPN |

```bash
ssh antonio@10.10.0.2 journalctl -t netwatch --since "-1d"
```

```
CAIDO hub-publico (107.175.134.57) · estado: router=ok internet=ok hub-publico=CAIDO vps-lab-publico=CAIDO hub-vpn=CAIDO vps-lab-vpn=CAIDO
mtr hub-publico:   7.|-- 200.87.x.x   0.0%  10  ...
mtr hub-publico:   8.|-- ???        100.0   10  ...
RECUPERADO hub-publico (107.175.134.57) tras 138 min · estado: router=ok internet=ok ...
```

Cómo leerlo: si caen los destinos públicos pero `internet` sigue bien, es la ruta de casa a RackNerd;
si solo cae la VPN, es WireGuard; si solo cae `vps-lab-vpn`, es el tramo hub → vps-lab (la tabla
completa, en el [postmortem](postmortems/2026-12-09-corte-vpn.md#si-vuelve-a-pasar)).

## Problemas conocidos

| Síntoma | Causa | Solución |
|---|---|---|
| `Failed to update apt cache` sin más detalle | Un repositorio de terceros con la clave de firma caducada (en el PC, el de HashiCorp). `apt update` a mano solo avisa, pero Ansible lo trata como error | Renovar la clave del repositorio (`sudo apt update` muestra cuál falla) |
| Los Secrets salían `changed` en cada ejecución | Se enviaban con `stringData`, que Kubernetes guarda como `data`: `kubectl apply` veía siempre una diferencia | Se envían con `data` en base64 |
| El agente no se une al reconstruir: `token CA hash does not match the Cluster CA certificate hash` | `vault_k3s_token` era el token completo de `node-token` (`K10<hash>::server:…`), que lleva el hash de la CA del clúster **antiguo** | Poner en el vault una cadena aleatoria simple (`openssl rand -hex 32`), `reset.yml` y `site.yml` |
| El agente se instala pero `kubectl wait node/vps-lab` dice `NotFound` | k3s llama al nodo como el hostname de la máquina (`racknerd-…` en las VPS), no como en el inventario; y recién instalado tarda unos segundos en registrarse | El rol `common` pone a cada máquina el hostname del inventario (y `node-name` en `/etc/rancher/k3s/config.yaml` por si acaso); la espera se reintenta |
| En la VPN, el hub falla al escribir `wg0.conf` | Otra máquina de la VPN falló antes de compartir su clave pública (por ejemplo, una contraseña de `sudo` mal escrita) | Arreglar esa máquina y volver a ejecutar `site.yml`: la VPN sigue con la configuración anterior mientras tanto |
| Los pings de la VPN fallan hacia y desde el PC (el PC sí llega al hub) | La salida `eeuu` estaba encendida y metía `wg0` dentro de su túnel: el hub perdió la dirección real del PC | `wg0` y `eeuu` llevan la misma `FwMark`, y lo marcado no entra en `eeuu`. Con una versión anterior: `sudo wg-quick down eeuu` y `sudo systemctl restart wg-quick@wg0` |
| NetworkManager se cae (`SIGABRT`, *assertion failed* en `nm-settings-utils.c`) al importar o tocar cualquier conexión | En Ubuntu 26.04 NetworkManager guarda las conexiones como netplan. Importar `eeuu.conf` tal cual dejó en `/etc/netplan/` una conexión **sin clave privada**; netplan la rechaza (*missing 'key' property*) y NetworkManager aborta | Borrar ese archivo (`sudo grep -l eeuu /etc/netplan/*`), `sudo netplan generate` sin errores, reiniciar NetworkManager e importar la copia con la clave ([wireguard.md](wireguard.md)) |
| Por la IP pública de `vps-lab`, Traefik veía IPs `10.42.x` en vez de la del visitante (el filtro solo-Cloudflare daba 403 a todos) | La IP pública no era una entrada conocida del Service de Traefik: ese tráfico lo atendía el svclb de ServiceLB, que cambia la IP de origen | La IP pública en `externalIPs` del Service (`platform/traefik/helmchartconfig.yaml`). Con `node-external-ip` en el nodo, ServiceLB dejaba de anunciar la IP de la Pi en la VPN |
| `Timed out waiting for become success or become password prompt` en el PC | Ubuntu 25.10+ usa **sudo-rs** como `sudo`, y su pregunta de contraseña no es la que Ansible espera | El PC usa el `sudo` clásico, que Ubuntu mantiene como `sudo.ws` ([`host_vars/nexcore.yml`](../ansible/host_vars/nexcore.yml)) |

## Reconstruir desde cero

Hay dos niveles de "desde cero":

| Nivel | Qué se borra | Cómo |
|---|---|---|
| **El clúster** | k3s y todo lo que vive en él; Ubuntu se queda | `reset.yml` (abajo) |
| Las máquinas | Todo, incluido Ubuntu | Grabar Ubuntu de nuevo, con la misma IP fija y SSH; copiar la clave SSH a la Pi |

En los dos casos se levanta igual: con `site.yml`.

### Borrar el clúster: `reset.yml`

Es el "destroy" del homelab: ejecuta los desinstaladores que deja k3s (`k3s-agent-uninstall.sh` en
los workers (y en cualquier máquina que aún tenga el agente) y `k3s-uninstall.sh` en la Pi). Sin `-e confirmar=destruir` se cancela sin tocar nada.

```bash
cd ansible
ansible-playbook reset.yml --ask-become-pass --ask-vault-pass -e confirmar=destruir
```

Se pierde lo que no está en Git: las métricas de Prometheus. Todo lo demás vuelve solo: los Secrets
salen del vault, y las apps, alertas y dashboards, de Git a través de ArgoCD.

Mientras el clúster no existe, healthchecks.io avisará de que el monitoring está caído: es lo
esperado.

### Volver a levantarlo, cronometrado

```bash
time ansible-playbook site.yml --ask-become-pass --ask-vault-pass
kubectl -n argocd get applications -w    # hasta que todo esté Synced y Healthy (Ctrl+C para salir)
```

Y comprobar que todo funciona como antes: `curl http://demo-api.home.arpa/info`, Grafana con sus
dashboards, una alerta de prueba en Telegram y healthchecks.io en verde.

### Resultado de la primera reconstrucción

| Fase | Tiempo |
|---|---|
| `site.yml`: k3s en las dos máquinas, Secrets y ArgoCD | **4 min 26 s**, sin fallos |
| demo-api responde en `demo-api.home.arpa` | ~7,5 min |
| Las 6 Applications `Synced` y `Healthy` | **~12 min** |

Traefik quedó con una copia en cada nodo desde el principio: los arreglos del experimento de chaos 4b
viven en Git y forman parte de la reconstrucción.

La primera vez el agente no se unía: el token de k3s del vault era el del clúster antiguo (ver
"Problemas conocidos"). Es justo el tipo de fallo que solo aparece reconstruyendo de verdad.

### Segunda reconstrucción: el paso a híbrido (2026-11-24)

El clúster pasó de Pi + portátil a Pi + `vps-lab`, hablando por la VPN ([wireguard.md](wireguard.md)).
Como cambiaban las IPs de los nodos, se reconstruyó en lugar de tocar el clúster en marcha.

| Intento | Resultado |
|---|---|
| 1 · `site.yml` (4 min 24 s) | El agente se unió, pero como `racknerd-5663cd5` (el hostname de la VPS), y la espera por `vps-lab` falló. Arreglo: hostname del inventario y `node-name` (#36) |
| 2 · `reset.yml` + `site.yml` (6 min 27 s) | Clúster creado: `devops-lab` y `vps-lab` `Ready` con IPs `10.10.0.x`. El portátil falló al principio (contraseña de `sudo` mal escrita) y por eso el hub no pudo escribir su configuración (le faltaba la clave pública del portátil) |
| 3 · `site.yml` otra vez (3 min 29 s) | `failed=0` en las cuatro máquinas. Las 6 Applications `Synced` y `Healthy`; demo-api respondiendo desde `vps-lab` |

Después apareció el último fallo, que solo se ve con un nodo en internet: Grafana respondía en la IP
pública de `vps-lab`. Se cerró con #37 (`403` desde internet, `302` por la VPN).

¿Por qué no Terraform? Terraform **crea máquinas** a través de la API de un proveedor (AWS, Azure…).
Aquí las máquinas son físicas y ya existen: solo hay que **configurarlas**, que es el trabajo de
Ansible.

## Actualizar k3s

Cambia `k3s_version` en `group_vars/all/main.yml` (la Pi y `vps-lab` deben ir a la misma versión)
y ejecuta el playbook. El instalador oficial actualiza k3s en su sitio.
