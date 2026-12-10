# 🌍 Las dos copias de demolab están en el mismo nodo

`DemoApiSingleNode` · ℹ️ **informativa** (no envía mensaje: se ve en Grafana y Alertmanager) · Regla: `platform/monitoring/demo-api-alerts.yaml`

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No**, funciona |
| ⏱️ ¿Tengo que actuar ya? | **No**, pero si ese nodo cae, la página se queda sin copias hasta que Kubernetes las mueva |
| 🔁 ¿Se arregla sola? | **Normalmente sí**: cuando el otro nodo vuelve, el Descheduler le devuelve una copia en unos minutos |

## 👉 Qué hacer

1. **¿El otro nodo está bien?** `kubectl get nodes`. Si está `NotReady`, esa es la causa: mira
   🌐 [NodoInalcanzable](NodoInalcanzable.md). Al volver, la copia regresa sola.
2. **Si los dos llevan un rato `Ready` y no se reparte,** borra uno de los pods: el nuevo se colocará
   en el otro nodo, y no se pierde ninguna petición (apagado limpio y PDB).
   ```bash
   kubectl -n demo-api get pods -o wide
   kubectl -n demo-api delete pod <pod>
   ```

## ✅ Cómo sé que está arreglado

`kubectl -n demo-api get pods -o wide` muestra una copia en `devops-lab` y otra en `vps-lab`.

<details>
<summary>🔎 Para investigar más</summary>

El chart reparte las copias con `topologySpreadConstraints` (`DoNotSchedule`, con
`nodeTaintsPolicy: Honor`): una por nodo, y un nodo caído no cuenta, así que las dos van al que
queda. Cuando vuelve, el Descheduler expulsa una para que el reparto vuelva a ser una y una
([chaos.md](../chaos.md), experimento 0).

</details>
