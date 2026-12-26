# Application interface

The NGINX web tier exposes the dashboard and two application routes. The database and instrumentation routes remain inside the stack.

| Route | Behavior |
| --- | --- |
| `GET /api/overview?days=14` | Returns aggregate KPIs, daily counts, service totals, sample count and rows sorted newest first. |
| `GET /api/overview?days=7&environment=production&live_only=true` | Excludes synthetic records. Valid windows are 7, 14 or 30 UTC days including today. Environments are `production` and `staging`. |
| `POST /api/deployments` | Local Compose only. Creates an event with a client-generated UUID. The same payload and UUID return the original event. A conflicting reuse returns 409. |
| `GET /livez` | API process health for the kubelet. |
| `GET /readyz` | Checks PostgreSQL connectivity and access to the release table. |
| `GET /metrics` | Internal Prometheus endpoint. Only the two application paths become request metric labels. |

## Try a write locally

Start Compose with `make up`. Submit this event twice to exercise the idempotency check.

```bash
curl -i http://127.0.0.1:8080/api/deployments \
  -H 'Content-Type: application/json' \
  -d '{"event_key":"1373e209-80ca-4e3e-854a-82c9e7b2de34","service":"checkout","revision":"d20a910","environment":"staging","status":"success","duration_s":73}'
curl -fsS 'http://127.0.0.1:8080/api/overview?days=7&live_only=true'
```

Valid outcomes are `success`, `failed` and `rolled_back`. Duration accepts whole seconds from 1 to 86,400. A revision contains 7 to 40 lowercase hexadecimal characters. Service names begin with a lowercase letter, followed by up to 39 lowercase letters, digits or hyphens.

The cloud recorder logs the app rollout duration after the web check passes. It does not track total CI runtime. Failed deployments appear in the workflow logs. The application does not manufacture failure records when its database may be unavailable.
