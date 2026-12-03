# ============================================================
# Harbor & Pine Security Automation
# Runbook: deploy-vm-jit-access
# Version: 0.7.1 HARD-008
# Runtime: PowerShell 7.4
#
# Capabilities:
#   - Discover Azure virtual machines
#   - Inventory existing Defender for Cloud JIT policies
#   - Evaluate preliminary remediation eligibility
#   - Preserve existing JIT configurations
#   - Deploy JIT to a selected VM or an explicitly authorized batch
#   - Verify deployment and generate structured evidence
#
# Default Mode: Audit
# ============================================================

param (
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,

    [string]$ResourceGroupName = "rg-hp-jit-lab-scus-01",

    [ValidateSet("Audit", "Deploy", "AutoRemediate")]
    [string]$Mode = "Audit",

    [string]$TargetVMName,

    [string[]]$AllowedSourceAddressPrefixes = @(),

    [string[]]$WindowsSourceAddressPrefixes = @(),

    [string[]]$LinuxSourceAddressPrefixes = @(),

    [bool]$EnableBatchRemediation = $false,

    [ValidateRange(1, 10)]
    [int]$MaxDeploymentFailures = 1,

    [ValidateSet("PT1H", "PT2H", "PT3H", "PT4H")]
    [string]$MaxRequestAccessDuration = "PT3H",

    [ValidateRange(1, 10)]
    [int]$MaxDeployments = 1,

    [string[]]$ExcludedVMResourceIds = @()
)


$ErrorActionPreference = "Stop"

$RunbookVersion = "0.7.1-HARD008"
$ExecutionId = [guid]::NewGuid().ToString()
$StartTime = Get-Date

$DeploymentAttempts = 0
$DeploymentSuccesses = 0
$DeploymentFailures = 0
$WriteRequestsAccepted = 0
$SelectedTargets = 0
$BatchDeferred = 0
$SafetyStop = $false
$SafetyStopReason = $null


# ============================================
# HARD-001 - Parameter Normalization
# ============================================

$OriginalDuration = $MaxRequestAccessDuration

$Mode = $Mode.Trim()

$MaxRequestAccessDuration = (
    $MaxRequestAccessDuration.Trim().ToUpperInvariant()
)

Write-Output "[PARAMETER VALIDATION]"
Write-Output "Execution Mode: $Mode"
Write-Output "Supplied Duration: $OriginalDuration"
Write-Output "Normalized Duration: $MaxRequestAccessDuration"

if ($MaxRequestAccessDuration -cne 'PT3H') {
    throw "Unsupported JIT duration. Approved duration: PT3H."
}

Write-Output "Parameter validation: Passed"
# ============================================
# Existing runbook initialization
# ============================================

# Continue with the existing script

# ============================================================
# 01 - Execution Information
# ============================================================

Write-Output "============================================"
Write-Output " Harbor & Pine - VM JIT Access Governance"
Write-Output "============================================"
Write-Output "Runbook Version: $RunbookVersion"
Write-Output "Execution Mode: $Mode"
Write-Output "Execution ID: $ExecutionId"
Write-Output "Start Time: $($StartTime.ToUniversalTime())"
Write-Output "Resource Group: $ResourceGroupName"
Write-Output "Target VM: $TargetVMName"
Write-Output "Maximum Deployments: $MaxDeployments"

# ============================================================
# 02 - Deployment Safety Controls
# ============================================================

# Validate all requested source profiles before any write.
function Assert-RestrictedSourcePrefixes {
    param ([string[]]$Prefixes)

    if ($Prefixes.Count -eq 0) {
        throw "At least one approved source IPv4 address or CIDR is required."
    }
    foreach ($prefix in $Prefixes) {
        if ($prefix -notmatch '^(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?:/[0-9]{1,2})?$') {
            throw "Invalid or unrestricted source address: $prefix"
        }
        $parts = $prefix.Split('/')
        $octets = $parts[0].Split('.')
        foreach ($octet in $octets) {
            if ([int]$octet -gt 255 -or ($octet.Length -gt 1 -and $octet.StartsWith('0'))) {
                throw "Invalid IPv4 octet in $prefix"
            }
        }
        if ($parts[0] -eq '0.0.0.0') {
            throw "Unspecified IPv4 address is prohibited: $prefix"
        }
        if ($parts.Count -eq 2) {
            $length = [int]$parts[1]
            if ($length -lt 1 -or $length -gt 32) {
                throw "Invalid or unrestricted CIDR: $prefix"
            }
            # Reject host bits to avoid ambiguous network definitions.
            $address = [uint64]0
            foreach ($octet in $octets) {
                $address = ($address * 256) + [int]$octet
            }
            $blockSize = [uint64][math]::Pow(2, 32 - $length)
            if (($address % $blockSize) -ne 0) {
                throw "CIDR must use its canonical network address: $prefix"
            }
        }
    }
}

if ($Mode -eq "Deploy") {
    if ([string]::IsNullOrWhiteSpace($TargetVMName)) {
        throw "Deploy mode requires an explicit TargetVMName."
    }
    if ($MaxDeployments -ne 1 -or $EnableBatchRemediation) {
        throw "Targeted Deploy requires MaxDeployments=1 and batch authorization disabled."
    }
    if ($AllowedSourceAddressPrefixes.Count -gt 0) {
        if ($WindowsSourceAddressPrefixes.Count -gt 0 -or $LinuxSourceAddressPrefixes.Count -gt 0) {
            throw "Use either the legacy targeted source parameter or OS profiles, not both."
        }
        Assert-RestrictedSourcePrefixes -Prefixes $AllowedSourceAddressPrefixes
    }
    else {
        if ($WindowsSourceAddressPrefixes.Count -eq 0 -and $LinuxSourceAddressPrefixes.Count -eq 0) {
            throw "Deploy mode requires a source profile."
        }
        if ($WindowsSourceAddressPrefixes.Count -gt 0) {
            Assert-RestrictedSourcePrefixes -Prefixes $WindowsSourceAddressPrefixes
        }
        if ($LinuxSourceAddressPrefixes.Count -gt 0) {
            Assert-RestrictedSourcePrefixes -Prefixes $LinuxSourceAddressPrefixes
        }
    }
}
elseif ($Mode -eq "AutoRemediate") {
    if (-not $EnableBatchRemediation) {
        throw "AutoRemediate requires EnableBatchRemediation=True."
    }
    if (-not [string]::IsNullOrWhiteSpace($TargetVMName)) {
        throw "AutoRemediate requires TargetVMName to be empty."
    }
    if ($AllowedSourceAddressPrefixes.Count -gt 0) {
        throw "AutoRemediate requires separate Windows and Linux source profiles."
    }
    Assert-RestrictedSourcePrefixes -Prefixes $WindowsSourceAddressPrefixes
    Assert-RestrictedSourcePrefixes -Prefixes $LinuxSourceAddressPrefixes
}

function Get-RemediationSourceProfile {
    param ([string]$OperatingSystem)
    if ($Mode -eq 'Deploy' -and $AllowedSourceAddressPrefixes.Count -gt 0) {
        return $AllowedSourceAddressPrefixes
    }
    switch ($OperatingSystem) {
        'Windows' { return $WindowsSourceAddressPrefixes }
        'Linux'   { return $LinuxSourceAddressPrefixes }
        default   { throw "Unsupported OS: $OperatingSystem" }
    }
}

# ============================================================
# 03 - Module Validation
# ============================================================

$requiredModules = [ordered]@{
    "Az.Accounts" = "5.5.5"
    "Az.Compute"  = "11.12.0"
    "Az.Security" = "1.10.0"
    "Az.Network"  = "8.5.0"
}

foreach ($module in $requiredModules.Keys) {

    try {

        Import-Module `
            -Name $module `
            -RequiredVersion $requiredModules[$module] `
            -ErrorAction Stop

        $loadedModule = Get-Module $module |
            Select-Object -First 1

        Write-Output (
            "Module loaded: $module " +
            "$($loadedModule.Version)"
        )
    }
    catch {

        throw (
            "Module initialization failed: $module. " +
            $_.Exception.Message
        )
    }
}

# ============================================================
# 04 - Managed Identity Authentication
# ============================================================

Write-Output "`n[AUTHENTICATION]"

Disable-AzContextAutosave -Scope Process | Out-Null

$context = (Connect-AzAccount -Identity).Context

$context = Set-AzContext `
    -SubscriptionId $SubscriptionId `
    -DefaultProfile $context

if ($context.Subscription.Id -ne $SubscriptionId) {
    throw "Subscription context validation failed."
}

# Lab-only scope protection

if (
    $Mode -ne "Audit" -and
    (
        $context.Subscription.Id -ne
        "e4b863f1-4645-4fe1-bdd6-eaae8a81e8b6" -or
        $ResourceGroupName -ne "rg-hp-jit-lab-scus-01"
    )
) {
    throw "Deployment is restricted to the approved personal lab."
}

Write-Output "Authentication successful."
Write-Output "Subscription: $($context.Subscription.Name)"
Write-Output "Subscription ID: $SubscriptionId"

# ============================================================
# 05 - Defender for Servers Licensing
# ============================================================

Write-Output "`n[DEFENDER LICENSING]"

$pricing = Get-AzSecurityPricing `
    -Name "VirtualMachines" `
    -DefaultProfile $context

$planEnabled = (
    $pricing.PricingTier -eq "Standard" -and
    $pricing.SubPlan -eq "P2"
)

Write-Output "Defender Pricing Tier: $($pricing.PricingTier)"
Write-Output "Defender SubPlan: $($pricing.SubPlan)"
Write-Output "Subscription Defender P2: $planEnabled"

if ($Mode -ne "Audit" -and -not $planEnabled) {
    throw "Deployment blocked. Defender for Servers P2 not confirmed."
}

# ============================================================
# 06 - JIT Inventory Function
# ============================================================

# ============================================================
# HARD-002 - Structured REST failure information
# ============================================================
function Get-ApiFailureClassification {
    param ([Nullable[int]]$HttpStatus)
    $category = switch ($HttpStatus) {
        400 { 'InvalidRequest' }
        401 { 'AuthenticationFailure' }
        403 { 'AuthorizationFailure' }
        404 { 'ResourceNotFound' }
        409 { 'Conflict' }
        429 { 'Throttling' }
        500 { 'InternalServerError' }
        502 { 'BadGateway' }
        503 { 'ServiceUnavailable' }
        504 { 'GatewayTimeout' }
        default { 'UnknownApiFailure' }
    }
    [PSCustomObject]@{
        Category = $category
        Retryable = ($HttpStatus -in @(429, 500, 502, 503, 504))
        DefinitiveRejection = ($HttpStatus -in @(400, 401, 403, 404, 429))
    }
}

function Get-AzureApiError {
    param ($Response, [System.Management.Automation.ErrorRecord]$ErrorRecord)
    $status = $null
    $body = $null
    $message = 'Azure API request failed.'
    if ($null -ne $Response) {
        if ($null -ne $Response.StatusCode) { $status = [int]$Response.StatusCode }
        $body = [string]$Response.Content
    }
    elseif ($null -ne $ErrorRecord) {
        $message = $ErrorRecord.Exception.Message
        $body = $ErrorRecord.ErrorDetails.Message
        $exception = $ErrorRecord.Exception
        while ($null -ne $exception) {
            if ($null -ne $exception.Response -and $null -ne $exception.Response.StatusCode) {
                $status = [int]$exception.Response.StatusCode
                break
            }
            $exception = $exception.InnerException
        }
    }
    $code = $null
    $details = @()
    if (-not [string]::IsNullOrWhiteSpace($body)) {
        try {
            $parsed = ConvertFrom-Json -InputObject $body -ErrorAction Stop
            $apiError = if ($parsed.error) { $parsed.error } else { $parsed }
            if ($apiError.code) { $code = [string]$apiError.code }
            if ($apiError.message) { $message = [string]$apiError.message }
            $details = @($apiError.details | Where-Object { $null -ne $_ } | ForEach-Object {
                [PSCustomObject]@{ Code = $_.code; Message = $_.message; Target = $_.target }
            })
        }
        catch { if ($null -ne $Response) { $message = 'Azure returned an unparseable error response.' } }
    }
    $classification = Get-ApiFailureClassification -HttpStatus $status
    [PSCustomObject]@{
        HttpStatus = $status
        ErrorCode = $code
        Message = $message
        Details = $details
        Category = $classification.Category
        Retryable = $classification.Retryable
        DefinitiveRejection = $classification.DefinitiveRejection
    }
}

function Stop-JitApiOperation {
    param ([string]$Stage, $Response, [System.Management.Automation.ErrorRecord]$ErrorRecord)
    $failure = Get-AzureApiError -Response $Response -ErrorRecord $ErrorRecord
    $exception = [System.InvalidOperationException]::new("JIT $Stage failed: $($failure.Message)")
    $exception.Data['JitApiFailure'] = $failure
    $exception.Data['JitApiStage'] = $Stage
    throw $exception
}

function Invoke-JitRestRequest {
    param ([string]$Method, [string]$Path, [string]$Uri, [string]$Payload, $Context,
           [string]$Stage, [int[]]$AcceptedStatus)
    $argsMap = @{ Method = $Method; DefaultProfile = $Context; ErrorAction = 'Stop' }
    if ($Path) { $argsMap.Path = $Path } else { $argsMap.Uri = $Uri }
    if ($PSBoundParameters.ContainsKey('Payload')) { $argsMap.Payload = $Payload }
    try { $response = Invoke-AzRestMethod @argsMap }
    catch { Stop-JitApiOperation -Stage $Stage -ErrorRecord $_ }
    if ($response.StatusCode -notin $AcceptedStatus) {
        Stop-JitApiOperation -Stage $Stage -Response $response
    }
    return $response
}

# HARD-003 - Classify failures by write phase, not HTTP status alone.
function Get-JitDeploymentOutcome {
    param (
        [ValidateSet('Preflight','Deployment','Verification')][string]$Phase,
        [Nullable[int]]$HttpStatus,
        [bool]$WriteAccepted = $false,
        [bool]$Verified = $false
    )
    $authFailure = $HttpStatus -in @(401,403)
    $stop = $authFailure
    $unknown = $false
    if ($WriteAccepted -and $Verified) {
        $result = 'DeployedAndVerified'; $status = 'Compliant'; $configured = $true
        $action = 'NoFurtherAction'
    }
    elseif ($WriteAccepted -or $Phase -eq 'Verification') {
        $result = 'VerificationRequired'; $unknown = $true
    }
    elseif ($Phase -eq 'Preflight') {
        $result = 'BlockedPreflight'; $status = 'NonCompliant'; $configured = $false
        $action = 'ReviewPreflight'
    }
    elseif ($HttpStatus -in @(400,401,403,404,429)) {
        $result = 'RejectedByAPI'; $status = 'NonCompliant'; $configured = $false
        $action = 'ReviewBeforeRetry'
    }
    else {
        $result = 'VerificationRequired'; $unknown = $true
    }
    if ($unknown) {
        $status = 'VerificationRequired'; $configured = $null
        $action = 'ReconcileBeforeRetry'; $stop = $true
    }
    [PSCustomObject]@{
        Result = $result; ComplianceStatus = $status; JITConfiguredAfter = $configured
        RecommendedAction = $action; VerificationRequired = $unknown
        SafetyStop = $stop
        SafetyStopReason = $(if ($authFailure) { 'AuthenticationOrAuthorizationFailure' }
                             elseif ($unknown) { 'UncertainWriteOutcome' } else { $null })
    }
}

function Get-JITInventory {

    param (
        [Parameter(Mandatory)]
        [string]$SubscriptionId,

        [Parameter(Mandatory)]
        $Context
    )

    $policies = @()
    $visitedPages = @{}

    $uri = (
        "https://management.azure.com/subscriptions/" +
        "$SubscriptionId/providers/Microsoft.Security/" +
        "jitNetworkAccessPolicies?api-version=2020-01-01"
    )

    do {

        if ($visitedPages.ContainsKey($uri)) {
            throw "Repeated JIT pagination URL detected."
        }

        $visitedPages[$uri] = $true

        $parsedUri = [uri]$uri

        if (
            $parsedUri.Scheme -ne "https" -or
            $parsedUri.Host -ne "management.azure.com"
        ) {
            throw "Unexpected JIT API endpoint."
        }

        $response = Invoke-JitRestRequest -Method GET -Uri $uri -Context $Context `
            -Stage Inventory -AcceptedStatus @(200)

        $page = $response.Content | ConvertFrom-Json

        if (
            $null -eq $page -or
            $page.PSObject.Properties.Name -notcontains "value" -or
            $null -eq $page.value
        ) {
            throw "Invalid JIT inventory response."
        }

        $policies += @($page.value)

        $uri = $page.nextLink

    } while ($uri)

    return $policies
}

# ============================================================
# 07 - Build JIT VM Lookup
# ============================================================

function Get-JITVMLookup {

    param (
        [AllowEmptyCollection()]
        [array]$Policies
    )

    $lookup = @{}

    foreach ($policy in $Policies) {

        if ($null -eq $policy.properties.virtualMachines) {
            throw "Invalid virtualMachines property in JIT inventory."
        }

        foreach ($jitVM in $policy.properties.virtualMachines) {

            if ([string]::IsNullOrWhiteSpace($jitVM.id)) {
                throw "Missing VM resource ID in JIT inventory."
            }

            $lookup[$jitVM.id.ToLowerInvariant()] = $policy
        }
    }

    return $lookup
}

# ============================================================
# 08 - Network Eligibility Function
# ============================================================

function Test-VMNetworkEligibility {

    param (
        [Parameter(Mandatory)]
        $VM,

        [Parameter(Mandatory)]
        $Context
    )

    $nsgIds = @()
    $subnetIds = @()
    $nicCount = 0
    $unprotectedNicCount = 0

    foreach ($nicReference in $VM.NetworkProfile.NetworkInterfaces) {

        if ([string]::IsNullOrWhiteSpace($nicReference.Id)) {
            throw "Invalid NIC reference."
        }

        $nicCount++

        $nicParts = $nicReference.Id.Split("/")

        $nic = Get-AzNetworkInterface `
            -ResourceGroupName $nicParts[4] `
            -Name $nicParts[-1] `
            -DefaultProfile $Context

        if ($null -eq $nic) {
            throw "Unable to retrieve network interface."
        }

        $nicHasNSG = $false

        if ($nic.NetworkSecurityGroup.Id) {

            $nsgIds += $nic.NetworkSecurityGroup.Id

            $nicHasNSG = $true
        }

        $allIPConfigsProtected = $true

        if (@($nic.IpConfigurations).Count -eq 0) {
            throw "NIC has no IP configurations."
        }

        foreach ($ipConfig in $nic.IpConfigurations) {

            if (-not $ipConfig.Subnet.Id) {
                throw "Missing subnet reference."
            }

            $subnetId = $ipConfig.Subnet.Id

            $subnetIds += $subnetId

            $subnetParts = $subnetId.Split("/")

            $vnet = Get-AzVirtualNetwork `
                -ResourceGroupName $subnetParts[4] `
                -Name $subnetParts[8] `
                -DefaultProfile $Context

            $subnet = $vnet.Subnets |
                Where-Object Name -eq $subnetParts[-1]

            if ($null -eq $subnet) {
                throw "Unable to locate subnet: $subnetId"
            }

            $subnetHasNSG = $false

            if ($subnet.NetworkSecurityGroup.Id) {

                $nsgIds += $subnet.NetworkSecurityGroup.Id

                $subnetHasNSG = $true
            }

            if (-not ($nicHasNSG -or $subnetHasNSG)) {

                $allIPConfigsProtected = $false
            }
        }

        if (-not $allIPConfigsProtected) {

            $unprotectedNicCount++
        }
    }

    $nsgIds = @($nsgIds | Sort-Object -Unique)
    $subnetIds = @($subnetIds | Sort-Object -Unique)

    return [PSCustomObject]@{

        HasNSG = ($nsgIds.Count -gt 0)

        AllNICsProtected = (
            $nicCount -gt 0 -and
            $unprotectedNicCount -eq 0
        )

        NICCount = $nicCount

        UnprotectedNICCount = $unprotectedNicCount

        NSGCount = $nsgIds.Count

        NSGResourceIds = $nsgIds

        SubnetResourceIds = $subnetIds
    }
}

# ============================================================
# 09 - Verify NSGs Are Dedicated to the Target VM
# ============================================================

function Test-DedicatedNSG {

    param (
        [Parameter(Mandatory)]
        $VM,

        [Parameter(Mandatory)]
        $Network,

        [Parameter(Mandatory)]
        $Context
    )

    $targetNicIds = @(
        $VM.NetworkProfile.NetworkInterfaces |
            ForEach-Object { $_.Id }
    )

    foreach ($nsgId in $Network.NSGResourceIds) {

        $parts = $nsgId.Split("/")

        $nsg = Get-AzNetworkSecurityGroup `
            -ResourceGroupName $parts[4] `
            -Name $parts[-1] `
            -DefaultProfile $Context

        if ($null -eq $nsg) {
            throw "Unable to retrieve NSG: $nsgId"
        }

        # Block subnet-level NSGs in this initial deployment
        # version because they may affect additional VMs.

        if (@($nsg.Subnets | Where-Object { $_.Id }).Count -gt 0) {
            return $false
        }

        foreach ($nic in $nsg.NetworkInterfaces) {

            if ($nic.Id -and $nic.Id -notin $targetNicIds) {
                return $false
            }
        }

        $associatedTargetNICs = @(
            $nsg.NetworkInterfaces |
                Where-Object { $_.Id -in $targetNicIds }
        )

        if ($associatedTargetNICs.Count -eq 0) {
            return $false
        }
    }

    return $true
}



# ============================================================
# OS-Specific JIT Configuration Profiles
# ============================================================

function Get-JITPortProfile {

    param (
        [Parameter(Mandatory)]
        [ValidateSet("Windows", "Linux")]
        [string]$OperatingSystem
    )

    switch ($OperatingSystem) {

        "Windows" {
            return @(3389, 6516)
        }

        "Linux" {
            return @(22)
        }

        default {
            throw "Unsupported operating system: $OperatingSystem"
        }
    }
}

# ============================================================
# 10 - Unified Windows and Linux JIT Deployment
# ============================================================

function New-VMJITConfiguration {

    param (
        [Parameter(Mandatory)]
        $VM,

        [Parameter(Mandatory)]
        [string[]]$SourcePrefixes,

        [Parameter(Mandatory)]
        [string]$AccessDuration,

        [Parameter(Mandatory)]
        [string]$SubscriptionId,

        [Parameter(Mandatory)]
        $Context,

        [Parameter(Mandatory)]
        [hashtable]$OperationState
    )

    # Determine the operating system.

    $os = [string]$VM.StorageProfile.OsDisk.OsType

    if ($os -notin @("Windows", "Linux")) {
        throw "Unsupported operating system: $os"
    }

    $expectedPorts = @(
        Get-JITPortProfile -OperatingSystem $os
    )

    # Refresh inventory before deployment.

    $freshPolicies = @(
        Get-JITInventory `
            -SubscriptionId $SubscriptionId `
            -Context $Context
    )

    $freshLookup = Get-JITVMLookup `
        -Policies $freshPolicies

    $normalizedVMId = $VM.Id.ToLowerInvariant()

    if ($freshLookup.ContainsKey($normalizedVMId)) {

        return [PSCustomObject]@{
            Action = "SkipExistingJIT"
            PolicyName = $freshLookup[$normalizedVMId].name
            OperatingSystem = $os
            ExpectedPorts = $expectedPorts
            HttpStatus = $null
            WriteAccepted = $false
            ResourceId = $freshLookup[$normalizedVMId].id
        }
    }

    # Generate deterministic JIT policy name.

    $bytes = [System.Text.Encoding]::UTF8.GetBytes(
        $normalizedVMId
    )

    $hashBytes = [System.Security.Cryptography.SHA256]::HashData(
        $bytes
    )

    $hash = [Convert]::ToHexString(
        $hashBytes
    ).ToLowerInvariant().Substring(0, 12)

    $jitPolicyName = "hp-jit-$hash"

    if (($jitPolicyName.Length + $VM.Name.Length) -gt 56) {
        throw "Combined VM and JIT policy name exceeds lab safety limit."
    }

    $location = $VM.Location
    $resourceGroup = $VM.ResourceGroupName

    $policyPath = (
        "/subscriptions/$SubscriptionId/" +
        "resourceGroups/$resourceGroup/" +
        "providers/Microsoft.Security/" +
        "locations/$location/" +
        "jitNetworkAccessPolicies/$jitPolicyName"
    )

    $uri = "${policyPath}?api-version=2020-01-01"

    # Prevent accidental overwrite.

    $existing = Invoke-JitRestRequest -Method GET -Path $uri -Context $Context `
        -Stage PolicyAbsence -AcceptedStatus @(200, 404)

    if ($existing.StatusCode -eq 200) {
        throw "JIT policy name already exists. Refusing to overwrite."
    }

    if ($existing.StatusCode -ne 404) {
        throw (
            "Unable to confirm JIT policy absence: " +
            "$($existing.StatusCode)"
        )
    }

    # Generate OS-specific management port configuration.

    $ports = @(foreach ($port in $expectedPorts) {

        @{
            number = [int]$port
            protocol = "TCP"
            allowedSourceAddressPrefixes = @($SourcePrefixes)
            maxRequestAccessDuration = $AccessDuration
        }
    })

    $payload = @{
        kind = "Basic"
        properties = @{
            virtualMachines = @(
                @{
                    id = $VM.Id
                    ports = $ports
                }
            )
        }
    }

    $body = $payload | ConvertTo-Json -Depth 20

    Write-Verbose "Operating system: $os"
    Write-Verbose "JIT policy: $jitPolicyName"
    Write-Verbose "Management ports: $($expectedPorts -join ',')"

    # Deploy Microsoft Defender for Cloud JIT.

    $OperationState.Phase = 'Deployment'
    $OperationState.WriteSubmitted = $true
    $response = Invoke-JitRestRequest -Method PUT -Path $uri -Payload $body `
        -Context $Context -Stage Deployment -AcceptedStatus @(200, 201, 202)

    $OperationState.WriteAccepted = $true
    $OperationState.HttpStatus = [int]$response.StatusCode
    return [PSCustomObject]@{
        Action = "DeploymentAccepted"
        PolicyName = $jitPolicyName
        OperatingSystem = $os
        ExpectedPorts = $expectedPorts
        HttpStatus = $response.StatusCode
        WriteAccepted = $true
        ResourceId = $policyPath
    }
}


# ============================================================
# 11 - Unified JIT Deployment Verification
# ============================================================

function Test-VMJITDeployment {

    param (
        [Parameter(Mandatory)]
        [string]$PolicyResourceId,

        [Parameter(Mandatory)]
        [string]$VMResourceId,

        [Parameter(Mandatory)]
        [int[]]$ExpectedPorts,

        [Parameter(Mandatory)]
        [string[]]$ExpectedSources,

        [Parameter(Mandatory)]
        [string]$ExpectedDuration,

        [Parameter(Mandatory)]
        $Context
    )

    $path = "${PolicyResourceId}?api-version=2020-01-01"

    for ($attempt = 1; $attempt -le 12; $attempt++) {

        $response = Invoke-JitRestRequest -Method GET -Path $path -Context $Context `
            -Stage Verification -AcceptedStatus @(200, 404)

        if ($response.StatusCode -eq 404) {

            Start-Sleep -Seconds 5

            continue
        }

        if ($response.StatusCode -ne 200) {
            throw "Verification API failed: $($response.StatusCode)"
        }

        $policy = $response.Content | ConvertFrom-Json

        $state = [string]$policy.properties.provisioningState

        if ($state -in @("Failed", "Canceled")) {
            throw "JIT policy provisioning state: $state"
        }

        $vmEntry = $policy.properties.virtualMachines |
            Where-Object id -eq $VMResourceId |
            Select-Object -First 1

        if ($vmEntry -and $state -eq "Succeeded") {

            $actualPorts = @($vmEntry.ports)

            if ($actualPorts.Count -ne $ExpectedPorts.Count) {
                throw "Unexpected number of JIT ports."
            }

            foreach ($expectedPort in $ExpectedPorts) {

                $matchingPorts = @(
                    $actualPorts | Where-Object number -eq $expectedPort
                )
                if ($matchingPorts.Count -ne 1) {
                    throw "Expected JIT port $expectedPort is missing or duplicated."
                }
                $portEntry = $matchingPorts[0]

                if ($portEntry.protocol -ne "TCP") {
                    throw "Unexpected protocol on port $expectedPort."
                }

                if (
                    $portEntry.maxRequestAccessDuration -ne
                    $ExpectedDuration
                ) {
                    throw "Unexpected access duration on port $expectedPort."
                }

                $actualSources = @(
                    $portEntry.allowedSourceAddressPrefixes |
                        Where-Object { $_ }
                )

                if ($portEntry.allowedSourceAddressPrefix) {

                    $actualSources +=
                        $portEntry.allowedSourceAddressPrefix
                }

                # Normalize single IPv4 addresses to /32.

                $actualSources = @(
                    $actualSources |
                        ForEach-Object {
                            if ($_ -notmatch "/") {
                                "$_/32"
                            }
                            else { $_ }
                        } |
                        Sort-Object -Unique
                )

                $expectedNormalized = @(
                    $ExpectedSources |
                        ForEach-Object {
                            if ($_ -notmatch "/") {
                                "$_/32"
                            }
                            else { $_ }
                        } |
                        Sort-Object -Unique
                )

                if ($actualSources.Count -eq 0) {
                    throw "No source addresses returned for port $expectedPort."
                }

                $difference = @(
                    Compare-Object `
                        -ReferenceObject $expectedNormalized `
                        -DifferenceObject $actualSources
                )

                if ($difference.Count -gt 0) {
                    throw "Source address mismatch on port $expectedPort."
                }
            }

            return $true
        }

        Start-Sleep -Seconds 5
    }

    return $false
}

# ============================================================
# 12 - VM and JIT Inventory
# ============================================================

Write-Output "`n[VM INVENTORY]"

$vms = @(
    Get-AzVM `
        -ResourceGroupName $ResourceGroupName `
        -DefaultProfile $context
)

Write-Output "VMs discovered: $($vms.Count)"

if ($Mode -eq "Deploy") {

    $targetMatches = @(
        $vms | Where-Object Name -eq $TargetVMName
    )

    if ($targetMatches.Count -ne 1) {
        throw "Exactly one target VM must be found."
    }

    $targetOS = [string]$targetMatches[0].StorageProfile.OsDisk.OsType

    if ($targetOS -notin @("Windows", "Linux")) {
        throw "Unsupported target operating system: $targetOS"
    }
    Assert-RestrictedSourcePrefixes -Prefixes @(Get-RemediationSourceProfile -OperatingSystem $targetOS)
}

Write-Output "`n[JIT INVENTORY]"

$jitPolicies = @(
    Get-JITInventory `
        -SubscriptionId $SubscriptionId `
        -Context $context
)

$jitVmIds = Get-JITVMLookup -Policies $jitPolicies

Write-Output "JIT policies discovered: $($jitPolicies.Count)"
Write-Output "VMs with JIT: $($jitVmIds.Count)"

# ============================================================
# 13 - Compliance and Eligibility Evaluation
# ============================================================

Write-Output "`n[COMPLIANCE EVALUATION]"

$results = @(foreach ($vm in $vms) {

    $vmId = $vm.Id.ToLowerInvariant()

    $os = [string]$vm.StorageProfile.OsDisk.OsType

    $supportedOS = $os -in @("Windows", "Linux")

    $jitConfigured = $jitVmIds.ContainsKey($vmId)

    $isExcluded = $vm.Id -in $ExcludedVMResourceIds

    $networkError = $null

    $dedicatedNSG = $false

    try {

        $network = Test-VMNetworkEligibility `
            -VM $vm `
            -Context $context

        if ($network.HasNSG) {

            $dedicatedNSG = Test-DedicatedNSG `
                -VM $vm `
                -Network $network `
                -Context $context
        }
    }
    catch {

        $networkError = $_.Exception.Message

        Write-Warning (
            "Network validation failed for " +
            "$($vm.Name): $networkError"
        )

        $network = [PSCustomObject]@{
            HasNSG = $false
            AllNICsProtected = $false
            NICCount = 0
            UnprotectedNICCount = 0
            NSGCount = 0
            NSGResourceIds = @()
            SubnetResourceIds = @()
        }
    }

    $candidate = (
        $planEnabled -and
        $supportedOS -and
        $network.HasNSG -and
        $network.AllNICsProtected -and
        -not $isExcluded -and
        -not $jitConfigured -and
        -not $networkError
    )

    $status = if ($isExcluded) {

        "Excluded"
    }
    elseif ($jitConfigured) {

        "Compliant"
    }
    elseif (-not $supportedOS) {

        "Unsupported"
    }
    else {

        "NonCompliant"
    }

    $ports = if ($supportedOS) {
        (Get-JITPortProfile -OperatingSystem $os) -join ","
    }
    else {
        "Unsupported"
    }

    $action = if ($isExcluded) {

        "SkipExcluded"
    }
    elseif ($jitConfigured) {

        "SkipExistingJIT"
    }
    elseif (-not $supportedOS) {

        "SkipUnsupportedOS"
    }
    elseif (-not $planEnabled) {

        "SkipDefenderPlan"
    }
    elseif ($networkError) {

        "SkipNetworkValidationFailed"
    }
    elseif (-not $network.HasNSG) {

        "SkipMissingNSG"
    }
    elseif (-not $network.AllNICsProtected) {

        "SkipIncompleteNSGCoverage"
    }
    elseif (-not $dedicatedNSG) {

        "ReviewSharedNSG"
    }
    else {

        "DeploymentRequired"
    }

    $jitPolicyName = if ($jitConfigured) {

        $jitVmIds[$vmId].name

    } else {

        $null
    }

    [PSCustomObject]@{

        ExecutionId = $ExecutionId

        RunbookVersion = $RunbookVersion

        VMName = $vm.Name

        ResourceGroup = $vm.ResourceGroupName

        SubscriptionId = $SubscriptionId

        Location = $vm.Location

        OperatingSystem = $os

        SupportedOS = $supportedOS

        JITConfiguredBefore = $jitConfigured

        JITConfiguredAfter = $jitConfigured

        JITPolicy = $jitPolicyName

        ComplianceStatus = $status

        DefenderP2 = $planEnabled

        HasNSG = $network.HasNSG

        AllNICsProtected = $network.AllNICsProtected

        DedicatedNSG = $dedicatedNSG

        NICCount = $network.NICCount

        NSGCount = $network.NSGCount

        NSGResourceIds = $network.NSGResourceIds

        SubnetResourceIds = $network.SubnetResourceIds

        NetworkError = $networkError

        Excluded = $isExcluded

        RemediationCandidate = $candidate

        DeploymentEligible = (
            $candidate -and
            $dedicatedNSG -and
            $supportedOS
        )

        ProposedPorts = $ports

        RecommendedAction = $action

        DeploymentResult = "NotAttempted"

        DeploymentHttpStatus = $null

        DeploymentError = $null
        DeploymentErrorCode = $null
        DeploymentErrorCategory = $null
        DeploymentErrorStage = $null
        DeploymentErrorHttpStatus = $null
        DeploymentRetryable = $false
        DeploymentErrorDetails = @()
        DeploymentWriteSubmitted = $false
        DeploymentWriteAccepted = $false
        DeploymentVerificationRequired = $false
        DeploymentSafetyStop = $false

        ExecutionMode = $Mode

        ResourceId = $vm.Id

        TimestampUTC = (
            Get-Date
        ).ToUniversalTime().ToString("o")
    }
})

# ============================================================
# 14 - Controlled Remediation
# ============================================================

# HARD-004 - Independent fleet coverage and operational metrics.
function Get-JITMetricPercent {
    param([int]$Numerator, [int]$Denominator)
    if ($Denominator -eq 0) { return $null }
    return [math]::Round(100.0 * $Numerator / $Denominator, 2)
}

function Get-JITComplianceMetrics {
    param(
        [AllowEmptyCollection()][object[]]$Records = @(),
        [ValidateRange(0,2147483647)][int]$DeploymentAttempts = 0,
        [ValidateRange(0,2147483647)][int]$DeploymentSuccesses = 0
    )
    $total = $Records.Count
    $before = @($Records | Where-Object { $_.JITConfiguredBefore -eq $true }).Count
    $after = @($Records | Where-Object { $_.JITConfiguredAfter -eq $true }).Count
    $unknown = @($Records | Where-Object { $null -eq $_.JITConfiguredAfter }).Count
    $absent = @($Records | Where-Object { $_.JITConfiguredAfter -eq $false }).Count
    $scope = @($Records | Where-Object { -not $_.Excluded -and $_.SupportedOS })
    $compliant = @($scope | Where-Object ComplianceStatus -eq 'Compliant').Count
    $noncompliant = @($scope | Where-Object ComplianceStatus -eq 'NonCompliant')
    $eligible = @($noncompliant | Where-Object DeploymentEligible -eq $true).Count
    $excluded = @($Records | Where-Object Excluded -eq $true).Count
    # Mutually exclusive scope categories: exclusion takes precedence.
    $unsupported = @($Records | Where-Object { -not $_.Excluded -and -not $_.SupportedOS }).Count
    $backlog = @($Records | Where-Object { $_.DeploymentVerificationRequired -or $_.ComplianceStatus -eq 'VerificationRequired' -or $null -eq $_.JITConfiguredAfter }).Count
    $submitted = @($Records | Where-Object DeploymentWriteSubmitted -eq $true).Count
    $accepted = @($Records | Where-Object DeploymentWriteAccepted -eq $true).Count
    $pre = Get-JITMetricPercent $before $total
    $post = Get-JITMetricPercent $after $total
    $delta = if ($total -gt 0) { [math]::Round(100.0 * ($after - $before) / $total, 2) } else { $null }
    [PSCustomObject]@{
        TotalVMs = $total
        FleetJITConfiguredBefore = $before
        FleetJITConfiguredAfter = $after
        FleetJITAbsentAfter = $absent
        FleetJITUnknownAfter = $unknown
        FleetJITCoverageBeforePercent = $pre
        FleetJITCoverageAfterPercent = $post
        FleetJITCoverageImprovementPoints = $delta
        InScopeVMs = $scope.Count
        InScopeCompliantVMs = $compliant
        InScopeNonCompliantVMs = $noncompliant.Count
        InScopeCompliancePercent = (Get-JITMetricPercent $compliant $scope.Count)
        ExcludedVMs = $excluded
        UnsupportedVMs = $unsupported
        ExceptionRatePercent = (Get-JITMetricPercent $excluded $total)
        UnsupportedRatePercent = (Get-JITMetricPercent $unsupported $total)
        EligibleNonCompliantVMs = $eligible
        RemediationEligibilityRatePercent = (Get-JITMetricPercent $eligible $noncompliant.Count)
        VerificationBacklog = $backlog
        RemediationSuccessRatePercent = (Get-JITMetricPercent $DeploymentSuccesses $DeploymentAttempts)
        WriteRequestsSubmitted = $submitted
        WriteRequestsAccepted = $accepted
        WriteAcceptanceRatePercent = (Get-JITMetricPercent $accepted $submitted)
    }
}

$metricsBefore = Get-JITComplianceMetrics -Records $results

Write-Output "`n[REMEDIATION]"

if ($Mode -eq "Audit") {
    Write-Output "Audit mode. No deployments will be performed."
}
else {
    if ($Mode -eq 'Deploy') {
        $targets = @($results | Where-Object VMName -eq $TargetVMName)
    }
    else {
        # Stable ordering; record why all other VMs were skipped.
        foreach ($record in $results) {
            if ($record.Excluded) { $record.DeploymentResult = 'SkippedExcluded' }
            elseif ($record.JITConfiguredBefore) { $record.DeploymentResult = 'SkippedExistingJIT' }
            elseif (-not $record.DeploymentEligible) { $record.DeploymentResult = 'SkippedIneligible' }
        }
        $targets = @($results | Where-Object DeploymentEligible | Sort-Object ResourceId)
    }
    $SelectedTargets = $targets.Count
    Write-Output "Selected targets: $SelectedTargets"
    foreach ($targetResult in $targets) {
        if ($targetResult.Excluded) {
            $targetResult.DeploymentResult = 'SkippedExcluded'
            continue
        }
        if ($targetResult.JITConfiguredBefore) {
            $targetResult.DeploymentResult = 'SkippedExistingJIT'
            continue
        }
        if (-not $targetResult.DeploymentEligible) {
            $targetResult.DeploymentResult = 'BlockedEligibility'
            continue
        }
        if ($SafetyStop) {
            $targetResult.DeploymentResult = 'DeferredSafetyStop'
            $targetResult.RecommendedAction = 'ReviewSafetyStop'
            $BatchDeferred++
            continue
        }
        if ($DeploymentFailures -ge $MaxDeploymentFailures) {
            $targetResult.DeploymentResult = 'DeferredFailureThreshold'
            $BatchDeferred++
            continue
        }
        if ($DeploymentAttempts -ge $MaxDeployments) {
            $targetResult.DeploymentResult = 'DeferredDeploymentLimit'
            $BatchDeferred++
            continue
        }

        # Count every attempted candidate, even pre-write failures, against the budget.
        $DeploymentAttempts++
        $operationState = @{ Phase = 'Preflight'; WriteSubmitted = $false; WriteAccepted = $false; HttpStatus = $null }
        $writeCounted = $false
        try {
            $targetVM = Get-AzVM -ResourceGroupName $ResourceGroupName `
                -Name $targetResult.VMName -DefaultProfile $context
            if ($targetVM.Id -ne $targetResult.ResourceId -or
                $targetVM.Id -in $ExcludedVMResourceIds -or
                [string]$targetVM.StorageProfile.OsDisk.OsType -ne $targetResult.OperatingSystem) {
                throw "Target identity, exclusion or OS changed before deployment."
            }
            $targetOS = [string]$targetVM.StorageProfile.OsDisk.OsType
            $targetSources = @(Get-RemediationSourceProfile -OperatingSystem $targetOS)
            Assert-RestrictedSourcePrefixes -Prefixes $targetSources
            $targetPorts = @(Get-JITPortProfile -OperatingSystem $targetOS)
            $freshNetwork = Test-VMNetworkEligibility -VM $targetVM -Context $context
            if (-not $freshNetwork.HasNSG -or -not $freshNetwork.AllNICsProtected) {
                throw "Network eligibility changed before deployment."
            }
            if (-not (Test-DedicatedNSG -VM $targetVM -Network $freshNetwork -Context $context)) {
                throw "Dedicated NSG eligibility changed before deployment."
            }
            # Recheck subscription plan before each candidate.
            $freshPricing = Get-AzSecurityPricing -Name VirtualMachines -DefaultProfile $context
            if ($freshPricing.PricingTier -ne 'Standard' -or $freshPricing.SubPlan -ne 'P2') {
                throw "Defender P2 no longer confirmed."
            }
            Write-Output "Deploying JIT to: $($targetVM.Name)"
            Write-Output "Operating System: $targetOS"
            Write-Output "Ports: TCP $($targetPorts -join ', ')"
            Write-Output "Duration: $MaxRequestAccessDuration"
            Write-Output "Approved sources: $($targetSources -join ', ')"
            $deployment = New-VMJITConfiguration -VM $targetVM `
                -SourcePrefixes $targetSources -AccessDuration $MaxRequestAccessDuration `
                -SubscriptionId $SubscriptionId -Context $context -OperationState $operationState
            $targetResult.DeploymentHttpStatus = $deployment.HttpStatus
            $targetResult.JITPolicy = $deployment.PolicyName
            if ($deployment.Action -eq 'SkipExistingJIT') {
                $targetResult.DeploymentResult = 'SkippedExistingJIT'
                $targetResult.JITConfiguredAfter = $true
                $targetResult.ComplianceStatus = 'Compliant'
                $targetResult.RemediationCandidate = $false
                $targetResult.DeploymentEligible = $false
                $targetResult.RecommendedAction = 'SkipExistingJIT'
                continue
            }
            if (-not $deployment.WriteAccepted) { throw "Unexpected deployment response." }
            $WriteRequestsAccepted++
            $writeCounted = $true
            $targetResult.DeploymentWriteSubmitted = $operationState.WriteSubmitted
            $targetResult.DeploymentWriteAccepted = $true
            Write-Output "Deployment API accepted the request."
            $operationState.Phase = 'Verification'
            $verified = Test-VMJITDeployment -PolicyResourceId $deployment.ResourceId `
                -VMResourceId $targetVM.Id -ExpectedPorts $deployment.ExpectedPorts `
                -ExpectedSources $targetSources -ExpectedDuration $MaxRequestAccessDuration `
                -Context $context
            if (-not $verified) { throw "JIT deployment could not be verified." }
            $outcome = Get-JitDeploymentOutcome -Phase Verification -WriteAccepted $true -Verified $true
            $targetResult.DeploymentResult = $outcome.Result
            $targetResult.JITConfiguredAfter = $outcome.JITConfiguredAfter
            $targetResult.ComplianceStatus = $outcome.ComplianceStatus
            $targetResult.RecommendedAction = $outcome.RecommendedAction
            $targetResult.RemediationCandidate = $false
            $targetResult.DeploymentEligible = $false
            $DeploymentSuccesses++
            Write-Output "JIT deployment verified successfully."
        }
        catch {
            $DeploymentFailures++
            $targetResult.DeploymentWriteSubmitted = $operationState.WriteSubmitted
            $targetResult.DeploymentError = $_.Exception.Message
            $targetResult.DeploymentErrorStage = $operationState.Phase
            $apiException = $_.Exception
            while ($null -ne $apiException -and -not $apiException.Data.Contains('JitApiFailure')) {
                $apiException = $apiException.InnerException
            }
            if ($null -ne $apiException) {
                $apiFailure = $apiException.Data['JitApiFailure']
                $targetResult.DeploymentErrorStage = $apiException.Data['JitApiStage']
                $targetResult.DeploymentErrorHttpStatus = $apiFailure.HttpStatus
                if ($targetResult.DeploymentErrorStage -eq 'Deployment') {
                    $targetResult.DeploymentHttpStatus = $apiFailure.HttpStatus
                }
                $targetResult.DeploymentErrorCode = $apiFailure.ErrorCode
                $targetResult.DeploymentErrorCategory = $apiFailure.Category
                $targetResult.DeploymentRetryable = $apiFailure.Retryable
                $targetResult.DeploymentErrorDetails = $apiFailure.Details
                $targetResult.DeploymentError = $apiFailure.Message
            }
            else {
                $fallback = Get-AzureApiError -ErrorRecord $_
                $targetResult.DeploymentErrorHttpStatus = $fallback.HttpStatus
                $targetResult.DeploymentErrorCode = $fallback.ErrorCode
                $targetResult.DeploymentErrorCategory = $fallback.Category
                $targetResult.DeploymentRetryable = $fallback.Retryable
                $targetResult.DeploymentErrorDetails = $fallback.Details
            }
            if ($operationState.WriteAccepted) {
                $targetResult.DeploymentWriteAccepted = $true
                $targetResult.DeploymentHttpStatus = $operationState.HttpStatus
                if (-not $writeCounted) { $WriteRequestsAccepted++ }
            }
            elseif ($operationState.Phase -eq 'Deployment') {
                $targetResult.DeploymentHttpStatus = $targetResult.DeploymentErrorHttpStatus
            }
            $outcome = Get-JitDeploymentOutcome -Phase $operationState.Phase `
                -HttpStatus $targetResult.DeploymentErrorHttpStatus `
                -WriteAccepted $operationState.WriteAccepted
            $targetResult.DeploymentResult = $outcome.Result
            $targetResult.ComplianceStatus = $outcome.ComplianceStatus
            $targetResult.JITConfiguredAfter = $outcome.JITConfiguredAfter
            $targetResult.RecommendedAction = $outcome.RecommendedAction
            $targetResult.DeploymentVerificationRequired = $outcome.VerificationRequired
            $targetResult.DeploymentSafetyStop = $outcome.SafetyStop
            if ($outcome.VerificationRequired) { $targetResult.DeploymentEligible = $false }
            if ($outcome.SafetyStop) {
                $SafetyStop = $true
                $SafetyStopReason = $outcome.SafetyStopReason
                Write-Warning "Safety stop: $SafetyStopReason. No further deployment writes in this job."
            }
            Write-Warning "Remediation failed for $($targetResult.VMName): $($_.Exception.Message)"
        }
    }
}

# ============================================================
# 15 - Final Compliance Statistics
# ============================================================

$compliant = @(
    $results |
        Where-Object ComplianceStatus -eq "Compliant"
).Count

$nonCompliant = @(
    $results |
        Where-Object ComplianceStatus -eq "NonCompliant"
).Count

$excluded = @(
    $results |
        Where-Object ComplianceStatus -eq "Excluded"
).Count

$unsupported = @(
    $results |
        Where-Object ComplianceStatus -eq "Unsupported"
).Count

$unverified = @(
    $results |
        Where-Object ComplianceStatus -eq "VerificationRequired"
).Count

$networkFailures = @(
    $results |
        Where-Object { $_.NetworkError }
).Count

$remainingCandidates = @(
    $results |
        Where-Object RemediationCandidate -eq $true
).Count

$metricsAfter = Get-JITComplianceMetrics -Records $results `
    -DeploymentAttempts $DeploymentAttempts -DeploymentSuccesses $DeploymentSuccesses

$inScope = $compliant + $nonCompliant + $unverified

$coverage = if ($inScope -gt 0) {

    [math]::Round(
        ($compliant / $inScope) * 100,
        2
    )
}
else {

    "N/A"
}

# ============================================================
# 16 - Compliance Summary
# ============================================================

Write-Output "`n============================================"
Write-Output " JIT COMPLIANCE SUMMARY"
Write-Output "============================================"

Write-Output "Runbook Version: $RunbookVersion"
Write-Output "Execution Mode: $Mode"
Write-Output "Total VMs: $($vms.Count)"
Write-Output "Compliant: $compliant"
Write-Output "Non-Compliant: $nonCompliant"
Write-Output "Excluded: $excluded"
Write-Output "Unsupported: $unsupported"
Write-Output "Verification Required: $unverified"
Write-Output "Network Failures: $networkFailures"
Write-Output "Deployment Attempts: $DeploymentAttempts"
Write-Output "Deployment Successes: $DeploymentSuccesses"
Write-Output "Deployment Failures: $DeploymentFailures"
Write-Output "Remaining Candidates: $remainingCandidates"
Write-Output "Selected Targets: $SelectedTargets"
Write-Output "Batch Deferred: $BatchDeferred"
Write-Output "Accepted Write Requests: $WriteRequestsAccepted"
Write-Output "JIT Coverage Percent: $coverage (legacy in-scope)"
Write-Output "Fleet JIT Coverage Before: $($metricsAfter.FleetJITCoverageBeforePercent)"
Write-Output "Fleet JIT Coverage After: $($metricsAfter.FleetJITCoverageAfterPercent)"
Write-Output "In-Scope Compliance Percent: $($metricsAfter.InScopeCompliancePercent)"
Write-Output "Fleet JIT Unknown: $($metricsAfter.FleetJITUnknownAfter)"
Write-Output "Verification Backlog: $($metricsAfter.VerificationBacklog)"
Write-Output "Submitted Write Requests: $($metricsAfter.WriteRequestsSubmitted)"

$results |
    Select-Object `
        VMName,
        OperatingSystem,
        JITConfiguredBefore,
        JITConfiguredAfter,
        DedicatedNSG,
        DeploymentResult,
        ComplianceStatus |
    Format-Table -AutoSize |
    Out-String -Width 240 |
    Write-Output

# ============================================================
# 17 - Structured JSON Evidence
# ============================================================

Write-Output "`n========== JSON EVIDENCE =========="

ConvertTo-Json `
    -InputObject @($results) `
    -Depth 20

# ============================================================
# 18 - Execution Summary
# ============================================================

$duration = [math]::Round(
    ((Get-Date) - $StartTime).TotalSeconds,
    2
)

# HARD-008 - Operational result independent of compliance posture.
function Get-JITExecutionStatus {
    param(
        [ValidateSet('Audit','Deploy','AutoRemediate')][string]$Mode = 'Audit',
        [AllowEmptyCollection()][object[]]$Records = @(),
        [int]$DeploymentFailures = 0,
        [bool]$SafetyStop = $false,
        [bool]$FailureThresholdReached = $false,
        [int]$BatchDeferred = 0
    )
    $limit = @($Records | Where-Object DeploymentResult -eq 'DeferredDeploymentLimit').Count
    $threshold = @($Records | Where-Object DeploymentResult -eq 'DeferredFailureThreshold').Count
    $safety = @($Records | Where-Object DeploymentResult -eq 'DeferredSafetyStop').Count
    $blocked = @($Records | Where-Object { $_.DeploymentResult -like 'Blocked*' }).Count
    $failedRecords = @($Records | Where-Object { $_.DeploymentResult -in @('RejectedByAPI','FailedOrUnverified','VerificationRequired') }).Count
    $network = @($Records | Where-Object { $_.NetworkError }).Count
    $unresolved = @($Records | Where-Object { $_.DeploymentVerificationRequired -or $_.ComplianceStatus -eq 'VerificationRequired' -or $null -eq $_.JITConfiguredAfter }).Count
    $remaining = @($Records | Where-Object { $_.ComplianceStatus -eq 'NonCompliant' -and $_.DeploymentResult -ne 'DeferredDeploymentLimit' }).Count
    $invalidDeferral = @($Records | Where-Object { $_.DeploymentResult -eq 'DeferredDeploymentLimit' -and (-not $_.DeploymentEligible -or $_.ComplianceStatus -ne 'NonCompliant') }).Count
    $reasons = @()
    $warnings = @()
    $critical = $false
    if ($SafetyStop -or $safety -gt 0) { $reasons += 'SafetyStop'; $critical = $true }
    if ($DeploymentFailures -gt 0 -or $failedRecords -gt 0) { $reasons += 'DeploymentFailure'; $critical = $true }
    if ($blocked -gt 0) { $reasons += 'BlockedDeployment'; $critical = $true }
    if ($FailureThresholdReached -or $threshold -gt 0) { $reasons += 'FailureThresholdReached'; $critical = $true }
    if ($network -gt 0) { $warnings += 'NetworkValidationFailure' }
    if ($unresolved -gt 0) { $warnings += 'UnresolvedVerification' }
    if ($Mode -eq 'AutoRemediate' -and $remaining -gt 0) { $warnings += 'RemainingNonCompliantNotBudgetDeferred' }
    if ($BatchDeferred -ne ($limit + $threshold + $safety) -or $invalidDeferral -gt 0 -or ($Mode -ne 'AutoRemediate' -and $limit -gt 0)) { $warnings += 'UnexpectedDeferralState' }
    $reasons += $warnings
    if ($limit -gt 0) { $reasons += 'DeploymentLimitDeferred' }
    $result = if ($critical) { 'Failed' }
        elseif ($warnings.Count -gt 0) { 'CompletedWithWarnings' }
        elseif ($limit -gt 0) { 'CompletedWithDeferrals' }
        else { 'Success' }
    if ($reasons.Count -eq 0) { $reasons += 'ExecutionCompleted' }
    [pscustomobject]@{
        Result = $result
        ExecutionReasonCodes = @($reasons)
        ExecutionWarnings = @($warnings)
        DeferredDeploymentLimitCount = $limit
        DeferredFailureThresholdCount = $threshold
        DeferredSafetyStopCount = $safety
    }
}

$executionStatus = Get-JITExecutionStatus -Mode $Mode -Records $results `
    -DeploymentFailures $DeploymentFailures -SafetyStop $SafetyStop `
    -FailureThresholdReached ($DeploymentFailures -ge $MaxDeploymentFailures) `
    -BatchDeferred $BatchDeferred
$result = $executionStatus.Result

$summary = [PSCustomObject]@{

    ExecutionId = $ExecutionId

    RunbookVersion = $RunbookVersion

    ExecutionMode = $Mode

    Subscription = $context.Subscription.Name

    ResourceGroup = $ResourceGroupName

    TargetVMName = $TargetVMName

    BatchAuthorized = $EnableBatchRemediation
    MaxDeployments = $MaxDeployments
    MaxDeploymentFailures = $MaxDeploymentFailures
    SelectedTargets = $SelectedTargets
    BatchDeferred = $BatchDeferred
    FailureThresholdReached = ($DeploymentFailures -ge $MaxDeploymentFailures)
    SafetyStop = $SafetyStop
    SafetyStopReason = $SafetyStopReason

    TotalVMs = $vms.Count

    CompliantVMs = $compliant

    NonCompliantVMs = $nonCompliant

    ExcludedVMs = $excluded

    UnsupportedVMs = $unsupported

    VerificationRequired = $unverified

    NetworkValidationFailures = $networkFailures

    DeploymentAttempts = $DeploymentAttempts

    DeploymentSuccesses = $DeploymentSuccesses

    DeploymentFailures = $DeploymentFailures

    WriteRequestsAccepted = $WriteRequestsAccepted

    RemainingCandidates = $remainingCandidates

    JITCoveragePercent = $coverage # Legacy in-scope metric retained for compatibility.
    MetricsBefore = $metricsBefore
    MetricsAfter = $metricsAfter

    DurationSeconds = $duration

    Result = $result
    ExecutionReasonCodes = $executionStatus.ExecutionReasonCodes
    ExecutionWarnings = $executionStatus.ExecutionWarnings
    DeferredDeploymentLimitCount = $executionStatus.DeferredDeploymentLimitCount
    DeferredFailureThresholdCount = $executionStatus.DeferredFailureThresholdCount
    DeferredSafetyStopCount = $executionStatus.DeferredSafetyStopCount
}

Write-Output "`n========== EXECUTION SUMMARY =========="

$summary | ConvertTo-Json -Depth 10

if ($Mode -eq "Audit") {

    Write-Output "Audit completed. No Azure resources modified."
}

if ($result -eq "Failed") {

    throw "Runbook completed with a critical operational failure. Review ExecutionReasonCodes."
}

Write-Output "Runbook execution completed."
