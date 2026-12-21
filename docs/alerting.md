# Alertas en Telegram

Prometheus evalúa las reglas, Alertmanager decide a quién avisar y Telegram entrega el mensaje
con un enlace al [runbook](runbooks/README.md) de la alerta.

```
Prometheus ──alerta──▶ Alertmanager ──agrupa, silencia, enruta──▶ Bot de Telegram ──▶ tu móvil
```

## Qué llega y qué no

| Alerta | ¿Mensaje? | ¿Suena el móvil? |
|---|---|---|
| 🔴 **La página está caída o en riesgo** (`critical` de categoría página: `DemoApiDown`, quema rápida del SLO) | ✅ Sí, y otro al resolverse | 🔔 **Sí**, también al resolverse: si te despertó la caída, te avisa de que ya volvió |
| 🟠 **Todo lo demás** (red, nodos, certificados, pods, disco, monitorización…), aunque sea `critical` | ✅ Sí, y otro al resolverse | 🔕 No: llega y se ve en el chat y en la barra de notificaciones, pero no suena ni vibra |
| `info` (p. ej. `DemoApiSingleNode`) | ❌ No | Informativas: se ven en Grafana y Alertmanager |
| `Watchdog` | ❌ No (va a healthchecks.io) | Está siempre activa: es la señal de vida del [dead man's switch](#dead-mans-switch) |

La idea: **solo te interrumpe lo que notan los visitantes.** Un corte de red a las 3 de la mañana que
no afecta a la página te espera en el chat hasta que te despiertas.

### Cómo se lee un mensaje

Cada mensaje responde a tres preguntas: **¿la página está bien? ¿es urgente? ¿qué hago?** En español,
con los términos técnicos en inglés (pod, CrashLoopBackOff, deployment…):

```
🟠 AVISO · 🌐 Red
El nodo devops-lab no responde
Prometheus no llega ni a su kubelet ni a su node-exporter (10.10.0.2) desde hace 3 minutos…
🌍 Página web: ⚠️ Funciona con 1 de 2 copias (puede ir algo más lenta)
⏱️ ¿Urgente? No: la página sigue con la otra copia. Si llega una alerta 🔴 de la página, entonces sí
👉 Qué hacer: nada por ahora. Si dura más de 1 hora, mira la caja negra: ssh raspberrypi y journalctl -t netwatch --since today
📖 Guía rápida
```

```
✅ RESUELTO · 🌐 Red
El nodo devops-lab no responde      ← tachado
⏱️ Duró 2h 15m 28s
```

- **Tipo de problema:** 🌍 Página web · 🌐 Red · 🖥️ Servidor · 📦 App · 💾 Disco · 🔒 Certificado ·
  📊 Monitorización. En las alertas propias es la etiqueta `categoria`; en las estándar se deduce del nombre.
- **🌍 Página web** no es un texto fijo: Prometheus cuenta **en ese momento** cuántas copias de demo-api
  responden: `✅ Funcionando (2 de 2)`, `⚠️ Funciona con 1 de 2 copias` (la caída se salta con un reintento, así que puede ir algo más lenta) o `❌ Caída (0 de 2)`.
- **Alertas estándar de Kubernetes:** las 22 más comunes (TargetDown, KubePodCrashLooping, disco lleno…)
  están traducidas en su origen (`defaultRules.additionalRuleAnnotations` en `apps/monitoring.yaml`).
  Las demás llegan en inglés con la marca 🤖.
- **Campos** de cada alerta: `summary` (título), `description` (detalle), `pagina`, `urgencia` y `accion`.
  Una alerta nueva debe llevarlos para que el mensaje quede completo.

- **Agrupación:** alertas con el mismo nombre llegan en **un solo mensaje**, con una línea por cada
  una (namespace, pod...): `TargetDown` en cinco namespaces es un mensaje, no cinco (`group_by: [alertname]`).
- **Repetición:** si una alerta sigue activa, se recuerda cada 4 horas.
- **Inhibición:** si salta una `critical`, no se avisa también de la `warning` del mismo problema.
  Si se quema rápido el presupuesto de un SLO, no se avisa también de la quema lenta.
- **Causa raíz:** si un nodo no responde ([`NodoInalcanzable`](runbooks/NodoInalcanzable.md)), se
  silencian sus consecuencias (`TargetDown`, kubelet, la API, CoreDNS, cert-manager sin métricas, pods
  sin réplica...) mientras dure. Las alertas de los SLO de demo-api **nunca** se silencian: miden lo
  que notan los usuarios. Las silenciadas no se pierden: si siguen activas cuando el nodo vuelve,
  avisan entonces. Así, un corte como el del [9 de diciembre](postmortems/2026-12-09-corte-vpn.md)
  pasa de más de una docena de avisos a **un mensaje al empezar y otro al terminar**.

La configuración está en [`apps/monitoring.yaml`](../apps/monitoring.yaml) (sección `alertmanager`)
y el CI la valida con `amtool` ([`tests/alertmanager/`](../tests/alertmanager)).

## Puesta en marcha (una vez)

El token del bot es una credencial: **no va en Git ni se pega en ningún chat**. Vive en un
Secret de Kubernetes creado a mano, igual que la contraseña de Grafana.

1. **Crear el bot.** En Telegram, abre [@BotFather](https://t.me/BotFather), envía `/newbot`,
   elige un nombre y un usuario acabado en `bot`. Te dará un **token**.
2. **Escribir al bot.** Abre el chat con tu bot y envíale cualquier mensaje (por ejemplo `hola`).
   Un bot no puede escribirte hasta que tú le escribas primero.
3. **Guardar el token y obtener tu chat ID** (en el PC, sin que el token quede en el historial):
   ```bash
   read -rs -p "Token del bot: " TG_TOKEN; echo
   curl -s "https://api.telegram.org/bot${TG_TOKEN}/getUpdates" | grep -o '"chat":{"id":-\?[0-9]*' | head -1
   ```
   El número tras `"id":` es tu **chat ID**.
4. **Crear el Secret:**
   ```bash
   read -r -p "Chat ID: " TG_CHAT
   kubectl -n monitoring create secret generic alertmanager-telegram \
     --from-literal=bot-token="${TG_TOKEN}" --from-literal=chat-id="${TG_CHAT}"
   unset TG_TOKEN TG_CHAT
   ```

El Secret debe existir **antes** de desplegar la configuración: Alertmanager lo monta como archivos
y su pod no arranca sin él.

## Dead man's switch

**El problema:** Prometheus y Alertmanager corren en el PC. Si el PC se apaga (o se va la luz o
internet), las alertas se apagan con él y **no llega ningún aviso**.

**La solución:** Alertmanager envía cada minuto la alerta `Watchdog` (siempre activa) a
[healthchecks.io](https://healthchecks.io), un servicio **de fuera de casa**. Si deja de recibirla
unos 7 minutos (2 de periodo + 5 de gracia), healthchecks.io avisa por Telegram y email. Qué hacer entonces:
[runbook](runbooks/DeadMansSwitch.md).

```
Alertmanager ──Watchdog cada minuto──▶ healthchecks.io ──¿7 min sin señal?──▶ Telegram
```

| Si cae… | ¿Quién avisa? |
|---|---|
| El PC, la luz o internet de casa | healthchecks.io (deja de recibir el Watchdog) |
| Alertmanager o Prometheus | healthchecks.io |
| La Raspberry Pi | Prometheus, desde el PC (`TargetDown`) |

**Puesta en marcha (una vez):**

1. En healthchecks.io: **Add Check** con *Period* 2 minutos y *Grace Time* 5 minutos. El periodo
   es de 2 minutos aunque el ping salga cada minuto: Alertmanager a veces tarda hasta ~2 minutos en
   reenviarlo (`group_interval` + `repeat_interval`), y con 1 minuto el check se pondría en naranja
   (*late*) sin motivo. En
   **Integrations**, conecta Telegram (healthchecks usa su propio bot). En la descripción del
   check, pega el enlace al [runbook](runbooks/DeadMansSwitch.md).
2. Copia la **Ping URL** del check. Es una credencial: quien la tenga puede enviar señales falsas.
3. Crea el Secret (en el PC, sin que la URL quede en el historial):
   ```bash
   read -rs HC_URL   # pega la URL (no se ve) y pulsa Enter
   kubectl -n monitoring create secret generic alertmanager-healthchecks --from-file=url=/dev/stdin <<< "$HC_URL"
   unset HC_URL
   ```

Como el de Telegram, este Secret debe existir **antes** de desplegar la configuración.

## Probarlo

Envía alertas de prueba directamente a Alertmanager, una de cada nivel, para oír la diferencia:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093 &
```

🟠 **En silencio** (llega sin sonido):
```bash
curl -s -XPOST localhost:9093/api/v2/alerts -H 'Content-Type: application/json' -d '[{
  "labels": {"alertname": "PruebaAviso", "severity": "warning", "categoria": "red"},
  "annotations": {"summary": "Alerta de prueba (en silencio)", "description": "Si lees esto sin que haya sonado, el nivel 🟠 funciona.",
                  "pagina": "✅ Funcionando (prueba)", "urgencia": "No, es una prueba", "accion": "nada",
                  "runbook_url": "https://github.com/EA-etn/homelab-k3s/blob/main/docs/alerting.md"}
}]'
```

🔴 **Con sonido** (solo las de la página):
```bash
curl -s -XPOST localhost:9093/api/v2/alerts -H 'Content-Type: application/json' -d '[{
  "labels": {"alertname": "PruebaUrgente", "severity": "critical", "categoria": "pagina"},
  "annotations": {"summary": "Alerta de prueba (con sonido)", "description": "Si ha sonado, el nivel 🔴 funciona.",
                  "pagina": "✅ Funcionando (prueba)", "urgencia": "No, es una prueba", "accion": "nada",
                  "runbook_url": "https://github.com/EA-etn/homelab-k3s/blob/main/docs/alerting.md"}
}]'
```

En unos 30 segundos (`group_wait`) llega cada mensaje. Caducan solas a los 5 minutos
(`resolve_timeout`) y entonces llega su ✅ RESUELTO.

## Silenciar una alerta (mantenimiento)

Antes de apagar un nodo a propósito, crea un **silencio** en la interfaz de Alertmanager
(`localhost:9093` con el port-forward anterior → **New Silence**), con un motivo y una duración.
Así no recibes alertas de algo planificado.

## Cambiar el token

```bash
kubectl -n monitoring delete secret alertmanager-telegram
# y repetir los pasos 3 y 4
```
