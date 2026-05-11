# EKS-A GitOps

> Declarative cluster state for my home Kubernetes lab. Everything that runs on the cluster lives here. ArgoCD watches this repo, you push, the cluster reconciles.

![GitOps](https://img.shields.io/badge/GitOps-ArgoCD-EF7B4D?logo=argo)
![Pattern](https://img.shields.io/badge/pattern-App--of--Apps-blue)
![Storage](https://img.shields.io/badge/storage-Longhorn-32B6E2)
![Cluster](https://img.shields.io/badge/cluster-EKS--A%201.33.8-326CE5?logo=kubernetes)

---

## Where the Cluster Comes From

This repo is the **state layer**. The cluster it runs on is built by a separate infra repo: **[eksa-proxmox-lab](https://github.com/zeyad-mhmd/eksa-proxmox-lab)** — EKS Anywhere on Proxmox VMs via Tinkerbell.

---

## The Pattern: App-of-Apps

```
   git push                              ArgoCD reconciles
      │                                       │
      ▼                                       ▼
┌───────────┐    polls every 3 min   ┌──────────────────────┐
│  GitHub   │ ◄──────────────────────│  ArgoCD on cluster   │
└───────────┘                        └──────────────────────┘
                                                │
                                          applies/manages
                                                │
                                                ▼
                                     ┌──────────────────────┐
                                     │   apps & resources   │
                                     └──────────────────────┘
```

After a one-time bootstrap, this is the only loop. **Adding an app = create a folder, drop a YAML, `git push`.** No `kubectl apply`, no `helm install`, no remembering what's deployed where.

---

## Layout

```
.
├── bootstrap/              ← chicken-and-egg: applied ONCE, then self-managed
│   ├── argocd-values.yaml  ← Helm values for ArgoCD install
│   ├── projects.yaml       ← AppProjects (security boundaries)
│   └── root-app.yaml       ← App-of-Apps ApplicationSet
│
├── infrastructure/         ← cluster-level services
│   └── longhorn/           ← distributed storage (150 GB raw, 3-way replicated)
│
├── workloads/              ← my actual applications
│
├── scripts/                ← one-time bootstrap helpers
└── docs/                   ← walkthroughs and rationale
```

### Why two folders (`infrastructure/` vs `workloads/`)

They run under different ArgoCD `AppProject`s with different blast radii:

| Project           | Can install | Cannot install |
|-------------------|-------------|----------------|
| `infrastructure`  | CRDs, StorageClasses, ClusterRoles, anything cluster-scoped | — |
| `workloads`       | Deployments, Services, Ingresses, PVCs, ConfigMaps, Secrets | CRDs, cluster-scoped resources, `kube-system`, `argocd`, infra namespaces |

So an accidentally-bad workload manifest can't break the cluster. It can only break itself.

---

## Quick Start

> Assumes the cluster is up — see [`eksa-proxmox-lab`](https://github.com/zeyad-mhmd/eksa-proxmox-lab) for that.

```bash
# 1. Fork and clone this repo
git clone https://github.com/zeyad-mhmd/eksa-gitops.git
cd eksa-gitops

# 2. Point the root app at YOUR fork (replaces YOUR_USERNAME)
./scripts/00-init.sh https://github.com/YOUR_USERNAME/eksa-gitops.git

# 3. Prep worker storage (one-time — formats /dev/vdb on each worker)
./scripts/01-prep-worker-disks.sh

# 4. Install ArgoCD on the cluster
./scripts/02-install-argocd.sh

# 5. Apply the App-of-Apps root (ArgoCD takes over from here)
./scripts/03-bootstrap.sh
```

Within ~5 minutes ArgoCD has installed Longhorn and is watching for new apps.

Full walkthrough with screenshots and troubleshooting: **[docs/01-bootstrap.md](docs/01-bootstrap.md)**

---

## Adding a New App

The whole point of this repo:

```bash
mkdir -p workloads/gitea
cat > workloads/gitea/application.yaml <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: gitea
  namespace: argocd
spec:
  project: workloads
  source:
    repoURL: https://dl.gitea.com/charts/
    chart: gitea
    targetRevision: 10.6.0
    helm:
      values: |
        persistence:
          storageClass: longhorn
          size: 10Gi
  destination:
    server: https://kubernetes.default.svc
    namespace: gitea
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true, ServerSideApply=true]
EOF

git add . && git commit -m "feat: deploy gitea" && git push
```

ArgoCD picks it up on the next sync cycle (~3 min) or you force it with `argocd app sync gitea`. The new app appears as a child of `workload-apps` in the UI.

---

## What's Deployed

| Layer          | App          | Version | Purpose                                                  |
|----------------|--------------|---------|----------------------------------------------------------|
| infrastructure | argocd       | 7.7.10  | This repo's controller — bootstrap installed, self-managed thereafter |
| infrastructure | longhorn     | 1.7.2   | Distributed block storage, 3-way replicated              |
| workloads      | —            | —       | (empty — open a PR if you want suggestions)              |

Storage tiers Longhorn exposes:

| StorageClass        | Replicas | Reclaim | Use case                              |
|---------------------|:--------:|---------|---------------------------------------|
| `longhorn` (default)|     3    | Delete  | Most things                            |
| `longhorn-fast`     |     1    | Delete  | Caches, scratch space                  |
| `longhorn-durable`  |     3    | Retain  | Databases, anything irreplaceable      |

---

## Roadmap

- [x] ArgoCD bootstrap + App-of-Apps
- [x] Longhorn (3-way replicated storage)
- [ ] cert-manager (TLS automation)
- [ ] ingress-nginx (replaces port-forward for UIs)
- [ ] Sealed Secrets (commit encrypted secrets to git)
- [ ] kube-prometheus-stack (Prometheus + Grafana + AlertManager)
- [ ] Loki (logs)
- [ ] Renovate or argocd-image-updater (auto chart bumps)
- [ ] First real workload (Gitea? Vaultwarden? Homepage?)

---

## Why You Should Care (If You're Reading This For Ideas)

This setup deliberately leans into a few practices that aren't obvious from "just install ArgoCD":

1. **ApplicationSet with directory generator** — adding apps is literally creating a folder. No templating boilerplate, no manual `Application` manifest registration.
2. **Two AppProjects with explicit allowlists** — `workloads` is sandboxed; it physically cannot install CRDs or touch infra. A bad manifest can't break the cluster.
3. **`nodeSelector: node-type: worker`** on every infrastructure component — control plane nodes stay clean for etcd/api-server. Cheap and prevents resource contention.
4. **UUID-based fstab entries** for worker disks — survives `/dev/vdX` enumeration changes across reboots.
5. **`ignoreDifferences` on Longhorn** — controllers mutate some fields, this prevents constant "OutOfSync" noise that conditions you to ignore the dashboard.

If any of those make you go "huh, smart", you're the audience.

---

## License

MIT — see [LICENSE](LICENSE).

## See Also

- **[eksa-proxmox-lab](https://github.com/YOUR_USERNAME/eksa-proxmox-lab)** — the infrastructure repo that builds the cluster this runs on
- [ArgoCD docs](https://argo-cd.readthedocs.io/)
- [Longhorn docs](https://longhorn.io/docs/)
