#!/usr/bin/env bash
# install-quickstart.sh
#
# Spins up a local k3d cluster and installs all four OpenChoreo planes.
# This is the exact sequence used in the PlatformOps Studio VID-001 video.
#
# For production, use install-production.sh instead.

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-openchoreo-tour}"
CHART_VERSION="${CHART_VERSION:-1.0.0}"
CHART_REPO="${CHART_REPO:-oci://ghcr.io/openchoreo/helm-charts}"
VALUES_FILE="${VALUES_FILE:-charts/values-quickstart.yaml}"

info()   { printf '\033[1;36m▸\033[0m %s\n' "$*"; }
ok()     { printf '\033[1;32m✔\033[0m %s\n' "$*"; }
warn()   { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }
fatal()  { printf '\033[1;31m✘ %s\033[0m\n' "$*" >&2; exit 1; }

require() {
  command -v "$1" >/dev/null 2>&1 || fatal "Missing dependency: $1"
}

require k3d
require kubectl
require helm

# ---------------------------------------------------------------------
# 1. Cluster
# ---------------------------------------------------------------------
if k3d cluster list -o json | grep -q "\"name\":\"${CLUSTER_NAME}\""; then
  warn "Cluster ${CLUSTER_NAME} already exists — skipping create"
else
  info "Creating k3d cluster: ${CLUSTER_NAME}"
  k3d cluster create "${CLUSTER_NAME}" \
    --agents 2 \
    --port "8443:443@loadbalancer" \
    --port "7007:7007@loadbalancer" \
    --k3s-arg "--disable=traefik@server:*"
  ok "Cluster up"
fi

kubectl config use-context "k3d-${CLUSTER_NAME}"

# ---------------------------------------------------------------------
# 2. Install the four planes
# ---------------------------------------------------------------------
install_plane() {
  local name="$1"
  local chart="$2"
  local namespace="$3"

  info "Installing ${name} (namespace: ${namespace})"
  helm upgrade --install "${name}" "${chart}" \
    --version "${CHART_VERSION}" \
    --namespace "${namespace}" \
    --create-namespace \
    --values "${VALUES_FILE}" \
    --wait \
    --timeout 10m
  ok "${name} installed"
}

install_plane "openchoreo-cp"  "${CHART_REPO}/openchoreo-control-plane"   "openchoreo-cp"
install_plane "openchoreo-dp"  "${CHART_REPO}/openchoreo-data-plane"      "openchoreo-dp"
install_plane "openchoreo-ci"  "${CHART_REPO}/openchoreo-ci-plane"        "openchoreo-ci"
install_plane "openchoreo-obs" "${CHART_REPO}/openchoreo-observability-plane" "openchoreo-obs"

# ---------------------------------------------------------------------
# 3. Verify
# ---------------------------------------------------------------------
info "Verifying installation"
./scripts/verify.sh || {
  warn "Verify script reported issues — see docs/failure-modes.md"
  warn "If the failure is at cluster-agent-copy-ca, that is issue #1744."
  exit 1
}

# ---------------------------------------------------------------------
# 4. Print portal credentials
# ---------------------------------------------------------------------
info "Fetching Backstage portal credentials"
portal_password="$(kubectl -n openchoreo-cp get secret openchoreo-portal-admin \
  -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo '')"

if [[ -n "${portal_password}" ]]; then
  cat <<EOF

╭─────────────────────────────────────────────────────────────╮
│ OpenChoreo installed on cluster: k3d-${CLUSTER_NAME}
├─────────────────────────────────────────────────────────────┤
│ Portal URL: http://localhost:7007
│ Username:   admin
│ Password:   ${portal_password}
├─────────────────────────────────────────────────────────────┤
│ Next steps:
│   1. Access the portal:
│        kubectl port-forward -n openchoreo-cp svc/openchoreo-portal 7007:7007
│   2. Deploy the sample project:
│        kubectl apply -f examples/payments-project.yaml
│        kubectl apply -f examples/checkout-api-component.yaml
│   3. See the docs:
│        docs/architecture.md
│        docs/failure-modes.md
╰─────────────────────────────────────────────────────────────╯

EOF
else
  warn "Could not find portal admin secret. Check the openchoreo-portal pod logs."
fi
