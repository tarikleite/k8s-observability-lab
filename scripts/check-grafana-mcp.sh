#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-observability}"
GRAFANA_SERVICE="${GRAFANA_SERVICE:-kube-prometheus-stack-grafana}"
MCP_SERVICE="${MCP_SERVICE:-grafana-mcp}"
GRAFANA_LOCAL_PORT="${GRAFANA_LOCAL_PORT:-3010}"
MCP_LOCAL_PORT="${MCP_LOCAL_PORT:-8010}"

cleanup() {
  if [ -n "${GRAFANA_PF_PID:-}" ]; then
    kill "${GRAFANA_PF_PID}" >/dev/null 2>&1 || true
  fi
  if [ -n "${MCP_PF_PID:-}" ]; then
    kill "${MCP_PF_PID}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

echo "== Kubernetes =="
kubectl -n "${NAMESPACE}" get pods,svc | grep -E "(${MCP_SERVICE}|${GRAFANA_SERVICE})" || true

echo
echo "== MCP logs =="
kubectl -n "${NAMESPACE}" logs "deploy/${MCP_SERVICE}" --tail=40

echo
echo "== Grafana token =="
TOKEN="$(kubectl -n "${NAMESPACE}" get secret grafana-mcp-token -o jsonpath='{.data.token}' | base64 -d)"
if [ -z "${TOKEN}" ]; then
  echo "Token vazio no secret grafana-mcp-token."
  exit 1
fi
echo "Secret grafana-mcp-token OK."

kubectl -n "${NAMESPACE}" port-forward "svc/${GRAFANA_SERVICE}" "${GRAFANA_LOCAL_PORT}:80" >/tmp/check-grafana-mcp-grafana-pf.log 2>&1 &
GRAFANA_PF_PID="$!"
kubectl -n "${NAMESPACE}" port-forward "svc/${MCP_SERVICE}" "${MCP_LOCAL_PORT}:8000" >/tmp/check-grafana-mcp-server-pf.log 2>&1 &
MCP_PF_PID="$!"
sleep 2

echo
echo "== Grafana API usando token do MCP =="
curl -fsS -H "Authorization: Bearer ${TOKEN}" "http://127.0.0.1:${GRAFANA_LOCAL_PORT}/api/user"
echo
curl -fsS -H "Authorization: Bearer ${TOKEN}" "http://127.0.0.1:${GRAFANA_LOCAL_PORT}/api/datasources" | head -c 800 || true
echo

echo
echo "== MCP HTTP =="
curl -fsS -i "http://127.0.0.1:${MCP_LOCAL_PORT}/metrics" | head -20 || true
echo
echo "MCP endpoint para cliente: http://localhost:${MCP_LOCAL_PORT}/mcp"
