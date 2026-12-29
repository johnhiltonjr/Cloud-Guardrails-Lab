# Cloud Governance & Platform Security — Azure + AWS

**Harbor & Pine Insurance — Enterprise Architecture Program**

Part of the [Enterprise Security Architecture Portfolio](https://github.com/johnhiltonjr/cloud-security-architecture-portfolio).

This workstream establishes the cloud governance and platform
security foundations that support Harbor & Pine's Enterprise
Connectivity & Digital Workplace and Data Security &
Information Protection initiatives.

**Primary pillar:** Cloud Security Architecture & Engineering

**Supporting pillar:** Leadership, Governance and Technical Leadership


**John Hilton Jr.** · Cloud Security Engineer · [LinkedIn](https://www.linkedin.com/in/johnhilton1/)

**Status as of December 29, 2026**

- **Working:** every pull request runs Terraform checks, Checkov, Rego policy tests and 16 Python tests without cloud credentials. Deployment can only be started manually, from `main`, and needs approval.
- **Not proven yet:** nothing has been deployed to Azure by this pipeline, so no control here is claimed as enforced.
- **Next:** integrate the Module 2 just-in-time access work, planned for January 7, 2027.

[Plan handoff decision (ADR-CGPS-001)](docs/adr/ADR-CGPS-001-plan-handoff-protection.md) · [CI workflow](.github/workflows/guardrails.yml) · [Checkov evidence](modules/01-guardrails-as-code/evidence/week-02/checkov/README.md) · [Engineering findings](docs/engineering-findings.md) and [project status](docs/project-status.md) (December 6 checkpoints, update pending)

## Why I'm building this

I'm a cloud security engineer developing enterprise cloud security architecture skills. This lab demonstrates the chain from a business risk to a defensible architecture decision, a control in code, and evidence of its behavior.

```mermaid
flowchart LR
    F[Audit finding] --> D[Architecture decision] --> C[Control in code] --> V[Validation evidence] --> R[Residual risk]
```

## Business scenario

[Harbor & Pine Insurance](docs/scenario.md) is a fictional regional insurer with approximately 1,200 employees, a Microsoft-centric estate and a newly acquired AWS-based insurtech, QuoteFast. The organization needs consistent cloud governance without disrupting workloads or adding unnecessary cost.

| Scenario finding | Control intent |
|---|---|
| F-1: Public network access to policyholder storage | C-02, C-04, C-05: network exposure and secure transfer |
| F-2: Long-lived deployment credential | C-06: federated, least-privilege pipeline identities |
| F-3: Inconsistent resource ownership | C-01: accountable Owner tags |
| F-4: Deployment outside approved regions | C-03: location restrictions |
| R-1: New SaaS claims tool | C-07: risk-based onboarding review |

The credential finding is modeled, not evidence of a leaked credential. Scenario IDs differ from the six observed lab findings in the [findings register](docs/findings-register.md).

## Architecture and implementation

```mermaid
flowchart TD
    PR[Pull request] --> S[Credential-free static checks and Rego tests]
    S --> M[Reviewed merge to main]
    M --> W[Manual start from main]
    W --> P[Terraform plan and Conftest]
    P --> G{Plan evaluation passes}
    G -->|No| B[Block deployment]
    G -->|Yes| H[Private plan storage, digest and signed attestation]
    H --> A[Lab environment approval]
    A --> K[Verify digest, age and origin]
    K --> D[Apply same checked plan]
    D --> X[Delete plan]
    P -.-> I[OIDC planning identity]
    D -.-> J[OIDC deployment identity]
    D --> AZ[Azure management-group policy baseline]
    AZ --> E[Compliance and remediation evidence]
    AWS[QuoteFast AWS guardrails: future module] -.-> E
```

The credential-free checks run on every pull request. The `lab` environment requires a reviewer, accepts only `main` and allows no administrator bypass. The steps after the manual start are implemented and tested with synthetic plans, but haven't run in Azure in this form.

**Why the workflow changed in December 2026:** the first version published Terraform plans in this public repository's logs and started a deployment on every push to `main`. Review found the exposure, the public logs were deleted, and the handoff was redesigned. [ADR-CGPS-001](docs/adr/ADR-CGPS-001-plan-handoff-protection.md) records the options, trade-offs and remaining risks.

| Capability | Implementation status |
|---|---|
| Management-group Azure Policy baseline | Terraform code: one custom definition, four built-ins, independent effects; live assignment verification pending |
| Progressive enforcement | Audit-first design; C-02 Deny rollout and rejection evidence pending |
| Static analysis | Checkov 3.4.12 pinned and running in CI; C-02 fixtures and source coverage decision checked |
| Security regression automation | Runs in CI: Checkov regression suite, 6 Rego tests, 5 coverage validator tests and 11 plan handoff tests |
| Fault injection | Baseline plus five negative scenarios validated manually |
| CI plan evaluation | Conftest passed on real Azure plans in earlier `main` runs; not yet run in the redesigned workflow |
| Secretless deployment | Planning identity has signed in to Azure through OIDC. Deployment identity sign-in fails and needs a credential correction. Roles are recorded in ADR-CGPS-001 |
| Plan handoff protection | Implemented and tested with synthetic plans; private plan storage not created yet |
| Remediation and AWS translation | In progress / planned by module |

## Modules

| Module | Purpose | Status |
|---|---|---|
| [01 — Guardrails as Code](modules/01-guardrails-as-code/) | Prevent recurring configuration violations | CI gate complete; Azure deployment and Deny rollout pending |
| [02 — Detect and Remediate](modules/02-detect-and-remediate/) | Remediate existing violations and govern exceptions | JIT access v0.7.1 developed on a separate branch; integration planned for January 7, 2027 |
| [03 — Secretless Pipelines](modules/03-secretless-pipelines/) | Harden pipeline identity and supply chain | Planned; foundational OIDC workflow exists |
| [04 — AWS Translation](modules/04-aws-translation/) | Translate control intent into AWS | Planned |
| [05 — Onboarding Standard](modules/05-onboarding-standard/) | Security review standard and executive memo | Planned |

## Architecture artifacts

| Artifact | Status |
|---|---|
| [Current state](docs/current-state.md) | Documented; scope reconciliation pending |
| [Target state](docs/target-state.md) | Documented; deployment validation pending |
| [Control catalog](docs/scenario.md#control-catalog) and [findings register](docs/findings-register.md) | Requirements and baseline traceability documented |
| [ADR-001 — Assignment scope and enforcement](modules/01-guardrails-as-code/ADR-001.md) | Proposed; design reflected in Terraform |
| [ADR-002 — Federated pipeline identities](modules/01-guardrails-as-code/ADR-002.md) | Proposed; workflow structure reflects design |
| [ADR-CGPS-001 — Plan handoff protection](docs/adr/ADR-CGPS-001-plan-handoff-protection.md) | Design accepted; workflow implemented; Azure resources not created |
| Before/after compliance record | Baseline documented; after evidence pending |
| Exception rule, pipeline threat model, ADR-003 | Planned / status not verified |
| Azure–AWS control mapping, onboarding standard, executive memo | Planned |

## Reproduce the checks locally

From the repository root on `main`, with Python, Bash, jq and Terraform available:

```bash
python -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements-checkov.txt -r requirements-dev.txt
modules/01-guardrails-as-code/scripts/test-checkov.sh
python -m pytest -q modules/01-guardrails-as-code/tests/validator modules/01-guardrails-as-code/tests/plan_handoff
```

No Azure access is needed. The fixtures are deliberately insecure or compliant test inputs. Never deploy them. See the [Module 1 guide](modules/01-guardrails-as-code/README.md) for runtime limitations and evidence.

## Repository operating standards

- Evidence or it didn't happen: link claims to code, test runs or measured cloud results.
- Follow the [naming convention](docs/naming-convention.md); reconcile existing naming drift without renaming live objects casually.
- Keep real tenant IDs, credentials, state, sensitive plans and unnecessary resource identifiers out of public artifacts.
- Use isolated lab resources, approved changes and explicit teardown; retain only what subsequent modules need.
- Audit first; review dependencies and exceptions before Deny. Audit and Deny do not remediate existing resources.

## Scope boundaries

Conditional Access as code, Microsoft Purview and Microsoft Sentinel remain outside this lab. Module 2 JIT access governance is an explicit scope extension that may require Defender for Cloud paid capabilities; cost and licensing approval remain separate from the original minimal-budget scenario. The scenario names production, nonproduction and sandbox subscriptions; Azure target documents and ADR-001 name a platform subscription instead. Confirm actual hierarchy and update the scenario through a reviewed decision before claiming estate-wide coverage.
