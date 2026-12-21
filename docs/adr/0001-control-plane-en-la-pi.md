# ADR 0001 · El control plane se queda en la Raspberry Pi

| | |
|---|---|
| **Estado** | Aceptada |
| **Fecha** | 21 de diciembre de 2026 |
| **Contexto** | [Experimento 5 de chaos.md](../chaos.md#5--apagar-la-pi-en-el-clúster-híbrido) |

Un ADR (*Architecture Decision Record*) guarda **qué se decidió, por qué y qué se aceptó a cambio**,
para que meses después no haya que adivinarlo.

## Contexto

El clúster tiene un solo control plane (el «cerebro» de Kubernetes), y está en la Raspberry Pi, en
casa. Es la máquina menos fiable del homelab: depende de la luz y del internet de casa, y llega al
resto por la VPN. En diciembre:

- **9 de diciembre:** corte de la VPN de 2 h 18 min ([postmortem](../postmortems/2026-12-09-corte-vpn.md)).
- **20 de diciembre:** al apagar la Pi, la mitad de las visitas a demolab daban `504` tras 30 s
  ([experimento 5](../chaos.md#5--apagar-la-pi-en-el-clúster-híbrido)). Sin cerebro, nadie quita la
  copia de la Pi de la lista de destinos.

La Pi era el control plane desde `v1.0-casa`. En el paso a híbrido solo se cambió el worker (la
laptop por `vps-lab`) y la Pi siguió como estaba. Esa decisión no quedó escrita: de ahí este ADR.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| **A · Seguir en la Pi + reintentar en Traefik** | Sin migración. La página funciona siempre (#59) | Con la Pi apagada no se puede gestionar el clúster |
| **B · Mover el control plane a `vps-lab`** | El cerebro, junto a la entrada pública y al monitoring, en la nube | `vps-lab` tiene **4 GB** y ya lleva Prometheus (hasta 1,5 GB), Grafana, Alertmanager, Traefik y demo-api. Sin memoria, el sistema mataría procesos, empezando por Prometheus. Reconstruir el clúster: 15–20 min de caída y se pierden 30 días de métricas |
| **C · Mover el control plane a `vps-estable`** (el hub) | Está casi vacía, y el hub ya es imprescindible (toda la VPN pasa por él) | Mezcla el cerebro con la pieza más delicada: si consume de más, puede tumbar la VPN |
| **D · Tres control planes** (alta disponibilidad) | Ninguna caída de un nodo afecta a la gestión | etcd necesita baja latencia entre los tres, y la VPN a la Pi tiene 150–300 ms. Haría falta otra máquina |

## Decisión

**A: el control plane se queda en la Pi**, con Traefik reintentando en la otra copia
(`dialTimeout` de 2 s y el middleware `reintentar`).

## Consecuencias

Con la Pi apagada:

| | Resultado |
|---|---|
| 🌍 La página pública | ✅ Sigue respondiendo con la copia de `vps-lab`; algunas visitas, con hasta 2 s más |
| 🔔 Las alertas | ✅ Siguen llegando: Prometheus y Alertmanager viven en `vps-lab` |
| 🛠️ Gestionar el clúster | ❌ Ni `kubectl` ni ArgoCD hasta que vuelva la Pi |

Medido al apagar la Pi (experimento 5): 10 de 10 peticiones correctas, la mayoría en ~2,6 s.

Se acepta perder la gestión durante una caída de la Pi: en un homelab no hace falta desplegar
mientras se va la luz en casa.

## Cuándo replantearlo

- Si `vps-lab` (o una VPS nueva) tiene **8 GB o más**: la opción B pasa a ser la mejor.
- Si la Pi cae a menudo, o si hace falta desplegar durante sus caídas.
- Si el homelab llega a tener tres máquinas con baja latencia entre sí (opción D).
