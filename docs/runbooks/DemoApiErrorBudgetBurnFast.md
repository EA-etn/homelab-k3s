# 🌍 demolab está fallando

`DemoApiErrorBudgetBurnFast` · 🔴 **urgente** (suena) · Regla: `platform/monitoring/demo-api-slo.yaml` · SLOs: [docs/slo.md](../slo.md)

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **En parte**: responde, pero muchas peticiones fallan o van lentas |
| ⏱️ ¿Tengo que actuar ya? | **Sí**: a este ritmo, el presupuesto de errores del mes se acaba en menos de 5 días |
| 🔁 ¿Se arregla sola? | Rara vez. Casi siempre hay un cambio reciente detrás |

La etiqueta `slo` del mensaje dice qué falla: **disponibilidad** (respuestas 5xx) o **latencia**
(respuestas de más de 100 ms).

## 👉 Qué hacer

1. **Abre el dashboard «demo-api · SLOs»** en Grafana y mira cuándo empezó.
2. **¿Coincide con un despliegue?** Si sí, **vuelve a la versión anterior** antes de investigar
   ([cómo](README.md#volver-a-la-versión-anterior)). Primero se recupera el servicio.
3. **¿Falla una sola copia?** En el dashboard «demo-api», compara los dos pods. Si es solo uno,
   bórralo y Kubernetes crea otro:
   ```bash
   kubectl -n demo-api delete pod <pod>
   ```

## ✅ Cómo sé que está arreglado

El *burn rate* de 1 hora baja de 14,4 en el dashboard y llega **✅ RESUELTO**. Si se gastó más del
20 % del presupuesto, escribe un postmortem ([ejemplo](../postmortems/2026-12-09-corte-vpn.md)).

<details>
<summary>🔎 Para investigar más</summary>

### Qué mide exactamente
Salta si en 1 hora se gasta un 2 % del presupuesto de 30 días (o un 5 % en 6 horas), confirmado
por una ventana corta: el problema sigue ocurriendo **ahora**.

### Logs de la app (sin las respuestas 200)
```bash
kubectl -n demo-api logs -l app.kubernetes.io/name=demo-api --since=30m --prefix | grep -v " 200 "
```

### Si es latencia
¿Algún nodo está saturado? Dashboard **Node Exporter / USE Method / Node**. La Raspberry Pi tiene
menos CPU que vps-lab y, si se calienta, baja su frecuencia. Además, sus respuestas viajan por la VPN.
```bash
kubectl top pods -n demo-api
kubectl top nodes
```

</details>
