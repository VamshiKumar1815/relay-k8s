# Evidence and reproducibility

## Kubernetes load and recovery

[Interactive test results](https://vamshikumar1815.github.io/relay-k8s/evidence/) · [GitHub Actions run](https://github.com/VamshiKumar1815/relay-k8s/actions/runs/51920446486) · [Replica samples](evidence/hpa.csv) · [Raw k6 output](evidence/cluster-k6.txt)

The workflow used its own ephemeral K3s cluster on a GitHub-hosted Ubuntu runner. The test Job sent eight virtual users to the internal NGINX Service for three minutes. The service forwarded requests to FastAPI and PostgreSQL. The ingress, read-only policy and monitoring targets passed separate checks before the Job started.

| Observed signal | Result |
| --- | --- |
| Ready API pods | 2 → 6 → 2 |
| First observed peak | 72 s after the first load-phase sample |
| Return to baseline | 151 s after the first cooldown sample |
| HTTP requests and failures | 25,546 requests, 0 failures |
| Throughput | 141.88 requests/s |
| Client-side p95 | 8.33 ms |

Times are sampled approximately every ten seconds. Job startup and sampling intervals affect the elapsed times. A missing CPU cell means no utilization was reported for that observation. The [rendering script](evidence/timeline.py) draws the timeline from the CSV. Neither this test nor the local baseline measures an EC2 instance.

## Local baseline

The baseline was collected on 26 December 2026 with NGINX 1.26.3, one Uvicorn process, Python 3.12, PostgreSQL 16.2 and k6 1.4.2. NGINX connected to the API on loopback. The database contained labelled fixtures. Native processes shared one machine with the load generator. Connection reuse, available CPU, storage and network latency will affect other runs.

Run the same request pattern against a local stack.

```bash
make up
mkdir -p evidence
VUS=5 DURATION=30s k6 run --summary-export evidence/my-k6.json scripts/load.js
```

The test pauses 50 ms after each response and checks that the API returns 14 daily buckets. The thresholds require under 1% HTTP errors, over 99% successful response checks and p95 below one second. The baseline passed all three. See the [text report](evidence/local-k6.txt) and [JSON](evidence/local-k6.json).

The [Prometheus query sample](evidence/local-prometheus.json) came from a second run with three users over 12 seconds and two-second local scrapes. The API process had already handled smoke checks. The server-side histogram estimates latency in seconds. k6 measures client-side latency in milliseconds.

## Verification boundaries

| Check | Evidence |
| --- | --- |
| API and database | 15 pytest cases passed with real PostgreSQL, including deduplication, time filters and validation failures. |
| Web | Chromium checks at 350, 390, 768 and 1440 pixels covered navigation, filtering, details, CSV download and the no-records state. Manual entry was checked on the live local stack. |
| Metrics | Prometheus scraped the running API. Promtool accepted the scrape configuration and three alert rules, and the unavailable-target test passed. |
| Deployment definitions | Docker Compose configuration, Kustomize rendering, Kubernetes schema checks, shell lint, workflow lint, HCL parsing and Terraform formatting were checked locally. |
| Provider and runtime | GitHub Actions passed Terraform validation, three mocked AWS plans, Docker Compose smoke checks, a K3s deployment, ingress checks and Prometheus target verification. |
| AWS and HPA | The HPA result comes from a disposable K3s cluster in CI. AWS provisioning is a separate, opt-in operation. |

## Evidence to capture on a cluster

Run **Relay delivery** manually on the default branch with **exercise_hpa** selected. The workflow saves the replica timeline, k6 log, HPA conditions and cluster diagnostics in an Actions artifact. Download it before retention expires. Compare the peak ready count with the starting and ending counts. Review deployment logs for failed rollouts and timeouts.

The [dashboard](../k8s/monitoring/dashboard.json) visualizes application throughput, p95 latency, ready and desired replicas, server errors, CPU and process memory. CPU from the application process is a diagnostic signal. HPA consumes pod resource metrics from Metrics Server.

To rebuild the published pages from the checked-in sample data, run `make preview` with the API Python dependencies installed, then run `python3 docs/evidence/timeline.py` to redraw the recorded timeline and restore the link to the report.
