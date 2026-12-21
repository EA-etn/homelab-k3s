# 🌐 Un nodo no responde

`NodoInalcanzable` · 🟠 **aviso** (en silencio) · Regla: `platform/monitoring/nodes-alerts.yaml`

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No**: la otra copia, en vps-lab, sigue atendiendo. Puede ir algo más lenta: las visitas que iban a la copia caída se reintentan en la buena (hasta 2 s más) |
| ⏱️ ¿Tengo que actuar ya? | **No.** Solo si además llega una alerta 🔴 de la página |
| 🔁 ¿Se arregla sola? | **Casi siempre**: el 9 de diciembre, un corte de red de 2 h 18 min se resolvió solo ([postmortem](../postmortems/2026-12-09-corte-vpn.md)) |

Mientras dure, las alertas que son consecuencia (TargetDown, kubelet, la API…) quedan en silencio:
recibes **un mensaje al empezar y otro al terminar**. Esta alerta solo puede hablar de **la Pi**,
porque Prometheus vive en vps-lab. Si cae vps-lab, avisa healthchecks.io ([guía](DeadMansSwitch.md)).

## 👉 Qué hacer

1. **Nada por ahora.** Espera a ver si se resuelve sola.
2. **Si dura más de 1 hora**, mira si la Pi está encendida (sus luces).
3. **Si está encendida, el problema es la red.** Pregúntale a la caja negra qué tramo falla. Desde
   casa:
   ```bash
   ssh raspberrypi journalctl -t netwatch --since today
   ```
   | La caja negra dice | Qué falla | Qué hacer |
   |---|---|---|
   | `hub-publico` y `vps-lab-publico` CAÍDOS, `internet=ok` | La ruta de tu proveedor a RackNerd | Nada: es externo. Esperar |
   | Solo `hub-vpn` CAÍDO | El túnel WireGuard | `sudo systemctl restart wg-quick@wg0` en la Pi |
   | Solo `vps-lab-vpn` CAÍDO | El tramo hub → vps-lab | Mira la caja negra del hub (abajo) |
   | `router` CAÍDO | La red de casa | Revisa el router y el cable |

## ✅ Cómo sé que está arreglado

Llega **✅ RESUELTO** con cuánto duró (5 minutos después de que vuelva el nodo: así sus consecuencias se resuelven sin mensajes de ruido), y `kubectl get nodes` muestra los dos nodos `Ready`. Si fue un
corte largo, escribe un postmortem ([ejemplo](../postmortems/2026-12-09-corte-vpn.md)).

<details>
<summary>🔎 Para investigar más</summary>

### Qué mide exactamente
Prometheus no llega **ni al kubelet ni al node-exporter** del mismo nodo (misma IP) durante
3 minutos. Si solo fallara uno de los dos, sería ese componente y no saltaría.

### Si la Pi está caída del todo
No se puede gestionar el clúster (ni `kubectl` ni ArgoCD aplican cambios) hasta que vuelva. Las
apps siguen funcionando en vps-lab. Al encenderla, k3s arranca solo.

### La caja negra del otro lado
En el hub (sin `sudo` si tu usuario está en el grupo `adm`):
```bash
ssh antonio@107.175.134.57 sudo journalctl -t netwatch --since today
```
Si no puedes entrar a la Pi ni por la VPN, comprueba desde casa, sin VPN, si llegas a cada VPS por
su IP pública: `ping` y `mtr`.

</details>
