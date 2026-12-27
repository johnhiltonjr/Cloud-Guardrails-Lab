#!/usr/bin/env bash
# Run a Terraform command without publishing its output (ADR-CGPS-001).
# Usage: tf-quiet.sh <init|plan|apply> [args...]
# The full log stays on the runner's temporary disk. To see a withheld error
# message, reproduce the command from a trusted workstation.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command="$1"; shift
log="$(mktemp "${RUNNER_TEMP:-/tmp}/tf-${command}.XXXXXX")"
trap 'rm -f "$log"' EXIT

rc=0
"${TF_BIN:-terraform}" "$command" -json "$@" >"$log" 2>&1 || rc=$?
python3 "$here/plan_handoff.py" safe-log "$log"
echo "terraform ${command}: exit ${rc}"
exit "$rc"
