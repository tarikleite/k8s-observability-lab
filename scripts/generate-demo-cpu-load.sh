#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-demo}"
SERVICE="${SERVICE:-demo-dotnet}"
LOCAL_PORT="${LOCAL_PORT:-8099}"
REQUESTS="${REQUESTS:-120}"
CONCURRENCY="${CONCURRENCY:-4}"

kubectl -n "${NAMESPACE}" port-forward "svc/${SERVICE}" "${LOCAL_PORT}:80" >/tmp/demo-cpu-load-port-forward.log 2>&1 &
PF_PID="$!"

cleanup() {
  kill "${PF_PID}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

for _ in $(seq 1 30); do
  if curl -fsS "http://localhost:${LOCAL_PORT}/healthz" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

run_worker() {
  local count="$1"
  for _ in $(seq 1 "${count}"); do
    curl -fsS "http://localhost:${LOCAL_PORT}/cpu" >/dev/null
  done
}

per_worker="$((REQUESTS / CONCURRENCY))"

for _ in $(seq 1 "${CONCURRENCY}"); do
  run_worker "${per_worker}" &
done

wait
echo "Generated ${REQUESTS} CPU requests against ${SERVICE}."

