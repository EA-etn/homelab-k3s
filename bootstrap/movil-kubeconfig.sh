#!/usr/bin/env bash
# Genera en la laptop el kubeconfig del móvil (docs/movil.md), con el token de la ServiceAccount
# "movil" (platform/access/movil.yaml). Lo deja en ~/movil-kubeconfig, legible solo por tu usuario.
#
#   bootstrap/movil-kubeconfig.sh
#
# Llévalo al móvil con KDE Connect y bórralo de la laptop después. Contiene un token de administrador:
# no lo subas a ningún sitio ni lo pegues en un chat.
set -euo pipefail

SERVER="${SERVER:-https://10.10.0.2:6443}"   # la API de k3s en la Pi, por la VPN
OUT="${OUT:-$HOME/movil-kubeconfig}"
NS=kube-system
SECRET=movil-token

token=$(kubectl -n "$NS" get secret "$SECRET" -o jsonpath='{.data.token}' | base64 -d)
ca=$(kubectl -n "$NS" get secret "$SECRET" -o jsonpath='{.data.ca\.crt}')
if [[ -z "$token" || -z "$ca" ]]; then
  echo "El Secret $NS/$SECRET aún no tiene token. ¿Está sincronizada la Application 'access'?" >&2
  exit 1
fi

umask 077
cat > "$OUT" <<KUBECONFIG
apiVersion: v1
kind: Config
clusters:
  - name: homelab
    cluster:
      server: ${SERVER}
      certificate-authority-data: ${ca}
users:
  - name: movil
    user:
      token: ${token}
contexts:
  - name: homelab-movil
    context:
      cluster: homelab
      user: movil
current-context: homelab-movil
KUBECONFIG

echo "Listo: $OUT (permisos $(stat -c %a "$OUT"))"
echo "Pruébalo antes de enviarlo:  KUBECONFIG=$OUT kubectl auth whoami"
