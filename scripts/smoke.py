"""Verify the real NGINX route, application response and database persistence."""

import argparse
import json
import os
import time
import urllib.error
import urllib.request
import uuid

base = os.environ.get("BASE_URL", "http://127.0.0.1:8080")
parser = argparse.ArgumentParser()
parser.add_argument("--read-only", action="store_true")
private = parser.parse_args().read_only


def request(path, expected=200, body=None):
    payload = json.dumps(body).encode() if body else None
    req = urllib.request.Request(
        base + path, payload, {"Content-Type": "application/json"}
    )
    try:
        with urllib.request.urlopen(req, timeout=8) as res:
            assert res.status == expected, (path, res.status)
            return res.read()
    except urllib.error.HTTPError as err:
        if err.code != expected:
            raise
        return None


for attempt in range(15):
    try:
        assert b"Relay" in request("/")
        data = json.loads(request("/api/overview?days=14"))
        assert data["manual_allowed"] != private
        assert len(data["daily"]) == 14
        break
    except (urllib.error.URLError, TimeoutError):
        if attempt == 14:
            raise
        time.sleep(2)

for path in ["/metrics", "/readyz", "/openapi.json"]:
    request(path, 404)
event = {
    "event_key": str(uuid.uuid4()),
    "service": "smoke",
    "revision": uuid.uuid4().hex[:8],
    "environment": "staging",
    "duration_s": 12,
    "status": "success",
}
if private:
    request("/api/deployments", 403, event)
else:
    saved = json.loads(request("/api/deployments", 201, event))
    replay = json.loads(request("/api/deployments", 200, event))
    assert saved["id"] == replay["id"]
    rows = json.loads(request("/api/overview?live_only=true"))["deployments"]
    assert sum(r["id"] == saved["id"] for r in rows) == 1
print("NGINX, API, PostgreSQL and access checks passed.")
