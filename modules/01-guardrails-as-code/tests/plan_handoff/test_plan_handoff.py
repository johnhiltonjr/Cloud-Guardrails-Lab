"""Offline tests for ADR-CGPS-001: synthetic plans only, no Azure access."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest
import yaml

HERE = Path(__file__).resolve().parent
SCRIPTS = HERE.parents[1] / "scripts"
WORKFLOWS = HERE.parents[3] / ".github" / "workflows"
sys.path.insert(0, str(SCRIPTS))
import plan_handoff as ph  # noqa: E402

TF = os.environ.get("TF_BIN", "terraform")


@pytest.fixture
def stack(tmp_path):
    if not shutil.which(TF):
        # CI sets REQUIRE_TF so that a missing binary fails instead of skipping.
        assert not os.environ.get("REQUIRE_TF"), "terraform is required in CI"
        pytest.skip("terraform not installed")
    shutil.copy(HERE / "synthetic" / "main.tf", tmp_path)

    def run(*args):
        return subprocess.run([str(SCRIPTS / "tf-quiet.sh"), *args], cwd=tmp_path,
                              capture_output=True, text=True,
                              env={**os.environ, "RUNNER_TEMP": str(tmp_path)})
    assert run("init").returncode == 0
    return tmp_path, run


def raw_json(path):
    return subprocess.run([TF, "show", "-json", "tfplan"], cwd=path,
                          capture_output=True, text=True, check=True).stdout


def test_create_update_and_apply_publish_no_values(stack):
    path, run = stack
    published = []
    for revision in ("one", "two"):
        r = run("plan", "-out=tfplan", f"-var=revision={revision}")
        assert r.returncode == 0
        raw = raw_json(path)
        # Positive control: the plan really does contain every kind of canary.
        for canary in ("CANARY-sensitive", "CANARY-plain", "CANARY-key", "CANARY-output"):
            assert canary in raw
        report = "\n".join(ph.summary(json.loads(raw)))
        a = run("apply", "tfplan")
        assert a.returncode == 0
        published += [r.stdout, r.stderr, report, a.stdout, a.stderr]
    text = "\n".join(published)
    assert "CANARY" not in text
    assert "3 to add" in text and "1 to change" in text
    assert "| `terraform_data.plain` | update | input, output |" in text
    assert 'terraform_data.keyed["<key>"]' in text


def test_failed_plan_fails_and_withholds_message(stack):
    _, run = stack
    r = run("plan", "-out=tfplan", "-var=fail=true")
    assert r.returncode != 0
    assert "error at main.tf:" in r.stdout
    assert "CANARY" not in r.stdout + r.stderr


def test_no_full_log_left_behind(stack):
    path, _ = stack
    assert not list(path.glob("tf-*"))


def test_non_json_output_is_withheld():
    assert ph.safe_log(["panic: CANARY\n", "[1]\n"]) == ["2 other log lines withheld"]


def verify(plan, sha, created, hours="24"):
    return subprocess.run([sys.executable, str(SCRIPTS / "plan_handoff.py"), "verify", str(plan),
                           "--sha256", sha, "--created", str(created), "--max-age-hours", hours],
                          capture_output=True, text=True)


def test_replaced_plan_passes_colocated_checksum_but_not_external_anchor(tmp_path):
    now = int(datetime.now(timezone.utc).timestamp())
    plan = tmp_path / "tfplan"
    plan.write_bytes(b"reviewed")
    anchor = hashlib.sha256(b"reviewed").hexdigest()
    assert verify(plan, anchor, now).returncode == 0

    # The attacker replaces the plan and recomputes the checksum stored beside it.
    plan.write_bytes(b"malicious")
    colocated = hashlib.sha256(plan.read_bytes()).hexdigest()
    assert verify(plan, colocated, now).returncode == 0   # the old design's blind spot
    assert verify(plan, anchor, now).returncode != 0      # the anchor held elsewhere


def test_stale_or_future_plan_is_refused(tmp_path):
    now = int(datetime.now(timezone.utc).timestamp())
    plan = tmp_path / "tfplan"
    plan.write_bytes(b"x")
    sha = hashlib.sha256(b"x").hexdigest()
    assert verify(plan, sha, now - 25 * 3600).returncode != 0
    assert verify(plan, sha, now + 3600).returncode != 0


def test_sweep_selects_only_expired_plans():
    now = datetime(2027, 1, 2, tzinfo=timezone.utc)
    blobs = [{"name": n, "created": (now - timedelta(hours=h)).isoformat()}
             for n, h in (("new", 1), ("limit", 18), ("old", 40))]
    assert ph.expired(blobs, now, 18) == ["limit", "old"]


# --- Workflow guard rails: fail the PR if a later edit reopens the exposure ---

def load(name):
    text = (WORKFLOWS / name).read_text()
    doc = yaml.safe_load(text)
    return doc, doc.get("on", doc.get(True))


def body(job):
    return "\n".join(str(s.get("run", "")) + str(s.get("uses", "")) for s in job["steps"])


def test_azure_jobs_run_only_on_manual_dispatch_from_main():
    doc, on = load("guardrails.yml")
    assert on["workflow_dispatch"]["inputs"]["deploy"]["default"] is False
    for name in ("plan-policy", "deploy"):
        cond = doc["jobs"][name]["if"]
        assert "github.event_name == 'workflow_dispatch'" in cond
        assert "github.ref == 'refs/heads/main'" in cond
    assert "inputs.deploy" in doc["jobs"]["deploy"]["if"]
    assert doc["jobs"]["deploy"]["environment"] == "lab"


def test_no_public_plan_path():
    doc, _ = load("guardrails.yml")
    for name in ("plan-policy", "deploy", "cleanup"):
        text = body(doc["jobs"][name])
        assert "upload-artifact" not in text
        for bare in ("terraform init", "terraform plan", "terraform apply", "terraform output"):
            assert bare not in text, f"{name} runs '{bare}' with a public log"


def test_deploy_verifies_before_apply():
    doc, _ = load("guardrails.yml")
    text = body(doc["jobs"]["deploy"])
    order = [text.index(s) for s in ("plan_handoff.py\" verify", "gh attestation verify", "tf-quiet.sh\" apply")]
    assert order == sorted(order)
    for flag in ("--signer-workflow", "--source-digest", "--source-ref", "--deny-self-hosted-runners"):
        assert flag in text


def test_cleanup_always_runs_with_plan_identity():
    doc, _ = load("guardrails.yml")
    job = doc["jobs"]["cleanup"]
    assert "always()" in job["if"] and "environment" not in job
    assert "AZURE_PLAN_CLIENT_ID" in str(job)
