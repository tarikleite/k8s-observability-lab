#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE_NAME="${IMAGE_NAME:-observability-demo-dotnet}"
IMAGE_TAG="${IMAGE_TAG:-0.1.0}"
CLUSTER_NAME="${CLUSTER_NAME:-lab}"

docker build -t "${IMAGE_NAME}:${IMAGE_TAG}" "${ROOT_DIR}/apps/observability-demo"
k3d image import "${IMAGE_NAME}:${IMAGE_TAG}" -c "${CLUSTER_NAME}"

echo "Image imported into k3d cluster '${CLUSTER_NAME}': ${IMAGE_NAME}:${IMAGE_TAG}"

