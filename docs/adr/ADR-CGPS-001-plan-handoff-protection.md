# ADR-CGPS-001 — Hand Terraform plans over through dedicated private storage

**Status:** Design direction accepted December 27, 2026. Workflow implemented in PR #5. Resource creation, RBAC changes and deployment are not yet authorized.
**Version / date:** 0.3, December 28, 2026
**Relates to:** ADR-002 (pipeline identities), C-02, Module 1 PR #5

## Context

This repository is public, so its Actions logs and artifacts are too. The Module 1 workflow published the saved plan as an artifact, printed plan and output values to the log, stored the plan's checksum beside the plan, and started a deployment on every push to `main`. A saved plan contains every planned value, including those Terraform marks sensitive.

## Options

| Option | Main strength | Main weakness |
|---|---|---|
| A. Encrypt the artifact | No new Azure resource | Long-lived private key to own and rotate |
| B1. Private container in the state account | No new account | Soft delete and versioning apply to the whole account, so deleted plans stay recoverable |
| **B2. Dedicated plan storage account** | Retention and access set for plans alone | One more account to govern |
| C. Re-plan at apply | Nothing to protect | Applies something nobody reviewed |

## Decision

We will use B2, because state must be recoverable and plans must not be.

| Concern | Control |
|---|---|
| Confidentiality | Private container, Entra ID only (shared key disabled). Logs show counts, masked addresses and changed attribute names, never values. |
| Retention (24 h maximum) | 1. `cleanup` deletes the plan after every run, whatever the result. 2. A sweep every 4 h deletes plans 18 h or older. 3. Apply refuses a plan older than 24 h. 4. A lifecycle rule is only a backstop: Azure runs it about once a day. |
| Integrity | SHA-256 passed as a job output, outside plan storage |
| Authenticity | Signed build attestation, checked for repository, workflow, commit, branch and hosted runner |
| Deployment | Manual start from `main`, plus `lab` environment approval |
| Least privilege | On the plan container only. Plan identity: Storage Blob Data Contributor. Deploy identity: Storage Blob Data Reader. Cleanup uses the plan identity, so the deploy identity can't alter or delete a plan. |

Both integrity checks are needed. The attestation proves which workflow and commit made the plan, but an older plan from the same commit would also pass. The job output ties the plan to this run.

## Trade-offs

- **Recoverability versus confidentiality:** state gets versioning and soft delete; plan storage gets neither. A lost plan is regenerated.
- **Automation versus deployment governance:** merging no longer deploys. Releases need a deliberate action.
- **Integrity versus authenticity:** a checksum beside the plan detects corruption, not replacement. A digest held elsewhere detects replacement. A signature shows origin.
- **Security assurance versus operational cost:** withheld error messages must be reproduced on a trusted workstation, and there is a second account and scheduled job to maintain.

## Residual risk (owner: John)

- Author and approver are the same person. The environment gate is a pause, not separation of duties.
- A malicious change merged to `main` would be attested as genuine. Pull request review is the control.
- The approver sees which attributes change, not their values, and must check values locally before approving.
- The 24 h limit is enforced for use. Deletion can run late if GitHub delays the sweep; GitHub also disables schedules in inactive public repositories.
- The attestation puts the plan's digest, commit and workflow in a permanent public log. No plan content is included.
- Storage uses its public endpoint, protected by Entra ID.
- Actions and the Conftest image are pinned by tag, not digest (Module 3).

## Gates before PR #5 leaves draft

| # | Gate | Status |
|---|---|---|
| 1 | Design direction accepted | Met, December 27, 2026 |
| 2 | Synthetic-plan tests pass in pull request CI | Met: run 52301123985, Terraform 1.17.1 |
| 3 | Earlier `main` runs inspected; any waiting deployment rejected | Met: none waiting, nothing deployed; public logs containing plan output deleted |
| 4 | `lab` environment: required reviewer, `main` only | Met: confirmed by API; administrator bypass off |
| 5 | Plan and deploy role assignments recorded | Met: see below |

| Identity | Lab management group | Terraform state container |
|---|---|---|
| Plan | Reader | Storage Blob Data Contributor (state locking needs write) |
| Deploy | Resource Policy Contributor | Storage Blob Data Contributor |

Before the first deployment, not before merge: correct the deploy identity's federated credential, which doesn't yet match this environment; create plan storage and its two role assignments (separate approval), then complete one plan-only run and read its public log. That run is the first proof with a real plan.

## Revisit when

A second approver joins, private runners become available, or the repository becomes private.

## Evidence

`modules/01-guardrails-as-code/tests/plan_handoff/` and [guardrails.yml](../../.github/workflows/guardrails.yml).
