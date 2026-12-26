# Relay · Three-tier deployment tracker

[![Relay delivery](https://github.com/VamshiKumar1815/relay-k8s/actions/workflows/delivery.yml/badge.svg)](https://github.com/VamshiKumar1815/relay-k8s/actions/workflows/delivery.yml)

**[Open interactive demo](https://vamshikumar1815.github.io/relay-k8s/)** · **[Explore scaling results](https://vamshikumar1815.github.io/relay-k8s/evidence/)** · **[Vamshi Kumar](https://github.com/VamshiKumar1815) · DevOps portfolio** &nbsp; | &nbsp; [Architecture](#architecture) · [Test results](#measured-results) · [AWS runbook](docs/aws.md) · [Scaling lab](docs/scaling.md)

Relay answers a release engineer's first question after an incident. **What changed, when, and in which environment?** Select a day or service, filter the history by outcome, then open a release to see its commit, duration and source.

The project follows a release from a Git commit to two Docker images, an ephemeral Kubernetes test, and an optional AWS rollout. The deployment script writes a release event after the new version passes its ingress check. Switch off **Include samples** to isolate recorded releases.

**Verified on K3s** · The API scaled from **2 to 6 ready pods** under load and returned to **2** during recovery. A three-minute k6 run completed **25,546 requests** with **0 HTTP failures** and **8.33 ms p95**. [Inspect the workflow run](https://github.com/VamshiKumar1815/relay-k8s/actions/runs/51920446486).

The dashboard preview uses labelled samples. The [scaling report](https://vamshikumar1815.github.io/relay-k8s/evidence/) uses recorded measurements from GitHub Actions. AWS deployment is optional.

## Architecture

![Relay delivery from GitHub Actions through S3 and Systems Manager to one K3s node, with NGINX, FastAPI, PostgreSQL, autoscaling and monitoring](docs/architecture.svg)

| Layer | Implementation | What to inspect |
| --- | --- | --- |
| Web | NGINX serves the dashboard and proxies the two application paths. | [Proxy](web/nginx.conf) · [Interface](web/public/app.js) |
| Application | Stateless FastAPI pods validate requests and aggregate releases. An event key makes retries idempotent. | [API](api/main.py) · [Data access](api/storage.py) |
| Data | PostgreSQL runs as a StatefulSet with a 5 GiB volume. A network policy limits database traffic to API pods. | [Database](k8s/db.yaml) · [Policies](k8s/policies.yaml) |
| Infrastructure | Terraform provisions a VPC, a single EC2 instance, IAM, S3 and a Systems Manager command in Mumbai by default. | [Terraform](infra) |
| Delivery | GitHub Actions tests PostgreSQL, builds both images, deploys them to k3d and optionally promotes that same bundle to EC2. | [Workflow](.github/workflows/delivery.yml) · [Rollout](scripts/install.sh) |
| Scaling and monitoring | Metrics Server supplies CPU measurements to HPA. Prometheus collects API and Kubernetes metrics for six Grafana panels. | [HPA](k8s/api.yaml) · [Monitoring](k8s/monitoring) |

## Measured results

### Kubernetes load and recovery

![Observed scale-out and recovery on K3s](docs/evidence/hpa.svg)

Eight concurrent k6 users called the NGINX Service for three minutes on a single-server K3s cluster running in GitHub Actions. The API served **141.88 requests/s** on average. The horizontal pod autoscaler requested replicas using CPU utilization. The test checked that extra pods became ready and that the original count returned after load stopped.

[Inspect measurements](https://vamshikumar1815.github.io/relay-k8s/evidence/) · [Replica CSV](docs/evidence/hpa.csv) · [k6 output](docs/evidence/cluster-k6.txt) · [Test conditions](docs/verification.md)

### Local baseline

A 30-second k6 run sent five concurrent virtual users through **NGINX → FastAPI → PostgreSQL** on one development machine. Each request queried a 14-day window containing 203 sample deployments. The test also checked the response structure.

| Requests | Failed HTTP requests | Average throughput | Median latency | p95 latency |
| ---: | ---: | ---: | ---: | ---: |
| 1,956 | 0 | 65.05 req/s | 18.43 ms | 53.82 ms |

[Raw k6 output](docs/evidence/local-k6.txt) · [Machine-readable results](docs/evidence/local-k6.json) · [Separate live Prometheus query results](docs/evidence/local-prometheus.json) · [Method and limits](docs/verification.md)

The local baseline used native processes on loopback. The two tests use different load profiles and environments. Re-run the cluster experiment with `make scale` or **Actions → Relay delivery → Run workflow → exercise_hpa**.

## Run locally

Install Docker with Compose v2, Make, OpenSSL and Python 3.12. Run from the repository root.

```bash
make up
# Open http://127.0.0.1:8080
make smoke
make test
make down
```

`make up` generates a local password in an ignored `.env` file. The browser accesses only the loopback web port. Manual event creation is enabled here. `make smoke` adds a staging event and retries it to verify that the event is stored once. `make test` uses its own temporary PostgreSQL container. `make down` preserves the local data volume.

## Watch Kubernetes scale

With Docker running, install `k3d`, `kubectl` and `jq`. Allow several minutes for the first image pulls.

```bash
make cluster     # creates k3d-relay and tests http://127.0.0.1:9080
make watch       # keep this terminal open
# In another terminal at the repo root
make scale       # writes evidence/hpa.csv, k6.txt and hpa.txt
```

The API requests 100 millicores per pod. HPA targets 60% average utilization, roughly 60 millicores per pod. A two-minute scale-down stabilization window limits rapid changes. The [lab](docs/scaling.md) includes Grafana access, failure diagnosis and cleanup.

## Deliver to AWS

Infrastructure changes are explicit. A push to `main` runs checks. The deployment job also requires `DEPLOY_ENABLED=true` and the Terraform-generated repository variables. The [AWS runbook](docs/aws.md) covers cost controls, GitHub OIDC, setup, verification, rollback and teardown. No long-lived AWS keys or kubeconfig belong in GitHub.

## Design decisions

- **One node keeps the lab small.** HPA adds API pods within existing CPU and memory. A node failure still interrupts the service. PostgreSQL and its local volume share that failure domain.
- **The same images move through the pipeline.** A single-node cluster can import a verified image bundle from a private, expiring S3 path. For multiple nodes, a registry and digest-pinned pulls would simplify distribution.
- **Liveness and readiness serve different purposes.** A database outage removes an API pod from service through readiness. The liveness probe checks the process independently.
- **A public view is read-only.** In Kubernetes, manual POST requests return 403. A verified AWS release uses an internal recorder. Synthetic data is labelled separately.
- **Bounded history keeps the demo predictable.** Windows above 5,000 rows return a filter error. Larger installations should move aggregation and pagination into SQL.

[Operations and scaling](docs/scaling.md) · [API examples](docs/api.md) · [Evidence and reproducibility](docs/verification.md)
