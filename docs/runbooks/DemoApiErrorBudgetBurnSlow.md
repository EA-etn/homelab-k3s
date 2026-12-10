# 🌍 demolab tiene errores constantes

`DemoApiErrorBudgetBurnSlow` · 🟠 **aviso** (en silencio) · Regla: `platform/monitoring/demo-api-slo.yaml` · SLOs: [docs/slo.md](../slo.md)

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No**, pero falla o va lenta un poco más de lo aceptable, de forma continua |
| ⏱️ ¿Tengo que actuar ya? | **No hoy, pero sí esta semana** |
| 🔁 ¿Se arregla sola? | No: es una degradación pequeña que se mantiene |

Si a la vez llega 🔴 «demolab está fallando» del mismo SLO, esta se silencia: sigue
[aquella guía](DemoApiErrorBudgetBurnFast.md).

## 👉 Qué hacer

1. **Dashboard «demo-api · SLOs», rango de 7 días.** ¿Subió de golpe (un cambio) o poco a poco
   (algo que se degrada)?
2. **Busca qué cambió en ese momento:** despliegues de la app (commits `chore(gitops)` en
   `devsecops-pipeline`), cambios en este repo o una actualización de los nodos.
3. **Apúntalo como tarea** y arréglalo en un momento tranquilo. Si fue un despliegue, plantéate
   revertirlo.

## ✅ Cómo sé que está arreglado

El *burn rate* de 1 día baja de 3 y llega **✅ RESUELTO**.

<details>
<summary>🔎 Para investigar más</summary>

### Qué mide exactamente
Salta si se gasta un 10 % del presupuesto de 30 días en 1 día, o en 3 días. Una alerta de umbral
fijo nunca vería una degradación tan pequeña y continua.

### Pistas habituales
- **Latencia siempre en el mismo nodo:** compara la Pi y vps-lab en el dashboard **demo-api**.
- **Más tráfico:** un HPA en su máximo indica falta de capacidad: `kubectl -n demo-api get hpa`.
- Si el presupuesto restante baja del 25 %, aplica la
  [política de presupuesto](../slo.md#política-de-presupuesto-de-errores): solo cambios que mejoran la fiabilidad.

</details>
