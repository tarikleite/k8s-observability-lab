#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_URL="${1:-}"
TARGET_REVISION="${TARGET_REVISION:-main}"

if [ -z "${REPO_URL}" ]; then
  echo "Uso: $0 <repo-url-git-acessivel-pelo-argocd>" >&2
  echo "Exemplo: $0 https://github.com/seu-usuario/k8s-argo-grafana.git" >&2
  exit 1
fi

"${ROOT_DIR}/scripts/build-demo-image.sh"

kubectl apply -f "${ROOT_DIR}/argocd/projects/demo.yaml"

TMP_FILE="$(mktemp)"
sed \
  -e "s#https://github.com/CHANGE_ME/k8s-argo-grafana.git#${REPO_URL}#g" \
  -e "s#targetRevision: main#targetRevision: ${TARGET_REVISION}#g" \
  "${ROOT_DIR}/argocd/examples/demo-dotnet-application.yaml" > "${TMP_FILE}"

kubectl apply -f "${TMP_FILE}"
rm -f "${TMP_FILE}"

echo "Argo CD Application demo-dotnet applied."

