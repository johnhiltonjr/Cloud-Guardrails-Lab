"""Unit tests for the C-02 coverage decision (evaluate_coverage)."""

import importlib.util
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "validate-scan-coverage.py"
_spec = importlib.util.spec_from_file_location("validator", SCRIPT)
validator = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(validator)

STORAGE = {"resource_type": "azurerm_storage_account", "address": "azurerm_storage_account.test"}
POLICY = {"resource_type": "azurerm_policy_definition", "address": "azurerm_policy_definition.owner_tag"}
C02 = ("CKV_AZURE_59", "azurerm_storage_account.test")


def report(passed=(), failed=(), skipped=()):
    def as_checks(items):
        return [{"check_id": c, "resource": r} for c, r in items]
    return {"results": {
        "passed_checks": as_checks(passed),
        "failed_checks": as_checks(failed),
        "skipped_checks": as_checks(skipped),
    }}


def test_compliant_storage_is_accepted():
    result = validator.evaluate_coverage([STORAGE], report(passed=[C02]))
    assert result["decision"] == "ACCEPT"


def test_failed_check_is_rejected_as_failed():
    result = validator.evaluate_coverage([STORAGE], report(failed=[C02]))
    assert result["decision"] == "REJECT"
    assert result["violations"][0]["status"] == "failed"


def test_missing_evaluation_is_rejected_as_missing():
    result = validator.evaluate_coverage([STORAGE], report())
    assert result["decision"] == "REJECT"
    assert result["violations"][0]["status"] == "missing"


def test_skipped_check_is_rejected_as_skipped():
    result = validator.evaluate_coverage([STORAGE], report(skipped=[C02]))
    assert result["decision"] == "REJECT"
    assert result["violations"][0]["status"] == "skipped"


def test_governance_only_is_out_of_scope_not_compliant():
    result = validator.evaluate_coverage([POLICY], report())
    assert result["decision"] == "ACCEPT"
    assert result["findings"] == []
    assert result["out_of_scope"] == ["azurerm_policy_definition.owner_tag"]
