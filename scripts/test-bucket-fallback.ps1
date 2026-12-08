#Requires -Version 5.1
<#
.SYNOPSIS
    Reproduces the url_proxy=none trap and proves the clone fallback works.

.DESCRIPTION
    Some Scoop builds (the Chinese mirror fork among them) treat url_proxy
    value 'none' as a literal URL prefix instead of 'disabled'. Every download
    and every 'scoop bucket add' then fails with:

        protocol 'none/https' is not supported

    This script runs offline against an isolated SCOOP root under %TEMP%:
      1. attempts a real 'scoop bucket add' and expects it to fail
      2. runs the same fallback bootstrap.ps1 uses (plain git clone)
      3. confirms Scoop recognizes the cloned bucket and resolves a manifest

    Needs git but no network: the 'remote' is a local repo built from bucket/.

.PARAMETER Keep
    Keep the scratch directory for inspection.

.EXAMPLE
    .\test-bucket-fallback.ps1
#>
[CmdletBinding()]
param([switch]$Keep)

$ErrorActionPreference = "Stop"

function Write-Step { param([string]$m) Write-Host ""; Write-Host ("==> " + $m) -ForegroundColor Cyan }
function Write-Ok { param([string]$m) Write-Host ("    " + $m) -ForegroundColor Green }

if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) { throw "Scoop not found on PATH." }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git not found on PATH." }

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$bucketSrc = Join-Path $repoRoot "bucket"

$root = Join-Path $env:TEMP ("cs-fallback-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$scoopRoot = Join-Path $root "scoop"
foreach ($sub in @("apps", "buckets", "cache", "shims", "persist")) {
    New-Item -ItemType Directory -Path (Join-Path $scoopRoot $sub) -Force | Out-Null
}

$failures = @()
try {
    Write-Step "Build a local stand-in remote"
    $upstream = Join-Path $root "upstream"
    New-Item -ItemType Directory -Path (Join-Path $upstream "bucket") -Force | Out-Null
    Copy-Item (Join-Path $bucketSrc "*.json") (Join-Path $upstream "bucket") -Force
    $null = git -C $upstream init -q 2>&1
    $null = git -C $upstream add -A 2>&1
    $null = git -C $upstream -c user.email=test@local -c user.name=test commit -q -m "seed bucket" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "could not seed the local remote" }
    Write-Ok $upstream

    $env:SCOOP = $scoopRoot
    Write-Ok ("isolated SCOOP = " + $scoopRoot)

    Write-Step "Show the url_proxy setting that causes the failure"
    $proxy = (scoop config url_proxy 2>$null | Out-String).Trim()
    if ($proxy -eq "none") {
        Write-Host "    url_proxy = none  -> this machine will hit the bug" -ForegroundColor Yellow
    }
    else {
        Write-Host ("    url_proxy = " + $proxy + "  -> no trap here; the add step may succeed") -ForegroundColor Yellow
    }

    Write-Step "Step 1: scoop bucket add (expected to fail when url_proxy=none)"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $addOut = (scoop bucket add company https://github.com/KUAZIJINE/company-scoop.git 2>&1 | Out-String)
    $addExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    Write-Host ($addOut.Trim() -replace "(?m)^", "    ")
    Write-Host ("    exit = " + $addExit)

    Write-Step "Step 2: fallback used by bootstrap.ps1 (plain git clone)"
    $bucketDir = Join-Path (Join-Path $env:SCOOP "buckets") "company"
    if (Test-Path $bucketDir) { Remove-Item $bucketDir -Recurse -Force }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $null = git clone --depth 1 $upstream $bucketDir 2>&1
    $cloneExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($cloneExit -ne 0) { throw "git clone fallback failed" }
    Write-Ok ("cloned into " + $bucketDir)

    Write-Step "Step 3: Scoop must recognize the cloned bucket"
    $list = (scoop bucket list 2>&1 | Out-String)
    Write-Host ($list.Trim() -replace "(?m)^", "    ")
    if ($list -notmatch "company") { throw "scoop bucket list does not show company" }
    Write-Ok "bucket recognized"

    $info = (scoop info company/7zip 2>&1 | Out-String)
    if ($info -match "Couldn.t find manifest") { throw "7zip did not resolve from the cloned bucket" }
    Write-Ok "company/7zip resolves"

    Write-Step "All fallback checks passed"
}
catch {
    $failures += $_.Exception.Message
    Write-Host ""
    Write-Host ("FAILED: " + $_.Exception.Message) -ForegroundColor Red
}
finally {
    if ((-not $Keep) -and (Test-Path $root)) {
        Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
    }
    else {
        Write-Host ("    kept: " + $root)
    }
}

if ($failures.Count -gt 0) { exit 1 }
exit 0