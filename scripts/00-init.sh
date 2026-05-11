#!/usr/bin/env bash
# 00-init.sh
# One-time setup: stamp this repo's URL into bootstrap/root-app.yaml.
# After running this, commit and push before bootstrapping ArgoCD.

set -euo pipefail

if [[ $# -lt 1 ]]; then
  cat <<EOF
Usage: $0 <repo-url>

Example:
  $0 https://github.com/yourname/eksa-gitops.git
EOF
  exit 1
fi

REPO_URL="$1"
ROOT_APP="$(dirname "$0")/../bootstrap/root-app.yaml"

if [[ ! -f "$ROOT_APP" ]]; then
  echo "ERROR: $ROOT_APP not found" >&2
  exit 1
fi

if ! grep -q REPO_URL_PLACEHOLDER "$ROOT_APP"; then
  echo "WARN: root-app.yaml already has a real URL — refusing to overwrite"
  grep -E 'repoURL:' "$ROOT_APP" | head -2
  exit 0
fi

# macOS sed -i vs GNU sed -i compatibility
if sed --version 2>/dev/null | grep -q GNU; then
  sed -i "s|REPO_URL_PLACEHOLDER|$REPO_URL|g" "$ROOT_APP"
else
  sed -i '' "s|REPO_URL_PLACEHOLDER|$REPO_URL|g" "$ROOT_APP"
fi

echo "==> Updated $ROOT_APP"
grep -E 'repoURL:' "$ROOT_APP" | head -2

cat <<EOF

==> Next:
    git add bootstrap/root-app.yaml
    git commit -m "chore: stamp repo URL for ArgoCD"
    git push

    Then on the cluster:
    ./scripts/01-prep-worker-disks.sh
    ./scripts/02-install-argocd.sh
    ./scripts/03-bootstrap.sh
EOF
