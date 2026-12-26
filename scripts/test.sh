#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
password=$(openssl rand -hex 16)
db=$(docker run -d --rm -e POSTGRES_PASSWORD="$password" -e POSTGRES_DB=relay_test \
  -p 127.0.0.1::5432 postgres:16-alpine)
trap 'docker stop "$db" >/dev/null' EXIT
for _ in {1..45}; do
  if docker exec "$db" pg_isready -h 127.0.0.1 -U postgres -d relay_test; then break; fi
  sleep 1
done
if [[ ! -x .venv/bin/python ]]; then python3 -m venv .venv; fi
.venv/bin/python -m pip install --quiet -r api/requirements-dev.txt
PGPORT=$(docker port "$db" 5432/tcp | cut -d: -f2)
export PGPORT PGDATABASE=relay_test PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD="$password"
cd api
../.venv/bin/python -m pytest -q
