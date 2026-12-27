# Module 01 — Guardrails as Code and the CI Gate

**Weeks 1–2 · Status: In progress · Checkpoint: TM-05.2 (December 6, 2026)**

Objective: prevent recurrence of scenario findings F-1, F-3 and F-4 through inherited Azure governance, static analysis and checked-plan deployment. Local C-02 validation is complete; cloud enforcement and end-to-end CI proof are pending.

## Design and traceability

The Terraform implementation defines `hp-resource-group-owner-tag` (custom), `hp-security-baseline` (initiative) and `hp-baseline` (management-group assignment) at `mg-hp-guardrails-lab`. Four built-ins and one custom definition use independent effect parameters. Audit is the starting configuration; only C-02 has a dedicated assignment input (`storage_public_network_effect`), default `Audit`. Other assignment effects are currently explicitly set to Audit. A controlled C-02 Deny rollout is planned.

| Control | Azure Policy implementation | Static analysis status |
|---|---|---|
| C-01 — Owner tag | Custom; `ownerTagEffect` | Not validated |
| C-02 — Storage public network disabled | Built-in; `storagePublicNetworkEffect` | `CKV_AZURE_59` locally validated |
| C-03 — Allowed locations | Built-in; `allowedLocationsEffect`; `southcentralus` | Not validated |
| C-04 — Key Vault public network disabled | Built-in; `keyVaultPublicNetworkEffect` | `CKV_AZURE_189` partial coverage; strict alternative pending |
| C-05 — HTTPS only | Built-in; `secureTransferEffect` | `CKV_AZURE_3` property compatibility unresolved |

See [Terraform source](terraform/main.tf), [variables](terraform/variables.tf), [scenario control catalog](../../docs/scenario.md#control-catalog), [ADR-001](ADR-001.md), [ADR-002](ADR-002.md), [current state](../../docs/current-state.md) and [target state](../../docs/target-state.md). Both ADRs remain Proposed; their design is reflected in code but acceptance evidence is incomplete.

## Week 1 — Governance foundation

| Deliverable | Status |
|---|---|
| Current and target architecture documents | Present |
| ADR-001 and ADR-002 | Proposed |
| Terraform initiative and assignment | Implemented in source; formatting and validation passed |
| Seeded baseline | November 22 baseline documented in findings register |
| Effective management-group assignment and inheritance | Live verification required |
| Azure Policy Audit compliance export | Verify evidence and reconcile actual counts |

## Week 2 — Checkov milestones

| Milestone | Status |
|---|---|
| TM-01: Install and pin scanner | Complete |
| TM-02: Baseline and troubleshooting | Complete as investigation; source coverage issue open |
| TM-03: C-02 positive/negative fixtures | Complete |
| TM-04: Configuration, automated assertions and evidence | Complete locally |
| TM-05.1: CI architecture review | Complete |
| TM-05.2: Implement Checkov Integration | **Paused before implementation** |
| TM-06: End-to-end gate validation | Pending |

The merge conflict was resolved and post-merge Terraform and regression tests passed. Last validated technical commit: `49eb797`.

## Local testing

Prerequisites: Bash, Python virtual environment, jq, mktemp and Terraform. Local validation used Python 3.14.4, Checkov 3.4.12, jq 1.8.1, Terraform 1.17.1 and AzureRM 5.14.0. The workflow currently specifies Python 3.12; compatibility with the pinned scanner has not yet been demonstrated in CI. Do not upgrade dependencies without regression testing.

From the repository root:

```bash
source .venv/bin/activate
python -m pip install -r requirements-checkov.txt
export MODULE_ROOT=modules/01-guardrails-as-code
export TF_DIR="$MODULE_ROOT/terraform"
export CKV_PARSE_ERROR_FAIL=true
bash -n "$MODULE_ROOT/scripts/test-checkov.sh" && \
  "$MODULE_ROOT/scripts/test-checkov.sh"
```

Expected: three tests pass; runner exits 0. The intentionally noncompliant fixture and malformed HCL each cause scanner exit 1, for different reasons. The runner validates structured results, not just exit codes.

```bash
terraform -chdir="$TF_DIR" fmt -check -recursive && \
terraform -chdir="$TF_DIR" init -backend=false -input=false -lockfile=readonly && \
terraform -chdir="$TF_DIR" validate
```

These commands do not deploy infrastructure. For an investigative source scan:

```bash
checkov --config-file "$MODULE_ROOT/.checkov.yml" \
  --directory "$TF_DIR" --output json
```

The observed source result is zero evaluated resources, zero parsing errors and exit 0. The selected storage check may be nonapplicable to governance-only Terraform; this is not proof of coverage or compliance. Confirm applicability independently before allowing N/A. Never deploy the fixtures under `tests/checkov/`.

## CI architecture and remaining work

The [workflow](../../.github/workflows/guardrails.yml) defines four jobs: credential-free `static-scan` on PRs and main pushes; Azure-connected `plan-policy`, started manually from main; `deploy`, only when requested, using the `lab` environment; and `cleanup`, which deletes the plan. The plan is evaluated by Conftest, handed over through private storage, and checked for digest, age and provenance before applying ([ADR-CGPS-001](../../docs/adr/ADR-CGPS-001-plan-handoff-protection.md)). Actual federation, role assignments, approvals and runtime results require verification.

Current CI installs Checkov 3.4.11 and does not run the new regression runner. TM-05.2 must consume the pinned requirements, enable fail-closed parsing, run regression tests, preserve the existing broader source scan scope, implement applicability-aware coverage checks and retain only safe evidence. Do not replace the broader scan with the single C-02 regression configuration without reviewing coverage.

Remaining acceptance criteria:

- [ ] Integrate and validate Checkov in CI; demonstrate successful and rejected PRs without cloud credentials.
- [ ] Verify Rego rule coverage and unit tests; demonstrate rejection of an insecure plan.
- [ ] Confirm required status checks, OIDC trust, role boundaries and environment protections.
- [ ] Resolve public plan artifact confidentiality before Azure-connected execution.
- [ ] Verify Audit assignment, seeded compliance and dependent workload connectivity.
- [ ] Approve C-02 Deny rollout; capture actual `RequestDisallowedByPolicy` and compliant deployment result.
- [ ] Link CI runs and cloud validation evidence; record residual risks.

## Evidence and engineering findings

[Checkov evidence index](evidence/week-02/checkov/README.md) contains the ten local evidence artifacts, including 3/3 automated cases, 26 fixture JSON assertions and six isolated scenarios (one baseline and five faults). [Engineering findings](../../docs/engineering-findings.md) tracks remaining work. [Project status](../../docs/project-status.md) records the pause point.

## Scaling and teardown

At 200 subscriptions, use a reviewed management-group hierarchy, deployment cohorts, accountable workload owners and risk-committee-approved, time-bound exemptions. This is a proposed scaling approach; no 200-subscription validation is claimed. Keep the baseline for Module 2 if needed; review a scoped destroy plan before tearing down lab resources. Do not remove shared state or governance resources by accident.
