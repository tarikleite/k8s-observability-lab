#!/usr/bin/env bash
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-lab}"

if command -v k3d >/dev/null 2>&1 && k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
  k3d cluster delete "${CLUSTER_NAME}"
else
  echo "Cluster '${CLUSTER_NAME}' não encontrado."
fi

