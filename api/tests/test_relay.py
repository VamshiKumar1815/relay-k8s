"""Integration suite. Use a separate empty PostgreSQL database ending in _test."""

import os
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import psycopg
import pytest
from fastapi.testclient import TestClient
from psycopg.rows import dict_row

from main import app
from storage import initialize, samples


@pytest.fixture
def db():
    assert os.environ.get("PGDATABASE", "").endswith("_test"), (
        "Point PGDATABASE at a test database"
    )
    with psycopg.connect(row_factory=dict_row, autocommit=True) as conn:
        assert conn.info.dbname.endswith("_test")
        with conn.transaction():
            initialize(conn, False)
        conn.execute("TRUNCATE deployments")
        yield conn


@pytest.fixture
def client(db, monkeypatch):
    monkeypatch.setenv("ALLOW_MANUAL", "true")
    monkeypatch.setenv("SEED_DEMO", "false")
    with TestClient(app) as api:
        yield api


def event(**fields):
    return {
        "event_key": str(uuid4()),
        "service": "checkout",
        "environment": "production",
        "status": "success",
        "duration_s": 80,
        "revision": "a173eef",
        **fields,
    }


def test_probes_and_empty_window(client):
    assert client.get("/livez").json()["status"] == "ok"
    assert client.get("/readyz").status_code == 200
    data = client.get("/api/overview").json()
    assert len(data["daily"]) == 14
    assert data["total"] == 0 and data["success_rate"] is None
    assert data["median_s"] is None


def test_idempotent_create_and_conflicting_reuse(client):
    original = event()
    result = client.post("/api/deployments", json=original)
    assert result.status_code == 201
    retry = client.post("/api/deployments", json=original)
    assert retry.status_code == 200 and result.json()["id"] == retry.json()["id"]
    conflict = client.post("/api/deployments", json={**original, "duration_s": 500})
    assert conflict.status_code == 409
    assert client.get("/api/overview").json()["total"] == 1


@pytest.mark.parametrize(
    "bad",
    [
        {"service": "<script>"},
        {"duration_s": 0},
        {"duration_s": True},
        {"revision": "xyz"},
        {"environment": "dev"},
        {"status": "pending"},
        {"source": "pipeline"},
        {"duration_s": 90000},
        {"event_key": "invalid"},
    ],
)
def test_invalid_input(client, bad):
    assert client.post("/api/deployments", json=event(**bad)).status_code == 422


def test_filters_and_aggregation(client, db):
    records = [
        event(),
        event(status="failed", duration_s=90),
        event(environment="staging", status="rolled_back", duration_s=180),
        event(service="website", duration_s=70),
    ]
    for record in records:
        assert client.post("/api/deployments", json=record).status_code == 201
    db.execute(
        "UPDATE deployments SET created_at = NOW() - INTERVAL '10 days' WHERE service = 'website'"
    )
    data = client.get("/api/overview?days=7&environment=production").json()
    assert data["median_s"] == 85 and data["success_rate"] == 50
    assert data["services"] == {"checkout": 2}
    assert data["failures"] == 1 and data["rollbacks"] == 0
    assert len(data["daily"]) == 7
    all_data = client.get("/api/overview?days=14").json()
    assert all_data["total"] == 4 and all_data["rollbacks"] == 1
    assert sum(r["success"] for r in all_data["daily"]) == 2
    assert client.get("/api/overview?days=0").status_code == 422
    assert client.get("/api/overview?environment=fake").status_code == 422


def test_default_read_only_and_seed_once(db, monkeypatch):
    monkeypatch.delenv("ALLOW_MANUAL", raising=False)
    monkeypatch.setenv("SEED_DEMO", "true")
    counts = []
    for _ in range(2):
        with TestClient(app) as api:
            assert api.post("/api/deployments", json=event()).status_code == 403
            data = api.get("/api/overview?days=30").json()
            assert data["manual_allowed"] is False
            assert data["sample_count"] == data["total"] > 200
            assert api.get("/api/overview?live_only=true").json()["total"] == 0
            counts.append(data["total"])
    assert counts[0] == counts[1]


def test_metrics_low_cardinality(client):
    client.get("/api/overview")
    client.get("/not-a-label")
    metrics = client.get("/metrics").text
    assert (
        'relay_requests_total{method="GET",route="/api/overview",status="200"}'
        in metrics
    )
    assert "relay_request_duration_seconds_bucket" in metrics
    assert "not-a-label" not in metrics


def test_sample_bounds():
    now = datetime(2026, 1, 1, tzinfo=UTC)
    rows = list(samples(now))
    assert all(now - timedelta(days=30) < r["created_at"] <= now for r in rows)
    assert len({r["event_key"] for r in rows}) == len(rows)
