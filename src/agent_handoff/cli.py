"""Thin client for the PostgreSQL handoff API. Never log inputs or DSNs."""
import argparse
import json
import os
import re
import sys
from uuid import uuid4

OWNED = {"claim", "takeover", "checkpoint", "heartbeat", "finish", "block", "release"}
KNOWN_ERRORS = {
    "task_not_found", "task_definition_conflict", "lease_required", "task_not_ready",
    "takeover_not_eligible", "lease_no_longer_current", "task_not_running",
    "next_step_required", "unblock_not_eligible", "merge_evidence_required",
}


def epoch_value(raw):
    if re.fullmatch(r"[0-9]{1,18}", raw) is None or int(raw) == 0:
        raise argparse.ArgumentTypeError("epoch must be a positive integer")
    return int(raw)


def parser():
    root = argparse.ArgumentParser(prog="agent-handoff", description=__doc__)
    sub = root.add_subparsers(dest="op", required=True)
    cfg = sub.add_parser("configure", help="Enter or clear credentials locally; never pass them as CLI arguments.")
    mode = cfg.add_mutually_exclusive_group()
    mode.add_argument("--gui", action="store_true")
    mode.add_argument("--clear", action="store_true")
    sub.add_parser("doctor", help="Verify connection and installed schema without printing credentials.")
    sub.add_parser("keygen", help="Generate a UUID claim key; keep it local to the owner session.")
    listing = sub.add_parser("list")
    listing.add_argument("project")
    for op in ("create", "get", "claim", "heartbeat", "checkpoint", "release", "block",
               "finish", "takeover", "unblock"):
        c = sub.add_parser(op)
        c.add_argument("project")
        c.add_argument("task")
        if op not in ("create", "get", "claim"):
            c.add_argument("--epoch", required=True, type=epoch_value)
        if op == "create":
            for flag in ("repo", "target", "base-sha", "design-ref", "goal", "done-when"):
                c.add_argument("--" + flag, required=True)
        if op in ("claim", "takeover"):
            c.add_argument("--holder", required=True)
            c.add_argument("--platform", required=True, help="e.g. codex-macos, claude-linux")
        if op == "takeover":
            c.add_argument("--notice-ref", required=True)
        if op in ("checkpoint", "release", "block", "unblock"):
            c.add_argument("--next-step", required=True)
        if op == "checkpoint":
            c.add_argument("--checkpoint-sha", help="Only for a remotely retrievable commit")
            c.add_argument("--evidence")
        if op == "finish":
            c.add_argument("--merge-sha", required=True)
            c.add_argument("--evidence", required=True)
    return root


def db_call(dsn, op, payload, *, read_only=False):
    import psycopg
    from psycopg.types.json import Jsonb

    from psycopg.conninfo import conninfo_to_dict
    opts = conninfo_to_dict(dsn)
    if opts.get("host") and opts["host"].endswith(".neon.tech") and opts.get("sslmode") != "verify-full":
        raise ValueError("Neon connections require sslmode=verify-full")
    stmt = "SELECT handoff.read_task(%s, %s)" if read_only else "SELECT handoff.command(%s, %s)"
    # psycopg supports both standard PostgreSQL and Neon connection strings.
    with psycopg.connect(dsn, connect_timeout=8, options="-c statement_timeout=10000") as conn:
        row = conn.execute(stmt, (op, Jsonb(payload))).fetchone()
        return row[0]


def main(argv=None):
    payload = {k: v for k, v in vars(parser().parse_args(argv)).items() if v is not None}
    op = payload.pop("op")
    if op == "keygen":
        print(uuid4())
        return 0
    from .settings import load_dsn, configure
    if op == "configure":
        try:
            return configure(gui=payload["gui"], clear=payload["clear"])
        except Exception:
            return error("configuration_failed")
    dsn = load_dsn()
    if not dsn:
        return error("database_not_configured")
    if op in OWNED:
        if not os.getenv("HANDOFF_LEASE"):
            return error("lease_required")
        payload["lease"] = os.environ["HANDOFF_LEASE"]
    try:
        result = db_call(dsn, "list", {"project": "agent-handoff-doctor"}, read_only=True) if op == "doctor" else db_call(dsn, op, payload, read_only=op in {"get","list"})
        if op == "doctor":
            result = {"connection": "ok", "schema": "ok"}
    except ImportError:
        return error("driver_not_installed")
    except Exception as exc:
        diag = getattr(exc, "diag", None)
        code = getattr(diag, "message_primary", "")
        state = getattr(exc, "sqlstate", "")
        if state == "P0001" and code in KNOWN_ERRORS:
            return error(code)
        if state in {"23502", "23514", "22P02"}:
            return error("invalid_input")
        if state in {"42501", "28P01"}:
            return error("database_access_denied")
        return error("database_request_failed")
    print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
    return 0


def error(code):
    print(json.dumps({"error": code}), file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
