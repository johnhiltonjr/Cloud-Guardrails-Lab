# Engineering Findings and Security Assurance Backlog

**Review:** December 6, 2026 · **Checkpoint:** TM-05.2 paused

This register tracks implementation risks separately from the business and workload findings. Priority is proposed: P0 = resolve before affected enforcement/deployment; P1 = planned hardening; P2 = maintenance. No risk acceptance is implied.

| ID | Finding | State | Priority | Next action / closure criterion |
|---|---|---|---|---|
| ENG-001 | HCL parser rejects unquoted `if`/`then` keys | Resolved locally | — | Preserve quoted keys; post-merge Terraform validation and zero parsing errors observed |
| ENG-002 | Parsing failures could return success | Mitigated locally | P0 | Enforce `CKV_PARSE_ERROR_FAIL=true` in CI; verify malformed input blocks gate |
| ENG-003 | `CKV_AZURE_189` does not fully match strict C-04 network intent | Open | P1 | Implement/validate stricter policy with positive and negative tests |
| ENG-004 | `CKV_AZURE_3` property compatibility with current AzureRM | Open | P1 | Test current HTTPS property and implement verified alternative if needed |
| ENG-005 | Zero-resource scan can return exit 0 | Partial mitigation | P0 | Fixture rejection proven; source applicability and coverage checks required |
| ENG-006 | Incorrect check selection can change enforcement | Locally tested | P0 | TC-09 rejected via exit code; validate CI and independently exercise check-ID mismatch assertion |
| ENG-007 | Fault-injection test contamination | Resolved | — | Restored baseline and repeated TC-10 with one intended fault |
| CI-001 | Workflow scanner 3.4.11 differs from approved 3.4.12 | Open | P0 | Install pinned version; verify runner |
| CI-002 | Workflow bypasses requirements file | Open | P0 | Consume `requirements-checkov.txt`; validate dependency resolution |
| CI-003 | Regression YAML not integrated | Open | P0 | Use explicit config for regression; preserve broader source check scope |
| CI-004 | Regression runner not executed in workflow | Open | P0 | Run harness in credential-free static job; test failure propagation |
| CI-005 | CI fail-closed parsing variable absent | Open | P0 | Set job environment; demonstrate rejection |
| CI-006 | Source scan coverage not validated | Open | P0 | Distinguish verified N/A from unexpected empty scan; test both |
| CI-007 | Mutable action tags and container references | Deferred to M3 | P1 | Pin reviewed commit SHAs and image digests |
| CI-008 | Trailing whitespace in evidence and script | Open | P2 | Preserve historical logs; clean script during reviewed maintenance and refresh evidence checksum |
| CI-009 | Saved Terraform plan may expose sensitive data in public repository artifacts | Open | P0 | Verify confidentiality/access; use protected storage or redesign handoff before live plan upload |
| CI-010 | Python runtime differs between local and CI | Open | P0 | Validate pinned scanner and dependencies on selected CI Python runtime |
| CI-011 | Branch and environment protection not independently verified | Open | P0 | Verify required checks, trusted contexts and approval settings |
| CI-012 | `terraform output` prints deployment outputs | Open | P1 | Review and allowlist non-sensitive outputs before live execution |
| DOC-001 | Sandbox/platform scope differs across scenario and ADRs | Open | P1 | Verify actual subscription hierarchy and reconcile documents through reviewed decision |
| DOC-002 | Naming convention differs from deployed/source labels and ADR paths | Open | P2 | Document actual conventions; avoid unintended resource replacements |
| DOC-003 | Module 2 JIT extends original minimal-budget / paid-plan exclusions | Open | P1 | Review separate branch, approve scope and cost/licensing impact |
| REP-001 | Missing explicit Python/CI artifact ignore patterns; duplicate ignore entries | Open | P2 | Review `.gitignore`, tracked files and generated outputs |
| REP-002 | Public evidence may include workstation paths and resource identifiers | Open | P1 | Review current and historical exposure; sanitize future reports; separate secret scan |

## Proposed engineering standards

These are proposed practices pending formal adoption in repository standards:

- HPI-DEVSECOPS-001: scanner parsing must fail closed.
- HPI-DEVSECOPS-002: pin dependencies and validate changes before upgrading.
- HPI-DEVSECOPS-003: trace scanner rules to organizational controls.
- HPI-DEVSECOPS-004: maintain positive and negative control tests.
- HPI-DEVSECOPS-005: verify expected coverage; distinguish N/A from scan failure.
- HPI-DEVSECOPS-006: isolate fault injection and restore baseline between cases.
- HPI-HCL-001: preserve parser-compatible quoted object keys where required by tested tooling.

## Evidence and disposition rules

Use [Checkov evidence](../modules/01-guardrails-as-code/evidence/week-02/checkov/README.md) for ENG-001–007 and the [workflow](../.github/workflows/guardrails.yml) for CI configuration findings. See [ADR-001](../modules/01-guardrails-as-code/ADR-001.md), [ADR-002](../modules/01-guardrails-as-code/ADR-002.md) and [project status](project-status.md). Close issues only with reproducible evidence for the affected scope. Local mitigation is not CI enforcement, and CI success is not cloud compliance. Record residual risk and approval separately.
