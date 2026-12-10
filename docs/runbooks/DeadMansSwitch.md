# 📵 Las alertas del homelab no funcionan

Aviso de **healthchecks.io** («homelab-alertmanager is DOWN»), por su propio bot de Telegram y por
email · Configuración: ruta `Watchdog` en [`apps/monitoring.yaml`](../../apps/monitoring.yaml)

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No se sabe**: ábrela en el navegador, [demolab.antoniocloud.dev](https://demolab.antoniocloud.dev) |
| ⏱️ ¿Tengo que actuar ya? | **Sí, en cuanto puedas**: mientras dure, **no te llegará ninguna otra alerta** |
| 🔁 ¿Se arregla sola? | A veces: si vps-lab se reinició, vuelve en unos minutos |

Alertmanager manda una señal de vida a healthchecks.io cada minuto. Este aviso significa que lleva
unos 7 minutos sin llegar. Por eso viene de fuera del homelab. El color naranja (*late*) no es una
alerta: la señal llegó algo tarde, pero dentro del margen.

## 👉 Qué hacer

Prometheus y Alertmanager viven en **vps-lab**. Ve de lo más grande a lo más pequeño:

1. **¿vps-lab está encendida?** Prueba a entrar:
   ```bash
   ssh antonio@216.45.53.36 uptime
   ```
   Si no responde, mira el panel de RackNerd (reiníciala desde allí si hace falta).
2. **¿El nodo está `Ready`?** `kubectl get nodes`. Si vps-lab está `NotReady`:
   `sudo systemctl status k3s-agent` en vps-lab.
3. **¿Alertmanager está en marcha?**
   ```bash
   kubectl -n monitoring get pods | grep alertmanager
   ```
   Si no está `Running`, mira los Events: `kubectl -n monitoring describe pod <pod>`.

## ✅ Cómo sé que está arreglado

En healthchecks.io el check vuelve a **UP** (verde) y llega su aviso de recuperación.

<details>
<summary>🔎 Para investigar más</summary>

### ¿Alertmanager consigue enviar la señal?
```bash
kubectl -n monitoring logs alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager | grep -i healthchecks
```
Errores de red: ¿vps-lab tiene internet? ¿La URL del Secret es correcta?

### Qué NO cubre
Si se cae **la Pi**, vps-lab sigue enviando la señal y healthchecks.io no avisa. Ese caso lo cubre
el propio Prometheus: salta 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### Cambiar la URL de la señal
```bash
read -rs HC_URL   # pega la URL nueva (no se ve) y pulsa Enter
kubectl -n monitoring create secret generic alertmanager-healthchecks \
  --from-file=url=/dev/stdin --dry-run=client -o yaml <<< "$HC_URL" | kubectl apply -f -
unset HC_URL
```

</details>
