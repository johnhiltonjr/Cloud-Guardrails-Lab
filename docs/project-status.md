# Cloud Guardrails Lab — Project Status

**As of:** 2026-12-06 · **Target:** 2027-01-07 · **Technical development: paused at TM-05.2 — Implement Checkov Integration**

This is the project execution checkpoint, not a certification of deployed controls. Status terms: Complete locally = tested on workstation; Implemented = source exists; Pending = evidence or implementation still required.

## Recovery points

| Workstream | Branch / reference | Last observed state |
|---|---|---|
| Module 1 | `feature/m1-checkov-static-analysis` | `49eb797`; pushed; clean working tree |
| Module 1 local automation | `9c1f71e` | Regression runner and evidence committed |
| Remote main | `053f4f2` | Verified ancestor of Module 1 at checkpoint |
| Module 2 JIT | `feature/m2-jit-access-governance` | `8675068`; tag `jit-v0.7.1` per prior terminal history; later changes not reviewed |
| Module 1 PR | [#4](https://github.com/johnhiltonjr/Cloud-Guardrails-Lab/pull/4) | Open, non-draft at review; recommended draft until CI validation |

Module 2 descends from an earlier Module 1 commit. Deliberately integrate later Module 1 changes when appropriate; do not assume they are inherited automatically or discard outstanding local work.

## Module 1 checkpoint

| Milestone | Status | Evidence |
|---|---|---|
| TM-01 | Complete locally | Environment and pinned scanner |
| TM-02 | Investigation complete | Baseline; zero-resource issue remains |
| TM-03 | Complete locally | Positive/negative C-02 fixtures |
| TM-04 | Complete locally | YAML configuration, automated runner and fault injection |
| TM-05.1 | Design reviewed | Existing three-job workflow |
| TM-05.2 | **Paused** | No new CI integration claimed |
| TM-06 | Pending | End-to-end validation |

Results: 3/3 automated regression tests; 26 detailed fixture assertions; 6/6 isolated scenarios (one baseline, five negative). Terraform format and validate passed after merge; source scan reported zero parsing errors and zero evaluated resources. See [evidence index](../modules/01-guardrails-as-code/evidence/week-02/checkov/README.md).

## Remaining program work

| Workstream | Status / next deliverable |
|---|---|
| Module 1 | CI integration, coverage validation, Rego/Conftest verification, C-02 Deny rollout |
| Module 2 | Detection, remediation, exceptions, before/after compliance; separate JIT workstream |
| Module 3 | Validate OIDC identity permissions and trust; immutable dependencies; threat-model tests |
| Module 4 | AWS-native control mapping and implementation |
| Module 5 | SaaS/workload onboarding standard and executive memo |

## Resume instructions (next technical session only)

```bash
cd ~/projects/cloud-guardrails-lab
source .venv/bin/activate
git branch --show-current
git status --short
git log -1 --oneline
cat .github/workflows/guardrails.yml
cat requirements-checkov.txt
```

Resume on the Module 1 feature branch. Integrate pinned scanner dependencies and regression suite, preserve broader source scan coverage, add fail-closed handling and safe evidence capture. Validate public artifact confidentiality and branch/environment protections before enabling deployment. No Azure apply, PR merge or policy enforcement change is authorized by this checkpoint.

## Documentation and governance follow-up

- Reconcile sandbox versus platform subscription references with actual hierarchy; keep both ADRs Proposed until acceptance criteria are satisfied.
- Review public repository exposure, `.gitignore`, naming drift, branch protections and PR description.
- Review Module 2 separately before claiming additional JIT results or accepting licensing/scope changes.
- Track open findings in [engineering-findings.md](engineering-findings.md); do not close based on fixture evidence alone.

The January 7 target is a planning objective, not a confirmed delivery forecast. Reassess remaining scope after CI validation.
