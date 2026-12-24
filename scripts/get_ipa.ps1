# Download the protected 3105 IPA that the CI built.
#
# An IPA cannot be compiled on Windows: it needs Xcode on macOS. The two
# pipelines of this repository build it on a macOS runner, so the work from a
# Windows machine is to push the branch and collect the artifact.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File scripts\get_ipa.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\get_ipa.ps1 -Run 51018913187
#
param(
  [string]$Repo = "deymejiamejia-commits/GREEG-IOS",
  [string]$Branch = "itunes-store",
  [string]$Token = $env:GITHUB_PAT,
  [string]$Output = "build\ios\ipa",
  [long]$Run = 0
)

$ErrorActionPreference = "Stop"
$Headers = @{ "Accept" = "application/vnd.github+json" }
if ($Token) { $Headers["Authorization"] = "Bearer $Token" }

function Invoke-Gh {
  param([string]$Url, [string]$OutFile)
  if ($OutFile) {
    Invoke-WebRequest -Uri $Url -Headers $Headers -OutFile $OutFile -UseBasicParsing
  } else {
    (Invoke-WebRequest -Uri $Url -Headers $Headers -UseBasicParsing).Content | ConvertFrom-Json
  }
}

if ($Run -eq 0) {
  $runs = Invoke-Gh "https://api.github.com/repos/$Repo/actions/workflows/build-3105-ipa.yml/runs?branch=$Branch&per_page=5"
  $target = $runs.workflow_runs | Where-Object { $_.head_branch -eq $Branch } | Select-Object -First 1
  if (-not $target) { throw "no build found for $Branch" }
  $Run = $target.id
  Write-Host "build $Run ($($target.head_sha.Substring(0,7))) - $($target.status) $($target.conclusion)"
  Write-Host "$($target.html_url)"
} else {
  $target = Invoke-Gh "https://api.github.com/repos/$Repo/actions/runs/$Run"
}

while ($target.status -ne "completed") {
  Start-Sleep -Seconds 30
  $target = Invoke-Gh "https://api.github.com/repos/$Repo/actions/runs/$Run"
  Write-Host "[$($target.status) $($target.conclusion)]"
}

if ($target.conclusion -ne "success") {
  Write-Host "the build did not succeed: $($target.conclusion)"
  Write-Host "$($target.html_url)"
  exit 1
}

$artifacts = Invoke-Gh "https://api.github.com/repos/$Repo/actions/runs/$Run/artifacts"
$ipa = $artifacts.artifacts | Where-Object { $_.name -eq "Nexus-Hub-3105-IPA" } | Select-Object -First 1
if (-not $ipa) { $ipa = $artifacts.artifacts | Where-Object { $_.name -like "*IPA*" } | Select-Object -First 1 }
if (-not $ipa) { throw "the build published no IPA artifact" }

New-Item -ItemType Directory -Force -Path $Output | Out-Null
$zip = Join-Path $env:TEMP "3105-artifact.zip"
Invoke-Gh "https://api.github.com/repos/$Repo/actions/artifacts/$($ipa.id)/zip" $zip
Expand-Archive -Path $zip -DestinationPath $Output -Force
Remove-Item $zip -Force

Write-Host ""
Write-Host "the IPA is in $Output"
Get-ChildItem $Output | Select-Object Name, Length | Format-Table -AutoSize
