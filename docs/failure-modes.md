# Failure modes — the three things every OpenChoreo tutorial hides

Long-form of the "part that usually breaks" section (9:30-11:30) in the [VID-001 video](https://youtube.com/@PlatformOpsStudio).

Every OpenChoreo tutorial you'll find goes: `helm install`, look at Backstage, deploy hello-world, thumbs up. In practice, three things bite every team that tries to move past the quickstart. All three are open on the OpenChoreo GitHub. All three have workarounds. All three are addressed by [`charts/values-production.yaml`](../charts/values-production.yaml).

---

## Failure #1 — ESO install ordering

**Upstream issue**: [openchoreo/openchoreo#1678](https://github.com/openchoreo/openchoreo/issues/1678)

### What it looks like

You run `helm install openchoreo-cp …` on a clean cluster. It hangs at `Waiting for deployment openchoreo-controller to become ready`. You wait 10 minutes. You check the controller pod:

```
kubectl -n openchoreo-cp describe pod openchoreo-controller-xxx
```

The events show it can't mount a secret called `openchoreo-controller-db`. That secret is supposed to be created by an ExternalSecret. But you look at the External Secrets Operator:

```
kubectl get pods -n external-secrets
```

There are no pods. ESO isn't installed yet.

### Why it happens

The External Secrets Operator ships as a subchart of the **data plane** chart, not the control plane chart. But the control plane needs its database credentials via ESO **before** the data plane is installed. So on a clean cluster, if you install the control plane first (which the quickstart docs tell you to do), you deadlock.

On a local k3d cluster where you install everything back-to-back with `--wait`, this usually works because Helm queues the installs and things eventually reconcile. On a real cluster where you're following the docs' recommended order and installing one plane at a time, you deadlock.

### The fix

Install ESO **separately**, before either OpenChoreo plane:

```bash
helm install external-secrets external-secrets/external-secrets \
  --namespace external-secrets \
  --create-namespace \
  --set installCRDs=true
```

Then set `externalSecretsOperator.installedSeparately: true` and `dataPlane.externalSecrets.enabled: false` in your values file so the subchart is not installed twice.

`install-production.sh` does this for you. See also `values-production.yaml`.

---

## Failure #2 — Helm hook failures with no rollback

**Upstream issue**: [openchoreo/openchoreo#1744](https://github.com/openchoreo/openchoreo/issues/1744)

### What it looks like

`helm install openchoreo-cp …` — you see it get past the deployment stage, then hang for a while at what looks like `post-install: waiting for hook cluster-agent-copy-ca-hook`. You check the jobs:

```
kubectl -n openchoreo-cp get jobs
NAME                          COMPLETIONS   DURATION   AGE
cluster-agent-copy-ca         0/1           5m         5m
server-ca-configmap           1/1           30s        5m
```

`cluster-agent-copy-ca` never finishes. Eventually Helm times out. Your release is now `Status: failed`. You try `helm uninstall openchoreo-cp` — it complains about a broken state. You try to re-install — it complains a release exists. You try `helm rollback` — there's no previous revision to roll back to.

### Why it happens

OpenChoreo uses Helm post-install hook jobs to copy CA certificates across namespaces. The `cluster-agent-copy-ca` job specifically reads a Secret from one namespace and writes it to another. If the job's pod gets scheduled onto a node with insufficient CPU or memory (very common on constrained clusters — small nodes, `--agents 1` on k3d, tight resource requests), the pod either OOMs or times out, and the job's `activeDeadlineSeconds` kicks in without ever writing the secret.

Once the hook fails, Helm marks the release failed. Because the hook wrote no annotations, there's nothing to roll back to. You're stuck in a broken state that requires manual cleanup (`kubectl delete` on the release resources, then `helm uninstall --no-hooks`).

A deeper problem: even when the hook succeeds, you now have the same certificate in two namespaces, with no single source of truth for rotation. When the cert expires, both copies need to be rotated in lockstep.

### The fix

Two-part:

1. Disable the hook-based copy: set `certManagement.hookBasedCopying: false` in your values.
2. Pre-provision an ExternalSecret named `openchoreo-ca-bundle` in the `openchoreo-cp` namespace, backed by Vault (or your secret manager). The controllers will read the cert from there instead.

`install-production.sh` does both. The ExternalSecret manifest is inline in the script.

### Recovery from a stuck install (if you already hit this)

```bash
# Force-remove all the release's resources
kubectl -n openchoreo-cp delete jobs --all --force --grace-period=0
kubectl -n openchoreo-cp delete pods --all --force --grace-period=0
helm uninstall openchoreo-cp -n openchoreo-cp --no-hooks
kubectl delete namespace openchoreo-cp

# Then follow install-production.sh from a clean start
```

---

## Failure #3 — quickstart values are not production values

**Upstream discussion**: [openchoreo/openchoreo#1794](https://github.com/openchoreo/openchoreo/discussions/1794)

### What it looks like

Everything installs. Portal comes up. You deploy a service. Everything works. You feel good.

Then, a week later:

- The `openchoreo-controller` pod is restarted (node upgrade, image pull, whatever) and you have zero controllers running for 30 seconds. During that window, every developer's `kubectl apply` for a new Component silently fails to reconcile.
- The in-cluster Postgres StatefulSet backing the control plane is running on a single PVC. The PVC's underlying node dies. Your entire control plane state is gone.
- You go to run a Kyverno policy at admission and discover you can't, because the controller's ServiceAccount has cluster-admin (quickstart default) so admission checks bypass it.

None of these are OpenChoreo bugs. They're all consequences of running with the quickstart-safe defaults.

### Why it happens

The stock Helm charts default to values that let you install successfully on a laptop:

- `controlPlane.replicas: 1`
- `dataPlane.replicas: 1`
- `controlPlane.database.external: false` (uses bundled Postgres)
- `controlPlane.postgres.primary.persistence.size: 5Gi`
- No PodDisruptionBudgets
- No NetworkPolicies
- ServiceAccounts with wide permissions to reduce install-time failures

This is a reasonable choice for the quickstart. It becomes a problem when a team `helm install`s the quickstart on their prod cluster, adds a workload, and thinks they're done.

The discussion in `#1794` is about flipping these defaults so the chart is production-safe by default and there's a `quickstart-values.yaml` for the demo case. It's not merged yet (as of August 2026). Until it is, you have to do the work yourself.

### The fix

Use [`charts/values-production.yaml`](../charts/values-production.yaml). It:

- Runs 3 replicas of every controller
- Adds PodDisruptionBudgets requiring `minAvailable: 2`
- Points `controlPlane.database.external: true` — you supply the connection string for your managed Postgres
- Disables the bundled Prometheus/Grafana/Loki in favour of routing OTLP to your existing observability
- Disables the bundled Portal admin user in favour of your OIDC/SAML SSO
- Removes the wildcard ServiceAccount permissions where possible

It's a **starter**. You still need to:

- Add NetworkPolicies scoped to your actual traffic
- Add resource quotas per namespace
- Configure your ingress controller correctly (cert-manager, DNS)
- Add your monitoring alerts (deployment restart rate, controller queue depth, etc.)

---

## Broader pattern

These are not OpenChoreo-specific failure modes. They are the failure modes of every v1.0 CNCF Sandbox project. What matters is that all three are:

1. **Filed on GitHub** — anyone can find them
2. **Actively discussed** — maintainers are engaging with the community on fixes
3. **Have workarounds** — you can ship today, not in six months

That's a healthier signal than a polished v1.0 release with no visible issues, which usually means the issues are hidden until you hit them. Go in prepared, not surprised.
