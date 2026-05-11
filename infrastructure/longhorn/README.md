# Longhorn

> Distributed block storage. Backs PVCs with the 50 GB raw disks on each worker node.

## Capacity

| Node    | Disk     | Size  |
|---------|----------|-------|
| eksa-w1 | /dev/vdb | 50 GB |
| eksa-w2 | /dev/vdb | 50 GB |
| eksa-w3 | /dev/vdb | 50 GB |
| **Raw total**                | | **150 GB** |
| **Usable (3-way replicated)**| | **~45 GB** |

3-way replication means every PVC consumes 3× its requested size. ~45 GB of usable space is enough for several small databases and stateful apps in a homelab.

If you need more usable space, drop `defaultClassReplicaCount` to `2` in `application.yaml` → ~67 GB usable, but no longer survives a node failure.

## Files

| File                    | Purpose                                                |
|-------------------------|--------------------------------------------------------|
| `application.yaml`      | ArgoCD `Application` with inline Helm values           |
| `storage-classes.yaml`  | Extra SC tiers: `longhorn-fast`, `longhorn-durable`    |

## Prerequisites

- `/dev/vdb` formatted and mounted at `/var/lib/longhorn` on each worker — see [`scripts/01-prep-worker-disks.sh`](../../scripts/01-prep-worker-disks.sh)
- `open-iscsi` running on each worker (included in the EKS-A node image)
- `nfs-common` if you want NFS-backed backups (optional, configure `backupTarget` in values)

## StorageClasses Provided

| StorageClass         | Replicas | Reclaim | Use case                              |
|----------------------|:--------:|---------|---------------------------------------|
| `longhorn` (default) |     3    | Delete  | Most things                            |
| `longhorn-fast`      |     1    | Delete  | Caches, build artifacts, scratch space|
| `longhorn-durable`   |     3    | Retain  | Databases, anything irreplaceable     |

## UI Access

The Longhorn UI ships as a ClusterIP service (no ingress yet):

```bash
kubectl port-forward -n longhorn-system svc/longhorn-frontend 8888:80
# Open http://localhost:8888
```

Once you deploy ingress-nginx + cert-manager, add an `Ingress` here to expose it properly.

## Verification

After ArgoCD syncs Longhorn (takes ~5 minutes on first install):

```bash
# All Longhorn pods Running
kubectl get pods -n longhorn-system

# StorageClasses present
kubectl get sc

# All 3 worker nodes showing up with 50 GB each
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
kubectl get pvc longhorn-test    # should be Bound within a few seconds
kubectl delete pvc longhorn-test
```

## Upgrade Procedure

```bash
# 1. Bump targetRevision in application.yaml
# 2. Commit and push
# 3. ArgoCD auto-syncs within ~3 minutes
# Or force immediately:
argocd app sync longhorn
```

Always check the [Longhorn upgrade guide](https://longhorn.io/docs/1.7.2/deploy/upgrade/) for the version you're going to, in case there are required pre-upgrade steps.

## Common Issues

| Symptom                                    | Fix                                                          |
|--------------------------------------------|--------------------------------------------------------------|
| Pods stuck `ContainerCreating` mounting PV | Check `iscsid` is running on the worker                      |
| Longhorn UI shows node `Disabled`          | `/var/lib/longhorn` mount missing or `/dev/vdb` not attached |
| PVC stuck `Pending`                        | `kubectl describe pvc <name>` — usually scheduling-related   |
| Replica count alarms                       | Node down — Longhorn waits 30 min before rebuilding          |
| App constantly `OutOfSync` after install   | Match the field in `ignoreDifferences` of application.yaml   |
