#Requires -Version 5.1
<#
.SYNOPSIS
    End-to-end local test: manifest -> hash -> extract -> shim -> run -> uninstall.

.DESCRIPTION
    Uses an isolated SCOOP root under %TEMP%, so your real install is untouched.

    About the download step: some Scoop distributions (notably the Chinese mirror
    installer) patch download.ps1 with a Url_Proxy wrapper that rewrites every
    non-public URL through a proxy host. That breaks http://127.0.0.1 downloads.
    When this script detects the patch, it seeds the Scoop cache with the local
    package instead, so the rest of the chain is still verified end to end.

.PARAMETER Port
    Local HTTP port. Default 18741.

.PARAMETER Keep
    Keep the scratch directory for inspection.

.EXAMPLE
    .\test-local.ps1
#>
[CmdletBinding()]
param(
    [int]$Port = 18741,
    [switch]$Keep
)

$ErrorActionPreference = "Stop"

function Write-Step { param([string]$m) Write-Host ""; Write-Host "==> $m" -ForegroundColor Cyan }
function Write-Ok   { param([string]$m) Write-Host "    $m" -ForegroundColor Green }
function Write-Warn { param([string]$m) Write-Host "    $m" -ForegroundColor Yellow }
function Assert-True {
    param([bool]$c, [string]$m)
    if (-not $c) { throw ("ASSERT FAILED: " + $m) }
    Write-Host ("    ok: " + $m) -ForegroundColor Green
}

if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) { throw "Scoop not found on PATH." }

# Detect the Url_Proxy patch that rewrites local URLs.
# The scoop command is a shim, so resolve the real lib directory under apps/scoop/current.
$hasUrlProxy = $false
$scoopHome = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE "scoop" }
# Url_Proxy is defined in core.ps1 in the Chinese mirror build.
$libDirs = @(
    (Join-Path $scoopHome "apps\scoop\current\lib"),
    (Join-Path (Split-Path (Get-Command scoop).Source -Parent) "..\apps\scoop\current\lib")
)
foreach ($libDir in $libDirs) {
    if (-not (Test-Path $libDir)) { continue }
    $coreFile = Join-Path $libDir "core.ps1"
    if (-not (Test-Path $coreFile)) { continue }
    try {
        $hasUrlProxy = ((Get-Content $coreFile -Raw) -match "function Url_Proxy")
        break
    }
    catch { }
}

$root = Join-Path $env:TEMP ("cs-test-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$scoopRoot = Join-Path $root "scoop"
foreach ($sub in @("apps", "buckets", "cache", "shims", "persist")) {
    New-Item -ItemType Directory -Path (Join-Path $scoopRoot $sub) -Force | Out-Null
}

# Isolate from the real install.
$env:SCOOP = $scoopRoot
Write-Ok ("isolated SCOOP = " + $scoopRoot)
if ($hasUrlProxy) {
    Write-Warn "local Scoop has a Url_Proxy patch; localhost download will be rewritten."
    Write-Warn "the test will seed the cache instead of downloading."
}

$serverProc = $null
$failures = @()
try {
    # ---------- 1. build package ----------
    Write-Step "Build test package"
    $pkgSrc = Join-Path $root "pkg"
    New-Item -ItemType Directory -Path $pkgSrc -Force | Out-Null
    $cmdText = "@echo off" + [Environment]::NewLine + "echo hello-from-company-scoop"
    Set-Content -Path (Join-Path $pkgSrc "hello.cmd") -Value $cmdText -Encoding ASCII
    $zipName = "hello-1.0.0.zip"
    $zipPath = Join-Path $root $zipName
    Compress-Archive -Path (Join-Path $pkgSrc "*") -DestinationPath $zipPath -Force
    $hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLower()
    Write-Ok ("sha256 = " + $hash)

    # ---------- 2. serve over HTTP ----------
    Write-Step ("Serve on http://127.0.0.1:" + $Port)
    $serveScript = Join-Path $PSScriptRoot "_serve.ps1"
    if (-not (Test-Path $serveScript)) { throw "Missing helper: $serveScript" }
    $srvArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $serveScript, "-Port", "$Port", "-Root", $root)
    $serverProc = Start-Process -FilePath "powershell" -ArgumentList $srvArgs -PassThru -WindowStyle Hidden

    $url = "http://127.0.0.1:" + $Port + "/" + $zipName
    $ok = $false
    for ($i = 0; $i -lt 20; $i++) {
        try {
            $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 3
            if ($r.StatusCode -eq 200) { $ok = $true; break }
        }
        catch { Start-Sleep -Milliseconds 400 }
    }
    Assert-True $ok "package reachable over HTTP"

    # ---------- 3. write manifest ----------
    Write-Step "Write manifest"
    $bucketParent = Join-Path $scoopRoot "buckets\local"
    $bucketDir = Join-Path $bucketParent "bucket"
    New-Item -ItemType Directory -Path $bucketDir -Force | Out-Null
    $m = [ordered]@{
        version     = "1.0.0"
        description = "Local end-to-end test"
        homepage    = "https://example.local"
        license     = "MIT"
        url         = $url
        hash        = "sha256:" + $hash
        bin         = "hello.cmd"
    }
    $manifestPath = Join-Path $bucketDir "hello.json"
    [System.IO.File]::WriteAllText($manifestPath, ($m | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    Write-Ok $manifestPath

    $null = git -C $bucketParent init -q 2>&1
    $null = git -C $bucketParent add -A 2>&1
    $null = git -C $bucketParent -c user.email=test@local -c user.name=test commit -q -m "test: seed bucket" 2>&1
    Write-Ok "bucket is a git repo with one commit"

    # ---------- 4. seed cache when the URL proxy would rewrite localhost ----------
    if ($hasUrlProxy) {
        Write-Step "Seed Scoop cache (bypasses the Url_Proxy patch)"
        $urlStream = [System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($url))
        $sha7 = (Get-FileHash -Algorithm SHA256 -InputStream $urlStream).Hash.ToLower().Substring(0, 7)
        $cacheFile = Join-Path $scoopRoot ("cache\hello#1.0.0#" + $sha7 + ".zip")
        Copy-Item $zipPath $cacheFile -Force
        Assert-True (Test-Path $cacheFile) ("cache seeded: " + (Split-Path $cacheFile -Leaf))
    }

    # ---------- 5. install ----------
    Write-Step "scoop install local/hello"
    # Adding the shims dir to PATH touches HKCU; a restricted shell can deny that.
    # It is unrelated to the package chain, so record it and keep going.
    $installOut = ""
    try {
        $installOut = (scoop install "local/hello" 2>&1 | Out-String)
    }
    catch {
        # Scoop updates PATH via HKCU, which a restricted shell can deny. That is
        # unrelated to the package chain, so keep the partial output and continue.
        $installOut += [Environment]::NewLine + $_.Exception.Message
    }
    Write-Host ($installOut -replace "(?m)^", "    ")
    if ($installOut -match "registry access is not allowed") {
        Write-Warn "PATH update was blocked by the sandbox; harmless for this test."
    }
    $sandboxBlocked = ($installOut -match "registry access is not allowed")
    if ($sandboxBlocked) {
        # This shell cannot write HKCU, so Scoop stops while adding shims to PATH.
        # Everything up to that point is still real evidence, so verify it and skip the rest.
        Write-Warn "PATH registration is blocked in this shell; verifying what landed on disk."
        $appDir = Join-Path $scoopRoot "apps\hello\1.0.0"
        Assert-True (Test-Path $appDir) ("app extracted to: " + $appDir)
        Assert-True (Test-Path (Join-Path $appDir "hello.cmd")) "hello.cmd present in the app dir"
        Write-Step "Partial pass"
        Write-Host "    install/hash/extract verified; shim, run and uninstall need a normal PowerShell." -ForegroundColor Yellow
        Write-Host "    run this script outside the restricted shell for the full chain." -ForegroundColor Yellow
        return
    }

    $shimPath = Join-Path $scoopRoot "shims\hello.cmd"
    Assert-True (Test-Path $shimPath) ("shim created: " + $shimPath)

    $shim = Join-Path $scoopRoot "shims\hello.cmd"
    Assert-True (Test-Path $shim) ("shim created: " + $shim)

    # ---------- 6. run ----------
    Write-Step "Run shim"
    $out = (& $shim 2>&1 | Out-String)
    Assert-True ($out -match "hello-from-company-scoop") "shim prints expected output"

    # ---------- 7. uninstall ----------
    Write-Step "scoop uninstall hello"
    $unOut = (scoop uninstall hello 2>&1 | Out-String)
    Write-Host ($unOut -replace "(?m)^", "    ")
    Assert-True (-not (Test-Path $shim)) "shim removed"

    Write-Step "All checks passed"
}
catch {
    $failures += $_.Exception.Message
    Write-Host ""
    Write-Host ("FAILED: " + $_.Exception.Message) -ForegroundColor Red
}
finally {
    if ($serverProc -and -not $serverProc.HasExited) {
        Stop-Process -Id $serverProc.Id -Force -ErrorAction SilentlyContinue
    }
    if ((-not $Keep) -and (Test-Path $root)) {
        Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
    }
    else {
        Write-Host ("    kept: " + $root)
    }
}

if ($failures.Count -gt 0) { exit 1 }
exit 0
