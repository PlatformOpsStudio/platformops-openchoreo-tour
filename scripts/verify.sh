#!/usr/bin/env bash
# verify.sh
#
# Checks that all four OpenChoreo planes are healthy and their
# CRDs are registered. Same commands used at 4:00 in the video.

set -euo pipefail

ok()    { printf '\033[1;32m✔\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }
fatal() { printf '\033[1;31m✘ %s\033[0m\n' "$*" >&2; }

fails=0
check() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    ok "${desc}"
  else
    fatal "${desc}"
    fails=$((fails + 1))
  fi
}

# ---------- namespaces ----------
check "Namespace openchoreo-cp exists"  kubectl get ns openchoreo-cp
check "Namespace openchoreo-dp exists"  kubectl get ns openchoreo-dp
check "Namespace openchoreo-ci exists"  kubectl get ns openchoreo-ci
check "Namespace openchoreo-obs exists" kubectl get ns openchoreo-obs

# ---------- control plane namespace label ----------
check "Control plane namespace label present" \
  bash -c "kubectl get namespaces -l openchoreo.dev/controlplane-namespace=true | grep -q openchoreo-cp"

# ---------- CRDs ----------
check "CRD dataplanes.openchoreo.dev registered"     kubectl get crd dataplanes.openchoreo.dev
check "CRD environments.openchoreo.dev registered"   kubectl get crd environments.openchoreo.dev
check "CRD projects.openchoreo.dev registered"       kubectl get crd projects.openchoreo.dev
check "CRD componenttypes.openchoreo.dev registered" kubectl get crd componenttypes.openchoreo.dev
check "CRD components.openchoreo.dev registered"     kubectl get crd components.openchoreo.dev
check "CRD cells.openchoreo.dev registered"          kubectl get crd cells.openchoreo.dev

# ---------- default resources ----------
check "Default DataPlane exists"           bash -c "kubectl get dataplanes 2>/dev/null | grep -qv '^$'"
check "Environments exist"                 bash -c "kubectl get environments 2>/dev/null | grep -qE 'development|staging|production'"
check "ComponentTypes registered"          bash -c "kubectl get componenttypes 2>/dev/null | grep -qE 'Service|WebApplication'"

# ---------- pod readiness ----------
readiness() {
  local ns="$1"
  local not_ready
  not_ready=$(kubectl -n "${ns}" get pods --no-headers 2>/dev/null | \
    awk '$3 != "Running" && $3 != "Completed" && $3 != "Succeeded" { print $1 }' || true)
  if [[ -z "${not_ready}" ]]; then
    ok "All pods Ready in ${ns}"
  else
    fatal "Pods not Ready in ${ns}: ${not_ready}"
    fails=$((fails + 1))
  fi
}
readiness openchoreo-cp
readiness openchoreo-dp
readiness openchoreo-ci
readiness openchoreo-obs

# ---------- known-failure canary: cluster-agent-copy-ca hook ----------
if kubectl -n openchoreo-cp get jobs 2>/dev/null | grep -qE 'cluster-agent-copy-ca.*Failed'; then
  warn "cluster-agent-copy-ca hook FAILED — this is openchoreo#1744"
  warn "See docs/failure-modes.md for the workaround."
  fails=$((fails + 1))
fi

echo
if (( fails > 0 )); then
  fatal "${fails} check(s) failed"
  exit 1
else
  ok "All checks passed"
fi
