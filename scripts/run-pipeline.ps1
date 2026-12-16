param(
    [switch]$Refresh,
    [int]$PerPage = 0
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$skillScript = Join-Path $projectRoot ".agent\skills\fertilizer-evidence-atlas\scripts\run-pipeline.ps1"

Write-Host "Invoking self-authored skill: fertilizer-evidence-atlas"
& $skillScript -ProjectRoot $projectRoot -Refresh:$Refresh -PerPage $PerPage
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
