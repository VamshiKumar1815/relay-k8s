#!/usr/bin/env bash
# Caller imports the two release images on the single node before running this script.
set -euo pipefail
cd "$(dirname "$0")/.."
release=${1:-local}
[[ "$release" == local || "$release" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || exit 2
started=$SECONDS
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
k() { kubectl -n relay "$@"; }
echo "Deploying $release to $(kubectl config current-context)"
kubectl apply -f k8s/namespace.yaml
if [[ -z "$(k get secret credentials --ignore-not-found -o name)" ]]; then
  if [[ -n "$(k get pvc data-db-0 --ignore-not-found -o name)" ]]; then
    echo "Refusing to generate new database passwords for an existing volume." >&2
    exit 1
  fi
  umask 077
  for key in db-user db-admin grafana; do
    openssl rand -hex 32 | tr -d '\n' > "$scratch/$key"
  done
  k create secret generic credentials --from-file="$scratch"
fi
kubectl kustomize k8s | sed "s/relay-api:local/relay-api:$release/g;s/relay-web:local/relay-web:$release/g" > "$scratch/release.yaml"
# Remember the previous pair. kubectl rollout undo on an unchanged tier can select an older revision.
api_old=$(k get deployment api --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].image}')
web_old=$(k get deployment web --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].image}')
rollback() {
  local rc=$?
  trap - ERR
  set +e
  echo "Release failed. Collecting diagnostics."
  k get pods,deploy,hpa,pvc -o wide
  k get events --sort-by=.lastTimestamp | tail -20
  if [[ -n "$api_old" && -n "$web_old" ]]; then
    echo "Restoring the previous pair of application images."
    k set image deployment/api api="$api_old"
    k set image deployment/web web="$web_old"
    k rollout status deployment/api --timeout=180s
    k rollout status deployment/web --timeout=180s
  fi
  exit "$rc"
}
trap rollback ERR
k apply -f "$scratch/release.yaml"
k rollout status statefulset/db --timeout=240s
for d in api web state-metrics prometheus grafana; do
  k rollout status "deployment/$d" --timeout=240s
done
# Use the real ingress from the VPS. CI and local k3d map it onto a loopback port.
if [[ -z "${BASE_URL:-}" ]]; then
  ip=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
  BASE_URL="http://$ip"
fi
curl --retry 12 --retry-delay 5 --retry-all-errors -fsS "$BASE_URL/api/overview?days=7" > "$scratch/check.json"
grep -q '"manual_allowed":false' "$scratch/check.json"
curl --retry 3 -fsS "$BASE_URL/" | grep -q "Relay"
k get deploy,hpa
trap - ERR
if [[ "${RECORD_RELEASE:-false}" == true && "$release" != local ]]; then
  k exec deployment/api -- python record.py "${release%%-*}" "$((SECONDS-started+1))" "$release"
fi
