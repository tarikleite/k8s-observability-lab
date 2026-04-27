#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${NAMESPACE:-observability}"
RELEASE_NAME="${RELEASE_NAME:-grafana-mcp}"

"${ROOT_DIR}/scripts/create-grafana-mcp-token.sh"

helm upgrade --install "${RELEASE_NAME}" "${ROOT_DIR}/deploy/charts/grafana-mcp" \
  --namespace "${NAMESPACE}" \
  --wait \
  --timeout 5m

echo "Grafana MCP deployed."
echo "Port-forward: kubectl -n ${NAMESPACE} port-forward svc/${RELEASE_NAME} 8000:8000"

