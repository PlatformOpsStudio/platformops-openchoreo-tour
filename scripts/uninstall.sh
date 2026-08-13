#!/usr/bin/env bash
# uninstall.sh
#
# Uninstalls OpenChoreo cleanly. If you installed via install-quickstart.sh,
# use `--delete-cluster` to also nuke the k3d cluster.

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-openchoreo-tour}"
DELETE_CLUSTER=false

for arg in "$@"; do
  case "${arg}" in
    --delete-cluster) DELETE_CLUSTER=true ;;
    -h|--help)
      cat <<EOF
Usage: ./scripts/uninstall.sh [--delete-cluster]

  --delete-cluster   Also delete the k3d cluster (quickstart only)

EOF
      exit 0
      ;;
  esac
done

info() { printf '\033[1;36m▸\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m✔\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!\033[0m %s\n' "$*" >&2; }

for release in openchoreo-obs openchoreo-ci openchoreo-dp openchoreo-cp; do
  ns="${release/openchoreo-/openchoreo-}"
  info "Uninstalling ${release} from ${ns}"
  helm uninstall "${release}" -n "${ns}" || warn "Failed to uninstall ${release}"
done

info "Removing OpenChoreo CRDs"
for crd in $(kubectl get crd -o name | grep openchoreo.dev || true); do
  kubectl delete "${crd}" || true
done

info "Removing namespaces"
for ns in openchoreo-cp openchoreo-dp openchoreo-ci openchoreo-obs; do
  kubectl delete ns "${ns}" --ignore-not-found
done
ok "Namespaces removed"

if [[ "${DELETE_CLUSTER}" == "true" ]]; then
  info "Deleting k3d cluster ${CLUSTER_NAME}"
  k3d cluster delete "${CLUSTER_NAME}"
  ok "Cluster deleted"
else
  info "Cluster preserved. Use --delete-cluster to remove it."
fi
