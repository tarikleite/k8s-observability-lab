#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="${CLUSTER_NAME:-lab}"
RANCHER_HOSTNAME="${RANCHER_HOSTNAME:-rancher.localhost}"
RANCHER_BOOTSTRAP_PASSWORD="${RANCHER_BOOTSTRAP_PASSWORD:-adminadminadmin}"

require() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Comando obrigatorio nao encontrado: $1" >&2
    exit 1
  fi
}

require docker
require k3d
require kubectl
require helm

echo "Criando cluster k3d '${CLUSTER_NAME}'..."
if ! k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
  k3d cluster create --config "${ROOT_DIR}/clusters/k3d-lab.yaml"
else
  echo "Cluster '${CLUSTER_NAME}' ja existe."
  k3d kubeconfig merge "${CLUSTER_NAME}" --kubeconfig-switch-context
fi

echo "Aguardando nodes..."
kubectl wait --for=condition=Ready nodes --all --timeout=180s

echo "Configurando repositorios Helm..."
helm repo add jetstack https://charts.jetstack.io >/dev/null
helm repo add rancher-latest https://releases.rancher.com/server-charts/latest >/dev/null
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null
helm repo update >/dev/null

echo "Instalando cert-manager..."
helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true \
  --wait

echo "Instalando Rancher..."
helm upgrade --install rancher rancher-latest/rancher \
  --namespace cattle-system \
  --create-namespace \
  --set hostname="${RANCHER_HOSTNAME}" \
  --set bootstrapPassword="${RANCHER_BOOTSTRAP_PASSWORD}" \
  --set replicas=1 \
  --wait

echo "Instalando Argo CD..."
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --create-namespace \
  --values "${ROOT_DIR}/argocd/values/argocd.yaml" \
  --wait

echo "Aplicando projeto e apps do Argo CD..."
kubectl apply -f "${ROOT_DIR}/argocd/projects"
kubectl apply -f "${ROOT_DIR}/argocd/apps"

echo
echo "Bootstrap finalizado."
echo "Argo CD: kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "Grafana: kubectl -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80"
echo "Rancher: kubectl -n cattle-system port-forward svc/rancher 8443:443"
