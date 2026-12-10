# 🌍 demolab no responde

`DemoApiDown` · 🔴 **urgente** (suena) · Regla: `platform/monitoring/demo-api-alerts.yaml`

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **Sí**: ninguna de las dos copias de demo-api responde |
| ⏱️ ¿Tengo que actuar ya? | **Sí**: los visitantes ven un error |
| 🔁 ¿Se arregla sola? | A veces, si solo se estaban reiniciando los pods (2–3 minutos) |

## 👉 Qué hacer

Desde la laptop o el móvil (Termux), con la VPN encendida:

1. **¿Hubo un despliegue hace poco?** Es la causa más habitual.
   ```bash
   kubectl -n argocd get application demo-api
   ```
   Si está `Degraded` o `OutOfSync` justo después de un cambio, **vuelve a la versión anterior**:
   en `devsecops-pipeline`, `git revert` del último commit `chore(gitops): desplegar sha-…` y súbelo
   en un PR ([cómo](README.md#volver-a-la-versión-anterior)).
2. **¿Cómo están los pods?**
   ```bash
   kubectl -n demo-api get pods -o wide
   ```
   | Ves | Significa |
   |---|---|
   | `CrashLoopBackOff` o `Error` | La app falla al arrancar → `kubectl -n demo-api logs <pod> --previous` |
   | `ImagePullBackOff` | La imagen no existe → revisa el último commit del bot |
   | `Pending` | No hay nodo donde colocarlos → paso 3 |
   | `Running 1/1` | La app está bien: falla Prometheus, no la página → mira «Para investigar más», abajo |
3. **¿Los dos nodos están bien?** `kubectl get nodes`. Si los dos están `NotReady`, no hay dónde
   ejecutar la app: mira la alerta 🌐 [NodoInalcanzable](NodoInalcanzable.md).

## ✅ Cómo sé que está arreglado

```bash
curl -s https://demolab.antoniocloud.dev/health
```
Devuelve `{"status":"ok"}`, y en Telegram llega **✅ RESUELTO**.

<details>
<summary>🔎 Para investigar más</summary>

### Por qué existe esta alerta
Las alertas del SLO miden errores y lentitud en las peticiones. Si no queda ninguna copia, no hay
peticiones que medir y el SLO no ve nada: esta alerta cubre ese hueco. Salta cuando Prometheus no
lee las métricas de ninguna copia durante 2 minutos.

### Si los pods están `Running 1/1`
La app funciona, pero Prometheus no la ve. En Prometheus, **Status → Targets**, busca `demo-api`:
un error ahí apunta al ServiceMonitor o a la red entre nodos, no a la app.

### Pods en `Pending` o `Running 0/1`
```bash
kubectl -n demo-api describe pod <pod>    # sección Events, al final
```
`0/1` significa que la *readiness probe* (`/health`) falla.

</details>
