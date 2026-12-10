#!/usr/bin/env bash
# Valida la configuración de Alertmanager definida en apps/monitoring.yaml (sin clúster):
# sintaxis, a qué receptor va cada alerta y cómo queda el mensaje de Telegram.
set -euo pipefail
cd "$(dirname "$0")"

values='.spec.source.helm.valuesObject.alertmanager'
yq "${values}.config" ../../apps/monitoring.yaml > alertmanager.generated.yaml
yq -r "${values}.templateFiles.\"telegram.tmpl\"" ../../apps/monitoring.yaml > telegram.generated.tmpl

amtool check-config alertmanager.generated.yaml

# routes test: alerta (etiquetas) → receptor esperado
expect_route() {
  local expected=$1; shift
  amtool config routes test --config.file=alertmanager.generated.yaml --verify.receivers="${expected}" "$@" >/dev/null \
    || { echo "FALLO: $* debería ir a ${expected}"; exit 1; }
  echo "ok: $* → ${expected}"
}
# 🔴 Suena: solo lo que pone en riesgo la página
expect_route telegram-urgente alertname=DemoApiDown severity=critical categoria=pagina
expect_route telegram-urgente alertname=DemoApiErrorBudgetBurnFast severity=critical categoria=pagina slo=disponibilidad
# 🟠 En silencio: todo lo demás, también las critical que no afectan a la página
expect_route telegram-silencio alertname=DemoApiErrorBudgetBurnSlow severity=warning categoria=pagina slo=disponibilidad
expect_route telegram-silencio alertname=NodoInalcanzable severity=warning categoria=red node=devops-lab
expect_route telegram-silencio alertname=KubeAPIDown severity=critical
expect_route telegram-silencio alertname=KubePodCrashLooping severity=warning namespace=demo-api
expect_route healthchecks alertname=Watchdog severity=none
expect_route null alertname=DemoApiSingleNode severity=info categoria=pagina

# Inhibición: con NodoInalcanzable activa, las consecuencias del corte del 9 de diciembre quedan en
# silencio (docs/postmortems/2026-12-09-corte-vpn.md), pero NUNCA las que miden a los usuarios
inhibited=$(yq -r '.inhibit_rules[] | select(.source_matchers[0] == "alertname = \"NodoInalcanzable\"") | .target_matchers[0]' alertmanager.generated.yaml \
  | sed -E 's/^alertname =~ "(.*)"$/\1/')
[[ -n ${inhibited} ]] || { echo "FALLO: no encuentro la inhibición de NodoInalcanzable"; exit 1; }
for a in TargetDown KubeletInstanceUnreachable KubeAPIInstanceUnreachable CertManagerMetricsAbsent; do
  [[ $a =~ ^(${inhibited})$ ]] || { echo "FALLO: NodoInalcanzable debería silenciar ${a}"; exit 1; }
  echo "ok: NodoInalcanzable silencia ${a}"
done
for a in DemoApiDown DemoApiErrorBudgetBurnFast DemoApiErrorBudgetBurnSlow NodoInalcanzable Watchdog; do
  [[ $a =~ ^(${inhibited})$ ]] && { echo "FALLO: NodoInalcanzable NO debe silenciar ${a}"; exit 1; }
  echo "ok: NodoInalcanzable no silencia ${a}"
done

# Mensajes de ejemplo: 🔴 la página caída, 🟠 la red, ✅ resuelta, 🟠 un grupo (mismo alertname en
# varios namespaces, uno resuelto) y una estándar sin traducir (🤖)
for data in alerts.json alerts-red.json alerts-resuelta.json alerts-grupo.json alerts-estandar.json; do
  echo "--- Mensaje de Telegram de ejemplo (${data}):"
  amtool template render --template.glob=telegram.generated.tmpl \
    --template.data="${data}" --template.text='{{ template "telegram.homelab" . }}'
  echo
done
