"""Record an actual release. Run inside the API deployment via kubectl exec."""

import argparse
from uuid import NAMESPACE_URL, uuid5

import psycopg
from psycopg.rows import dict_row

from storage import Deployment, store


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("revision")
    parser.add_argument("duration", type=int)
    parser.add_argument("run_id")
    args = parser.parse_args()
    event = Deployment(
        event_key=uuid5(NAMESPACE_URL, f"relay/release/{args.run_id}"),
        service="relay",
        revision=args.revision,
        environment="production",
        status="success",
        duration_s=max(1, args.duration),
    )
    with psycopg.connect(row_factory=dict_row, connect_timeout=4) as conn:
        row, created = store(conn, event, "pipeline")
        print("Recorded release" if created else "Already recorded", row["id"])


if __name__ == "__main__":
    main()
