# 📖 Guías rápidas

Una guía responde a una pregunta: **acaba de llegar esta alerta, ¿qué hago?** Cada mensaje de
Telegram enlaza a la suya con «📖 Guía rápida». Están pensadas para leerlas en el móvil:

- **⚡ En 10 segundos:** ¿la página está caída? ¿Tengo que actuar ya? ¿Se arregla sola?
- **👉 Qué hacer:** dos o tres pasos.
- **✅ Cómo sé que está arreglado.**
- **🔎 Para investigar más:** los detalles técnicos, plegados al final.

| Mensaje | Alerta | Nivel | Guía |
|---|---|---|---|
| 🌍 demolab no responde | `DemoApiDown` | 🔴 suena | [DemoApiDown](DemoApiDown.md) |
| 🌍 demolab está fallando | `DemoApiErrorBudgetBurnFast` | 🔴 suena | [DemoApiErrorBudgetBurnFast](DemoApiErrorBudgetBurnFast.md) |
| 🌍 demolab tiene errores constantes | `DemoApiErrorBudgetBurnSlow` | 🟠 silencio | [DemoApiErrorBudgetBurnSlow](DemoApiErrorBudgetBurnSlow.md) |
| 🌍 Se agotó el presupuesto de errores | `DemoApiErrorBudgetExhausted` | 🟠 silencio | [DemoApiErrorBudgetExhausted](DemoApiErrorBudgetExhausted.md) |
| 🌍 Las dos copias en el mismo nodo | `DemoApiSingleNode` | ℹ️ sin mensaje | [DemoApiSingleNode](DemoApiSingleNode.md) |
| 🌐 Un nodo no responde | `NodoInalcanzable` | 🟠 silencio | [NodoInalcanzable](NodoInalcanzable.md) |
| 🔒 Un certificado no se renueva | `CertificateExpiringSoon`, `CertificateNotReady`, `CertManagerMetricsAbsent` | 🟠 silencio | [Certificados](Certificados.md) |
| 🤖 Alertas estándar de Kubernetes | TargetDown, KubePodCrashLooping, disco lleno… (22) | 🟠 silencio | [Kubernetes](Kubernetes.md) |
| 📵 Las alertas no funcionan | Aviso de healthchecks.io | por su bot | [DeadMansSwitch](DeadMansSwitch.md) |

Cómo se leen los mensajes y qué suena: [docs/alerting.md](../alerting.md).

## Ante cualquier alerta

1. **Lee el mensaje:** la línea 🌍 dice si la página está bien, comprobado en el momento.
2. **Mitiga primero, investiga después:** volver a la versión anterior suele ser más rápido que
   arreglar el fallo en caliente.
3. **Espera el ✅ RESUELTO** de Telegram.
4. **Aprende:** si fue un corte largo o se gastó una parte importante del presupuesto, escribe un
   postmortem sin culpables ([ejemplo](../postmortems/2026-12-09-corte-vpn.md)).

## Volver a la versión anterior

En el repo `devsecops-pipeline`, revierte el último commit del bot (`chore(gitops): desplegar sha-…`)
y súbelo en un PR:

```bash
git checkout main && git pull
git log --oneline -5 -- chart/demo-api/values-homelab.yaml   # el último "desplegar sha-…"
git checkout -b revert-despliegue
git revert --no-edit <sha-del-commit>
git push -u origin revert-despliegue                          # y abre el PR
```

Al hacer merge, ArgoCD despliega la imagen anterior. No uses `kubectl rollout undo`: ArgoCD lo
desharía (`selfHeal`).

## Comandos que se repiten

```bash
# Estado de la app y en qué nodo está cada copia
kubectl -n demo-api get pods -o wide

# Por qué un pod no arranca o se reinicia
kubectl -n demo-api describe pod <pod>
kubectl -n demo-api logs <pod> --previous

# Últimos eventos del namespace
kubectl -n demo-api get events --sort-by=.lastTimestamp | tail -20

# Qué versión está desplegada y si ArgoCD está sincronizado
kubectl -n argocd get application demo-api
kubectl -n demo-api get deploy demo-api -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```
