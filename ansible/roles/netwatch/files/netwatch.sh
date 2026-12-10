#!/usr/bin/env bash
# Vigilante de red del homelab. Cada minuto hace ping a cada tramo del camino (router, internet,
# las VPS por IP pública y por la VPN) y escribe en el journal SOLO cuando algo cambia:
#
#   CAIDO hub-vpn (10.10.0.1) · estado: router=ok internet=ok hub-publico=ok hub-vpn=CAIDO ...
#   RECUPERADO hub-vpn (10.10.0.1) tras 138 min · estado: ...
#
# Al caer un destino guarda además el camino (mtr) o el último contacto de WireGuard, para ver
# después en qué tramo se cortó. El registro queda en el disco de la propia máquina: sobrevive
# aunque la red esté cortada y Prometheus no pueda leerla.
#
#   journalctl -t netwatch --since "2026-12-09 15:00"
#
# Los destinos están en /etc/netwatch/targets (una línea "nombre ip"; "gateway" es el router).
set -uo pipefail

TARGETS=${NETWATCH_TARGETS:-/etc/netwatch/targets}
STATE=${NETWATCH_STATE:-/var/lib/netwatch}
INTERVAL=${NETWATCH_INTERVAL:-60}

log() { logger -t netwatch -p "user.$1" -- "$2"; }

gateway() { ip -4 route show default | awk '{print $3; exit}'; }

# IPs privadas (la VPN): mtr no ve nada dentro del túnel, así que se mira WireGuard
is_private() { [[ $1 =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.) ]]; }

# Último contacto de cada vecino de wg0. Solo las IPs permitidas y la antigüedad: nunca las claves
wg_status() {
  command -v wg >/dev/null || return 0
  local now; now=$(date +%s)
  wg show wg0 dump 2>/dev/null | tail -n +2 | while IFS=$'\t' read -r _ _ _ allowed handshake _; do
    if [[ $handshake == 0 ]]; then echo "wg0 ${allowed}: sin contacto desde que arrancó"
    else echo "wg0 ${allowed}: último contacto hace $(( now - handshake )) s"; fi
  done
}

# Detalle del corte: en qué salto se pierde (destinos públicos) o el estado de WireGuard (VPN)
detail() {
  local name=$1 ip=$2
  if is_private "$ip"; then
    wg_status | while IFS= read -r l; do log warning "detalle ${name}: ${l}"; done
  elif command -v mtr >/dev/null; then
    mtr -n -r -w -c 10 "$ip" 2>&1 | while IFS= read -r l; do log warning "mtr ${name}: ${l}"; done
  fi
}

check() {
  local -a changes=()
  local summary="" name ip now prev since
  while read -r name ip _; do
    [[ -z ${name:-} || $name == \#* ]] && continue
    [[ $ip == gateway ]] && ip=$(gateway)
    # 3 pings: un paquete perdido suelto no cuenta como caída
    if [[ -n $ip ]] && ping -n -q -c 3 -W 2 "$ip" >/dev/null 2>&1; then now=ok; else now=CAIDO; fi
    read -r prev since 2>/dev/null < "${STATE}/${name}" || { prev=ok; since=$(date +%s); }
    if [[ $now != "$prev" ]]; then
      changes+=("${name} ${ip:-?} ${now} ${since}")
      echo "${now} $(date +%s)" > "${STATE}/${name}"
    fi
    summary+="${name}=${now} "
  done < "$TARGETS"

  local c
  for c in "${changes[@]}"; do
    read -r name ip now since <<< "$c"
    if [[ $now == CAIDO ]]; then
      log warning "CAIDO ${name} (${ip}) · estado: ${summary% }"
      detail "$name" "$ip"
    else
      log notice "RECUPERADO ${name} (${ip}) tras $(( ($(date +%s) - since) / 60 )) min · estado: ${summary% }"
    fi
  done
}

mkdir -p "$STATE"
[[ -r $TARGETS ]] || { log err "no encuentro la lista de destinos ${TARGETS}"; exit 1; }
log info "arranca: vigila $(grep -cv '^\s*\(#\|$\)' "$TARGETS") destinos cada ${INTERVAL} s"
while true; do
  check
  sleep "$INTERVAL"
done
