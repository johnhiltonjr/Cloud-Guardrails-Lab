# Harbor & Pine Insurance — Negative Testing Report

## 1. Test Metadata

| Attribute | Value |
|---|---|
| Module | 01 — Guardrails as Code |
| Milestone | TM-04.5.7 |
| Test date | December 6, 2026 |
| Control | C-02 |
| Security check | CKV_AZURE_59 |
| Scanner version | Checkov 3.4.12 |
| Test method | Controlled fault injection |
| Overall result | PASS |

## 2. Objective

Validate that the automated security regression test runner rejects missing inputs, insufficient scan coverage, incorrect security configuration, and unexpected scanner behavior.

## 3. Test Results

| Test ID | Scenario | Expected Exit | Actual Exit | Result |
|---|---|---:|---:|---|
| TC-00 | Isolated baseline | 0 | 0 | PASS |
| TC-06 | Missing Terraform fixture | 1 | 1 | PASS |
| TC-07 | Empty Terraform fixture | 1 | 1 | PASS |
| TC-08 | Zero-resource scan | 1 | 1 | PASS |
| TC-09 | Incorrect security check selection | 1 | 1 | PASS |
| TC-10 | Unexpected security control result | 1 | 1 | PASS |

## 4. Observed Failure Conditions

### TC-06 and TC-07

The test runner rejected missing and empty Terraform fixtures before scanner execution.

Observed failure:

`[FAIL] Missing or empty test fixture: compliant`

### TC-08

Checkov returned exit code 0 without producing the expected nested scan summary. The test runner rejected the result.

Observed failure:

`[FAIL] Assertion failed: Expected passed check count`

### TC-09

The mandatory security check was replaced with CKV_AZURE_35. The scanner returned an unexpected exit code, resulting in rejection.

Observed failure:

`[FAIL] Unexpected exit code for noncompliant`

### TC-10

The noncompliant fixture was replaced with a compliant configuration while retaining the approved security check.

Observed failure:

`[FAIL] Unexpected exit code for noncompliant`

## 5. Engineering Findings

### Test Contamination

The initial TC-10 execution contained two simultaneous faults because the configuration modification from TC-09 had not been restored.

The initial result was classified as inconclusive.

Corrective actions:

- Restored the approved scanner configuration.
- Verified both original fixtures.
- Reexecuted the isolated baseline.
- Confirmed all baseline tests passed.
- Repeated TC-10 with one controlled fault.
- Restored the modified fixture.

Disposition: Resolved.

## 6. Proposed Engineering Standard

HPI-DEVSECOPS-006 — Security Test Isolation

Security fault-injection tests must execute in isolated environments. Baseline integrity must be verified between independent test cases.

## 7. Residual Limitations

- Negative tests are currently manually orchestrated.
- Incorrect check selection was rejected through exit-code validation rather than direct negative testing of the check-ID assertion.
- Production Terraform scan coverage requires separate validation.
- GitHub Actions enforcement has not yet been implemented.
- Additional organizational security controls require independent regression testing.

## 8. Conclusion

All six planned test scenarios produced their expected outcomes. The local regression test runner demonstrated appropriate rejection of the tested invalid inputs and unexpected scanner behavior.

The implementation is ready to proceed to CI integration and end-to-end validation.
