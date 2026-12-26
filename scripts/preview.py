"""Build one offline HTML file with synthetic data only. No API or database access."""

import base64
import json
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from urllib.parse import urlencode

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "api"))
from storage import samples, summarize

public = root / "web/public"
as_of = datetime(2026, 12, 26, 7, 55, tzinfo=UTC)
records = []
for index, row in enumerate(samples(as_of), 1):
    row.pop("event_key")
    row["id"] = index
    records.append(row)
records.sort(key=lambda r: (r["created_at"], r["id"]), reverse=True)
windows = {}
for days in (7, 14, 30):
    first = as_of.date() - timedelta(days=days - 1)
    for env in ("", "production", "staging"):
        for live in ("true", "false"):
            params = {"days": days, "live_only": live}
            if env:
                params["environment"] = env
            subset = [
                r
                for r in records
                if live == "false"
                and r["created_at"].date() >= first
                and (not env or r["environment"] == env)
            ]
            windows[urlencode(params)] = dict(
                **summarize(subset, first, days),
                as_of=as_of,
                manual_allowed=False,
            )

payload = json.dumps(
    {"records": records, "windows": windows},
    separators=(",", ":"),
    default=lambda dt: dt.isoformat(),
)


def inline(path, media):
    return "data:" + media + ";base64," + base64.b64encode(path.read_bytes()).decode()


page = (public / "index.html").read_text()
style = (
    (public / "style.css")
    .read_text()
    .replace(
        "url(inter.woff2)", "url(" + inline(public / "inter.woff2", "font/woff2") + ")"
    )
)
page = page.replace(
    '<link rel="stylesheet" href="style.css" />', f"<style>{style}</style>"
)
page = page.replace("logo.svg", inline(public / "logo.svg", "image/svg+xml"))
page = page.replace('<script defer src="app.js"></script>', "")
page = page.replace(
    "</nav>", '<button class="bare" id="design">Architecture</button></nav>'
)
diagram = inline(root / "docs/architecture.svg", "image/svg+xml")
extra = f"""
<dialog id="blueprint">
  <div class="cardhead"><h2>How Relay runs</h2>
    <button class="bare close" aria-label="Close">Close</button></div>
  <div class="blueprint-content">
    <img src="{diagram}" alt="Traefik routes browser traffic to NGINX, FastAPI and PostgreSQL on K3s. Metrics Server feeds the HPA. Prometheus feeds Grafana." />
    <p>This interactive preview uses a fixed set of sample releases. The full application reads PostgreSQL through FastAPI and records successful deployments from GitHub Actions.</p>
    <p><strong>Local load test</strong> &nbsp; 1,956 requests in 30 seconds, zero HTTP failures and 53.8 ms p95 latency. This measurement used native processes on one machine. Cluster scaling has a separate test.</p>
    <p><a href="https://github.com/VamshiKumar1815" target="_blank" rel="noopener noreferrer">Vamshi Kumar on GitHub ↗</a> &nbsp; · &nbsp; <a href="https://github.com/VamshiKumar1815/relay-k8s" target="_blank" rel="noopener noreferrer">Source code ↗</a></p>
  </div>
</dialog>
"""
js = (public / "app.js").read_text()
page = page.replace(
    "</body>",
    extra
    + "<script>window.RELAY_PREVIEW="
    + payload
    + ";\n"
    + js
    + "\n$('design').onclick=()=>$('blueprint').showModal();</script></body>",
)
page = page.replace(
    "</html>", "<!--\n" + (public / "Inter-LICENSE.txt").read_text() + "\n-->\n</html>"
)
if any(ref in page for ref in ('src="app.js"', 'href="style.css"', "url(inter.woff2)")):
    raise RuntimeError("Unexpected template format. Preview is not self-contained.")
(root / "docs/index.html").write_text(
    "\n".join(line.rstrip() for line in page.splitlines()) + "\n"
)
