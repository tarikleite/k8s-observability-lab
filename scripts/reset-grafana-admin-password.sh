#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-observability}"
NEW_PASSWORD="${1:-admin}"

kubectl -n "${NAMESPACE}" exec deploy/kube-prometheus-stack-grafana -c grafana -- \
  grafana-cli admin reset-admin-password "${NEW_PASSWORD}"

kubectl -n "${NAMESPACE}" create secret generic kube-prometheus-stack-grafana \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="${NEW_PASSWORD}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Senha admin do Grafana redefinida para '${NEW_PASSWORD}'."

