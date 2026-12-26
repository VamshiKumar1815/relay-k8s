#!/usr/bin/env bash
# This is intentionally restricted to the in-cluster web Service.
set -euo pipefail
cd "$(dirname "$0")/.."
k() { kubectl -n relay "$@"; }
out=${EVIDENCE_DIR:-evidence}
mkdir -p "$out"
echo "Testing in $(kubectl config current-context), namespace relay"
echo 'utc,phase,cpu_percent,current,desired,ready' > "$out/hpa.csv"
sample() {
  local stats
  stats=$(k get hpa api -o jsonpath='{.status.currentMetrics[*].resource.current.averageUtilization},{.status.currentReplicas},{.status.desiredReplicas}')
  IFS=, read -r cpu current desired <<< "$stats"
  ready=$(k get deployment api -o jsonpath='{.status.readyReplicas}')
  ready=${ready:-0}
  echo "$(date -u +%FT%TZ),$1,$cpu,$current,$desired,$ready" | tee -a "$out/hpa.csv"
}
kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=180s
minimum=$(k get hpa api -o jsonpath='{.spec.minReplicas}')
for _ in {1..36}; do
  sample baseline
  if [[ "$ready" == "$minimum" && "$desired" == "$minimum" && -n "$cpu" ]]; then break; fi
  sleep 10
done
if [[ "$ready" != "$minimum" || "$desired" != "$minimum" || -z "$cpu" ]]; then
  echo "No idle baseline with CPU metrics. Inspect kubectl -n relay describe hpa api." >&2
  exit 1
fi
k create configmap relay-traffic --from-file=scripts/load.js --dry-run=client -o yaml | k apply -f -
k create -f scripts/traffic.yaml
# shellcheck disable=SC2329
collect() {
  k logs job/relay-traffic > "$out/k6.txt" 2>&1 || true
  k describe hpa api > "$out/hpa.txt" 2>&1 || true
  k delete job relay-traffic --ignore-not-found --wait=false >/dev/null || true
  k delete configmap relay-traffic --ignore-not-found >/dev/null || true
}
trap collect EXIT
peak=$minimum
complete=""
for _ in {1..36}; do
  sample load
  if (( ready > peak )); then peak=$ready; fi
  complete=$(k get job relay-traffic -o jsonpath='{.status.succeeded}')
  failed=$(k get job relay-traffic -o jsonpath='{.status.failed}')
  if [[ "$complete" == 1 || "$failed" == 1 ]]; then break; fi
  sleep 10
done
k logs job/relay-traffic
[[ "$complete" == 1 ]] || { echo "Load test failed or timed out."; exit 1; }
(( peak > minimum )) || { echo "No scale-out observed. Check traffic and metrics."; exit 1; }
for _ in {1..42}; do
  sample cooldown
  if [[ "$ready" == "$minimum" && "$desired" == "$minimum" && -n "$cpu" ]]; then
    echo "Verified $minimum → $peak → $ready ready API pods."
    exit 0
  fi
  sleep 10
done
echo "Scale-in was not observed before timeout." >&2
exit 1
