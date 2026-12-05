#!/usr/bin/env bash
# Tests unitarios de las alertas de certificados con promtool (sin clúster).
set -euo pipefail
cd "$(dirname "$0")"

yq '.spec' ../../platform/monitoring/certificates-alerts.yaml > rules.generated.yaml
promtool check rules rules.generated.yaml
promtool test rules certificates_test.yaml
