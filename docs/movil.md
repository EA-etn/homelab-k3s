# Gestionar el clúster desde el móvil

Para cuando no tengo la laptop a mano: el móvil entra en la VPN del homelab y lleva `kubectl` y `k9s`
(en Termux), con una credencial **propia** de administrador que se puede revocar sin tocar la laptop.

| Pieza | Dónde | Qué hace |
|---|---|---|
| Perfil **homelab** de WireGuard (`10.10.0.10`) | Rol `wireguard` (`wireguard_devices`) | El móvil entra en la VPN del homelab. Solo lleva por el túnel `10.10.0.0/24`: lo demás sale por la conexión normal |
| ServiceAccount `kube-system/movil` + `cluster-admin` | `platform/access/movil.yaml` (Application `access`) | La identidad del móvil en el clúster |
| Token en el Secret `kube-system/movil-token` | Lo genera el clúster | Nunca pasa por Git |
| `bootstrap/movil-kubeconfig.sh` | En la laptop | Crea el kubeconfig del móvil a partir del token |

El móvil tiene además el perfil **eeuu** (salida por EE. UU., [wireguard.md](wireguard.md)). Android
solo activa un túnel a la vez: **homelab** para gestionar, **eeuu** para salir por EE. UU.

## Por qué una credencial propia

El kubeconfig de la laptop es el administrador de k3s: un certificado que no se puede revocar sin
regenerar los del clúster. El del móvil es un token de una ServiceAccount: si se pierde el móvil, se
borra el Secret y deja de valer al momento. Además, Kubernetes registra sus acciones como `movil`.

## Puesta en marcha

1. **Perfil homelab en el móvil.** En el hub, mostrar el QR (solo lo lee root; lleva la clave privada
   del móvil, no se copia a ningún sitio) y escanearlo en la app de WireGuard:

   ```bash
   ssh -t antonio@107.175.134.57 sudo qrencode -t ansiutf8 -r /etc/wireguard/clientes/movil-homelab.conf
   ```

2. **Termux** (desde F-Droid): `pkg install kubectl k9s`.

3. **Kubeconfig** en la laptop, comprobarlo y enviarlo con KDE Connect:

   ```bash
   bootstrap/movil-kubeconfig.sh
   KUBECONFIG=~/movil-kubeconfig kubectl auth whoami   # system:serviceaccount:kube-system:movil
   ```

4. **En Termux**, con el perfil homelab encendido (`termux-setup-storage` da acceso a Descargas):

   ```bash
   mkdir -p ~/.kube && mv ~/storage/downloads/movil-kubeconfig ~/.kube/config && chmod 600 ~/.kube/config
   kubectl get nodes
   k9s
   ```

5. Borrar la copia de la laptop: `rm ~/movil-kubeconfig`.

Grafana, desde el navegador del móvil con el perfil homelab: `https://grafana.lab.antoniocloud.dev`.

## Si pierdo el móvil

| Qué | Cómo |
|---|---|
| Cortar el acceso al clúster (al momento) | `kubectl -n kube-system delete secret movil-token`. ArgoCD lo vuelve a crear con un token **nuevo**; el viejo deja de valer |
| Cortar la VPN | Quitar el móvil de `wireguard_devices` (`roles/wireguard/defaults/main.yml`) y ejecutar `site.yml` |
| Cortar también la salida por EE. UU. | Igual, en `wireguard_exit_devices` (`roles/wireguard_exit/defaults/main.yml`) |

Para el móvil nuevo: los mismos pasos de la puesta en marcha (el borrado del Secret ya dejó un token nuevo).

## Lo que protege el móvil

- Bloqueo de pantalla fuerte: quien tenga el móvil desbloqueado tiene el clúster.
- Los archivos de Termux solo los lee Termux; el almacenamiento de Android va cifrado.
- El token no caduca solo: por eso la revocación es un solo comando.
