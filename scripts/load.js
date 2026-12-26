import http from "k6/http";
import { check, sleep } from "k6";

const base = __ENV.BASE_URL || "http://127.0.0.1:8080";
const users = Number(__ENV.VUS || 8);
if (!Number.isInteger(users) || users < 1 || users > 30) throw new Error("Choose 1 to 30 VUs");

export const options = {
  scenarios: {
    dashboard: {
      executor: "constant-vus",
      vus: users,
      duration: __ENV.DURATION || "3m",
      gracefulStop: "10s",
    },
  },
  thresholds: {
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<1000"],
    checks: ["rate>0.99"],
  },
};

export default function () {
  const res = http.get(base + "/api/overview?days=14", {timeout: "5s"});
  check(res, {
    "valid 14-day response": (r) => r.status === 200 && r.json("daily").length === 14,
  });
  sleep(0.05);
}
