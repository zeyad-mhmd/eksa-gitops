# 01 — Bootstrap

> Take a running EKS-A cluster from zero applications to GitOps-managed in ~10 minutes.

## What You Need Before Starting

- A working cluster (`kubectl get nodes` shows everything `Ready`)
- 50 GB raw disk attached to each worker as `/dev/vdb`
- `kubectl` and `helm` on the management VM
- This repo cloned somewhere with write access (your fork on GitHub)

If you don't have the cluster yet, see [eksa-proxmox-lab](https://github.com/zeyad-mhmd/eksa-proxmox-lab).

## The 5-Step Bootstrap

### 1. Fork & Clone

```bash
# Fork this repo on GitHub first, then:
git clone https://github.com/YOUR_USERNAME/eksa-gitops.git
cd eksa-gitops
```

### 2. Stamp Your Repo URL

The root App-of-Apps needs to know which git repo to watch. Run:

```bash
./scripts/00-init.sh https://github.com/YOUR_USERNAME/eksa-gitops.git

git add bootstrap/root-app.yaml
git commit -m "chore: stamp repo URL for ArgoCD"
git push
```

This replaces `REPO_URL_PLACEHOLDER` in `bootstrap/root-app.yaml` with your actual URL. ArgoCD will polls this URL once installed.

### 3. Prep Worker Disks

```bash
./scripts/01-prep-worker-disks.sh
```

On each worker, via SSH:

1. Formats `/dev/vdb` as ext4 (skipped if already formatted)
2. Creates `/var/lib/longhorn` and mounts the disk
3. Adds a UUID-based fstab entry for persistence
4. Verifies `iscsid` is running (Longhorn requires it)

Verify:

```bash
for w in eksa-w1 eksa-w2 eksa-w3; do
  echo "=== $w ==="
  ssh ec2-user@$w 'df -h /var/lib/longhorn && systemctl is-active iscsid'
done
```

### 4. Install ArgoCD

```bash
./scripts/02-install-argocd.sh
```

What this does:

1. Installs Helm if missing
2. Adds the ArgoCD Helm repo
3. Installs ArgoCD using [`bootstrap/argocd-values.yaml`](../bootstrap/argocd-values.yaml)
4. Applies the AppProject definitions (`infrastructure` and `workloads`)
5. Prints the initial admin password — **save it**

Takes ~3 minutes. Access the UI:

```bash
kubectl port-forward -n argocd svc/argocd-server 8080:443 &
# https://localhost:8080
# Username: admin
# Password: (from step output)
```

You'll see an empty dashboard. Next step fixes that.

### 5. Apply the App-of-Apps Root

```bash
./scripts/03-bootstrap.sh
```

This applies the root `ApplicationSet` manifest. Within a minute ArgoCD:

1. Reads `infrastructure/` and `workloads/` from your repo
2. Generates an `Application` per subdirectory found
3. Syncs them

Watch it:

```bash
watch kubectl get applications -n argocd
```

Expect `longhorn` to go: `OutOfSync` → `Syncing` → `Healthy`/`Synced`. ~5 minutes for the first install (CRDs + DaemonSets + UI).

## Verification

```bash
# All Longhorn pods Running
kubectl get pods -n longhorn-system

# StorageClasses present
kubectl get sc
# longhorn (default), longhorn-fast, longhorn-durable

# All 3 workers with 50 GB each
kubectl get nodes.longhorn.io -n longhorn-system

# Smoke test
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: longhorn-test
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: longhorn
  resources:
    requests:
      storage: 1Gi
EOF
kubectl get pvc longhorn-test    # Bound within seconds
kubectl delete pvc longhorn-test
```

Longhorn UI:

```bash
kubectl port-forward -n longhorn-system svc/longhorn-frontend 8888:80 &
# http://localhost:8888
```

You should see all 3 nodes, ~150 GB raw, scheduling enabled.

## What's Running Now

```
Cluster
├── argocd/                            ← bootstrapped manually (one time)
│   ├── argocd-server
│   ├── argocd-repo-server (×2)
│   ├── argocd-application-controller
│   └── argocd-applicationset-controller
│
├── infrastructure-apps  (ApplicationSet)
│   └── longhorn         (Application)
│       └── longhorn-system/           ← managed via git from here on
│           ├── longhorn-manager (DaemonSet)
│           ├── longhorn-csi-plugin
│           ├── longhorn-driver-deployer
│           └── longhorn-ui
│
└── workload-apps        (ApplicationSet)
    └── (empty)
```

## Disaster Recovery

If you ever lose the cluster:

1. Rebuild the cluster (via [`eksa-proxmox-lab`](https://github.com/YOUR_USERNAME/eksa-proxmox-lab))
2. Run steps 3–5 above on the new cluster
3. ArgoCD pulls everything back from this repo
4. PVC data is gone (unless you set up `backupTarget` first — see Longhorn docs)

That's the whole DR plan. Git is your source of truth; the cluster is replaceable.

## Common Issues

| Symptom                                              | Fix                                                                     |
|------------------------------------------------------|-------------------------------------------------------------------------|
| ApplicationSet stays empty after apply               | Repo URL wrong, repo private, or branch isn't `main` — check ApplicationSet status |
| Longhorn `Synced` but pods stuck `ContainerCreating` | `iscsid` not running on a node — re-run `01-prep-worker-disks.sh`       |
| PVC stuck `Pending`                                  | `kubectl describe pvc <name>` — usually scheduling-related              |
| ArgoCD app constantly `OutOfSync`                    | Look at the diff — usually a field a controller mutates that needs to go in `ignoreDifferences` |
| ArgoCD pods scheduling on control plane              | Check `nodeSelector: node-type: worker` was actually applied            |

## Next

→ [Adding Your First App](02-adding-apps.md)
