#!/usr/bin/env python3

"""
Harbor & Pine Insurance
Module 01 - Guardrails as Code
Terraform Security Coverage Validation

Version: 0.2.0
Milestone: TM-05.2.6.2

Purpose:
    Discover Terraform resource declarations as the
    foundation for security coverage validation.
"""

import argparse
import json
import sys
from pathlib import Path

import hcl2


VERSION = "0.2.0"


def discover_resources(tf_dir: Path) -> list[dict]:
    """
    Discover managed resources in a Terraform root directory.

    Returns:
        A list of resource dictionaries.

    Raises:
        ValueError: If the directory is invalid or
                    unsupported source structures are found.
    """

    if not tf_dir.is_dir():
        raise ValueError(
            f"Invalid Terraform directory: {tf_dir}"
        )

    tf_files = sorted(tf_dir.glob("*.tf"))

    if not tf_files:
        raise ValueError(
            "No Terraform source files found"
        )

    if list(tf_dir.glob("*.tf.json")):
        raise ValueError(
            "Terraform JSON source is not supported"
        )

    inventory = []
    seen_addresses = set()

    for path in tf_files:

        with path.open(encoding="utf-8") as file:
            document = hcl2.load(file)

        if document.get("module"):
            raise ValueError(
                f"Module expansion not supported: {path.name}"
            )

        for block in document.get("resource", []):

            for resource_type, resources in block.items():

                for name in resources:

                    address = f"{resource_type}.{name}"

                    if address in seen_addresses:
                        raise ValueError(
                            f"Duplicate resource: {address}"
                        )

                    seen_addresses.add(address)

                    inventory.append({
                        "file": path.name,
                        "resource_type": resource_type,
                        "resource_name": name,
                        "address": address
                    })

    return inventory



def normalize_checkov_report(report_path: Path) -> dict:
    """Normalize and validate Checkov Terraform JSON reports."""

    if not report_path.is_file():
        raise ValueError(
            f"Checkov report not found: {report_path}"
        )

    with report_path.open(encoding="utf-8") as file:
        report = json.load(file)

    if isinstance(report, list):
        if len(report) != 1:
            raise ValueError(
                "Expected exactly one framework report"
            )
        report = report[0]

    if not isinstance(report, dict):
        raise ValueError(
            "Checkov report must be a JSON object"
        )

    summary_only = "summary" not in report

    if not summary_only:
        if report.get("check_type") != "terraform":
            raise ValueError(
                "Unexpected Checkov framework"
            )

        summary = report["summary"]
        results = report.get("results")

        if not isinstance(results, dict):
            raise ValueError(
                "Missing or invalid check results"
            )

    else:
        summary = report

        results = {
            "passed_checks": [],
            "failed_checks": [],
            "skipped_checks": []
        }

    if not isinstance(summary, dict):
        raise ValueError("Invalid report summary")

    numeric_fields = (
        "passed",
        "failed",
        "skipped",
        "parsing_errors",
        "resource_count"
    )

    for field in numeric_fields:
        value = summary.get(field)

        if type(value) is not int or value < 0:
            raise ValueError(
                f"Invalid summary field: {field}"
            )

    if summary.get("checkov_version") != "3.4.12":
        raise ValueError("Unexpected Checkov version")

    if summary_only and summary["resource_count"] != 0:
        raise ValueError(
            "Summary-only report has unexpected resource count"
        )

    normalized_results = {}

    for status in ("passed", "failed", "skipped"):

        result_key = f"{status}_checks"
        checks = results.get(result_key)

        if not isinstance(checks, list):
            raise ValueError(
                f"Invalid result list: {result_key}"
            )

        if len(checks) != summary[status]:
            raise ValueError(
                f"Inconsistent check count: {status}"
            )

        normalized_checks = []

        for check in checks:

            if not isinstance(check, dict):
                raise ValueError(
                    f"Invalid check record: {result_key}"
                )

            for field in ("check_id", "resource"):
                value = check.get(field)

                if not isinstance(value, str) or not value.strip():
                    raise ValueError(
                        f"Missing or invalid {field}"
                    )

            normalized_checks.append({
                "check_id": check["check_id"],
                "resource": check["resource"]
            })

        normalized_results[result_key] = normalized_checks

    return {
        "summary": {
            **{
                field: summary[field]
                for field in numeric_fields
            },
            "checkov_version": summary["checkov_version"]
        },
        "results": normalized_results
    }


def main() -> int:
    """Execute resource discovery."""

    parser = argparse.ArgumentParser(
        description="Terraform security coverage validation"
    )

    parser.add_argument(
        "--directory",
        required=True,
        type=Path,
        help="Terraform root directory"
    )

    parser.add_argument(
        "--version",
        action="version",
        version=VERSION
    )

    parser.add_argument(
        "--report",
        type=Path,
        help="Checkov JSON report to normalize"
    )

    args = parser.parse_args()

    try:

        resources = discover_resources(args.directory)

        report = {
            "validator_version": VERSION,
            "stage": "resource_discovery",
            "resource_count": len(resources),
            "resources": resources
        }

        if args.report is not None:
            report["stage"] = "report_normalization"
            report["checkov"] = normalize_checkov_report(
                args.report
            )

        print(json.dumps(report, indent=2))

        return 0

    except Exception as error:

        print(
            f"[ERROR] {error}",
            file=sys.stderr
        )

        return 2


if __name__ == "__main__":
    sys.exit(main())
