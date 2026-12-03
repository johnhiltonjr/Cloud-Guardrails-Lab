param([string]$RunbookPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'releases/v0.7.1/deploy-vm-jit-access-v0.7.1-HARD002.ps1'))
$ErrorActionPreference = 'Stop'
$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($RunbookPath,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
foreach ($name in @('Get-ApiFailureClassification','Get-AzureApiError','Stop-JitApiOperation','Invoke-JitRestRequest')) {
    $node = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name}, $true)
    if (-not $node) { throw "Missing function: $name" }
    . ([scriptblock]::Create($node.Extent.Text))
}
function Assert-Equal($Actual,$Expected,[string]$Name) {
    if ($Actual -ne $Expected) { throw "$Name expected '$Expected', got '$Actual'" }
}
# Local stub shadows Azure command; no Azure module or connection needed.
function Invoke-AzRestMethod { param($Method,$Path,$Uri,$Payload,$DefaultProfile,$ErrorAction)
    if ($script:MockThrow) { throw 'Simulated transport error' }
    $script:MockResponse
}
foreach ($case in @(@(400,'InvalidRequest',$false),@(401,'AuthenticationFailure',$false),@(403,'AuthorizationFailure',$false),@(404,'ResourceNotFound',$false),@(409,'Conflict',$false),@(429,'Throttling',$true),@(503,'ServiceUnavailable',$true),@(504,'GatewayTimeout',$true))) {
    $script:MockResponse = [pscustomobject]@{ StatusCode=$case[0]; Content='{"error":{"code":"TestCode","message":"Simulated error","details":[{"code":"field","message":"Invalid value"}]}}' }
    $caught = $false
    try { $null = Invoke-JitRestRequest -Method PUT -Path '/mock' -Payload '{}' -Context $null -Stage Deployment -AcceptedStatus @(200,201,202) }
    catch {
        $caught = $true; $f = $_.Exception.Data['JitApiFailure']
        if (-not $f) { throw }
        Assert-Equal $f.HttpStatus $case[0] 'HTTP status'
        Assert-Equal $f.Category $case[1] 'Category'
        Assert-Equal $f.Retryable $case[2] 'Retryable'
        Assert-Equal $f.ErrorCode 'TestCode' 'API code'
        Assert-Equal $f.Details[0].Code 'field' 'Details'
    }
    if (-not $caught) { throw 'Expected rejection' }
    Write-Output "PASS HTTP $($case[0])"
}
$script:MockResponse = [pscustomobject]@{StatusCode=200;Content='{}'}
$r = Invoke-JitRestRequest -Method GET -Path '/mock' -Context $null -Stage Verification -AcceptedStatus @(200,404)
Assert-Equal $r.StatusCode 200 'Accepted response'
Write-Output 'PASS accepted response'
$script:MockThrow = $true
$caught = $false
try { $null = Invoke-JitRestRequest -Method PUT -Path '/mock' -Context $null -Stage Deployment -AcceptedStatus @(200,201,202) }
catch { $caught = $true; $f=$_.Exception.Data['JitApiFailure']; if (-not $f) {throw}; Assert-Equal $f.HttpStatus $null 'Unknown status'; Assert-Equal $f.Category 'UnknownApiFailure' 'Transport category' }
if (-not $caught) {throw 'Expected transport failure'}
Write-Output 'PASS transport failure'
Write-Output 'All HARD-002 simulated tests passed. No Azure requests made.'
