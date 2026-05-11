#!/usr/bin/env bash
# 03-bootstrap.sh
# Apply the root App-of-Apps ApplicationSet manifest.
# After this runs, ArgoCD discovers and reconciles everything in:
#   - infrastructure/*
#   - workloads/*

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
ROOT_APP="$REPO_ROOT/bootstrap/root-app.yaml"

KUBECONFIG_DEFAULT="$HOME/eks-a-lab/eksa-devops-local/eksa-devops-local-eks-a-cluster.kubeconfig"
export KUBECONFIG="${KUBECONFIG:-$KUBECONFIG_DEFAULT}"

# ---------- Pre-flight ----------
[[ -f "$ROOT_APP" ]] || { echo "ERROR: $ROOT_APP not found" >&2; exit 1; }

if grep -q REPO_URL_PLACEHOLDER "$ROOT_APP"; then
  echo "ERROR: $ROOT_APP still contains REPO_URL_PLACEHOLDER" >&2
  echo "       Run: ./scripts/00-init.sh <your-repo-url>" >&2
  echo "       Then commit and push before running this script." >&2
  exit 1
fi

if ! kubectl get ns argocd >/dev/null 2>&1; then
  echo "ERROR: argocd namespace not found — run 02-install-argocd.sh first" >&2
  exit 1
fi

# ---------- Apply ----------
echo "==> Applying root App-of-Apps ApplicationSet"
kubectl apply -f "$ROOT_APP"

echo
echo "==> ApplicationSet status:"
kubectl get applicationset -n argocd

echo
echo "==> Generated Applications (may take ~1 minute to appear):"
sleep 10
kubectl get applications -n argocd

cat <<EOF

==> ArgoCD is now reconciling. Watch progress:
    watch kubectl get applications -n argocd

==> First Longhorn sync takes ~5 minutes. Once it's Healthy + Synced:
    kubectl get pods -n longhorn-system
    kubectl get sc
    kubectl get nodes.longhorn.io -n longhorn-system

==> From now on, anything under infrastructure/ or workloads/ is auto-discovered.
    Push changes, ArgoCD reconciles within ~3 minutes (or argocd app sync NAME).
EOF
