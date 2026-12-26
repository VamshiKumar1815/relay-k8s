"""PostgreSQL operations shared by the API and the on-node release recorder."""

from collections import Counter
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from random import Random
from statistics import median
from typing import Literal
from uuid import UUID

from psycopg import Connection
from pydantic import BaseModel, ConfigDict, Field

Environment = Literal["production", "staging"]
Outcome = Literal["success", "failed", "rolled_back"]


class Deployment(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    event_key: UUID
    service: str = Field(pattern=r"^[a-z][a-z0-9-]{0,39}$")
    revision: str = Field(pattern=r"^[a-f0-9]{7,40}$")
    environment: Environment
    status: Outcome
    duration_s: int = Field(strict=True, ge=1, le=86400)


INSERT = """
    INSERT INTO deployments
        (event_key, service, revision, environment, status, duration_s, source, created_at)
    VALUES (%(event_key)s, %(service)s, %(revision)s, %(environment)s, %(status)s,
            %(duration_s)s, %(source)s, COALESCE(%(created_at)s, now()))
    ON CONFLICT (event_key) DO NOTHING
"""


def store(conn: Connection, event: Deployment, source: str):
    params = dict(event.model_dump(), source=source, created_at=None)
    row = conn.execute(INSERT + " RETURNING *", params).fetchone()
    if row:
        return row, True
    previous = conn.execute(
        "SELECT * FROM deployments WHERE event_key = %s", (event.event_key,)
    ).fetchone()
    if any(previous[k] != v for k, v in params.items() if k != "created_at"):
        raise ValueError("That event key belongs to a different deployment.")
    return previous, False


def samples(now: datetime):
    """Synthetic, labelled data for the first launch. Keep timestamps in the past."""
    rand = Random(317)
    midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
    for day in range(29, -1, -1):
        start = midnight - timedelta(days=day)
        seconds = min(86400, max(1, int((now - start).total_seconds())))
        for _ in range(rand.randint(6, 23)):
            yield {
                "event_key": UUID(int=rand.getrandbits(128)),
                "service": rand.choices(
                    ["api-gateway", "storefront", "payments", "auth-service", "worker"],
                    [30, 24, 21, 15, 10],
                )[0],
                "revision": f"{rand.getrandbits(28):07x}",
                "environment": rand.choice(["production", "staging", "production"]),
                "status": rand.choices(
                    ["success", "failed", "rolled_back"], [91, 6, 3]
                )[0],
                "duration_s": rand.randint(28, 286),
                "source": "sample",
                "created_at": start + timedelta(seconds=rand.randrange(seconds)),
            }


def initialize(conn: Connection, seed: bool):
    # A rolling update can start several API replicas at once.
    conn.execute("SELECT pg_advisory_xact_lock(780142)")
    conn.execute(Path(__file__).with_name("schema.sql").read_text())
    if seed and not conn.execute("SELECT 1 FROM deployments LIMIT 1").fetchone():
        with conn.cursor() as cur:
            cur.executemany(INSERT, samples(datetime.now(UTC)))


def summarize(rows: list[dict], first: date, days: int):
    """Compute the chart, KPIs and service split from one consistent result set."""
    daily = {
        first + timedelta(days=i): {"success": 0, "failed": 0, "rolled_back": 0}
        for i in range(days)
    }
    services = Counter()
    counts = Counter()
    durations = []
    for row in rows:
        daily[row["created_at"].astimezone(UTC).date()][row["status"]] += 1
        services[row["service"]] += 1
        counts[row["status"]] += 1
        durations.append(row["duration_s"])
    return {
        "total": len(rows),
        "success_rate": round(counts["success"] * 100 / len(rows), 1) if rows else None,
        "failures": counts["failed"],
        "rollbacks": counts["rolled_back"],
        "median_s": round(median(durations), 1) if rows else None,
        "daily": [dict(day=day, **values) for day, values in daily.items()],
        "services": dict(services.most_common()),
        "sample_count": sum(r["source"] == "sample" for r in rows),
    }


def overview(conn: Connection, days: int, environment: str | None, live_only: bool):
    end = datetime.now(UTC)
    start = end.replace(hour=0, minute=0, second=0, microsecond=0) - timedelta(
        days=days - 1
    )
    # Keep memory bounded even on a long-running install. Never silently truncate KPIs.
    rows = conn.execute(
        """
        SELECT id, service, revision, environment, status, duration_s, source, created_at
        FROM deployments
        WHERE created_at BETWEEN %s AND %s
          AND (%s::text IS NULL OR environment = %s)
          AND (NOT %s OR source <> 'sample')
        ORDER BY created_at DESC, id DESC LIMIT 5001
        """,
        (start, end, environment, environment, live_only),
    ).fetchall()
    if len(rows) > 5000:
        raise OverflowError(
            "More than 5,000 records. Narrow the date or environment filter."
        )
    return dict(**summarize(rows, start.date(), days), deployments=rows, as_of=end)
