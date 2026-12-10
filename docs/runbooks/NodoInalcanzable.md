# NodoInalcanzable

**Severidad:** warning (🟠, llega en silencio: la página sigue con la otra copia) · **Regla:** `platform/monitoring/nodes-alerts.yaml`

## Qué significa

Prometheus no llega **ni al kubelet ni al node-exporter** de un nodo desde hace 3 minutos: el nodo
está apagado o la red hacia él (la VPN wg0) está cortada. Si solo fallara uno de los dos, sería ese
componente y no saltaría esta alerta.

Mientras dure, Alertmanager **silencia sus consecuencias** (`TargetDown` de cada componente, kubelet,
la API, CoreDNS, cert-manager sin métricas, pods sin réplica...): un solo mensaje en lugar de una
docena. Las silenciadas no se pierden: si siguen activas cuando el nodo vuelve, avisan entonces.

Prometheus y Alertmanager viven en `vps-lab`, así que esta alerta solo puede hablar de **la Pi**.
Si el que cae es `vps-lab`, avisa healthchecks.io ([DeadMansSwitch](DeadMansSwitch.md)).

## Impacto

- **demo-api** sigue respondiendo con la réplica del otro nodo (mira el dashboard **demo-api · SLOs**).
- Si el nodo caído es la Pi (control plane), **no se puede gestionar el clúster** desde fuera: ni
  `kubectl` desde el PC ni ArgoCD aplican cambios hasta que vuelva.

## Diagnóstico

1. **¿El nodo está encendido?** Entra por SSH con la VPN, o mira la Pi en persona.
   ```bash
   ssh antonio@10.10.0.2 uptime
   ```
2. **Si está encendido, es la red.** El vigilante de red dice qué tramo falla, en cada máquina:
   ```bash
   ssh antonio@10.10.0.2 journalctl -t netwatch --since "-1h"
   ```
   | Lo que registra la Pi | Tramo que falla |
   |---|---|
   | `hub-publico` y `vps-lab-publico` CAÍDOS, `internet` ok | La ruta de casa a RackNerd (el `mtr` dice en qué salto) |
   | Solo `hub-vpn` CAÍDO | WireGuard (`sudo wg show` en la Pi y en el hub) |
   | Solo `vps-lab-vpn` CAÍDO | El tramo hub → vps-lab (mira también el registro del hub) |
   | `router` CAÍDO | La red de casa |
3. **Si no puedes entrar a la Pi** ni por la VPN: comprueba desde casa, sin VPN, si llegas a cada VPS
   por su IP pública (`ping`, `mtr`).

## Mitigación

- **Nodo apagado o colgado:** encenderlo o reiniciarlo. k3s arranca solo y los pods vuelven.
- **Fallo de red externo** (ruta del proveedor o de RackNerd): no hay nada que reiniciar en el
  homelab; la app sigue con la otra réplica. Esperar y documentar.
- **WireGuard:** `sudo systemctl restart wg-quick@wg0` en la máquina afectada.

## Verificación

El mensaje ✅ RESUELTA llega a Telegram y `kubectl get nodes` muestra los dos nodos `Ready`. Si
fue un corte real, escribe un postmortem (ejemplo: [2026-12-09](../postmortems/2026-12-09-corte-vpn.md)).
