# 🌍 Se agotó el presupuesto de errores del mes

`DemoApiErrorBudgetExhausted` · 🟠 **aviso** (en silencio) · Regla: `platform/monitoring/demo-api-slo.yaml` · SLOs: [docs/slo.md](../slo.md)

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No necesariamente**: no habla de ahora, sino del balance de los últimos 30 días |
| ⏱️ ¿Tengo que actuar ya? | **No es una caída**, pero ya no queda margen: el SLO del mes está incumplido |
| 🔁 ¿Se arregla sola? | Sí, con el tiempo: los fallos antiguos van saliendo de la ventana de 30 días |

## 👉 Qué hacer

Aplicar la [política de presupuesto de errores](../slo.md#política-de-presupuesto-de-errores):

1. **Congela los cambios arriesgados** en demo-api y en el clúster hasta que el presupuesto se recupere.
2. **Escribe un postmortem** de lo que lo gastó ([ejemplo](../postmortems/2026-12-09-corte-vpn.md)):
   qué pasó, por qué no se vio antes y qué cambia.
3. **Dedica el trabajo a fiabilidad:** más réplicas, mejores tests, alertas más tempranas.

## ✅ Cómo sé que está arreglado

El presupuesto restante vuelve a ser positivo (dashboard «demo-api · SLOs») y llega **✅ RESUELTO**.

<details>
<summary>🔎 Para investigar más</summary>

Si el SLO se incumple a menudo sin un fallo claro, quizá el objetivo no es realista para esta
infraestructura. Revisarlo es válido, pero como una decisión explícita y documentada en [docs/slo.md](../slo.md).

</details>
