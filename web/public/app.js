"use strict";

const $ = (id) => document.getElementById(id);
const paths = {
  grid: "M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z",
  clock: "M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M12 7v5l3 2",
  sync: "M20 10a8 8 0 0 0-14-4L3 9m0-5v5h5 M4 14a8 8 0 0 0 14 4l3-3m0 5v-5h-5",
  layers: "m12 3 10 5-10 5L2 8z M2 12l10 5 10-5 M2 16l10 5 10-5",
  calendar: "M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2M3 10h18M8 3v4m8-4v4",
  down: "m6 9 6 6 6-6",
  plus: "M5 12h14 M12 5v14",
  export: "M12 3v12m-5-5 5 5 5-5 M4 16v5h16v-5",
  check: "M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M8 12l3 3 5-6",
  failed: "M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M9 9l6 6m0-6-6 6",
  undo: "M4 10h11a5 5 0 0 1 0 10h-4M9 5l-5 5 5 5",
  arrow: "M4 12h16m-6-6 6 6-6 6",
  right: "m9 6 6 6-6 6",
  x: "M6 6l12 12m0-12L6 18",
  search: "M3 10.5a7.5 7.5 0 1 0 15 0 7.5 7.5 0 1 0-15 0 M16 16l5 5",
  box: "m12 2 9 5v10l-9 5-9-5V7z M3 7l9 5 9-5M12 12v10M7 5l9 5",
  card: "M3 5h18v14H3zM3 10h18M6 15h4",
  code: "m7 7-5 5 5 5m10-10 5 5-5 5M14 4l-4 16",
  shield: "m12 2 8 3v6q0 7-8 11-8-4-8-11V5zM8 11l3 3 5-5",
  browser: "M3 4h18v16H3zM3 9h18M6 6.5h.5m3 0h.5",
};
const svg = (icon) =>
  `<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[icon]}"/></svg>`;
document.querySelectorAll("[data-icon]").forEach((el) => (el.innerHTML = svg(el.dataset.icon)));
const labels = { success: "Successful", failed: "Failed", rolled_back: "Rolled back" };
const sourceNames = { sample: "Sample", pipeline: "GitHub Actions", manual: "Manual" };
const statusIcon = { success: "check", failed: "failed", rolled_back: "undo" };
const serviceIcons = {
  "api-gateway": "code",
  storefront: "browser",
  payments: "card",
  "auth-service": "shield",
  worker: "layers",
};
const fullDate = (value) =>
  new Date(value).toLocaleString("en-GB", {
    timeZone: "UTC",
    dateStyle: "medium",
    timeStyle: "medium",
  }) + " UTC";
const capitalize = (s) => s[0].toUpperCase() + s.slice(1);
const escapeHTML = (value) =>
  String(value).replace(
    /[&<>"']/g,
    (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c],
  );
function duration(s) {
  if (s === null) return "—";
  const sec = Math.round(s);
  return sec < 60 ? sec + "s" : `${Math.floor(sec / 60)}m ${sec % 60}s`;
}
let data,
  page = 0,
  generation = 0;
const preview = window.RELAY_PREVIEW;
const historyView = () => location.hash === "#history";
const size = 12;
const total = (d) => d.success + d.failed + d.rolled_back;
function ago(iso) {
  const minutes = Math.max(0, Math.floor((Date.parse(data.as_of) - Date.parse(iso)) / 60000));
  if (!minutes) return "Just now";
  if (minutes < 60) return minutes + "m ago";
  if (minutes < 1440) return Math.floor(minutes / 60) + "h ago";
  return Math.floor(minutes / 1440) + "d ago";
}

function spark(values, color, index) {
  if (!values.length) return "";
  const min = Math.min(...values),
    range = Math.max(1, Math.max(...values) - min);
  const points = values.map((v, i) => [(i * 100) / (values.length - 1), 31 - ((v - min) * 26) / range]);
  const line = "M" + points.map((p) => p.join(",")).join(" L");
  return `<svg aria-hidden="true" class="spark" viewBox="0 0 100 38" preserveAspectRatio="none">
  <defs><linearGradient id="shade${index}" x1="0%" x2="0%" y1="0%" y2="100%"><stop offset="0%" stop-color="${color}" stop-opacity=".22"/><stop offset="100%" stop-color="${color}" stop-opacity="0"/></linearGradient></defs>
  <path d="${line} L100 38 H0 Z" fill="url(#shade${index})"/>
  <path d="${line}" fill="none" stroke="${color}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke"/>
 </svg>`;
}
function renderKPIs() {
  const times = new Map(data.daily.map((d) => [d.day, []]));
  data.deployments.forEach((r) => times.get(r.created_at.slice(0, 10)).push(r.duration_s));
  const medians = [...times.values()].map((list) => {
    list.sort((a, b) => a - b);
    return list.length
      ? (list[Math.floor(list.length / 2)] + list[Math.floor((list.length - 1) / 2)]) / 2
      : 0;
  });
  const cards = [
    ["Deployments", data.total, "layers", "#6353e9", "#efedff", data.daily.map(total)],
    [
      "Success rate",
      data.total ? data.success_rate.toFixed(1) + "%" : "—",
      "check",
      "#099e75",
      "#e6f8f2",
      data.daily.map((d) => (total(d) ? (d.success / total(d)) * 100 : 0)),
    ],
    ["Median duration", duration(data.median_s), "clock", "#3885e6", "#e9f3ff", medians],
    ["Rollbacks", data.rollbacks, "undo", "#e88b23", "#fff3e2", data.daily.map((d) => d.rolled_back)],
  ];
  $("kpis").innerHTML = cards
    .map(
      ([label, value, icon, color, tint, series], i) =>
        `<article class="card stat" style="--accent:${color};--tint:${tint}"><div class="label"><i>${svg(icon)}</i>${label}</div><strong>${value}</strong>${spark(data.total ? series : [], color, i)}</article>`,
    )
    .join("");
}

function renderCharts() {
  const peak = Math.max(1, ...data.daily.map(total));
  const step = Math.ceil(peak / 4),
    max = step * 4;
  const lines = Array.from(
    { length: 5 },
    (_, i) => `<div class="gridline" style="bottom:${i * 25}%"><span>${step * i}</span></div>`,
  );
  const bars = data.daily.map((d, i) => {
    const count = total(d);
    const date = new Date(d.day + "T00:00:00Z").toLocaleDateString("en-US", {
      month: "short",
      day: "numeric",
      timeZone: "UTC",
    });
    const summary = `${date} · ${count} total\n${d.success} successful\n${d.failed} failed\n${d.rolled_back} rolled back`;
    const parts = [d.rolled_back, d.failed, d.success]
      .map((n) => `<em style="flex:${n}"></em>`)
      .join("");
    const show = data.daily.length === 7 || (data.daily.length === 14 ? i % 2 === 0 : i % 4 === 0);
    return `<button class="column" data-day="${d.day}" aria-label="${summary}"><div style="height:${(count * 100) / max}%">${parts}</div>${show ? "<small>" + date + "</small>" : ""}</button>`;
  });
  $("chart").innerHTML = lines.join("") + bars.join("");
  const services = Object.entries(data.services);
  $("serviceCount").textContent = services.length + " service" + (services.length === 1 ? "" : "s");
  $("services").innerHTML =
    services
      .slice(0, 5)
      .map(([name, count]) => {
        const percent = (count / data.total) * 100;
        return `<button data-service="${escapeHTML(name)}" class="service"><span>${escapeHTML(name)}</span><span>${count}<small>${Math.round(percent)}%</small></span><span class="track"><b style="width:${percent}%"></b></span></button>`;
      })
      .join("") || '<p class="empty">No deployments in this window.</p>';
  if (services.length > 5) $("serviceCount").textContent = "Top 5 of " + services.length;
}

function filtered() {
  const search = $("query").value.trim().toLowerCase();
  return data.deployments.filter(
    (r) =>
      (!$("result").value || r.status === $("result").value) &&
      [r.service, r.revision, r.created_at.slice(0, 10)].some((field) => field.includes(search)),
  );
}
function renderTable() {
  const history = historyView();
  const matches = history ? filtered() : data.deployments;
  page = Math.min(page, Math.max(0, Math.ceil(matches.length / size) - 1));
  const start = history ? page * size : 0;
  const rows = matches.slice(start, start + (history ? size : 5));
  $("tableTitle").textContent = history ? `Deployments (${matches.length})` : "Recent deployments";
  $("rows").innerHTML =
    rows
      .map(
        (r) => `<tr data-id="${r.id}">
 <td><button class="svc"><i>${svg(serviceIcons[r.service] || "box")}</i>${escapeHTML(r.service)}</button></td>
 <td><span class="badge ${r.status}">${svg(statusIcon[r.status])}${labels[r.status]}</span></td>
 <td><span class="env ${r.environment}">${capitalize(r.environment)}</span></td>
 <td><code>${r.revision.slice(0, 7)}</code></td>
 <td>${duration(r.duration_s)}</td><td title="${fullDate(r.created_at)}">${ago(r.created_at)}</td><td>${svg("right")}</td></tr>`,
      )
      .join("") ||
    '<tr><td class="empty" colspan="7">No matching deployments. Adjust the filters or include samples.</td></tr>';
  $("pages").hidden = !history || !matches.length;
  $("pages").firstElementChild.textContent = `${start + 1}–${start + rows.length} of ${matches.length}`;
  $("prev").disabled = page === 0;
  $("next").disabled = start + rows.length >= matches.length;
  $("export").disabled = !matches.length;
}
function render() {
  const history = historyView();
  const title = history ? "Deployment history" : "Deployment overview";
  $("title").textContent = title;
  document.title = "Relay · " + title;
  $("overview").hidden = history;
  $("searchTools").hidden = !history;
  $("all").hidden = history;
  for (const id of ["overviewNav", "historyNav"]) {
    if ((id === "historyNav") === history) $(id).setAttribute("aria-current", "page");
    else $(id).removeAttribute("aria-current");
  }
  if (!data) return;
  $("add").hidden = !data.manual_allowed || history;
  $("export").hidden = !history && data.manual_allowed;
  $("updated").textContent = preview
    ? "Sample data · Dec 26"
    : "Updated " +
      new Date(data.as_of).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
  $("source").textContent =
    `${data.sample_count} sample · ${data.total - data.sample_count} recorded · Dates in UTC`;
  if (!history) {
    renderKPIs();
    renderCharts();
  }
  renderTable();
}

async function load() {
  const current = ++generation;
  const params = new URLSearchParams({
    days: $("days").value,
    live_only: String(!$("samples").checked),
  });
  if ($("environment").value) params.set("environment", $("environment").value);
  $("refresh").disabled = true;
  try {
    let next;
    if (preview) {
      const summary = preview.windows[params.toString()];
      const first = summary.daily[0].day;
      const env = $("environment").value;
      const deployments = $("samples").checked
        ? preview.records.filter(
            (r) => r.created_at.slice(0, 10) >= first && (!env || r.environment === env),
          )
        : [];
      next = { ...summary, deployments };
    } else {
      const res = await fetch("/api/overview?" + params, {
        cache: "no-store",
        signal: AbortSignal.timeout(12000),
      });
      if (!res.ok)
        throw new Error(
          res.status === 422 ? (await res.json()).detail : "Could not reach the API. Try refreshing.",
        );
      next = await res.json();
    }
    if (current !== generation) return;
    data = next;
    $("connection").textContent = preview ? "Vamshi Kumar" : "API online";
    $("connection").className = preview ? "" : "online";
    $("notice").hidden = true;
    render();
  } catch (err) {
    if (current !== generation) return;
    $("connection").textContent = "Unavailable";
    $("connection").className = "offline";
    $("notice").textContent = err.message + (data ? " Showing the last successful response." : "");
    $("notice").hidden = false;
  } finally {
    if (current === generation) $("refresh").disabled = false;
  }
}
function showHistory(query = "") {
  $("query").value = query;
  $("result").value = "";
  page = 0;
  location.hash = "history";
}
function details(title, fields) {
  $("detailTitle").textContent = title;
  $("detailBody").innerHTML =
    "<dl>" +
    Object.entries(fields)
      .map(([key, value]) => `<dt>${key}</dt><dd>${escapeHTML(value)}</dd>`)
      .join("") +
    "</dl>";
  $("details").showModal();
}
$("rows").onclick = (e) => {
  const row = e.target.closest("tr[data-id]");
  if (!row) return;
  const d = data.deployments.find((r) => r.id === Number(row.dataset.id));
  details(d.service, {
    Status: labels[d.status],
    Environment: capitalize(d.environment),
    Revision: d.revision,
    Duration: duration(d.duration_s),
    Deployed: fullDate(d.created_at),
    Source: sourceNames[d.source],
  });
};
$("about").onclick = () => {
  $("detailTitle").textContent = "About Relay";
  $("detailBody").innerHTML =
    "<p>Vamshi Kumar · DevOps portfolio</p><p>Relay tracks release outcomes across services. Its web interface runs on NGINX, with a FastAPI service and PostgreSQL database.</p><p>Sample events are synthetic. Turn off “Include samples” to see only recorded deployments. Select a bar to explore a day or a row to see its source.</p>";
  $("details").showModal();
};
$("services").onclick = (e) => {
  const b = e.target.closest("button");
  if (b) showHistory(b.dataset.service);
};
$("chart").onclick = (e) => {
  const b = e.target.closest("button");
  if (b) showHistory(b.dataset.day);
};
$("all").onclick = () => showHistory();
$("historyNav").onclick = () => {
  showHistory();
  if (data) render();
};
$("prev").onclick = () => {
  page--;
  renderTable();
};
$("next").onclick = () => {
  page++;
  renderTable();
};
for (const id of ["query", "result"])
  $(id).oninput = () => {
    page = 0;
    if (data) renderTable();
  };
for (const id of ["days", "environment", "samples"])
  $(id).onchange = () => {
    page = 0;
    load();
  };
$("refresh").onclick = load;
window.onhashchange = () => {
  page = 0;
  render();
  window.scrollTo(0, 0);
};
document
  .querySelectorAll(".close")
  .forEach((btn) => (btn.onclick = () => btn.closest("dialog").close()));
let pendingKey;
$("add").onclick = () => {
  $("entry").reset();
  $("entry").elements.environment.value = $("environment").value || "production";
  pendingKey = crypto.randomUUID();
  $("problem").textContent = "";
  $("newEvent").showModal();
};
$("entry").onsubmit = async (e) => {
  e.preventDefault();
  const event = Object.fromEntries(new FormData(e.target));
  event.event_key = pendingKey;
  event.duration_s = Number(event.duration_s);
  const submit = e.target.querySelector("button");
  submit.disabled = true;
  try {
    const res = await fetch("/api/deployments", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(event),
      signal: AbortSignal.timeout(12000),
    });
    if (!res.ok)
      throw new Error(
        res.status === 409
          ? "Record already exists. Reopen the form for a new event."
          : "Could not save. Check the fields and retry.",
      );
    $("newEvent").close();
    if ($("environment").value) $("environment").value = event.environment;
    await load();
  } catch (err) {
    $("problem").textContent = err.message;
  } finally {
    submit.disabled = false;
  }
};
$("export").onclick = () => {
  const fields = [
    "id",
    "service",
    "revision",
    "environment",
    "status",
    "duration_s",
    "created_at",
    "source",
  ];
  const values = historyView() ? filtered() : data.deployments;
  const csv = [fields.join(","), ...values.map((r) => fields.map((k) => r[k]).join(","))].join("\r\n");
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
  a.download = "relay-deployments.csv";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
};
if (preview) $("refresh").hidden = true;
else
  setInterval(() => {
    if (!document.hidden && !$("refresh").disabled) load();
  }, 60000);
render();
load();
