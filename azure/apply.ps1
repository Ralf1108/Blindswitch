# Sets image, size and settings of the Azure Container App (used by deploy.cmd and update.cmd).
# config.json next to this script goes into the container as /config/config.json: Azure keeps it
# as a "secret" and mounts it as a file. Nothing in it is secret; that is just the way to hand a
# file to a Container App.
param(
    [Parameter(Mandatory)] [string] $Name,
    [Parameter(Mandatory)] [string] $Group,
    [Parameter(Mandatory)] [string] $Image,
    [double] $Cpu = 0.25,
    [string] $Memory = '0.5Gi',
    [int] $Min = 0,
    [int] $Max = 1
)
$ErrorActionPreference = 'Stop'

$configPath = Join-Path $PSScriptRoot 'config.json'
$config = [IO.File]::ReadAllText($configPath)
$null = $config | ConvertFrom-Json   # stops here when config.json is not valid JSON
$sha = [Security.Cryptography.SHA256]::Create()
$hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($config)) | ForEach-Object { $_.ToString('x2') })

$app = [ordered]@{
    properties = [ordered]@{
        configuration = [ordered]@{
            activeRevisionsMode = 'Single'
            ingress = [ordered]@{ external = $true; targetPort = 8090; transport = 'auto'; allowInsecure = $false }
            secrets = @([ordered]@{ name = 'config-json'; value = $config })
        }
        template = [ordered]@{
            containers = @([ordered]@{
                name = $Name
                image = $Image
                args = @('-config', '/config/config.json')
                # A change of config.json changes this value, so Azure starts the relay again.
                env = @([ordered]@{ name = 'CONFIG_SHA256'; value = $hash })
                resources = [ordered]@{ cpu = $Cpu; memory = $Memory }
                volumeMounts = @([ordered]@{ volumeName = 'config'; mountPath = '/config' })
            })
            scale = [ordered]@{ minReplicas = $Min; maxReplicas = $Max }
            volumes = @([ordered]@{
                name = 'config'
                storageType = 'Secret'
                secrets = @([ordered]@{ secretRef = 'config-json'; path = 'config.json' })
            })
        }
    }
}

# JSON is valid YAML, so the file goes to "--yaml".
$file = Join-Path ([IO.Path]::GetTempPath()) "blindswitch-containerapp-$PID.json"
[IO.File]::WriteAllText($file, ($app | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding $false))
try {
    az containerapp update --name $Name --resource-group $Group --yaml $file --output none
    if ($LASTEXITCODE -ne 0) { exit 1 }
} finally {
    Remove-Item $file -ErrorAction SilentlyContinue
}
