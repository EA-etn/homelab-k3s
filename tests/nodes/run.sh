#!/usr/bin/env bash
# Tests unitarios de la alerta de nodo inalcanzable con promtool (sin clúster).
set -euo pipefail
cd "$(dirname "$0")"

yq '.spec' ../../platform/monitoring/nodes-alerts.yaml > rules.generated.yaml
promtool check rules rules.generated.yaml
promtool test rules nodes_test.yaml
