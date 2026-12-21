# Chaos engineering

Fallos provocados a propósito, con una hipótesis previa, para comprobar que el homelab aguanta y
avisa. Cada experimento sigue el mismo método: **estado estable → hipótesis → fallo → observación →
conclusión**.

| # | Experimento | Resultado |
|---|---|---|
| 0 | El nodo vuelve tras no estar disponible (`cordon` / `uncordon`) | ✅ El Descheduler devuelve un pod a su nodo |
| 1 | Matar un pod con tráfico | ✅ 300 peticiones, 0 fallidas |
| 2 | Desplegar una imagen que no existe | ✅ Sin impacto para los usuarios; aviso y vuelta atrás con `git revert` |
| 3 | Un 20 % de errores 5xx | ✅ Alerta crítica del SLO en ~21 minutos, como predice el cálculo |
| 4a | Apagar el PC (donde vive el monitoring) | ✅ healthchecks.io avisa desde fuera por Telegram y email |
| 4b | Apagar la Pi (control plane) | ⚠️→✅ La entrada (Traefik) y el DNS (CoreDNS) solo vivían en la Pi: 0 % de peticiones y ninguna alerta. Tras el arreglo, `TargetDown` en 10 min y la app responde en parte |
| 5 | Apagar la Pi en el clúster híbrido (Cloudflare → vps-lab) | ⚠️→✅ Antes: 5 de 10 peticiones con `504` tras 30 s. Con el arreglo (rendirse en 2 s y reintentar en la otra copia): **10 de 10 bien**, la mayoría en ~2,6 s. Aviso 🟠 en 3 min, en silencio |
| 6 | Apagar el hub de la VPN (`vps-estable`) | ✅ 38 de 38 peticiones bien; la caja negra señaló el hub en 1 min; el hub vuelve solo. Hallazgo: al volver, el monitoring se reinició y se perdió el ✅ del aviso. Arreglo: el monitoring tolera la pérdida de contacto |

**Incidentes reales** (no provocados), con su postmortem:

- [2026-12-09 · Corte de la VPN entre la Pi y vps-lab](postmortems/2026-12-09-corte-vpn.md): 2 h 18 min, causa externa; de ahí nace el vigilante de red `netwatch`

## 1 · Matar un pod con tráfico

- **Hipótesis:** si borro un pod de `demo-api` mientras recibe tráfico, no se pierde ninguna petición
  y no llega ninguna alerta.
- **Fallo:** 300 peticiones en 30 segundos y, en medio, `kubectl delete pod` del pod del PC.
- **Resultado:** ✅ 300 correctas, 0 fallidas. El sustituto se creó en el mismo nodo, respetando la
  regla de reparto obligatoria.
- **Por qué funciona:** el Service deja de enviar tráfico al pod que se apaga, el `preStop` da tiempo
  a Traefik a enterarse, y la otra réplica atiende mientras tanto.

## 2 · Desplegar una imagen que no existe

- **Hipótesis:** si se despliega una imagen inexistente, la app sigue funcionando con la versión
  anterior, ArgoCD muestra el problema, llega un aviso y se arregla con `git revert`.
- **Fallo:** un PR en `devsecops-pipeline` que cambia `image.tag` a `sha-0000000`.
- **Observación:**
  - El pod nuevo se queda en `ImagePullBackOff` (`sha-0000000: not found`) y los dos anteriores siguen
    `Running`, uno en cada nodo: `maxUnavailable: 0` impide sustituir la versión buena.
  - ArgoCD: `Synced` + `Progressing`.
  - A los ~10 minutos llega a Telegram 🟠 **TargetDown** ("33,33 % de los targets caídos"):
    Prometheus no puede leer las métricas del pod roto.
- **Recuperación:** *Revert* del PR en GitHub. El pod roto desaparece, ArgoCD vuelve a `Synced` +
  `Healthy` y el aviso se resuelve en **3 minutos**.
- **Resultado:** ✅ confirmada.
- **Hallazgos:**
  - ArgoCD tardó **~7 minutos** en aplicar el merge: revisa Git cada ~3 minutos, más margen y caché.
    En producción se configuraría un webhook de GitHub. Para no esperar:
    `kubectl -n argocd annotate application demo-api argocd.argoproj.io/refresh=hard --overwrite`.
  - La primera alerta no fue `KubePodNotReady` sino `TargetDown`: el monitoring detectó el fallo sin
    ninguna regla escrita para este caso.

## 3 · Un 20 % de errores 5xx

- **Hipótesis:** si el 20 % de las peticiones falla, en unos 25 minutos llega la alerta crítica de
  quema rápida del presupuesto, con su runbook, y se resuelve al quitar el fallo.
- **Fallo:** `chaos.errorRate: 0.2` en `values-homelab.yaml` (la app responde 500 a una fracción de
  las peticiones; `/health` y `/metrics` nunca fallan).
- **Observación:**
  - Un contador externo midió **406 fallos de unas 2.050 peticiones (19,8 %)** durante 34 minutos.
  - Los errores empezaron a las 22:53 y la alerta 🔴 **DemoApiErrorBudgetBurnFast** llegó a las
    **23:15**: unos 21 minutos. La disparó el par de ventanas **6 h / 30 min** (burn rate > 6×) antes
    que el par 1 h / 5 min (> 14,4×).
  - **Los pods siguieron `Running` y las probes en verde todo el tiempo.**
- **Recuperación:** *Revert* del PR; los errores pararon en cuanto se reiniciaron los pods.
- **Resultado:** ✅ confirmada.
- **Hallazgos:**
  - **Un pod `Running` no significa que los usuarios estén bien.** Kubernetes no vio ningún problema;
    lo detectó la alerta del SLO, que mide lo que viven los usuarios.
  - El aviso de resolución tarda unos 25 minutos: la ventana corta del par que disparó la alerta es de
    30 minutos. Es el precio de no alertar por picos de un segundo.
  - Con solo una semana de datos en Prometheus, la ventana "de 30 días" tiene pocas peticiones y cada
    error pesa más: el presupuesto bajó al ~60 %. Se normaliza al acumular el mes completo.

## 4a · Apagar el PC

- **Hipótesis:** el PC aloja Prometheus y Alertmanager. Si se apaga, nadie dentro de casa puede
  avisar, pero healthchecks.io deja de recibir la señal de vida (`Watchdog`) y avisa desde fuera en
  unos 7 minutos (periodo de 2 min + margen de 5 min).
- **Fallo:** apagar el portátil.
- **Observación:** llegó el aviso 🔴 **DOWN** de healthchecks.io **por Telegram y por email**. Al
  encender el PC, llegó el aviso 🟢 **UP**.
- **Resultado:** ✅ confirmada.
- **Hallazgo:** el aviso tarda algo más de 7 minutos: cuenta desde el último ping que llegó, no desde
  el apagado. Bajar el margen avisaría antes, pero daría falsas alarmas cada vez que Alertmanager se
  reinicia.

## 4b · Apagar la Pi

- **Hipótesis:** la Pi es el control plane. Sin ella, `kubectl` deja de funcionar, pero:
  - la réplica de demo-api del PC sigue atendiendo, y
  - Prometheus y Alertmanager (en el PC) envían `TargetDown` a Telegram.
- **Fallo:** `sudo poweroff` en la Pi.
- **Observación:**
  - `kubectl` dejó de responder, como se esperaba.
  - **30 de 30 peticiones fallaron** entrando por la IP del PC, con un pod de demo-api `Running` en él.
  - **No llegó ninguna alerta a Telegram.** Los logs de Alertmanager (con `crictl`, sin `kubectl`):
    `lookup hc-ping.com on 10.43.0.10:53: i/o timeout`.
  - Sí llegó el 🔴 **DOWN de healthchecks.io**, por Telegram y email: Alertmanager tampoco podía
    enviarle la señal de vida.
- **Resultado:** ❌ refutada. Encontró **dos puntos únicos de fallo**:

  | Pieza | Qué hace | El problema |
  |---|---|---|
  | **Traefik** | Recibe las peticiones HTTP y las pasa a un pod | k3s lo instala con 1 copia, y estaba en la Pi. El PC solo tiene `svclb-traefik`, que reenvía al Traefik de la Pi |
  | **CoreDNS** | Traduce nombres (`api.telegram.org`) a IPs dentro del clúster | 1 copia, en la Pi. Sin él, Alertmanager no encuentra a Telegram ni a healthchecks.io |

- **Hallazgos:**
  - **El dead man's switch salvó el experimento:** fue el único aviso que llegó. Es justo para lo que
    existe: el vigilante vive fuera del sistema vigilado.
  - Que un pod esté `Running` no basta: también tienen que estar vivas las piezas por las que pasa una
    petición (la entrada y el DNS).
  - Los componentes que trae k3s (Traefik, CoreDNS) vienen pensados para un solo nodo. En un clúster
    de dos hay que revisarlos.
- **Arreglo:**
  - **Traefik con 2 copias, una en cada nodo**, mediante un `HelmChartConfig` que gestiona ArgoCD
    ([`platform/traefik/`](../platform/traefik/helmchartconfig.yaml)). El primer intento dejó las 2
    copias en el PC: la regla de reparto contaba también el pod viejo de la Pi, que se iba a borrar.
    Se arregló con `matchLabelKeys: [pod-template-hash]`, igual que en demo-api.
  - **Alertmanager usa el DNS del propio nodo** (`dnsPolicy: Default`): solo necesita nombres de
    internet, así que sus avisos ya no dependen de CoreDNS. Lo comprueba el CI
    (`tests/monitoring`).
- **Límites conocidos** (con un solo control plane, no tienen arreglo barato):
  - Mientras la Pi está apagada, nadie quita su pod de demo-api de la lista de destinos (lo haría el
    control plane). Traefik seguirá enviándole parte de las peticiones: se espera que **falle una
    parte, no todas**. *(Sí tenía un arreglo barato: reintentar en la otra copia. Ver el experimento 5.)*
  - `demo-api.home.arpa` apunta a la IP de la Pi en `/etc/hosts`. Con la Pi apagada se entra por la IP
    del PC. En una empresa: 3 nodos de control plane y una IP virtual (kube-vip, MetalLB) que salta al
    nodo vivo.
- **Repetición con el arreglo** (Pi apagada a las 21:28):
  - Traefik, una copia en cada nodo; Alertmanager, con el DNS del nodo y sin errores en sus logs.
  - 🔴 **`TargetDown` llegó a Telegram a las 21:38**: 10 minutos, lo que espera la regla (`for: 10m`).
  - **7 de 30 peticiones (23 %) salieron bien** por el PC; antes, 0. Es lo que predice el cálculo: cada
    petición pasa por dos repartos al 50 % (¿qué Traefik? y ¿qué pod de demo-api?), y sin control
    plane nadie quita de las listas lo que vivía en la Pi: 50 % × 50 % = 25 %.
  - Esta vez no hizo falta el dead man's switch: las alertas salieron por el camino normal.
- **Resultado final:** ✅ las alertas sobreviven a la caída de la Pi. La app sobrevive **en parte**;
  el resto es el límite de tener un solo control plane.

## 5 · Apagar la Pi en el clúster híbrido

Primer experimento de la etapa 2: el 4b, repetido en el clúster de ahora (la Pi en casa y vps-lab en
Ashburn), con la página pública entrando por Cloudflare.

- **Estado estable:** demolab responde por Cloudflare. Una copia de demo-api y otra de Traefik en
  cada nodo; Prometheus y Alertmanager en vps-lab.
- **Hipótesis:** la Pi es el control plane. Al apagarla, demolab sigue respondiendo con la copia de
  vps-lab, y llega 🌐 `NodoInalcanzable` a Telegram, en silencio.
- **Fallo:** apagar la Pi (20 de diciembre, ~21:00).
- **Observación:**
  - Cloudflare mostraba **`504 Gateway time-out`** (*Host Error*). A veces la página cargaba, pero
    tras un buen rato, y volver atrás también tardaba.
  - El 504 lo devolvía **Traefik**: Cloudflare sí llegaba a vps-lab (si no, habría dado 521 o 522).
- **Causa:** el límite conocido del experimento 4b. Sin control plane, nadie quita el pod de la Pi de
  la lista de destinos de demo-api. Traefik reparte las peticiones entre las dos copias; las que tocan
  la de la Pi intentan conectar con un pod que ya no existe y **esperan 30 segundos** (el límite por
  defecto de Traefik) antes de dar 504. La página pide muchos archivos (HTML, estilos, JavaScript,
  fuentes, logos): basta con que uno caiga en la copia muerta para que se vea rota o tarde.
- **Resultado:** ❌ refutada. La copia de vps-lab estaba sana, pero la mitad de las peticiones no
  llegaban a ella.
- **Hallazgos:**
  - **«Hay una copia sana» no es lo mismo que «la página funciona»:** también importa a cuál envía
    Traefik cada petición. La línea 🌍 de las alertas decía «✅ Funcionando (1 de 2 copias)», y
    engañaba.
  - El 4b lo dio por «límite sin arreglo barato». Sí lo tenía: el problema no era quitar la copia
    muerta de la lista, sino **no esperarla**.
- **Arreglo:**
  - **Traefik se rinde en 2 s** al conectar con un pod (`dialTimeout`, en
    [`platform/traefik/helmchartconfig.yaml`](../platform/traefik/helmchartconfig.yaml)) en lugar
    de 30. Dentro del clúster una conexión tarda milisegundos, y por la VPN hasta la Pi unos 300 ms.
  - **Middleware `reintentar`** en las dos entradas de demo-api (demolab y la VPN): si una copia no
    acepta la conexión, la petición pasa a la otra
    ([`platform/demo-api-public/middlewares.yaml`](../platform/demo-api-public/middlewares.yaml)).
    Solo reintenta errores de red: si la app contesta, aunque sea un 500, no se repite.
  - **La línea 🌍 de las alertas** dice ahora «⚠️ Funciona con 1 de 2 copias (puede ir algo más
    lenta)» cuando falta una.
- **Medición antes del arreglo** (Pi apagada, 10 peticiones a `/health` desde fuera):
  `504` en 30,8 s y `200` en 0,5 s, **alternando**: 5 de 10 fallidas. El registro de Traefik en
  `vps-lab` (con `crictl`, sin `kubectl`) mostraba cuándo perdió la conexión con la API:
  `http2: client connection lost`. Desde ahí, usaba la última lista de destinos que conocía.
- **Repetición con el arreglo** (21 de diciembre, Pi apagada ~23:36):
  - **10 de 10 peticiones con `200`.** Ningún 504.
  - **8 de 10 tardaron ~2,6 s** y 2, menos de 1 s. No alternan como se esperaba: el reintento
    consume el turno de la copia buena, y la petición siguiente vuelve a empezar por la muerta. Casi
    todas pagan los 2 s del intento fallido.
  - 🟠 **«El nodo devops-lab no responde» llegó a las 23:39**, en silencio, ~3 min después del
    apagado, con «⚠️ Funciona con 1 de 2 copias (puede ir algo más lenta)».
- **Resultado final:** ✅ la página sobrevive a la caída de la Pi, más lenta. Las alertas, también.
- **Por qué 2 s y no 1 s:** cuando se pierde el primer paquete de una conexión, Linux lo repite al
  cabo de 1 s. Con 2 s cabe ese reintento (1 s + 0,3 s de la VPN); con 1 s, Traefik daría por muerta
  una copia sana cada vez que la VPN pierde un paquete. Y el límite vale para todo Traefik: Grafana,
  que no tiene reintento, daría errores. Bajarlo ahorraría ~1 s solo con la Pi apagada.
- **Hallazgos de la repetición:**
  - **El SLO de latencia no vio los 2,6 s:** lo mide la propia app, que respondía rápido; la espera
    era antes, en Traefik. El SLO mide desde la app, no desde el visitante. Pendiente: medirlo en
    Traefik o desde fuera.
  - **Ruido al volver la Pi:** al resolverse «nodo no responde», se levantó el silencio de sus
    consecuencias justo cuando se estaban resolviendo, y llegó un mensaje de 9 `TargetDown` (8 ya
    resueltas). Arreglo: la alerta del nodo sigue activa 5 min más tras volver (`keep_firing_for`).
  - **El «qué hacer» de un mensaje agrupado** era el del primer componente (`kubectl -n default …`),
    que no valía para los otros 8. Arreglo: si cada uno tiene el suyo, se da uno general.
- **¿Mover el control plane a la nube?** Se valoró y, de momento, no:
  [ADR 0001](adr/0001-control-plane-en-la-pi.md).

## 6 · Apagar el hub de la VPN

El fallo del 9 de diciembre, pero provocado y medido: se cae la pieza por la que pasa toda la VPN.

- **Estado estable:** las tres máquinas en marcha; la página responde en menos de 1 s, alternando
  entre la Pi y `vps-lab`.
- **Hipótesis:**
  - la página sigue respondiendo, ~2,5 s más lenta (como en el experimento 5);
  - llega 🟠 «El nodo devops-lab no responde», en silencio;
  - la caja negra de la Pi marca el hub caído **por IP pública y por la VPN**, con `internet` y
    `vps-lab-publico` bien: es el hub, no la red de casa;
  - el hub vuelve solo al encenderlo (VPN, caja negra, fail2ban y firewall).
- **Fallo:** *Shutdown* de `vps-estable` desde el panel de RackNerd (21 de diciembre, 00:16) y *Boot*
  hacia las 00:41.
- **Observación:**

  | Hora | Qué pasó | Fuente |
  |---|---|---|
  | 00:16:19 | La Pi: `hub-publico` CAÍDO, `vps-lab-publico` ok, `internet` ok | Caja negra de la Pi |
  | 00:16:38 | `vps-lab` ve lo mismo desde su lado | Caja negra de `vps-lab` |
  | 00:16–00:21 | **26 de 26 peticiones con `200`**, casi todas en ~2,5 s. La página dice siempre «vps-lab» | Bucle de `curl` |
  | 00:20 | 🟠 «El nodo devops-lab no responde», con «⚠️ Funciona con 1 de 2 copias» | Telegram |
  | ~00:21 | El control plane (la Pi) da por muertos los pods de `vps-lab` y crea otra copia de demo-api en la Pi | Edad de los pods |
  | 00:42:40 | `RECUPERADO … tras 26 min` en todos los tramos | Cajas negras |
  | ~00:42 | **Prometheus y Alertmanager se reinician** en `vps-lab` | Edad de los pods |
  | 00:43–00:45 | 12 de 12 peticiones con `200`, en 0,16–1 s; una copia de demo-api en cada nodo | Bucle y `kubectl` |
  | 00:44 | 🟠 `TargetDown` de kube-state-metrics (resuelto a las 00:49) | Telegram |
  | — | **Nunca llegó el ✅ RESUELTO** de «El nodo devops-lab no responde» | Telegram |

  El `mtr` de la Pi mostró el camino entero (Bolivia → Level3 → NTT → RackNerd, ~119 ms) y que se
  cortaba en el último salto: el propio hub.
- **Resultado:** ✅ en lo principal. La página no se cayó (38 de 38), la caja negra dio el
  diagnóstico en 1 minuto, lo que el 9 de diciembre no se pudo saber, y el hub volvió solo: los
  cuatro servicios `active` y la VPN reconectada en ~1 min.
- **Hallazgo: el monitoring se reinicia al volver la conexión.**
  - A los 5 minutos sin contacto, el control plane (la Pi) dio por muertos los pods de `vps-lab`,
    también Prometheus y Alertmanager. En realidad siguieron funcionando allí: por eso avisaron.
  - Al volver la VPN, `vps-lab` supo que «oficialmente» estaban borrados y **los reinició**.
  - Consecuencias: Prometheus y Alertmanager olvidaron que «nodo no responde» estaba activa, así
    que **nunca llegó su ✅**, y sin ella se coló un `TargetDown` de ruido de kube-state-metrics.
  - Expulsarlos no sirve de nada: el monitoring **solo puede vivir en `vps-lab`** (`nodeSelector`).
    demo-api sí debe moverse, porque tiene otro nodo donde ir.
- **Arreglo:** el monitoring (Prometheus, Alertmanager, Grafana, kube-state-metrics y el operador)
  tolera sin límite la pérdida de contacto con su nodo (`tolerations` de `unreachable` y
  `not-ready` en [`apps/monitoring.yaml`](../apps/monitoring.yaml)). Lo comprueba el CI
  (`tests/monitoring`). Pendiente: repetir el experimento para verlo.
- **Pendiente menor:** `KubeAggregatedAPIDown` llegó sin traducir (🤖) al volver la Pi en el
  experimento 5.

