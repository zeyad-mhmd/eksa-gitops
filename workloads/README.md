# Workloads

> Actual applications. Anything that runs to do work, as opposed to cluster-level infrastructure (which lives in `../infrastructure/`).

## Empty for now — that's the point.

When you deploy your first app, follow this pattern:

```
workloads/
└── my-app/
    ├── application.yaml      ← ArgoCD Application
    └── README.md             ← what this app is and how to access it
```

The `workload-apps` ApplicationSet auto-discovers any directory under `workloads/`. No manual registration — just `git push`.

## Project Scope

Apps under `workloads/` run inside the `workloads` AppProject:

- ✅ Can deploy: Deployments, StatefulSets, ConfigMaps, Secrets, Services, Ingresses, NetworkPolicies, HPAs, PDBs, cert-manager Certificates
- ❌ Cannot deploy: CRDs, ClusterRoles, StorageClasses, mutating/validating webhooks, anything cluster-scoped
- ❌ Cannot deploy into: `kube-system`, `argocd`, `longhorn-system`

If your app needs cluster-scoped resources (e.g. ships its own CRD), it actually belongs under `../infrastructure/`.

## Example: Gitea

A self-hosted Git server. Demonstrates PVC + Ingress + dependency on Longhorn:

```yaml
# workloads/gitea/application.yaml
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
      releaseName: gitea
      values: |
        persistence:
          storageClass: longhorn
          size: 10Gi
        postgresql-ha:
          enabled: false
        postgresql:
          enabled: true
          primary:
            persistence:
              storageClass: longhorn-durable
              size: 5Gi
        redis-cluster:
          enabled: false
        redis:
          enabled: true
        service:
          http:
            type: ClusterIP
  destination:
    server: https://kubernetes.default.svc
    namespace: gitea
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true, ServerSideApply=true]
```

## Good First Workloads for a Homelab

| App           | Why                                                              |
|---------------|------------------------------------------------------------------|
| `gitea`       | Self-hosted git, shows off Longhorn + Postgres                   |
| `vaultwarden` | Password manager, demonstrates ingress + TLS                     |
| `homepage`    | Dashboard pointing at all your cluster services                  |
| `n8n`         | Workflow automation, fun to play with                            |
| `code-server` | VS Code in the browser, runs on the cluster                      |
| `paperless-ngx` | Document management with OCR — heavy on storage                |
