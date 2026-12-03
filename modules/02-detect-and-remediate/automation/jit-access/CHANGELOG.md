# Changelog

## v0.7.1 — 2026-12-03 (development complete)

| Control | Changes | Development validation |
|---|---|---|
| HARD-001 | Duration normalization and exact PT3H validation | Audit with mixed-case duration and invalid parameter rejection |
| HARD-002 | Structured API errors, HTTP classification, centralized REST handler | 10 simulations; Audit and no-op AutoRemediate |
| HARD-003 | Deployment outcome classification, accepted-write tracking and job-level safety stop | 12 simulations; Audit and no-op AutoRemediate |
| HARD-004 | Fleet vs in-scope metrics, before/after snapshots, submitted writes and null denominators | 10 simulations; Audit and no-op AutoRemediate |
| HARD-008 | Execution status precedence, reason codes, warnings and separate deferral counts | 15 simulations; Audit and no-op AutoRemediate |

Latest baseline: `0.7.1-HARD008`. Final AutoRemediate regression: 4/4 existing JIT configurations preserved, zero submitted/accepted writes, `Success`, `ExecutionCompleted`, no warnings, 21.53 seconds.

Historical release sources are preserved byte-for-byte, including original headers (HARD003 has a stale HARD002 comment header; its runtime version is HARD003). The main runbook is a byte-identical copy of HARD008. Test files have only their default source paths changed and HARD002 filename capitalization standardized. Package paths have been checked, but PowerShell is not available in the packaging environment; rerun tests after extraction.

### Outstanding

Live failure/deferral handling, safety-stop activation in the remediation loop, uncertain write reconciliation, actual metric improvement, multi-VM writes and effective enforcement remain unvalidated for this release. Early fatal failures may not produce a structured final summary. Formal evidence collection is deferred.

## v0.6.0 — autonomous remediation (prior milestone)

Explicit batch authorization, per-OS source profiles, deterministic target ordering, bounded attempts and failure threshold, fresh eligibility checks, existing-policy preservation. Prior development validated one VM per batch; multiple writes in one execution remain deferred.

## v0.5.0 — unified Windows/Linux deployment (prior milestone)

OS-specific ports and post-write verification, targeted deployment and idempotency.
