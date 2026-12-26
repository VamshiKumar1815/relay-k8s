"""Render the HPA evidence CSV as an SVG without external dependencies."""

import csv
from datetime import datetime
from pathlib import Path

folder = Path(__file__).parent
rows = list(csv.DictReader((folder / "hpa.csv").open(encoding="utf-8")))


def instant(row):
    return datetime.fromisoformat(row["utc"].replace("Z", "+00:00"))


start = instant(rows[0])
for row in rows:
    row["s"] = round((instant(row) - start).total_seconds())
    for k in ["cpu_percent", "desired", "ready"]:
        row[k] = int(row[k]) if row[k] else None

duration = rows[-1]["s"]
peak = max(r["ready"] for r in rows if r["ready"] is not None)
base = rows[0]["ready"]
final = rows[-1]["ready"]
load = next(r["s"] for r in rows if r["phase"] == "load")
cool = next(r["s"] for r in rows if r["phase"] == "cooldown")


def x(t):
    return round(78 + 975 * t / duration, 1)


def y(n):
    return round(294 - n * 27, 1)


def step(key):
    parts = []
    for row in rows:
        n = row[key]
        if n is not None:
            parts.append(
                f"H{x(row['s'])} V{y(n)}" if parts else f"M{x(row['s'])} {y(n)}"
            )
    return " ".join(parts)


pieces = [
    """<svg xmlns="http://www.w3.org/2000/svg" width="1100" height="373" viewBox="0 0 1100 373" role="img" aria-label="Ready and desired API replicas sampled during a Kubernetes load test">
<rect width="1100" height="373" fill="#f9faff" rx="14"/>
<style>text{font:15px Arial,sans-serif;fill:#555f77}.heading{font:bold 24px Arial,sans-serif;fill:#151c35}.small{font:14px Arial,sans-serif}.tag{font:bold 14px Arial,sans-serif;letter-spacing:1.2px}</style>
<text x="34" y="43" class="heading">API replicas during the k6 test</text>
<line x1="772" y1="35" x2="807" y2="35" stroke="#6049db" stroke-width="4"/><text x="816" y="40">Ready</text>
<line x1="904" y1="35" x2="939" y2="35" stroke="#088264" stroke-width="3" stroke-dasharray="6 4"/><text x="948" y="40">Desired</text>"""
]
pieces.append(
    f'<text x="35" y="70">K3s on GitHub Actions  ·  {base} baseline  →  {peak} peak  →  {final} after recovery</text>'
)
pieces.append(
    f'<rect x="{x(load)}" y="88" width="{x(cool) - x(load):.1f}" height="206" rx="4" fill="#eeebff"/>'
)
for label, moment in [
    ("LOAD JOB", (load + cool) / 2),
    ("COOLDOWN", (cool + duration) / 2),
]:
    pieces.append(
        f'<text x="{x(moment)}" y="109" text-anchor="middle" class="tag">{label}</text>'
    )
for i in range(7):
    pieces.append(
        f'<text x="53" y="{y(i) + 5}" text-anchor="end">{i}</text><line x1="78" y1="{y(i)}" x2="1053" y2="{y(i)}" stroke="#d4d9e9" stroke-dasharray="3 4"/>'
    )
for n in range(0, duration + 1, 60):
    pieces.append(f'<text x="{x(n)}" y="319" text-anchor="middle">{n // 60}m</text>')
pieces.extend(
    [
        f'<path d="{step("ready")}" stroke="#6049db" fill="none" stroke-width="5" stroke-linejoin="round"/>',
        f'<path d="{step("desired")}" stroke="#058363" fill="none" stroke-width="2.5" stroke-dasharray="7 5"/>',
    ]
)
for r in rows:
    if r["ready"] is not None:
        pieces.append(
            f'<circle cx="{x(r["s"])}" cy="{y(r["ready"])}" r="3.5" fill="#6049db"/>'
        )
pieces.append(
    f'<text x="35" y="352" class="small">Elapsed time from first sample · {len(rows)} observations over {duration} seconds · The shaded interval includes load job startup.</text></svg>'
)
(folder / "hpa.svg").write_text("\n".join(pieces) + "\n", encoding="utf-8")

# Keep the standalone preview usable before a first cluster test. Link the
# public report when rebuilding this recorded run from its CSV.
preview = folder.parent / "index.html"
if preview.exists():
    site = preview.read_text()
    if 'id="evidenceLink"' not in site:
        site = site.replace(
            "</nav>",
            '<a id="evidenceLink" href="https://vamshikumar1815.github.io/relay-k8s/evidence/">Scaling results</a></nav>',
            1,
        ).replace(
            "</style>",
            "@media(max-width:550px){nav{gap:15px}nav a i{display:none}}"
            "@media(max-width:370px){nav{gap:10px}nav a,#design{font-size:11px}}</style>",
            1,
        )
    preview.write_text(site.replace(" ↗", ""))
