#!/usr/bin/env bash
# 02-install-argocd.sh
# Bootstrap ArgoCD on the cluster via Helm. One-time operation.
# After this, ArgoCD manages itself (and everything else) via the root App-of-Apps.

set -euo pipefail

NAMESPACE="${NAMESPACE:-argocd}"
RELEASE="${RELEASE:-argocd}"
CHART_VERSION="${CHART_VERSION:-7.7.10}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
VALUES="${VALUES:-$REPO_ROOT/bootstrap/argocd-values.yaml}"
PROJECTS="$REPO_ROOT/bootstrap/projects.yaml"

KUBECONFIG_DEFAULT="$HOME/eks-a-lab/eksa-devops-local/eksa-devops-local-eks-a-cluster.kubeconfig"
export KUBECONFIG="${KUBECONFIG:-$KUBECONFIG_DEFAULT}"

# ---------- Pre-flight ----------
if [[ ! -f "$KUBECONFIG" ]]; then
  echo "ERROR: kubeconfig not found at $KUBECONFIG" >&2
  exit 1
fi

[[ -f "$VALUES" ]] || { echo "ERROR: $VALUES not found" >&2; exit 1; }
[[ -f "$PROJECTS" ]] || { echo "ERROR: $PROJECTS not found" >&2; exit 1; }

if ! command -v helm &>/dev/null; then
  echo "==> Installing helm"
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi
helm version --short

# ---------- Add repo ----------
echo "==> Adding ArgoCD Helm repo"
helm repo add argo https://argoproj.github.io/argo-helm 2>/dev/null || true
helm repo update argo

# ---------- Install ----------
echo "==> Installing ArgoCD ${CHART_VERSION}"
helm upgrade --install "$RELEASE" argo/argo-cd \
  --namespace "$NAMESPACE" \
  --create-namespace \
  --version "$CHART_VERSION" \
  --values "$VALUES" \
  --wait \
  --timeout 10m

# ---------- AppProjects ----------
echo "==> Applying AppProjects"
kubectl apply -f "$PROJECTS"

# ---------- Verify ----------
echo
echo "==> ArgoCD pods:"
kubectl get pods -n "$NAMESPACE"

echo
echo "==> Initial admin password:"
PASSWORD=$(kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d)
echo "    Username: admin"
echo "    Password: $PASSWORD"

cat <<EOF

==> Access the UI:
    kubectl port-forward -n argocd svc/argocd-server 8080:443 &
    open https://localhost:8080

==> Or install the argocd CLI:
    curl -sSL -o /usr/local/bin/argocd https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
    chmod +x /usr/local/bin/argocd
    argocd login localhost:8080 --insecure

==> Next: ./03-bootstrap.sh
EOF
