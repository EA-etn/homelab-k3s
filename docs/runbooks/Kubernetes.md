# 🤖 Alertas estándar de Kubernetes

Alertas que trae kube-prometheus-stack, traducidas en su origen (`defaultRules.additionalRuleAnnotations`
en [`apps/monitoring.yaml`](../../apps/monitoring.yaml)). Todas llegan 🟠 **en silencio**: ninguna mide
directamente la página. Si la página falla, avisan sus propias alertas 🔴.

Cada una responde a lo mismo: **qué significa**, **¿la página está caída?** y **qué hacer**. Los
comandos llevan `<namespace>`, `<pod>`… que el mensaje de Telegram ya trae rellenos.

Las que no están aquí llegan en inglés (marcadas con 🤖) y enlazan a la documentación oficial,
[runbooks.prometheus-operator.dev](https://runbooks.prometheus-operator.dev).

## 📊 Monitorización

### TargetDown

Prometheus no puede leer las métricas de un componente (el mensaje dice cuál y en qué namespace).

🌍 **¿La página está caída?** No: solo faltan métricas de ese componente.

👉 **Qué hacer:**
1. Mira si su pod está `Running`: `kubectl -n <namespace> get pods`.
2. Si la Pi no responde, llega también 🌐 [NodoInalcanzable](NodoInalcanzable.md) y esta queda en silencio.
3. Si el pod está bien, en Prometheus → **Status → Targets** sale el error concreto.

## 📦 App

### KubePodCrashLooping

Un pod está en `CrashLoopBackOff`: arranca, falla y Kubernetes lo reinicia una y otra vez.

🌍 **¿La página está caída?** Depende: si es demo-api, la otra copia sigue atendiendo.

👉 **Qué hacer:**
1. Mira por qué falla, en la ejecución anterior: `kubectl -n <namespace> logs <pod> --previous`.
2. Si empezó tras un despliegue, vuelve a la versión anterior ([cómo](README.md#volver-a-la-versión-anterior)).

### KubePodNotReady

Un pod lleva 15 minutos arrancado pero sin estar `Ready`: no recibe tráfico.

🌍 **¿La página está caída?** No, salvo que sea la única copia.

👉 **Qué hacer:**
1. Mira los Events del final: `kubectl -n <namespace> describe pod <pod>`.
2. Suele ser la *readiness probe* fallando o un pod en `Pending` sin nodo donde colocarse.

### KubeDeploymentReplicasMismatch

Un deployment lleva 15 minutos con menos réplicas de las que debería.

🌍 **¿La página está caída?** No, mientras quede al menos una réplica.

👉 **Qué hacer:**
1. Busca pods en `Pending` o `CrashLoopBackOff`: `kubectl -n <namespace> get pods`.
2. `Pending` con un nodo caído es normal: vuelve sola cuando el nodo regresa.

### KubeDeploymentRolloutStuck

Un despliegue (*rollout*) no avanza: la versión nueva no llega a estar lista.

🌍 **¿La página está caída?** No: siguen activas las réplicas de la versión anterior.

👉 **Qué hacer:**
1. `kubectl -n <namespace> rollout status deploy/<deployment>`.
2. Si la imagen nueva falla, vuelve atrás con `git revert` ([cómo](README.md#volver-a-la-versión-anterior)).

### KubeStatefulSetReplicasMismatch

Un statefulset lleva 15 minutos con menos réplicas de las que debería.

🌍 **¿La página está caída?** No, salvo que sea Prometheus o Alertmanager (entonces fallan las alertas).

👉 **Qué hacer:**
1. `kubectl -n <namespace> get pods` y `describe` del que no esté `Running`.

### KubeDaemonSetRolloutStuck

Un daemonset (un pod por nodo, como node-exporter) no está en todos los nodos.

🌍 **¿La página está caída?** No.

👉 **Qué hacer:**
1. Mira en qué nodo falta: `kubectl -n <namespace> get pods -o wide`.
2. Con un nodo caído es normal: se arregla cuando vuelve.

### KubeContainerWaiting

Un contenedor lleva 1 hora esperando para arrancar.

🌍 **¿La página está caída?** No.

👉 **Qué hacer:**
1. `kubectl -n <namespace> describe pod <pod>`: el motivo sale en `Reason`.
2. Suele ser `ImagePullBackOff`: la imagen o el tag no existen.

### KubeJobFailed

Un job (una tarea que se ejecuta una vez) terminó con error.

🌍 **¿La página está caída?** No.

👉 **Qué hacer:**
1. Mira el error: `kubectl -n <namespace> logs job/<job>`.
2. Cuando lo hayas revisado, bórralo y la alerta se resuelve: `kubectl -n <namespace> delete job <job>`.

## 🖥️ Servidor

### KubeNodeNotReady

Kubernetes lleva 15 minutos sin poder usar un nodo.

🌍 **¿La página está caída?** No, mientras el otro nodo atienda la página.

👉 **Qué hacer:**
1. Mira las Conditions: `kubectl describe node <nodo>`.
2. Si es la Pi y no responde, sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### KubeNodeUnreachable

Kubernetes ha marcado un nodo como inalcanzable.

🌍 **¿La página está caída?** No, mientras el otro nodo atienda la página.

👉 **Qué hacer:**
1. Sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md): ¿está encendido? ¿Qué dice la caja negra de la red?

### KubeletDown

Prometheus no encuentra ningún kubelet (el agente de Kubernetes en cada nodo).

🌍 **¿La página está caída?** Mira primero si la página responde.

👉 **Qué hacer:**
1. `kubectl get nodes`.
2. Suele ser la red hacia la Pi: sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### KubeletInstanceUnreachable

Prometheus no llega al kubelet de un nodo desde hace 15 minutos.

🌍 **¿La página está caída?** No, mientras el otro nodo atienda la página.

👉 **Qué hacer:**
1. Sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### KubeAPIDown

Prometheus no llega a la API de Kubernetes, que vive en la Pi.

🌍 **¿La página está caída?** No: las apps siguen funcionando. Lo que no se puede es aplicar cambios al clúster.

👉 **Qué hacer:**
1. ¿Está encendida la Pi? Sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### KubeAPIInstanceUnreachable

Prometheus no llega a la API de Kubernetes desde hace 15 minutos.

🌍 **¿La página está caída?** No: las apps siguen funcionando.

👉 **Qué hacer:**
1. Sigue la guía 🌐 [NodoInalcanzable](NodoInalcanzable.md).

### KubeMemoryOvercommit

Las reservas de memoria (*requests*) de los pods no cabrían en un solo nodo: si cae uno, no habría sitio para todos.

🌍 **¿La página está caída?** No, es un aviso de capacidad.

👉 **Qué hacer:**
1. Revisa las reservas: `kubectl describe nodes` (sección *Allocated resources*).
2. Con solo dos nodos es frecuente: baja los *requests* de lo que no los necesita.

### KubeCPUOvercommit

Las reservas de CPU (*requests*) de los pods no cabrían en un solo nodo.

🌍 **¿La página está caída?** No, es un aviso de capacidad.

👉 **Qué hacer:**
1. Revisa las reservas: `kubectl describe nodes` (sección *Allocated resources*).

### NodeMemoryHighUtilization

Una máquina está usando casi toda su memoria.

🌍 **¿La página está caída?** No, salvo que siga subiendo (Kubernetes empezaría a expulsar pods).

👉 **Qué hacer:**
1. Mira qué consume más: `kubectl top pods -A --sort-by=memory`.

### NodeClockNotSynchronising

El reloj de una máquina no se sincroniza por NTP.

🌍 **¿La página está caída?** No, pero un reloj desfasado rompe certificados y métricas.

👉 **Qué hacer:**
1. En esa máquina: `timedatectl status`.

## 💾 Disco

### NodeFilesystemSpaceFillingUp

El disco de una máquina se está llenando y, al ritmo actual, se llenará pronto.

🌍 **¿La página está caída?** Pronto: si se llena, los pods de ese nodo fallan.

👉 **Qué hacer:**
1. En esa máquina, mira qué ocupa más: `sudo du -xh / --max-depth=2 | sort -h | tail`.
2. Lo habitual: imágenes viejas de contenedores (`sudo k3s crictl rmi --prune`) o logs (`sudo journalctl --vacuum-size=200M`).

### NodeFilesystemAlmostOutOfSpace

Al disco de una máquina le queda muy poco espacio libre.

🌍 **¿La página está caída?** Pronto: si se llena, los pods de ese nodo fallan.

👉 **Qué hacer:**
1. Igual que [NodeFilesystemSpaceFillingUp](#nodefilesystemspacefillingup).

### KubePersistentVolumeFillingUp

Un volumen persistente se está llenando (normalmente el de Prometheus).

🌍 **¿La página está caída?** Pronto: si es el de Prometheus, deja de guardar métricas.

👉 **Qué hacer:**
1. `kubectl -n <namespace> get pvc`.
2. Amplía el volumen o reduce la retención de Prometheus (`retentionSize` en `apps/monitoring.yaml`).
