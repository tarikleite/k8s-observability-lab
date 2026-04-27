# Lab local Kubernetes + Rancher + Argo CD + Observability

Este projeto sobe um ambiente local no WSL usando:

- `k3d` para criar um cluster Kubernetes em Docker
- `cert-manager` e `Rancher`
- `Argo CD`
- `kube-prometheus-stack`, com Prometheus, Alertmanager e Grafana
- `Loki` para logs
- `Tempo` para traces
- `Pyroscope` para profiles
- `Grafana Alloy` para profiling eBPF
- `Promtail` para coletar logs dos nodes/pods e enviar ao Loki

## Pre-requisitos no WSL

Instale e valide:

```bash
docker version
kubectl version --client
helm version
k3d version
```

Instalacao rapida, caso precise:

```bash
curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

O Docker precisa estar disponivel dentro do WSL. Se usar Docker Desktop, habilite a integracao com a sua distro WSL.

## Subir tudo

No WSL, dentro desta pasta:

```bash
chmod +x scripts/*.sh
./scripts/bootstrap.sh
```

O script cria o cluster e instala as camadas base. Depois aplica as Applications do Argo CD para instalar a stack de observabilidade.

## Acessos locais

Argo CD:

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

Acesse `https://localhost:8080`.

Senha inicial do usuario `admin`:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

Grafana:

```bash
kubectl -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80
```

Acesse `http://localhost:3000`.

Credenciais padrao:

- usuario: `admin`
- senha: `admin`

Rancher:

```bash
kubectl -n cattle-system port-forward svc/rancher 8443:443
```

Acesse `https://localhost:8443`.

Senha bootstrap:

```bash
kubectl -n cattle-system get secret bootstrap-secret \
  -o go-template='{{.data.bootstrapPassword|base64decode}}{{"\n"}}'
```

## Fluxo GitOps

As apps do Argo estao em `argocd/apps`.

Para esse lab local, o bootstrap aplica diretamente os manifests das Applications:

```bash
kubectl apply -f argocd/projects
kubectl apply -f argocd/apps
```

Cada Application usa charts Helm remotos e valores inline, entao nao depende de publicar este repositorio em um Git remoto para funcionar.

Quando quiser transformar em GitOps completo, publique este repo e crie uma Application raiz apontando para o caminho `argocd/apps`.

## Limpar ambiente

```bash
./scripts/destroy.sh
```

Isso remove o cluster `lab`.

## App demo .NET instrumentada

Este repo tambem inclui uma API .NET em `apps/observability-demo` para testar a stack:

- logs via stdout, coletados pelo Promtail e enviados ao Loki
- traces via OTLP/gRPC para o Tempo
- metricas Prometheus expostas em `/metrics`
- carga falsa gerada por um `BackgroundService`
- endpoints manuais: `/`, `/work`, `/error`, `/healthz`, `/metrics`
- endpoint de CPU para profiling: `/cpu`
- profiler nativo Pyroscope para .NET, alem do profiling eBPF via Alloy

Deploy local direto via Helm, bom para validar a app no cluster agora:

```bash
./scripts/deploy-demo-local.sh
```

Acesso:

```bash
kubectl -n demo port-forward svc/demo-dotnet 8082:80
```

Abra:

- `http://localhost:8082`
- `http://localhost:8082/work`
- `http://localhost:8082/error`
- `http://localhost:8082/cpu`
- `http://localhost:8082/metrics`

Deploy via Argo CD:

O Argo CD precisa ler os manifests de um Git/Helm/OCI acessivel de dentro do cluster. Para usar GitOps de verdade, publique este repositorio em um Git remoto e rode:

```bash
./scripts/apply-demo-argocd.sh https://github.com/seu-usuario/k8s-argo-grafana.git
```

O script builda a imagem local, importa no k3d e cria a Application `demo-dotnet` usando o chart em `deploy/charts/demo-dotnet`.

## Grafana MCP server

Este lab tambem inclui o Grafana MCP server oficial para conectar clientes MCP ao Grafana.

Ele permite que um assistente MCP consulte datasources, Prometheus, Loki, dashboards e alertas. Alguns grupos de ferramentas sao opcionais no servidor oficial; por padrao este chart sobe em modo `streamable-http`.

Instalar/atualizar:

```bash
./scripts/deploy-grafana-mcp.sh
```

Se voce alterou a senha do usuario `admin` no Grafana, informe a senha atual:

```bash
GRAFANA_PASSWORD='sua-senha-atual' ./scripts/deploy-grafana-mcp.sh
```

Se quiser resetar a senha do admin do Grafana neste lab local:

```bash
./scripts/reset-grafana-admin-password.sh 'nova-senha-local'
```

O script:

- cria um Service Account `mcp-grafana` no Grafana com role `Editor`
- gera um token
- salva o token no Secret Kubernetes `observability/grafana-mcp-token`
- instala o chart local `deploy/charts/grafana-mcp`

Expor localmente:

```bash
kubectl -n observability port-forward svc/grafana-mcp 8000:8000
```

Endpoint MCP:

```text
http://localhost:8000/mcp
```

Exemplo de configuracao para cliente MCP que suporte streamable HTTP:

```json
{
  "mcpServers": {
    "grafana": {
      "type": "streamable-http",
      "url": "http://localhost:8000/mcp"
    }
  }
}
```

Para rodar sem permissoes de escrita, altere `deploy/charts/grafana-mcp/values.yaml`:

```yaml
mcp:
  disableWrite: true
```

## Continuous profiling com Pyroscope e eBPF

O lab inclui Pyroscope e Alloy eBPF para adicionar profiles como quarto sinal de observabilidade.

Componentes:

- `argocd/apps/pyroscope.yaml`: sobe Pyroscope em modo single-binary
- `argocd/apps/alloy-ebpf.yaml`: sobe Alloy como DaemonSet privilegiado com `hostPID`
- `argocd/apps/kube-prometheus-stack.yaml`: provisiona o datasource Pyroscope no Grafana e configura Tempo com traces to profiles

Aplicar no cluster atual:

```bash
kubectl apply -f argocd/apps/pyroscope.yaml
kubectl apply -f argocd/apps/alloy-ebpf.yaml
kubectl apply -f argocd/apps/kube-prometheus-stack.yaml
```

Verificar:

```bash
kubectl -n argocd get applications
kubectl -n observability get pods | grep -E 'pyroscope|alloy-ebpf'
```

Acessar Pyroscope diretamente:

```bash
kubectl -n observability port-forward svc/pyroscope 4040:4040
```

Abra:

```text
http://localhost:4040
```

No Grafana, use o datasource `Pyroscope`. Em Tempo, traces podem mostrar links para profiles quando houver dados compativeis no intervalo.

Observacao: eBPF em WSL/k3d depende das capacidades do kernel e das permissoes do container. O Alloy roda privilegiado e com `hostPID` de proposito neste lab local.
