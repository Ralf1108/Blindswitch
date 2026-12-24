# A monthly cost budget for the relay's resource group, and an emergency stop when it is used up.
#
# - Mails go to the owners of the subscription at 50 % and 100 % of the budget.
# - At 100 % a small Logic App takes the relay off the internet (its ingress becomes internal):
#   nobody reaches it any more, it scales to zero and costs nothing from then on.
# - azure\update.cmd puts it back on the internet.
# - Azure checks costs only every few hours: the stop comes up to about a day late.
#
# Nothing secret here: the Logic App gets its own Azure identity, allowed to change this one app only.
param(
    [Parameter(Mandatory)] [string] $Name,
    [Parameter(Mandatory)] [string] $Group,
    [Parameter(Mandatory)] [string] $Location,
    [Parameter(Mandatory)] [double] $Amount
)
$ErrorActionPreference = 'Stop'

function Invoke-Az {
    # Runs az; stops the script when az fails (az writes its error itself).
    $out = & az @args
    if ($LASTEXITCODE -ne 0) { throw "az $($args[0]) $($args[1]) failed" }
    return $out
}

function Send-Arm([string] $Method, [string] $Url, $Body) {
    # Calls the Azure Resource Manager; the body goes through a file (quotes on the command line break).
    $file = [IO.Path]::GetTempFileName()
    try {
        if ($null -ne $Body) {
            [IO.File]::WriteAllText($file, ($Body | ConvertTo-Json -Depth 20))
            $out = Invoke-Az rest --method $Method --url $Url --body "@$file" --headers 'Content-Type=application/json'
        } else {
            $out = Invoke-Az rest --method $Method --url $Url
        }
        if ($out) { return ($out | Out-String | ConvertFrom-Json) }
    } finally { Remove-Item $file -ErrorAction SilentlyContinue }
}

$arm = 'https://management.azure.com'
$sub = Invoke-Az account show --query id --output tsv
$appId = Invoke-Az containerapp show --name $Name --resource-group $Group --query id --output tsv
$rg = "/subscriptions/$sub/resourceGroups/$Group"

# The Azure services used here must be switched on for the subscription once (free).
foreach ($ns in 'Microsoft.Logic', 'Microsoft.Insights', 'Microsoft.Consumption') {
    if ((Invoke-Az provider show --namespace $ns --query registrationState --output tsv) -ne 'Registered') {
        Write-Host "Registering $ns for the subscription (once, takes a minute) ..."
        Invoke-Az provider register --namespace $ns --wait --output none
    }
}

# 1. The Logic App: when called, it switches the app's ingress to internal (JSON merge patch:
#    everything else of the app stays as it is).
$flow = "$Name-stop"
Write-Host "Logic App ${flow}: takes $Name off the internet when it is called ..."
$definition = @{
    '$schema'      = 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
    contentVersion = '1.0.0.0'
    triggers       = @{ budget = @{ type = 'Request'; kind = 'Http'; inputs = @{ schema = @{} } } }
    actions        = @{
        stop = @{
            type   = 'Http'
            inputs = @{
                method         = 'PATCH'
                uri            = "$arm$appId`?api-version=2024-03-01"
                body           = @{ properties = @{ configuration = @{ ingress = @{ external = $false } } } }
                authentication = @{ type = 'ManagedServiceIdentity'; audience = "$arm/" }
            }
        }
    }
    outputs        = @{}
}
$workflow = Send-Arm put "$arm$rg/providers/Microsoft.Logic/workflows/$flow`?api-version=2019-05-01" @{
    location   = $Location
    identity   = @{ type = 'SystemAssigned' }
    properties = @{ state = 'Enabled'; definition = $definition }
}
$principal = $workflow.identity.principalId

# 2. Its identity may change this one app, nothing else.
# (az is a .cmd file: no parentheses in its arguments, cmd would choke on them.)
# Not "--assignee": that looks the identity up in the directory and fails while it is still new.
$has = Invoke-Az role assignment list --scope $appId --role Contributor --query "[?principalId=='$principal'].id" --output tsv
if (-not $has) {
    Write-Host "Allowing the Logic App to change $Name ..."
    for ($i = 0; ; $i++) {
        # A new identity takes a moment until Azure knows it everywhere.
        & az role assignment create --assignee-object-id $principal --assignee-principal-type ServicePrincipal --role Contributor --scope $appId --output none
        if ($LASTEXITCODE -eq 0) { break }
        if ($i -ge 6) { throw 'role assignment failed' }
        Start-Sleep -Seconds 10
    }
}
$callback = (Send-Arm post "$arm$rg/providers/Microsoft.Logic/workflows/$flow/triggers/budget/listCallbackUrl?api-version=2019-05-01" $null).value

# 3. An action group that calls the Logic App (budgets can only call action groups).
Write-Host "Action group $flow ..."
$actionGroup = Send-Arm put "$arm$rg/providers/Microsoft.Insights/actionGroups/$flow`?api-version=2023-01-01" @{
    location   = 'Global'
    properties = @{
        groupShortName    = 'bsstop'
        enabled           = $true
        logicAppReceivers = @(@{ name = 'stop'; resourceId = $workflow.id; callbackUrl = $callback; useCommonAlertSchema = $false })
    }
}

# 4. The budget: mails at 50 % and 100 %, the stop at 100 % (actual costs, not forecasts).
$start = (Get-Date).ToUniversalTime().ToString('yyyy-MM-01T00:00:00Z')
Write-Host "Budget: $Amount a month (currency of the subscription) for $Group ..."
$null = Send-Arm put "$arm$rg/providers/Microsoft.Consumption/budgets/$Name-budget?api-version=2023-05-01" @{
    properties = @{
        category      = 'Cost'
        amount        = $Amount
        timeGrain     = 'Monthly'
        timePeriod    = @{ startDate = $start; endDate = '2036-12-31T00:00:00Z' }
        notifications = @{
            warn = @{ enabled = $true; operator = 'GreaterThanOrEqualTo'; threshold = 50; thresholdType = 'Actual'; contactRoles = @('Owner') }
            stop = @{ enabled = $true; operator = 'GreaterThanOrEqualTo'; threshold = 100; thresholdType = 'Actual'; contactRoles = @('Owner'); contactGroups = @($actionGroup.id) }
        }
    }
}
Write-Host "Done. At 50 % the owners get a mail; at 100 % also the stop. azure\update.cmd switches the relay on again."
