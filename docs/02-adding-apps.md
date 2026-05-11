# 02 — Adding Apps

> Pattern for every app you'll ever add. Memorize this.

## The Pattern

```
# 1. Create a folder under infrastructure/ or workloads/
mkdir -p workloads/my-app

# 2. Write an Application manifest
$EDITOR workloads/my-app/application.yaml

# 3. Commit and push
git add . && git commit -m "feat: add my-app" && git push

# 4. (optional) Force sync immediately instead of waiting 3 min
argocd app sync my-app
```

That's it. There is no step 5.

## Which Folder?

| Goes in `infrastructure/`              | Goes in `workloads/`                 |
|----------------------------------------|--------------------------------------|
| Installs CRDs                          | Pure k8s primitives (Deployment, etc.) |
| Cluster-scoped resources               | Only namespace-scoped                |
| Storage drivers, ingress controllers   | Apps that USE storage/ingress        |
| Monitoring, logging, secrets backends  | Apps that USE monitoring             |
| cert-manager, MetalLB, CNIs            | Your code, off-the-shelf apps        |

When in doubt: try `workloads/`. If the AppProject rejects it (you'll see errors in ArgoCD), promote it to `infrastructure/`.

## Helm Chart from a Repo (most common)

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: my-app
  namespace: argocd
spec:
  project: workloads      # or infrastructure
  source:
    repoURL: https://charts.example.com
    chart: my-app
    targetRevision: 1.2.3
    helm:
      releaseName: my-app
      values: |
        replicas: 2
        persistence:
          enabled: true
          storageClass: longhorn
          size: 5Gi
  destination:
    server: https://kubernetes.default.svc
    namespace: my-app
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
```

## Plain Manifests from This Repo

For apps you'd rather author yourself, drop the YAML files in the folder. ArgoCD applies everything it finds.

```yaml
# workloads/my-app/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: my-app
  namespace: my-app
spec:
  replicas: 1
  selector: { matchLabels: { app: my-app } }
  template:
    metadata: { labels: { app: my-app } }
    spec:
      containers:
        - name: app
          image: nginx:1.27
```

But you also need an `application.yaml` to register it with ArgoCD:

```yaml
# workloads/my-app/application.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: my-app
  namespace: argocd
spec:
  project: workloads
  source:
    repoURL: https://github.com/YOUR_USERNAME/eksa-gitops.git
    targetRevision: main
    path: workloads/my-app   # ArgoCD applies everything *.yaml here except itself
    directory:
      recurse: true
      include: '*.yaml'
      exclude: 'application.yaml'   # the App manifest itself isn't applied
  destination:
    server: https://kubernetes.default.svc
    namespace: my-app
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true, ServerSideApply=true]
```

## Kustomize

```yaml
spec:
  source:
    repoURL: https://github.com/YOUR_USERNAME/eksa-gitops.git
    targetRevision: main
    path: workloads/my-app
    kustomize:
      namePrefix: prod-
      commonLabels:
        env: prod
```

ArgoCD detects `kustomization.yaml` in the path and runs `kustomize build` automatically.

## Helm + External Values File (advanced)

When values get long, split them out. Uses ArgoCD's **multi-source** Applications:

```yaml
spec:
  sources:
    - repoURL: https://charts.example.com
      chart: my-app
      targetRevision: 1.2.3
      helm:
        releaseName: my-app
        valueFiles:
          - $values/workloads/my-app/values.yaml
    - repoURL: https://github.com/YOUR_USERNAME/eksa-gitops.git
      targetRevision: main
      ref: values
```

Then put your overrides in `workloads/my-app/values.yaml` — much easier to diff than inline values.

## Storage Classes for PVCs

| Class                | When to use                                                  |
|----------------------|--------------------------------------------------------------|
| `longhorn` (default) | Most things. 3-way replicated, deleted when PVC is deleted.  |
| `longhorn-fast`      | Caches, scratch space. 1 replica = data loss on node failure.|
| `longhorn-durable`   | Databases. 3 replicas + `Retain` — survives PVC deletion.    |

Specify in your PVC or Helm values:

```yaml
storageClassName: longhorn-durable
```

## Sync Policy Cheatsheet

```yaml
syncPolicy:
  automated:
    prune: true       # delete resources removed from git (DESTRUCTIVE)
    selfHeal: true    # revert manual kubectl changes
    allowEmpty: false # fail sync if all resources are removed (safety net)
  syncOptions:
    - CreateNamespace=true     # auto-create the destination ns
    - ServerSideApply=true     # better conflict resolution
    - ApplyOutOfSyncOnly=true  # only touch what's drifted
    - Replace=true             # for CRDs that don't merge well
    - PrunePropagationPolicy=foreground
  retry:
    limit: 5
    backoff:
      duration: 30s
      factor: 2
      maxDuration: 5m
```

## Pre-deployment Checklist

Before pushing a new app:

- [ ] Right folder (`infrastructure/` vs `workloads/`)?
- [ ] Project matches folder (`infrastructure` vs `workloads`)?
- [ ] Chart version pinned (not `latest` or `*`)?
- [ ] Storage class explicitly set if PVCs are used?
- [ ] `releaseName` set if installing a Helm chart?
- [ ] Resource requests/limits set on containers?
- [ ] `nodeSelector: node-type: worker` if it shouldn't run on CPs?

## Removing an App

`git rm` the directory, commit, push. ArgoCD prunes it.

```bash
git rm -r workloads/my-app
git commit -m "chore: remove my-app"
git push
```

> ⚠️ This deletes the namespace and all PVCs. Back up data first if you care about it.
