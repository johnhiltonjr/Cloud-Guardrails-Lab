param([string]$RunbookPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'releases/v0.7.1/deploy-vm-jit-access-v0.7.1-HARD008.ps1'))
$ErrorActionPreference = 'Stop'
$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($RunbookPath,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$node = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-JITExecutionStatus'}, $true)
if (-not $node) { throw 'Missing classifier' }
. ([scriptblock]::Create($node.Extent.Text))
function New-Record {
    param([string]$Status='NonCompliant',[string]$Outcome='NotAttempted',[bool]$Eligible=$true,[string]$NetworkError='', $Configured=$false,[bool]$Verify=$false)
    [pscustomobject]@{ComplianceStatus=$Status;DeploymentResult=$Outcome;DeploymentEligible=$Eligible;NetworkError=$NetworkError;JITConfiguredAfter=$Configured;DeploymentVerificationRequired=$Verify}
}
function Check {
    param([string]$Name,$Actual,[string]$Expected,[string[]]$Reasons=@(),[int]$Limit=0,[int]$Threshold=0,[int]$Safety=0,[string[]]$Warnings=@())
    if ($Actual.Result -ne $Expected) { throw "$Name expected $Expected got $($Actual.Result)" }
    foreach ($r in $Reasons) { if ($r -notin $Actual.ExecutionReasonCodes) { throw "$Name missing reason $r" } }
    foreach ($w in $Warnings) { if ($w -notin $Actual.ExecutionWarnings) { throw "$Name missing warning $w" } }
    if ($Actual.DeferredDeploymentLimitCount -ne $Limit -or $Actual.DeferredFailureThresholdCount -ne $Threshold -or $Actual.DeferredSafetyStopCount -ne $Safety) { throw "$Name incorrect deferral counts" }
    Write-Output "PASS $Name"
}
$c=New-Record -Status Compliant -Outcome SkippedExistingJIT -Eligible $false -Configured $true
$n=New-Record
$d=New-Record -Outcome DeferredDeploymentLimit
$w=New-Record -Outcome SkippedIneligible -Eligible $false -NetworkError 'Test network failure'
$i=New-Record -Outcome SkippedIneligible -Eligible $false
$f=New-Record -Outcome RejectedByAPI
$t=New-Record -Outcome DeferredFailureThreshold
$s=New-Record -Outcome DeferredSafetyStop
$q=New-Record -Status VerificationRequired -Outcome VerificationRequired -Configured $null -Verify $true -Eligible $false
$b=New-Record -Outcome BlockedEligibility -Eligible $false
Check 'T01 compliant' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($c)) Success -Reasons ExecutionCompleted
Check 'T02 audit noncompliance' (Get-JITExecutionStatus -Mode Audit -Records @($n)) Success
Check 'T03 budget deferral' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($c,$d) -BatchDeferred 1) CompletedWithDeferrals -Reasons DeploymentLimitDeferred -Limit 1
Check 'T04 network failure' (Get-JITExecutionStatus -Mode Audit -Records @($w)) CompletedWithWarnings -Warnings NetworkValidationFailure
Check 'T05 ineligible VM' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($i)) CompletedWithWarnings -Warnings RemainingNonCompliantNotBudgetDeferred
Check 'T06 deployment failure' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($f) -DeploymentFailures 1) Failed -Reasons DeploymentFailure
Check 'T07 safety stop' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($s) -SafetyStop $true -BatchDeferred 1) Failed -Reasons SafetyStop -Safety 1
Check 'T08 failure threshold' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($t) -FailureThresholdReached $true -BatchDeferred 1) Failed -Reasons FailureThresholdReached -Threshold 1
Check 'T09 warning plus deferral' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($w,$d) -BatchDeferred 1) CompletedWithWarnings -Limit 1 -Warnings NetworkValidationFailure
Check 'T10 failure plus deferral' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($f,$d) -DeploymentFailures 1 -BatchDeferred 1) Failed -Limit 1 -Reasons @('DeploymentFailure','DeploymentLimitDeferred')
Check 'T11 inconsistent deferral count' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($d)) CompletedWithWarnings -Limit 1 -Warnings UnexpectedDeferralState
Check 'T12 uncertain write' (Get-JITExecutionStatus -Mode AutoRemediate -Records @($q)) Failed -Reasons DeploymentFailure -Warnings UnresolvedVerification
Check 'T13 blocked target' (Get-JITExecutionStatus -Mode Deploy -Records @($b)) Failed -Reasons BlockedDeployment
Check 'T14 targeted unrelated noncompliance' (Get-JITExecutionStatus -Mode Deploy -Records @($c,$n)) Success
Check 'T15 empty inventory' (Get-JITExecutionStatus -Records @()) Success
Write-Output 'All 15 HARD-008 execution-status simulations passed. No Azure requests made.'
