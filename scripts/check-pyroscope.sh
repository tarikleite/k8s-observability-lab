#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-observability}"
LOCAL_PORT="${LOCAL_PORT:-4041}"

kubectl -n "${NAMESPACE}" port-forward svc/pyroscope "${LOCAL_PORT}:4040" >/tmp/pyroscope-port-forward.log 2>&1 &
PF_PID="$!"

cleanup() {
  kill "${PF_PID}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

for _ in $(seq 1 30); do
  if curl -fsS "http://localhost:${LOCAL_PORT}/ready" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

now="$(date +%s)"
start="$((now - 3600))"

echo "Label names:"
curl -fsS \
  -H "Content-Type: application/json" \
  -d "{\"start\":${start}000,\"end\":${now}000}" \
  "http://localhost:${LOCAL_PORT}/querier.v1.QuerierService/LabelNames"
echo

echo "service_name values:"
curl -fsS \
  -H "Content-Type: application/json" \
  -d "{\"start\":${start}000,\"end\":${now}000,\"name\":\"service_name\"}" \
  "http://localhost:${LOCAL_PORT}/querier.v1.QuerierService/LabelValues"
echo
