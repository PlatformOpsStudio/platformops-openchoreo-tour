# Contributing

Thanks for your interest in this repo. It's a companion to the PlatformOps Studio video on OpenChoreo, and it survives on real bug reports and improvements from people running it.

## What we accept

- **Bug reports** — you hit a failure mode not listed in `docs/failure-modes.md`, or one of the values files no longer works against upstream OpenChoreo. Open an issue with the version of OpenChoreo, your Kubernetes version, and the actual error.
- **Fixes to values files** — if upstream OpenChoreo changes something and our values drift, PRs welcome.
- **New failure modes** — if you find something the video didn't cover but should have, open an issue with the `failure-mode` label. Interesting ones get covered on the Thursday live stream.
- **Documentation improvements** — if `docs/architecture.md` or `docs/failure-modes.md` is unclear, PRs welcome.

## What we don't accept

- New Kubernetes IDPs. This is an OpenChoreo repo.
- Rewrites to a different templating engine. Helm stays.
- Feature additions unrelated to running OpenChoreo — this is a companion to a video, not a product.

## Style

- Shell scripts: bash, `set -euo pipefail`, shellcheck clean.
- YAML: 2-space indent, no trailing whitespace, passes `yamllint`.
- Commit messages: conventional-commits style. `fix:`, `docs:`, `chore:`, `feat:`.
- PR titles: same.

## Running locally before you PR

```bash
./scripts/verify.sh       # after install
helm lint charts/         # if you touched values
yamllint .                # if you touched YAML
```

CI runs the same three checks.

## Code of conduct

Be respectful. Attack ideas, not people. See [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md).
