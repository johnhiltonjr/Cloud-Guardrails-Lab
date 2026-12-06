# Module 01 — Checkov Validation Evidence

**Period:** December 1–6, 2026 · **Scanner:** Checkov 3.4.12 · **Control:** C-02 · **Status:** Local validation complete; CI integration paused at TM-05.2.

## Evidence index

| Artifact | Purpose / observed outcome |
|---|---|
| [01-environment.txt](01-environment.txt) | Local scanner and development environment inventory |
| [02-fail-open-test.txt](02-fail-open-test.txt) | Malformed HCL with fail-closed flag disabled; parsing error and exit 0 |
| [03-fail-closed-test.txt](03-fail-closed-test.txt) | Malformed HCL with safeguard enabled; parsing error and exit 1 |
| [04-baseline.json](04-baseline.json) | Zero evaluated resources, zero parsing errors; not compliance evidence |
| [05-noncompliant-test.txt](05-noncompliant-test.txt) | C-02 violation detected; scanner exit 1 |
| [06-compliant-test.txt](06-compliant-test.txt) | C-02 compliant configuration accepted; scanner exit 0 |
| [07-policy-discovery.txt](07-policy-discovery.txt) | Vendor check mapping and compatibility investigation |
| [08-configuration-validation.txt](08-configuration-validation.txt) | YAML config loaded; positive and negative behavior preserved |
| [09-automated-regression.txt](09-automated-regression.txt) | Automated suite 3/3 passed; implementation checksums |
| [10-negative-testing.md](10-negative-testing.md) | Isolated baseline and five fault-injection scenarios; TC-10 retest resolved contamination |

## Acceptance summary

| Case | Scanner exit | Harness outcome |
|---|---:|---|
| Noncompliant storage | 1 | PASS: expected violation |
| Compliant storage | 0 | PASS: expected compliance |
| Malformed HCL (TC-05) | 1 | PASS: parsing failure confirmed |

The two storage fixtures passed 26 detailed JSON assertions in total. The malformed case confirmed one parsing error and zero evaluated resources. The manual negative suite validated six scenarios (one baseline and five injected faults); it is not yet automated. TC-09 rejected incorrect check selection via exit-code mismatch, not direct failure of the check-ID assertion.

## Reproduction and integrity

Run from the repository root with the approved scanner and jq installed:

```bash
modules/01-guardrails-as-code/scripts/test-checkov.sh
```

To verify the implementation checksums recorded in artifact 09 (GNU/Linux):

```bash
sed -n '/^=== Implementation Checksums ===$/,/^=== Automated Regression Suite ===$/p' \
  modules/01-guardrails-as-code/evidence/week-02/checkov/09-automated-regression.txt \
  | grep -E '^[0-9a-f]{64}  ' | sha256sum -c -
```

Artifact 09 records the pre-commit HEAD `1aa7937` and hashes of the files tested, including then-uncommitted work. The implementation was committed in `9c1f71e`; post-merge validation was reported at `49eb797`. Checksums identify tested bytes, not authenticity. Re-run and record new evidence if implementation changes; retain historical evidence.

## Limitations

The selected check validates C-02 fixture behavior only. Governance-only Terraform source scanning returned zero evaluated resources, so coverage remains unresolved. No Azure remediation, Deny enforcement, broader control compliance or CI execution is demonstrated by these files. CI runtime compatibility, branch protections and safe artifact retention remain pending. Avoid publishing sensitive state, saved plans, credentials and unnecessary identifiers.

[Module guide](../../../README.md) · [Project checkpoint](../../../../../docs/project-status.md) · [Engineering findings](../../../../../docs/engineering-findings.md)
