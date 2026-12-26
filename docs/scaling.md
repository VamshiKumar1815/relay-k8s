# Autoscaling and monitoring lab

## Experiment

1. Run `make cluster` from the repository root. This creates a single-server k3d cluster, switches the active kubectl context to `k3d-relay`, imports the local images and installs Relay. The local web address is [127.0.0.1:9080](http://127.0.0.1:9080). Rebuild on the same cluster with `make install`.
2. Run `make watch` in a second terminal. For resource usage, run `kubectl -n relay top pods`.
3. Run `make scale`. The script waits for valid CPU metrics and two ready replicas, then starts an in-cluster k6 Job against `http://web/api/overview?days=14`. It uses eight virtual users for three minutes. Only run the experiment on a lab you control.
4. Inspect `evidence/hpa.csv` and `evidence/k6.txt`. The script requires k6 to pass, ready pods to rise above baseline and both desired and ready replicas to return to baseline. Results depend on actual CPU use and available capacity. The full experiment can take several minutes after traffic ends.
5. Remove the disposable cluster with `make uncluster` once you have saved the evidence. This deletes its local volumes.

For a GitHub-hosted run, use **Actions → Relay delivery → Run workflow** and leave **exercise_hpa** selected. It tests the temporary cluster. On an AWS node, start `make session` and run `sudo bash /opt/relay/scripts/scale.sh` after a successful release. Evidence remains under `/opt/relay/evidence`. That run uses the VPS's resources.

## Read the controller's decision

An approximate desired count for a CPU-based HPA is the current count multiplied by measured average CPU utilization divided by the target, rounded up. If two pods each use 120m against a request of 100m, measured utilization is 120%. At a 60% target the simple calculation requests four pods. This is an example. Readiness, missing samples, tolerance and scaling policies affect actual decisions.

The policy permits two additional pods per 30 seconds, up to six, and waits through a 120-second stabilization window before reducing replicas. The CPU limit is 450m per API pod. Requests drive scheduling and HPA utilization. Limits cap usage. The node cannot guarantee all pods their limits simultaneously.

## Grafana

Run `make grafana` on your local cluster. Open [localhost:3000](http://127.0.0.1:3000) and sign in as `admin`. Retrieve the generated password in a private terminal and keep it out of screenshots and CI logs.

```bash
kubectl --context k3d-relay -n relay get secret credentials -o jsonpath='{.data.grafana}' | openssl base64 -d -A
echo
```

The dashboard is provisioned from JSON on every Grafana restart. Changes made only in the UI are temporary. Prometheus keeps up to 24 hours of data subject to its size limit. Use `kubectl -n relay port-forward svc/prometheus 9090:9090` to inspect local targets and alert states. The configured rules evaluate availability, server errors and prolonged maximum scaling. External notifications need a separate Alertmanager setup.

## When a check fails

| Symptom | First checks |
| --- | --- |
| CPU shows `<unknown>` | Check `kubectl get apiservice v1beta1.metrics.k8s.io` and `kubectl -n kube-system logs deploy/metrics-server`. Wait for initial samples and verify pod CPU requests. |
| Desired pods exceed ready pods | Run `kubectl -n relay get pods` and `kubectl -n relay describe pod POD`. Look for insufficient CPU, missing imported image tags or readiness errors. |
| No scale-out | Check `kubectl -n relay describe hpa api` and k6 throughput. A fast host may handle eight users below the target. Keep the observed result intact. |
| Web responds but API returns 503 | Check `kubectl -n relay logs deploy/api`, the `db` StatefulSet, PVC binding and DNS/network policies. |
| No Grafana data | Check the Prometheus Targets page. The headless `api-metrics` service should expose each ready API pod. Inspect `kubectl -n relay logs deploy/state-metrics` for permission errors. |

[HPA behavior](https://kubernetes.io/docs/concepts/workloads/autoscaling/horizontal-pod-autoscale/) · [K3s packaged components](https://docs.k3s.io/installation/packaged-components)
