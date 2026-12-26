"""Relay API. One worker per pod keeps Prometheus counters process-local."""

import os
from contextlib import asynccontextmanager
from time import perf_counter

import psycopg
from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import JSONResponse
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool, PoolTimeout

from storage import Deployment, Environment, initialize, overview, store

REQUESTS = Counter("relay_requests", "Business requests", ["method", "route", "status"])
LATENCY = Histogram(
    "relay_request_duration_seconds", "Request time including database calls", ["route"]
)


@asynccontextmanager
async def lifespan(app: FastAPI):
    with ConnectionPool(
        min_size=1,
        max_size=5,
        timeout=3,
        open=False,
        kwargs={
            "row_factory": dict_row,
            "connect_timeout": 3,
            "options": "-c statement_timeout=5000 -c timezone=UTC",
        },
    ) as pool:
        pool.wait(timeout=40)
        with pool.connection() as conn:
            initialize(conn, os.getenv("SEED_DEMO", "false") == "true")
        app.state.pool = pool
        app.state.manual = os.getenv("ALLOW_MANUAL", "false") == "true"
        yield


app = FastAPI(title="Relay", lifespan=lifespan, docs_url=None, redoc_url=None)


@app.middleware("http")
async def measure(request: Request, call_next):
    path = request.url.path
    if path not in ("/api/overview", "/api/deployments"):
        return await call_next(request)
    start = perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        REQUESTS.labels(
            request.method if request.method in ("GET", "POST") else "other",
            path,
            str(status),
        ).inc()
        LATENCY.labels(path).observe(perf_counter() - start)


@app.exception_handler(PoolTimeout)
@app.exception_handler(psycopg.Error)
async def db_error(request, exc):
    return JSONResponse(status_code=503, content={"detail": "Database unavailable"})


@app.get("/livez")
def liveness():
    return {"status": "ok"}


@app.get("/readyz")
def readiness(request: Request):
    with request.app.state.pool.connection() as conn:
        conn.execute("SELECT 1 FROM deployments LIMIT 1")
    return {"status": "ready"}


@app.get("/metrics")
def metrics():
    return Response(
        content=generate_latest(), headers={"Content-Type": CONTENT_TYPE_LATEST}
    )


@app.get("/api/overview")
def dashboard(
    request: Request,
    days: int = 14,
    environment: Environment | None = None,
    live_only: bool = False,
):
    if days not in (7, 14, 30):
        raise HTTPException(422, "Choose 7, 14 or 30 days.")
    with request.app.state.pool.connection() as conn:
        try:
            data = overview(conn, days, environment, live_only)
        except OverflowError as exc:
            raise HTTPException(422, str(exc)) from exc
    return dict(**data, manual_allowed=request.app.state.manual)


@app.post("/api/deployments", status_code=201)
def log_deployment(event: Deployment, request: Request, response: Response):
    if not request.app.state.manual:
        raise HTTPException(403, "Manual entry is disabled on this instance.")
    with request.app.state.pool.connection() as conn:
        try:
            row, created = store(conn, event, "manual")
        except ValueError as exc:
            raise HTTPException(409, str(exc)) from exc
    if not created:
        response.status_code = 200
    return row
