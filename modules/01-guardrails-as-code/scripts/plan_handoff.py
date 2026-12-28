#!/usr/bin/env python3
"""Value-free reporting and integrity checks for the Terraform plan handoff.

Logs in a public repository are public. Nothing here prints an attribute value,
a resource ID, an instance key or a diagnostic message. See ADR-CGPS-001.
"""
import argparse
import hashlib
import hmac
import json
import re
import sys
from datetime import datetime, timedelta, timezone

# for_each keys can hold resource IDs, so string instance keys are masked.
INSTANCE_KEY = re.compile(r'\["(?:[^"\\]|\\.)*"\]')


def mask(address):
    return INSTANCE_KEY.sub('["<key>"]', address)


def location(diagnostic):
    """Masked address, else file and line: the source is already public."""
    if diagnostic.get("address"):
        return mask(diagnostic["address"])
    where = diagnostic.get("range") or {}
    if where.get("filename"):
        return f"{where['filename']}:{where.get('start', {}).get('line', '?')}"
    return "(no location)"


def safe_log(lines):
    """Reduce Terraform -json output to counts and masked addresses."""
    out, hidden = [], 0
    for line in lines:
        if not line.strip():
            continue
        try:
            event = json.loads(line)
        except ValueError:
            event = None
        if not isinstance(event, dict):
            hidden += 1
            continue
        if event.get("type") == "change_summary":
            c = event.get("changes", {})
            out.append("{}: {} to add, {} to change, {} to destroy".format(
                c.get("operation", "?"), c.get("add", 0), c.get("change", 0), c.get("remove", 0)))
        elif event.get("type") == "diagnostic":
            d = event.get("diagnostic", {})
            out.append(f"{d.get('severity', 'unknown')} at {location(d)} (message withheld)")
        else:
            hidden += 1
    out.append(f"{hidden} other log lines withheld")
    return out


def changed_attributes(change):
    """Names, never values, of the top-level attributes that change."""
    before, after = change.get("before") or {}, change.get("after") or {}
    unknown = change.get("after_unknown") or {}
    if not before or not after:
        return []
    return sorted(k for k in set(before) | set(after) | set(unknown)
                  if before.get(k) != after.get(k) or unknown.get(k))


def summary(plan):
    rows = ["| Resource | Actions | Changed attributes (names only) |", "|---|---|---|"]
    for rc in plan.get("resource_changes", []):
        change = rc["change"]
        if change["actions"] in (["no-op"], ["read"]):
            continue
        names = ", ".join(changed_attributes(change)) or "-"
        rows.append(f"| `{mask(rc['address'])}` | {' + '.join(change['actions'])} | {names} |")
    return rows if len(rows) > 2 else ["No resource changes."]


def digest(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def fresh(created_epoch, now_epoch, max_hours):
    age = now_epoch - created_epoch
    return 0 <= age <= max_hours * 3600


def expired(blobs, now, min_age_hours):
    limit = now - timedelta(hours=min_age_hours)
    return [b["name"] for b in blobs if datetime.fromisoformat(b["created"]) <= limit]


def main(argv=None):
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("safe-log").add_argument("file")
    sub.add_parser("summary").add_argument("file")
    v = sub.add_parser("verify")
    v.add_argument("file")
    v.add_argument("--sha256", required=True)
    v.add_argument("--created", type=int, required=True)
    v.add_argument("--max-age-hours", type=float, required=True)
    e = sub.add_parser("expired")
    e.add_argument("file")
    e.add_argument("--min-age-hours", type=float, required=True)
    a = p.parse_args(argv)
    now = datetime.now(timezone.utc)

    if a.cmd == "safe-log":
        with open(a.file, encoding="utf-8", errors="replace") as f:
            print("\n".join(safe_log(f)))
    elif a.cmd == "summary":
        with open(a.file, encoding="utf-8") as f:
            print("\n".join(summary(json.load(f))))
    elif a.cmd == "verify":
        if not hmac.compare_digest(digest(a.file), a.sha256):
            sys.exit("REFUSED: plan digest does not match the plan job output")
        if not fresh(a.created, now.timestamp(), a.max_age_hours):
            sys.exit("REFUSED: plan is older than the allowed age")
        print("Plan digest and age verified")
    elif a.cmd == "expired":
        with open(a.file, encoding="utf-8") as f:
            for name in expired(json.load(f), now, a.min_age_hours):
                print(name)


if __name__ == "__main__":
    main()
