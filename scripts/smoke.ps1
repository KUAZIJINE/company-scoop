#Requires -Version 5.1
<#
.SYNOPSIS
    Network-free smoke test: validate manifests and confirm Scoop can read them.

.DESCRIPTION
    Does not download and does not install anything.
    It verifies:
      - every manifest parses and has the required fields
      - Scoop recognizes the bucket and resolves each app

    Runs against an isolated SCOOP root under %TEMP%, so your real install is untouched.

.EXAMPLE
    .\smoke.ps1
#>
[CmdletBinding()]
param([switch]$Keep)

$ErrorActionPreference = "Stop"

function Write-Step { param([string]$m) Write-Host ""; Write-Host "==> $m" -ForegroundColor Cyan }
function Write-Ok   { param([string]$m) Write-Host "    $m" -ForegroundColor Green }
function Assert-True {
    param([bool]$c, [string]$m)
    if (-not $c) { throw ("ASSERT FAILED: " + $m) }
    Write-Host ("    ok: " + $m) -ForegroundColor Green
}

if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) { throw "Scoop not found on PATH." }

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$bucketSrc = Join-Path $repoRoot "bucket"

$root = Join-Path $env:TEMP ("cs-smoke-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$scoopRoot = Join-Path $root "scoop"
foreach ($sub in @("apps", "buckets", "cache", "shims", "persist")) {
    New-Item -ItemType Directory -Path (Join-Path $scoopRoot $sub) -Force | Out-Null
}

# Isolate from the real install.
$env:SCOOP = $scoopRoot
Write-Ok ("isolated SCOOP = " + $scoopRoot)

$failures = @()
try {
    # ---------- 1. static validation ----------
    Write-Step "Validate manifests (static)"
    $validator = Join-Path $PSScriptRoot "validate-manifests.ps1"
    & powershell -NoProfile -ExecutionPolicy Bypass -File $validator
    Assert-True ($LASTEXITCODE -eq 0) "all manifests pass validation"

    # ---------- 2. register bucket ----------
    # "scoop bucket add <path>" only accepts git URLs, so create the bucket layout
    # directly and make it a git repo: Scoop shells out to git inside bucket dirs.
    Write-Step "Register bucket directory"
    $bucketParent = Join-Path $scoopRoot "buckets\company-local"
    $bucketDir = Join-Path $bucketParent "bucket"
    New-Item -ItemType Directory -Path $bucketDir -Force | Out-Null
    Copy-Item (Join-Path $bucketSrc "*.json") $bucketDir -Force

    $manifests = @(Get-ChildItem $bucketDir -Filter *.json -File)
    Assert-True ($manifests.Count -gt 0) ("copied " + $manifests.Count + " manifest(s)")

    $gitOut = (git -C $bucketParent init -q 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { throw ("git init failed: " + $gitOut) }
    # Scoop reads the bucket HEAD, so the repo needs at least one commit.
    $null = git -C $bucketParent add -A 2>&1
    $null = git -C $bucketParent -c user.email=smoke@local -c user.name=smoke commit -q -m "smoke: seed bucket" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git commit failed for the temp bucket" }
    Write-Ok "bucket is a git repo with one commit"

    $listOut = (scoop bucket list 2>&1 | Out-String)
    Write-Host ($listOut -replace "(?m)^", "    ")
    Assert-True ($listOut -match "company-local") "scoop bucket list shows company-local"

    # ---------- 3. Scoop resolves every manifest ----------
    Write-Step "scoop info for each manifest"
    foreach ($f in $manifests) {
        $name = $f.BaseName
        $infoOut = (scoop info ("company-local/" + $name) 2>&1 | Out-String)
        Write-Host ($infoOut -replace "(?m)^", "    ")
        Assert-True ($infoOut -notmatch "Couldn.t find manifest") ("resolved " + $name)
        Assert-True ($infoOut -match "Version") ($name + " reports a version")
    }

    Write-Step "All smoke checks passed"
    Write-Host ""
    Write-Host "Next: .\test-local.ps1   (full install chain, needs localhost HTTP)" -ForegroundColor Cyan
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
