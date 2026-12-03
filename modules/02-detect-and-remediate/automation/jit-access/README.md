# Harbor & Pine — VM JIT Access Governance

**Module 02: Detect and Remediate | Development baseline v0.7.1-HARD008 | 2026-12-03**

Azure Automation PowerShell 7.4 runbook for discovering Defender for Cloud JIT policies, evaluating VM eligibility, safely creating missing policies, verifying new deployments, and reporting structured operational telemetry. Existing policies are preserved. This is a lab development baseline, not a production release.

## Layout

- `runbooks/deploy-vm-jit-access.ps1`: byte-identical copy of the HARD008 release.
- `tests/`: four standalone PowerShell test harnesses. Default paths point to their matching archived versions; no Azure calls are intended by the simulations.
- `releases/v0.7.1/`: original versioned source snapshots for HARD001, HARD002, HARD003, HARD004 and HARD008, plus SHA-256 manifest.
- `CHANGELOG.md`: development history and outstanding validation.

## Local simulation tests

From this `jit-access` directory using PowerShell 7:

```powershell
./tests/Test-HARD002.ps1
./tests/Test-HARD003.ps1
./tests/Test-HARD004.ps1
./tests/Test-HARD008.ps1
```

Expected case counts: 10, 12, 10, 15 (47 total). To check the current consolidated runbook instead of each historical release:

```powershell
$runbook = (Resolve-Path ./runbooks/deploy-vm-jit-access.ps1).Path
Get-ChildItem ./tests/Test-HARD*.ps1 | ForEach-Object { & $_.FullName -RunbookPath $runbook }
```

The latter is an additional integrated helper regression, not yet executed. Test harnesses parse and load selected functions, not the full remediation loop. Paths were adjusted during packaging; the test logic was retained.

## Azure lab runtime

Automation account: `aa-hp-security-scus-01`; runtime environment: `ps74-security-automation`. Module pins: Az.Accounts 5.5.5, Az.Compute 11.12.0, Az.Security 1.10.0, Az.Network 8.5.0. System-assigned managed identity, subscription Reader and lab-scoped JIT remediation permissions; least-privilege review pending. Defender for Servers P2 is checked at subscription level; per-VM entitlement review pending.

Import the main runbook as a draft and use Test pane. Start with Audit mode. Lab write scope is hardcoded in source to the existing sandbox subscription and `rg-hp-jit-lab-scus-01`; review before any portability changes. Do not schedule or publish for production.

| Parameter | Audit | AutoRemediate |
|---|---|---|
| SubscriptionId | Lab subscription ID | Same |
| ResourceGroupName | rg-hp-jit-lab-scus-01 | Same |
| Mode | Audit | AutoRemediate |
| EnableBatchRemediation | False | True |
| MaxDeployments | 1 | 4 for existing no-op regression |
| MaxDeploymentFailures | 1 | 1 |
| MaxRequestAccessDuration | PT3H | PT3H |
| WindowsSourceAddressPrefixes | Empty | ["10.40.10.0/27", "10.40.10.64/27"] |
| LinuxSourceAddressPrefixes | Empty | Same as Windows |
| TargetVMName, AllowedSourceAddressPrefixes, ExcludedVMResourceIds | Empty | Empty |

AutoRemediate can perform writes if eligible VMs exist; confirm inventory before execution. Targeted Deploy requires a named VM, MaxDeployments=1, batch authorization disabled, and an approved source profile. Windows TCP 3389/6516; Linux TCP 22. No automatic access initiation.

## Validation status

On December 3, 2026, 47 standalone cases passed across successive releases; four Audit and four AutoRemediate regressions passed. Final HARD008 Audit and AutoRemediate runs took 23.10 and 21.53 seconds respectively, with four existing policies, zero submitted/accepted writes, no warnings or safety stops. Coverage means policy presence, not effective enforcement. Existing JIT settings are not drift-checked yet.

Formal evidence collection is deferred until the Terraform rebuild. Live failure handling, actual deferrals, multi-VM writes, coverage improvement, connectivity/expiration, concurrency, exception governance and runtime reliability remain outstanding. No raw execution logs included in this package.

## Next releases

- v0.7.2: HARD007 drift detection (report only), HARD009 NSG conflict detection.
- v0.7.3: concurrency and bounded retry/reconciliation.
- v0.7.4: exceptions, effective licensing and least privilege.
- v0.7.5: runtime reliability and integrated regression.
- v0.8 / v0.9: Log Analytics/Sentinel and scheduling.
- v1.0: release candidate, Terraform rebuild and formal validation.
