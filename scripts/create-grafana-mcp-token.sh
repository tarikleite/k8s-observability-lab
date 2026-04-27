#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-observability}"
GRAFANA_SERVICE="${GRAFANA_SERVICE:-kube-prometheus-stack-grafana}"
LOCAL_PORT="${LOCAL_PORT:-3009}"
GRAFANA_USER="${GRAFANA_USER:-admin}"
GRAFANA_PASSWORD="${GRAFANA_PASSWORD:-}"
SERVICE_ACCOUNT_NAME="${SERVICE_ACCOUNT_NAME:-mcp-grafana}"
SERVICE_ACCOUNT_ROLE="${SERVICE_ACCOUNT_ROLE:-Editor}"
TOKEN_NAME="${TOKEN_NAME:-mcp-grafana-token}"
SECRET_NAME="${SECRET_NAME:-grafana-mcp-token}"

require() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Comando obrigatorio nao encontrado: $1" >&2
    exit 1
  fi
}

require curl
require kubectl

if [ -z "${GRAFANA_PASSWORD}" ]; then
  GRAFANA_PASSWORD="$(kubectl -n "${NAMESPACE}" get secret kube-prometheus-stack-grafana \
    -o jsonpath='{.data.admin-password}' 2>/dev/null | base64 -d || true)"
fi

if [ -z "${GRAFANA_PASSWORD}" ]; then
  echo "Informe a senha atual do Grafana com GRAFANA_PASSWORD='sua-senha' $0" >&2
  exit 1
fi

cleanup() {
  if [ -n "${PF_PID:-}" ]; then
    kill "${PF_PID}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

kubectl -n "${NAMESPACE}" port-forward "svc/${GRAFANA_SERVICE}" "${LOCAL_PORT}:80" >/tmp/grafana-mcp-port-forward.log 2>&1 &
PF_PID="$!"

for _ in $(seq 1 30); do
  if curl -fsS "http://localhost:${LOCAL_PORT}/api/health" >/dev/null; then
    break
  fi
  sleep 1
done

GRAFANA_URL="http://localhost:${LOCAL_PORT}"
AUTH=(-u "${GRAFANA_USER}:${GRAFANA_PASSWORD}")

if ! curl -fsS "${AUTH[@]}" "${GRAFANA_URL}/api/user" >/dev/null; then
  echo "Falha ao autenticar no Grafana com usuario '${GRAFANA_USER}'." >&2
  echo "Se voce alterou a senha no primeiro login, rode:" >&2
  echo "  GRAFANA_PASSWORD='sua-senha-atual' $0" >&2
  exit 1
fi

SA_ID="$(curl -fsS "${AUTH[@]}" "${GRAFANA_URL}/api/serviceaccounts/search?query=${SERVICE_ACCOUNT_NAME}" \
  | sed -n 's/.*"id":\([0-9][0-9]*\).*"name":"'"${SERVICE_ACCOUNT_NAME}"'".*/\1/p' \
  | head -n 1)"

if [ -z "${SA_ID}" ]; then
  SA_ID="$(curl -fsS "${AUTH[@]}" \
    -H "Content-Type: application/json" \
    -d "{\"name\":\"${SERVICE_ACCOUNT_NAME}\",\"role\":\"${SERVICE_ACCOUNT_ROLE}\"}" \
    "${GRAFANA_URL}/api/serviceaccounts" \
    | sed -n 's/.*"id":\([0-9][0-9]*\).*/\1/p')"
fi

if [ -z "${SA_ID}" ]; then
  echo "Nao foi possivel descobrir/criar o service account '${SERVICE_ACCOUNT_NAME}' no Grafana." >&2
  exit 1
fi

TOKEN="$(curl -fsS "${AUTH[@]}" \
  -H "Content-Type: application/json" \
  -d "{\"name\":\"${TOKEN_NAME}\"}" \
  "${GRAFANA_URL}/api/serviceaccounts/${SA_ID}/tokens" \
  | sed -n 's/.*"key":"\([^"]*\)".*/\1/p')"

if [ -z "${TOKEN}" ]; then
  echo "Nao foi possivel criar token para o service account '${SERVICE_ACCOUNT_NAME}'." >&2
  exit 1
fi

kubectl -n "${NAMESPACE}" create secret generic "${SECRET_NAME}" \
  --from-literal=token="${TOKEN}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Secret '${SECRET_NAME}' criada/atualizada no namespace '${NAMESPACE}'."
