#!/usr/bin/env bash
# install-production.sh
#
# Production install of OpenChoreo, addressing the three gotchas
# from the "part that usually breaks" section of the video:
#   1. openchoreo#1678 — install ESO FIRST, before the data plane
#   2. openchoreo#1744 — disable hook-based cert copy, use ESO to sync
#   3. openchoreo#1794 — HA everything, external DB, no in-cluster PG
#
# Prerequisites:
#   - kubectl already pointed at the target cluster
#   - cert-manager installed and configured with your issuer
#   - Vault (or your secret manager) already up
#   - charts/values-production.yaml filled in with your real values

set -euo pipefail

VALUES_FILE="${VALUES_FILE:-charts/values-production.yaml}"
CHART_VERSION="${CHART_VERSION:-1.0.0}"
CHART_REPO="${CHART_REPO:-oci://ghcr.io/openchoreo/helm-charts}"
ESO_VERSION="${ESO_VERSION:-0.14.4}"

info()  { printf '\033[1;36m▸\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m✔\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }
fatal() { printf '\033[1;31m✘ %s\033[0m\n' "$*" >&2; exit 1; }

require() {
  command -v "$1" >/dev/null 2>&1 || fatal "Missing dependency: $1"
}
require kubectl
require helm

# ---------------------------------------------------------------------
# 0. Preflight
# ---------------------------------------------------------------------
info "Preflight checks"

# cert-manager must be present
if ! kubectl get crd certificates.cert-manager.io >/dev/null 2>&1; then
  fatal "cert-manager not installed. Install it before running this."
fi
ok "cert-manager present"

# Look for common values-production.yaml TODOs — refuse to proceed if
# any are unresolved. Best-effort — grep on the file.
if grep -q "example.com\|example.internal\|TODO" "${VALUES_FILE}"; then
  fatal "${VALUES_FILE} still contains TODO / example.com placeholders. Edit it first."
fi
ok "${VALUES_FILE} looks filled in"

# ---------------------------------------------------------------------
# 1. Fix #1678 — Install ESO FIRST, separately from OpenChoreo
# ---------------------------------------------------------------------
info "Installing External Secrets Operator (fix for openchoreo#1678)"
helm repo add external-secrets https://charts.external-secrets.io 2>/dev/null || true
helm repo update external-secrets
helm upgrade --install external-secrets external-secrets/external-secrets \
  --version "${ESO_VERSION}" \
  --namespace external-secrets \
  --create-namespace \
  --set installCRDs=true \
  --wait --timeout 5m
ok "ESO installed"

# ---------------------------------------------------------------------
# 2. Pre-provision the CA bundle ExternalSecret (fix for openchoreo#1744)
# ---------------------------------------------------------------------
info "Provisioning openchoreo-ca-bundle ExternalSecret (fix for openchoreo#1744)"
kubectl create namespace openchoreo-cp --dry-run=client -o yaml | kubectl apply -f -

cat <<'EOF' | kubectl apply -f -
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: openchoreo-ca-bundle
  namespace: openchoreo-cp
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: platform-vault
    kind: ClusterSecretStore
  target:
    name: openchoreo-ca-bundle
    creationPolicy: Owner
  data:
    - secretKey: ca.crt
      remoteRef:
        key: openchoreo/ca
        property: ca_crt
    - secretKey: ca.key
      remoteRef:
        key: openchoreo/ca
        property: ca_key
EOF
ok "CA bundle ExternalSecret created (Vault sync starting)"

# Wait for ESO to actually populate the secret
info "Waiting for ExternalSecret to sync from Vault (up to 2 min)"
for _ in {1..24}; do
  if kubectl -n openchoreo-cp get secret openchoreo-ca-bundle >/dev/null 2>&1; then
    ok "CA bundle secret populated"
    break
  fi
  sleep 5
done

# ---------------------------------------------------------------------
# 3. Install the four OpenChoreo planes with production values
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
    --timeout 15m
  ok "${name} installed"
}

install_plane "openchoreo-cp"  "${CHART_REPO}/openchoreo-control-plane"       "openchoreo-cp"
install_plane "openchoreo-dp"  "${CHART_REPO}/openchoreo-data-plane"          "openchoreo-dp"
install_plane "openchoreo-ci"  "${CHART_REPO}/openchoreo-ci-plane"            "openchoreo-ci"
install_plane "openchoreo-obs" "${CHART_REPO}/openchoreo-observability-plane" "openchoreo-obs"

# ---------------------------------------------------------------------
# 4. Verify
# ---------------------------------------------------------------------
info "Running verify.sh"
./scripts/verify.sh

ok "OpenChoreo production install complete"
warn "Reminder: this is a STARTER. Add your own PodDisruptionBudgets,"
warn "NetworkPolicies, resource quotas, and monitoring alerts before"
warn "putting real traffic through this."
