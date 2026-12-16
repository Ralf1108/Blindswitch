# Prints the version of the newest BlindSwitch release (e.g. 1.0.5), or nothing when it cannot be found.
# Asks the GitHub page first (github.com/…/releases/latest redirects to the newest tag): the GitHub
# API allows only 60 requests an hour without a login and then answers 403. The API is the fallback.
$ErrorActionPreference = 'Stop'
$repo = 'Ralf1108/Blindswitch'
$tag = $null
try {
    $request = [Net.HttpWebRequest]::Create("https://github.com/$repo/releases/latest")
    $request.AllowAutoRedirect = $false
    $request.Method = 'HEAD'
    $response = $request.GetResponse()
    $tag = ($response.Headers['Location'] -split '/')[-1]
    $response.Close()
} catch { }
if ($tag -notmatch '^v\d+\.\d+\.\d+$') {
    try { $tag = (Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest").tag_name } catch { $tag = $null }
}
if ($tag -match '^v(\d+\.\d+\.\d+)$') { $Matches[1] }
