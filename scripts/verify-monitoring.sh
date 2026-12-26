#!/usr/bin/env bash
set -euo pipefail
mkdir -p evidence
kubectl -n relay port-forward svc/prometheus 19090:9090 >evidence/forward.log 2>&1 &
forward_pid=$!
trap 'kill "$forward_pid" 2>/dev/null || true' EXIT
kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=150s
for _ in {1..35}; do
  cpu=$(kubectl -n relay get hpa api -o jsonpath='{.status.currentMetrics[*].resource.current.averageUtilization}')
  if curl -sf 'http://127.0.0.1:19090/api/v1/targets' >evidence/targets.json &&
    jq -e '[.data.activeTargets[]|select(.health=="up")|.labels.job] | (index("relay-api")!=null and index("state-metrics")!=null)' evidence/targets.json >/dev/null &&
    [[ -n "$cpu" ]]; then
    kubectl -n relay top pods | tee evidence/cpu.txt
    exit 0
  fi
  sleep 5
done
echo "Missing Prometheus targets or HPA CPU metrics." >&2
exit 1
