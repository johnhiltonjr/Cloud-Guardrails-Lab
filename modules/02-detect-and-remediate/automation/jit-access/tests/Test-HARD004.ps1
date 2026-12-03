param([string]$RunbookPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'releases/v0.7.1/deploy-vm-jit-access-v0.7.1-HARD004.ps1'))
$ErrorActionPreference = 'Stop'
$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($RunbookPath,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in @('Get-JITMetricPercent','Get-JITComplianceMetrics')) {
    $node = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name}, $true)
    if (-not $node) { throw "Missing function: $name" }
    . ([scriptblock]::Create($node.Extent.Text))
}
function New-Record {
    param($Before=$false,$After=$false,[string]$Status='NonCompliant',[bool]$Excluded=$false,[bool]$Supported=$true,[bool]$Eligible=$true,[bool]$Submitted=$false,[bool]$Accepted=$false)
    [pscustomobject]@{ JITConfiguredBefore=$Before; JITConfiguredAfter=$After; ComplianceStatus=$Status; Excluded=$Excluded; SupportedOS=$Supported; DeploymentEligible=$Eligible; DeploymentWriteSubmitted=$Submitted; DeploymentWriteAccepted=$Accepted; DeploymentVerificationRequired=($Status -eq 'VerificationRequired') }
}
function Check($Name,$Metrics,$Expected) {
    foreach ($key in $Expected.Keys) {
        if ($null -eq $Metrics.PSObject.Properties[$key]) { throw "Missing metric $key" }
        $actual = $Metrics.$key; $want = $Expected[$key]
        if (($null -eq $want -and $null -ne $actual) -or ($null -ne $want -and ($null -eq $actual -or $actual -ne $want))) { throw "$Name $key expected '$want', got '$actual'" }
    }
    Write-Output "PASS $Name"
}
$c = New-Record -Before $true -After $true -Status Compliant -Eligible $false
$n = New-Record
$x = New-Record -Before $true -After $true -Status Excluded -Excluded $true -Eligible $false
$u = New-Record -Status Unsupported -Supported $false -Eligible $false
$q = New-Record -After $null -Status VerificationRequired -Eligible $false -Submitted $true
$d = New-Record -After $true -Status Compliant -Eligible $false -Submitted $true -Accepted $true
Check 'T01 fully compliant' (Get-JITComplianceMetrics -Records @($c,$c)) @{FleetJITCoverageAfterPercent=100; InScopeCompliancePercent=100; FleetJITUnknownAfter=0}
Check 'T02 mixed fleet' (Get-JITComplianceMetrics -Records @($c,$n)) @{FleetJITCoverageAfterPercent=50; InScopeCompliancePercent=50; RemediationEligibilityRatePercent=100}
Check 'T03 excluded with JIT' (Get-JITComplianceMetrics -Records @($x,$n)) @{FleetJITCoverageAfterPercent=50; InScopeCompliancePercent=0; ExceptionRatePercent=50}
Check 'T04 unsupported OS' (Get-JITComplianceMetrics -Records @($c,$u)) @{FleetJITCoverageAfterPercent=50; InScopeCompliancePercent=100; UnsupportedRatePercent=50}
Check 'T05 unknown outcome' (Get-JITComplianceMetrics -Records @($c,$q)) @{FleetJITUnknownAfter=1; FleetJITAbsentAfter=0; VerificationBacklog=1; FleetJITCoverageAfterPercent=50; InScopeCompliancePercent=50}
Check 'T06 empty inventory' (Get-JITComplianceMetrics -Records @()) @{TotalVMs=0; FleetJITCoverageAfterPercent=$null; InScopeCompliancePercent=$null; ExceptionRatePercent=$null; FleetJITCoverageImprovementPoints=$null}
Check 'T07 zero attempts' (Get-JITComplianceMetrics -Records @($c)) @{RemediationSuccessRatePercent=$null; WriteAcceptanceRatePercent=$null; RemediationEligibilityRatePercent=$null}
Check 'T08 verified improvement' (Get-JITComplianceMetrics -Records @($c,$d) -DeploymentAttempts 1 -DeploymentSuccesses 1) @{FleetJITCoverageBeforePercent=50; FleetJITCoverageAfterPercent=100; FleetJITCoverageImprovementPoints=50; RemediationSuccessRatePercent=100; WriteAcceptanceRatePercent=100}
Check 'T09 partial failure' (Get-JITComplianceMetrics -Records @($d,$q,$n) -DeploymentAttempts 3 -DeploymentSuccesses 1) @{RemediationSuccessRatePercent=33.33; WriteAcceptanceRatePercent=50; WriteRequestsSubmitted=2; WriteRequestsAccepted=1; VerificationBacklog=1}
$both = New-Record -Status Excluded -Excluded $true -Supported $false -Eligible $false
Check 'T10 overlapping exclusion and unsupported' (Get-JITComplianceMetrics -Records @($both)) @{ExcludedVMs=1; UnsupportedVMs=0; InScopeVMs=0; InScopeCompliancePercent=$null}
Write-Output 'All 10 HARD-004 metric simulations passed. No Azure requests made.'
