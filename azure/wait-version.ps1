# Waits until the relay answers with the given version (used by deploy.cmd and update.cmd).
# Azure starts the new revision and moves the traffic over about a minute after the update;
# until then the old version answers. The first request also wakes a relay scaled to zero.
param(
    [Parameter(Mandatory)] [string] $Address,  # host name of the app, e.g. blindswitch.....azurecontainerapps.io
    [Parameter(Mandatory)] [string] $Version,  # e.g. 1.0.4
    [int] $Seconds = 300
)
$url = "https://$Address/health"
$deadline = (Get-Date).AddSeconds($Seconds)
$seen = ''
while ((Get-Date) -lt $deadline) {
    try {
        $health = Invoke-RestMethod -Uri $url -TimeoutSec 30
        if ($health.version -eq $Version) {
            Write-Host "Running: version $($health.version), ok: $($health.ok), rooms: $($health.rooms), players: $($health.clients)"
            exit 0
        }
        if ($health.version -ne $seen) {
            $seen = $health.version
            Write-Host "Still version $seen running: waiting for Azure to switch to $Version ..."
        }
    } catch {
        if ($seen -ne '-') {
            $seen = '-'
            Write-Host "The relay does not answer yet: waiting ..."
        }
    }
    Start-Sleep -Seconds 5
}
Write-Host "WARNING: after $Seconds seconds the relay still does not run version $Version ($url)."
Write-Host "Look at it with: status.cmd and logs.cmd system"
exit 1
