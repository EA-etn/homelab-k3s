# Red privada WireGuard y firewall de las VPS

Dos VPS (RackNerd, Ashburn, EE. UU.) se suman al homelab. Para que hablen con la Pi y el PC sin
exponer nada a internet, todas las máquinas se unen en una **red privada cifrada con WireGuard**.

## Las máquinas

| Máquina | Dónde | IP en la VPN | Papel |
|---|---|---|---|
| `vps-estable` | VPS, IP pública | `10.10.0.1` | **Hub** de la VPN. Fuera del clúster: no se rompe en los experimentos |
| `devops-lab` | Pi, en casa | `10.10.0.2` | Control plane de k3s |
| `vps-lab` | VPS, IP pública | `10.10.0.3` | Laboratorio: será el worker de k3s (sustituye al portátil) |
| `nexcore` | Portátil | `10.10.0.4` | Estación de trabajo |

```
                vps-estable (hub, 10.10.0.1)  ← UDP 51820, el único puerto de la VPN abierto
               /            |             \
     devops-lab        vps-lab          nexcore
     (casa, NAT)       (Ashburn)        (casa o donde esté)
```

- La Pi y el portátil están detrás del router de casa: **son ellos los que llaman al hub** y lo
  mantienen con un saludo cada 25 s (`PersistentKeepalive`). No hay que abrir puertos en casa.
- Entre dos máquinas que no son el hub, el tráfico pasa por el hub. Las dos VPS están en el mismo
  centro de datos, así que la vuelta cuesta ~1 ms.

## Decisiones

| Decisión | Alternativa | Por qué |
|---|---|---|
| WireGuard propio | Tailscale, ZeroTier | Hay una VPS con IP pública, que es lo que Tailscale resuelve; así no depende de ningún servicio externo |
| Hub en la VPS estable | Hub en la VPS de laboratorio | Si el hub cae, cae la VPN entera: tiene que estar en la máquina que no se rompe a propósito |
| WireGuard en el sistema, fuera de k3s | Dentro del clúster | k3s hablará por esta red: si dependiera de k3s, al caer el clúster se caería también el camino para arreglarlo |
| Cada máquina genera su clave privada | Claves en el vault | La clave privada nunca sale de su máquina: ni en Git, ni en el vault, ni en `wg0.conf` (se carga con `PostUp`) |
| `ufw` gestionado por Ansible | Configurarlo a mano | El firewall queda escrito y se repite igual en una VPS nueva |

## El firewall de las VPS (rol `firewall`)

Por defecto se niega todo lo que entra. Se abre:

| Puerto | Dónde | Para qué |
|---|---|---|
| El de SSH (se pregunta a `sshd`) | Las dos | Administrar. Se abre **antes** de activar el firewall para no perder la conexión |
| 80, 443 TCP | Las dos | Webs (más adelante) |
| 51820 UDP | `vps-estable` | WireGuard |
| Todo lo que entra por `wg0` | Las dos | La red privada es de confianza |

En el hub, además, `ufw route allow in on wg0 out on wg0` deja pasar el tráfico entre dos máquinas
de la VPN, y `net.ipv4.ip_forward = 1` activa el reenvío.

## Ponerlo en marcha

1. Añadir al vault las contraseñas de `sudo` de las VPS (`vault_become_password_vps_lab` y
   `vault_become_password_vps_estable`, ver `ansible/vault.example.yml`):

   ```bash
   cd ansible
   EDITOR=nano ansible-vault edit group_vars/all/vault.yml
   ```

2. Simulación y después de verdad:

   ```bash
   ansible-playbook site.yml --ask-become-pass --ask-vault-pass --check --diff
   ansible-playbook site.yml --ask-become-pass --ask-vault-pass
   ```

   En la simulación, la primera vez, `PublicKey =` sale vacío y el arranque de WireGuard se salta:
   el paquete y las claves aún no existen. Se rellenan en la ejecución de verdad.

   El rol termina comprobando que **cada máquina llega a todas las demás** por la VPN (`ping` a cada
   `10.10.0.x`).

3. Comprobarlo a mano desde cualquier máquina:

   ```bash
   sudo wg show          # "latest handshake" reciente en cada peer
   ping -c 3 10.10.0.3
   ```

## El clúster por la VPN

El clúster pasa a ser **la Pi (control plane) + `vps-lab` (worker)**, y habla solo por `wg0`:

| Ajuste | Dónde | Efecto |
|---|---|---|
| `node-ip: 10.10.0.x` | `/etc/rancher/k3s/config.yaml` (roles `k3s_server` y `k3s_agent`) | Cada nodo se anuncia con su IP de la VPN |
| `flannel-iface: wg0` | El mismo archivo | La red de los pods (VXLAN) viaja dentro del túnel cifrado |
| `k3s_server_ip: 10.10.0.2` | `group_vars/all/main.yml` | El worker, el kubeconfig y `/etc/hosts` del portátil apuntan a la Pi por la VPN |
| `ufw allow from 10.42.0.0/16` y `10.43.0.0/16` | Rol `firewall` | Los pods pueden hablar con su propio nodo (kubelet, DNS, métricas) |

- El monitoring y la segunda réplica de demo-api se mudan solos a `vps-lab`: tiene la etiqueta
  `homelab/role=worker`.
- El portátil sale del clúster y queda como estación de trabajo. Como `kubectl` y los nombres
  `*.home.arpa` van por la VPN, **funcionan desde cualquier sitio**, no solo en casa.
- El portátil vuelve a suspenderse al cerrar la tapa: ya no es un nodo.

### Qué se ve desde internet

`vps-lab` tiene IP pública y Traefik escucha en sus puertos 80/443. Tras la migración, cualquiera
llegaba al login de Grafana enviando `Host: grafana.home.arpa` a esa IP. Se cerró así:

| Pieza | Qué hace |
|---|---|
| `externalTrafficPolicy: Local` en Traefik (`platform/traefik`) | Cada nodo entrega la petición a su propia copia de Traefik y Traefik ve la IP real de quien llama |
| Middleware `grafana-solo-vpn` (`platform/monitoring`) | Grafana solo acepta la VPN (`10.10.0.0/24`) y la red de casa; el resto recibe **403** |
| demo-api | Pública solo en `https://demolab.antoniocloud.dev`, **a través de Cloudflare**. Llamando directamente a la IP: 403 ([tls.md](tls.md#demo-api-pública-demolabantonioclouddev)) |

Se comprueba desde fuera de la VPN y desde dentro:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: grafana.home.arpa' http://216.45.53.36   # 403
curl -s -o /dev/null -w '%{http_code}\n' http://grafana.home.arpa                            # 302 (login), por la VPN
```

Grafana se movió después a `https://grafana.lab.antoniocloud.dev`, con certificado de Let's Encrypt
y el mismo bloqueo ([tls.md](tls.md)).

### La migración: reconstruir

Cambian las IPs de los nodos, así que en vez de tocar el clúster en marcha se reconstruye (ya
probado: ~12 min). Desde el portátil, en casa:

```bash
cd ansible
ansible-playbook reset.yml --ask-become-pass --ask-vault-pass -e confirmar=destruir
time ansible-playbook site.yml --ask-become-pass --ask-vault-pass
kubectl get nodes -o wide        # devops-lab y vps-lab, Ready, con IPs 10.10.0.x
```

`reset.yml` desinstala el agente en **cualquier** máquina que lo tenga, así que también limpia el
portátil aunque ya no esté en `k3s_agents`. Se pierden las métricas de Prometheus; lo demás vuelve
desde Git. El estado anterior (todo en casa) queda en la etiqueta `v1.0-casa`.

## Salida a internet por EE. UU. (rol `wireguard_exit`)

Un **segundo túnel**, aparte de la VPN del homelab, para que el portátil o el móvil naveguen con la
IP pública de `vps-estable` (Ashburn), como si estuvieran en EE. UU. Útil en Wi-Fi públicas (todo
va cifrado hasta el hub) o para webs que solo funcionan desde allí.

<img src="diagrams/es/03-salida-eeuu.svg" alt="Salida por EE. UU.: el portátil (wg0 y eeuu a la vez) y el móvil se conectan a vps-estable; wg0 va directo al puerto 51820, la salida entra por wg1 (51821/udp) y sale a internet con NAT y la IP de Ashburn; el IPv6 se descarta en el hub" width="100%">

| Pieza | Dónde | Qué hace |
|---|---|---|
| `wg1` (10.20.0.1, puerto 51821/udp) | `vps-estable` | Recibe el túnel y reenvía a internet con NAT (`MASQUERADE`) |
| `eeuu` (10.20.0.2) | Portátil | Todo el tráfico (`0.0.0.0/0, ::/0`) y el DNS (1.1.1.1) por el túnel. **No arranca solo** |
| `movil` (10.20.0.10) | Móvil, app de WireGuard | Configuración generada en el hub, para escanear como QR |

El móvil tiene además un perfil **homelab** en la VPN del homelab (`10.10.0.10`), para gestionar el
clúster sin la laptop ([movil.md](movil.md)).

La VPN del homelab (`wg0`) sigue funcionando igual con la salida encendida o apagada. Para eso, en el
portátil `wg0` y `eeuu` llevan la misma marca (`FwMark = 51820`): `eeuu` manda todo por su túnel
**salvo** lo marcado, así que los paquetes cifrados de `wg0` siguen yendo directos al hub. Sin la
marca, viajaban dentro de `eeuu`, el hub apuntaba como dirección del portátil la suya propia y nadie
llegaba al portátil por la VPN (pasó el 2026-12-02: `site.yml` fallaba en los pings).

### Usarlo

Portátil:

```bash
sudo wg-quick up eeuu      # salir por EE. UU.
curl -s ipinfo.io/country  # US
sudo wg-quick down eeuu    # volver a la conexión normal
```

O desde el icono de red de Kubuntu (NetworkManager entiende WireGuard). Se importa una vez; a partir
de ahí, `eeuu` sale en la lista de conexiones con su botón de conectar, sin `sudo`. Usa un método u
otro, no los dos a la vez: importarla con `wg-quick` encendido crea una entrada duplicada.

`eeuu.conf` no lleva la clave privada (la carga `PostUp` desde `eeuu.key`), y NetworkManager no
ejecuta `PostUp`. Por eso se importa una copia temporal con la clave dentro, que se borra al
momento con `shred`; la clave no sale en pantalla:

```bash
sudo wg-quick down eeuu   # si estaba encendida con wg-quick
sudo sh -c 'umask 077; sed -e "/^PostUp/d" -e "/^\[Interface\]/a PrivateKey = $(cat /etc/wireguard/eeuu.key)" /etc/wireguard/eeuu.conf > /root/eeuu.conf && nmcli connection import type wireguard file /root/eeuu.conf; shred -u /root/eeuu.conf'
sudo nmcli connection modify eeuu connection.autoconnect no
```

La copia de NetworkManager no sigue al archivo: si Ansible cambia `eeuu.conf` (claves nuevas,
`AllowedIPs`…), se borra con `sudo nmcli connection delete eeuu` y se vuelve a importar igual.

`wg0` también aparece en el panel, pero la arranca systemd (`wg-quick@wg0`), no NetworkManager. Si se
pulsa *Disconnect* por error, se recupera con `sudo systemctl restart wg-quick@wg0`.

Móvil: instalar la app **WireGuard**, entrar por SSH al hub y mostrar el QR (solo lo lee root; la
configuración lleva la clave privada del móvil, así que no se copia a ningún sitio):

```bash
ssh antonio@107.175.134.57
sudo qrencode -t ansiutf8 -r /etc/wireguard/clientes/movil.conf
```

En la app: **+** → **Escanear desde código QR**. Para añadir otro dispositivo, se suma a
`wireguard_exit_devices` (`roles/wireguard_exit/defaults/main.yml`) con una IP nueva.

### IPv6: que no se salte el túnel

El hub solo tiene IPv4. Si el túnel llevara solo `0.0.0.0/0` y la red del momento diera IPv6 (una
operadora móvil, la Wi-Fi de un hotel), las webs con IPv6 (Google, YouTube, Facebook…) irían **por
fuera del túnel** y verían el país real. Por eso `AllowedIPs` lleva también `::/0`: el IPv6 entra al
túnel, el hub lo descarta y las webs usan IPv4, que sí sale por EE. UU.

Comprobarlo con la salida encendida:

```bash
curl -s -6 --max-time 5 https://ifconfig.co/country || echo "sin IPv6: no hay fuga"
```

En el móvil, abrir **test-ipv6.com**: debe decir que no hay IPv6. Tras cambiar `AllowedIPs`, el móvil
necesita escanear el QR de nuevo.

### Lo que conviene saber

- Las plataformas de streaming suelen bloquear las IPs de centros de datos.
- La IP del hub tuvo otro dueño antes: algunas webs pueden pedir más captchas.
- Se añaden ~118 ms de latencia: bien para navegar, peor para juegos en línea.
- Todo el tráfico sale con la IP de la VPS: el proveedor responde ante abusos, y el responsable es
  quien la contrata.
