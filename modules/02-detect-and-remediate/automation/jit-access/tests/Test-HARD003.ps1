param([string]$RunbookPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'releases/v0.7.1/deploy-vm-jit-access-v0.7.1-HARD003.ps1'))
$ErrorActionPreference = 'Stop'
$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($RunbookPath,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in @('Get-JitDeploymentOutcome','Get-ApiFailureClassification','Get-AzureApiError','Stop-JitApiOperation','Invoke-JitRestRequest')) {
    $node = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name}, $true)
    if (-not $node) { throw "Missing function: $name" }
    . ([scriptblock]::Create($node.Extent.Text))
}
function Assert-Equal($Actual,$Expected,[string]$Name) {
    if ($Actual -ne $Expected) { throw "$Name expected '$Expected', got '$Actual'" }
}
$cases = @(
    @{Name='T01 HTTP 400'; Phase='Deployment'; Http=400; Accepted=$false; Verified=$false; Result='RejectedByAPI'; Stop=$false; Configured=$false},
    @{Name='T02 HTTP 403'; Phase='Deployment'; Http=403; Accepted=$false; Verified=$false; Result='RejectedByAPI'; Stop=$true; Configured=$false},
    @{Name='T03 preflight failure'; Phase='Preflight'; Http=$null; Accepted=$false; Verified=$false; Result='BlockedPreflight'; Stop=$false; Configured=$false},
    @{Name='T04 HTTP 504'; Phase='Deployment'; Http=504; Accepted=$false; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null},
    @{Name='T05 transport failure'; Phase='Deployment'; Http=$null; Accepted=$false; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null},
    @{Name='T06 accepted then verification failure'; Phase='Verification'; Http=403; Accepted=$true; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null},
    @{Name='T07 verified success'; Phase='Verification'; Http=200; Accepted=$true; Verified=$true; Result='DeployedAndVerified'; Stop=$false; Configured=$true},
    @{Name='Preflight authorization failure'; Phase='Preflight'; Http=401; Accepted=$false; Verified=$false; Result='BlockedPreflight'; Stop=$true; Configured=$false},
    @{Name='HTTP 409 conflict'; Phase='Deployment'; Http=409; Accepted=$false; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null},
    @{Name='HTTP 429 throttling'; Phase='Deployment'; Http=429; Accepted=$false; Verified=$false; Result='RejectedByAPI'; Stop=$false; Configured=$false},
    @{Name='Verification timeout'; Phase='Verification'; Http=$null; Accepted=$true; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null},
    @{Name='Accepted write overrides rejection'; Phase='Deployment'; Http=400; Accepted=$true; Verified=$false; Result='VerificationRequired'; Stop=$true; Configured=$null}
)
foreach ($case in $cases) {
    $r = Get-JitDeploymentOutcome -Phase $case.Phase -HttpStatus $case.Http -WriteAccepted $case.Accepted -Verified $case.Verified
    Assert-Equal $r.Result $case.Result "$($case.Name) result"
    Assert-Equal $r.SafetyStop $case.Stop "$($case.Name) safety stop"
    Assert-Equal $r.JITConfiguredAfter $case.Configured "$($case.Name) configured"
    Assert-Equal $r.VerificationRequired ($case.Result -eq 'VerificationRequired') "$($case.Name) verification"
    Write-Output "PASS $($case.Name)"
}
Write-Output 'All 12 HARD-003 outcome simulations passed. No Azure requests made.'
