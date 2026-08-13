# OpenChoreo architecture — the four planes

Long-form of the section starting at 4:30 in the [VID-001 video](https://youtube.com/@PlatformOpsStudio).

OpenChoreo is a multi-plane architecture. Each plane is a separate concern, shipped as a separate Helm chart, running (usually) in its own namespace. You can install all four together — that's what `install-quickstart.sh` does — or install them incrementally as you migrate off an existing platform.

The four planes are:

- **Control Plane** — the API surface
- **Data Plane** — where workloads run
- **CI / Workflow Plane** — build and delivery
- **Observability Plane** — logs, metrics, traces

Below is what each one owns, and why the boundary matters.

---

## Control Plane

**Namespace**: `openchoreo-cp` (labeled `openchoreo.dev/controlplane-namespace=true`)

The control plane is where the OpenChoreo CRDs live. Every developer-facing action — scaffolding a service, creating an environment, promoting a release — ultimately writes a CRD in this namespace. Think of it as the API of your platform.

Key CRDs:

| CRD | What it is |
|---|---|
| `dataplanes.openchoreo.dev` | A reference to a data plane the control plane can target. You can have many. |
| `environments.openchoreo.dev` | Named environments (development, staging, production, …) with their own promotion policies. |
| `projects.openchoreo.dev` | Grouping construct — a team's set of components. |
| `components.openchoreo.dev` | The unit a developer creates. A service, a web app, a scheduled task. |
| `componenttypes.openchoreo.dev` | The catalog of component templates the platform team maintains. |
| `cells.openchoreo.dev` | The runtime unit — see below. |

**Design intent**: keep this plane small, boring, and highly available. It's the piece that must not go down.

---

## Data Plane

**Namespace**: `openchoreo-dp` (per data plane, but you can label whatever you want)

The data plane is where the actual workloads run. This is where developers' code executes, where Cells are materialised, where the service mesh boundary lives, and where the ingress and egress gateways sit.

**You can have multiple data planes.** This is the killer capability. One control plane in your primary region can target:

- An EKS cluster in us-east-1
- A GKE cluster in europe-west1
- An on-prem cluster running Talos
- All at the same time

Application teams pick which data plane their workload lands in via the `deployment.dataPlane` field on their Component. The control plane routes the reconciliation appropriately.

The data plane bundles:

- **Envoy Gateway** — cluster ingress and per-Cell mesh gateways
- **Cilium** — service mesh + NetworkPolicy engine
- **Cell Controller** — reconciles Cell CRDs into K8s Deployments/Services/etc.
- **External Secrets Operator** (bundled by default — see [failure-modes.md](./failure-modes.md) for why you should install it separately in production)

---

## CI / Workflow Plane

**Namespace**: `openchoreo-ci`

The CI plane provides the built-in build system. When a developer commits to the Git repo referenced by their Component, this plane picks up the change, runs the build (buildpacks or Dockerfile), and produces the artifact the data plane will run.

**This is the plane you're most likely to swap out.** Most orgs already have GitHub Actions, Jenkins, GitLab CI, or Tekton. OpenChoreo lets you route Component builds to your existing CI instead — set `ciPlane.builtInCi: false` and configure the external webhook adapter.

If you use the built-in CI:

- The workflow engine is Argo Workflows under the hood
- Build cache and artifact storage go to whatever you configure (S3, GCS, OCI registry)
- Signing is off by default (add it in the DevSecOps follow-up video)

---

## Observability Plane

**Namespace**: `openchoreo-obs`

The observability plane collects logs, metrics, and traces from every Cell in every data plane. Every Cell is auto-instrumented — you do not add OTel SDKs to your app to get baseline coverage.

Bundled:

- OpenTelemetry Collector (the ingestion point)
- Prometheus (metrics)
- Loki (logs)
- Grafana (dashboards)
- Grafana Tempo (traces, optional)

**In production, replace all of these with your existing observability stack.** Point the OTLP endpoint at your Datadog / New Relic / Grafana Cloud / whatever you already use. Do not run a second Prometheus stack in your production cluster.

---

## Cells — the abstraction that ties it all together

A Cell is a secure, observable runtime unit. When a developer's Component is deployed, it's materialised as one or more Cells in the target data plane.

Each Cell includes, without configuration:

- An **ingress gateway** (Envoy) sitting on the Cell boundary
- An **egress gateway** (Envoy) for outbound traffic
- **mTLS** between components inside the Cell and to other Cells
- **NetworkPolicies** enforced by Cilium
- **Distributed tracing** on every gateway hop
- **Structured logs** shipped to the observability plane
- **Metrics** exposed at a well-known endpoint

The point of Cells is that you get a defensible security boundary AND a coherent observability slice for free, and neither is a developer concern.

---

## Adopting incrementally

Because every plane is a separate Helm chart, you can adopt in stages. The recommended order:

1. **Control plane only** — install just `openchoreo-control-plane`. Play with the CRDs. No workloads yet.
2. **Add one data plane** — install `openchoreo-data-plane` in one cluster. Deploy one non-critical service.
3. **Point at your existing CI** — set `ciPlane.builtInCi: false`. Route Component builds to GitHub Actions or whatever you already have.
4. **Point at your existing observability** — set the OTLP exporter to your existing collector.
5. **Add the CI plane** or **add the Observability plane** if and when you actually want to replace what you have.

This is different from most "platform in a box" products. Do not feel pressured to adopt everything.
