# platformops-openchoreo-tour

Companion repository for the PlatformOps Studio video **[OpenChoreo in 30 minutes — the honest tour](https://youtube.com/@PlatformOpsStudio)** (VID-001).

This is the exact `values.yaml` used in the video, plus a `values-production.yaml` starter that addresses the three quickstart-hides-this failure modes covered in the "part that usually breaks" section.

---

## What is OpenChoreo

[OpenChoreo](https://openchoreo.dev) is a Kubernetes-native Internal Developer Platform, contributed to the CNCF as a Sandbox project in January 2026 and released as 1.0 in April 2026. It is the open-source version of WSO2's Choreo SaaS platform — not a fork, a complete rewrite based on five years of running the SaaS.

Under the hood it's a four-plane architecture (Control, Data, CI/Workflow, Observability), each shipped as a separate Helm chart, with **Cells** as the core runtime abstraction — secure, observable units with built-in ingress/egress gateways and auto-instrumented tracing.

For the *why-this-shape* explanation, watch the video. For the *how-to-run-it*, read on.

---

## Prerequisites

- Kubernetes 1.24 or newer (this repo tests against 1.28 – 1.31)
- `kubectl` configured to your cluster
- `helm` 3.8 or newer
- For local: [`k3d`](https://k3d.io) 5.6 or newer
- 8 GB free memory on the target cluster (all four planes)

---

## Quickstart (local, ~6 minutes)

```bash
git clone https://github.com/PlatformOpsStudio/platformops-openchoreo-tour.git
cd platformops-openchoreo-tour
./scripts/install-quickstart.sh
```

This spins up a local k3d cluster and installs all four planes with the values in [`charts/values-quickstart.yaml`](./charts/values-quickstart.yaml). This is the same setup used in the video.

Verify everything came up:

```bash
./scripts/verify.sh
```

Access the Backstage-powered portal:

```bash
kubectl port-forward -n openchoreo-cp svc/openchoreo-portal 7007:7007
open http://localhost:7007
```

Login credentials are printed by the install script (Asgardio-managed).

Deploy the sample project and component:

```bash
kubectl apply -f examples/payments-project.yaml
kubectl apply -f examples/checkout-api-component.yaml
```

Refresh the portal — the `checkout-api` component appears wired up with CI, GitOps, and observability. No plugin authoring required.

---

## Production install

**Do not use `install-quickstart.sh` on a real cluster.** The quickstart values are what break in week two. Use the production starter instead:

```bash
./scripts/install-production.sh
```

This installs against [`charts/values-production.yaml`](./charts/values-production.yaml), which:

- Installs External Secrets Operator **first**, before the OpenChoreo control plane (fixes [openchoreo#1678](https://github.com/openchoreo/openchoreo/issues/1678))
- Uses external Postgres for the control-plane database (no in-cluster StatefulSet)
- Runs 3 replicas of every controller with PodDisruptionBudgets
- Disables the Helm cert-copy hooks in favour of ESO-managed cert sync (works around [openchoreo#1744](https://github.com/openchoreo/openchoreo/issues/1744))
- Follows the direction discussed in [openchoreo#1794](https://github.com/openchoreo/openchoreo/discussions/1794)

You will need to supply the external Postgres connection string and Vault/ESO configuration — the values file has clearly marked `# TODO` blocks.

---

## The three failure modes (from the video)

The full narrative is in [`docs/failure-modes.md`](./docs/failure-modes.md). TL;DR:

| # | GitHub issue | Symptom | Fix in this repo |
|---|---|---|---|
| 1 | [openchoreo#1678](https://github.com/openchoreo/openchoreo/issues/1678) | Control plane waits forever for secrets that ESO is supposed to create, but ESO isn't installed yet | `install-production.sh` installs ESO first, sets `eso.enabled=false` in data plane |
| 2 | [openchoreo#1744](https://github.com/openchoreo/openchoreo/issues/1744) | `helm install` hangs on `cluster-agent-copy-ca` post-install hook, release stuck | Disable hooks in production values, use ESO to sync certs |
| 3 | [openchoreo#1794](https://github.com/openchoreo/openchoreo/discussions/1794) | Single replicas, in-cluster Postgres, no HA — great for demo, unsafe for prod | `values-production.yaml` HA overrides |

---

## Repository layout

```
platformops-openchoreo-tour/
├── charts/
│   ├── values-quickstart.yaml       # what runs in the video
│   └── values-production.yaml       # HA-safe starter
├── scripts/
│   ├── install-quickstart.sh        # k3d + all four planes
│   ├── install-production.sh        # ESO-first, HA-first
│   ├── verify.sh                    # kubectl checks for all planes
│   └── uninstall.sh                 # tear-down
├── examples/
│   ├── payments-project.yaml
│   └── checkout-api-component.yaml
├── docs/
│   ├── architecture.md              # the four planes explained
│   └── failure-modes.md             # long-form of the 3 gotchas
└── .github/
    └── workflows/
        └── lint.yml                 # helm lint + yamllint
```

---

## Companion video and next steps

- **This repo pairs with** [OpenChoreo in 30 minutes — the honest tour](https://youtube.com/@PlatformOpsStudio) (VID-001)
- **Next in the series (VID-002)**: layering DevSecOps onto OpenChoreo — Kyverno policies at admission, Sigstore signing, SBOM in the CI plane
- **Live Q&A**: Thursdays 12:00 CT on the [PlatformOps Studio channel](https://youtube.com/@PlatformOpsStudio)

---

## Contributing

Bug reports, PRs, and platform stories all welcome. See [CONTRIBUTING.md](./CONTRIBUTING.md).

If you hit a failure mode not listed in `docs/failure-modes.md`, open an issue with the `failure-mode` label — I'll cover the interesting ones on the Thursday live stream.

---

## License

[Apache License 2.0](./LICENSE)

Copyright © 2026 PlatformOps Studio. This repository is not affiliated with or endorsed by WSO2 or the OpenChoreo project. It exists as an educational companion to the video series.
