#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="${NAMESPACE:-demo}"

"${ROOT_DIR}/scripts/build-demo-image.sh"

helm upgrade --install demo-dotnet "${ROOT_DIR}/deploy/charts/demo-dotnet" \
  --namespace "${NAMESPACE}" \
  --create-namespace \
  --wait

echo "Demo deployed."
echo "Port-forward: kubectl -n ${NAMESPACE} port-forward svc/demo-dotnet 8082:80"

