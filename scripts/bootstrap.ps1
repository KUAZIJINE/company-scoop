#Requires -Version 5.1
<#
.SYNOPSIS
    Bootstrap the company Scoop environment from a GitHub or Gitea bucket repo.

.DESCRIPTION
    Installs the official Scoop, ensures git, adds the bucket repo,
    and installs a few base apps. Never writes secrets or tokens.

.PARAMETER Provider
    github (default) or gitea.

.PARAMETER Owner
    Account or organization that owns the bucket repo.

.PARAMETER Repo
    Bucket repository name, e.g. company-scoop.

.PARAMETER GiteaBase
    Gitea base URL. Only used when -Provider gitea.

.PARAMETER BucketName
    Local bucket alias. Default: company.

.PARAMETER UrlProxy
    Value to write into scoop's url_proxy config when a forked Scoop is found.
    Some forks treat 'none' as a literal URL prefix instead of 'off'.
    Default: https://gh-proxy.com

.PARAMETER ScoopBranch
    Optional. When the installed Scoop is the Chinese mirror fork, switch it
    to this branch before anything else. 'archive' is the fork's unmodified
    copy of upstream Scoop and has no Url_Proxy at all.
    Example: -ScoopBranch archive

.PARAMETER ScoopInstallUrl
    Optional internal Scoop installer URL. Defaults to https://get.scoop.sh

.PARAMETER BaseApps
    Base apps to install on first run. Default: git, 7zip

.EXAMPLE
    .\bootstrap.ps1 -Owner KUAZIJINE -Repo company-scoop

.EXAMPLE
    .\bootstrap.ps1 -Provider gitea -GiteaBase https://gitea.example.local -Owner company -Repo test
#>
[CmdletBinding()]
param(
    [ValidateSet("github", "gitea")]
    [string]$Provider = "github",
    [string]$Owner = "KUAZIJINE",
    [string]$Repo = "company-scoop",
    [string]$GiteaBase = "https://gitea.example.local",
    [string]$BucketName = "company",
    [string]$UrlProxy = "https://gh-proxy.com",
    [string]$ScoopBranch = "",
    [string]$ScoopInstallUrl = "",
    [string[]]$BaseApps = @("git", "7zip"),
    [switch]$SkipBaseApps
)

$ErrorActionPreference = "Stop"

function Write-Step {
    param([string]$Message)
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Ok {
    param([string]$Message)
    Write-Host "    $Message" -ForegroundColor Green
}

if ($Provider -eq "gitea") {
    $bucketUrl = "$GiteaBase/$Owner/$Repo.git"
}
else {
    $bucketUrl = "https://github.com/$Owner/$Repo.git"
}

# ---------- 1. Scoop ----------
Write-Step "Check Scoop"
if (Get-Command scoop -ErrorAction SilentlyContinue) {
    Write-Ok "already installed: $((Get-Command scoop).Source)"
}
else {
    if ($ScoopInstallUrl) {
        Write-Ok "using internal installer: $ScoopInstallUrl"
        $installer = Join-Path $env:TEMP "scoop-install.ps1"
        Invoke-WebRequest -Uri $ScoopInstallUrl -OutFile $installer -UseBasicParsing
        & $installer
    }
    else {
        Write-Ok "using official installer: https://get.scoop.sh"
        Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
        Invoke-Expression (Invoke-RestMethod -Uri "https://get.scoop.sh")
    }
    if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
        throw "Scoop install failed. Check network or pass -ScoopInstallUrl with an internal mirror."
    }
}

# ---------- 2. git ----------
Write-Step "Ensure git (the bucket is fetched over git)"
if (Get-Command git -ErrorAction SilentlyContinue) {
    Write-Ok "git already installed"
}
else {
    scoop install git
}

# ---------- 2b. forked Scoop / url_proxy ----------
# The Chinese mirror fork (scoop_repo = gitee.com/scoop-installer/Scoop) adds a
# Url_Proxy helper to lib/core.ps1 that rewrites every download URL. Upstream
# Scoop has no such function. Detect it by looking at the installed files.
Write-Step "Check for a forked Scoop"
# "scoop prefix scoop" is the reliable way to find the install dir; Get-Command
# scoop points at the shim under $SCOOP\shims.
$scoopCore = ""
try {
    $scoopHome = (scoop prefix scoop 2>$null | Out-String).Trim()
    if ($scoopHome) { $scoopCore = Join-Path $scoopHome "lib\core.ps1" }
}
catch {
    $scoopCore = ""
}

$isFork = $false
if ($scoopCore -and (Test-Path $scoopCore)) {
    $isFork = ((Get-Content $scoopCore -Raw) -match "function Url_Proxy")
}

if (-not $isFork) {
    Write-Ok "upstream Scoop, no Url_Proxy patch"
}
else {
    Write-Host "    this Scoop is the Chinese mirror fork (it has Url_Proxy in lib/core.ps1)" -ForegroundColor Yellow
    Write-Host "    that helper rewrites download URLs and breaks localhost / bucket add" -ForegroundColor Yellow

    if ($ScoopBranch) {
        Write-Ok "switching Scoop to branch $ScoopBranch (the fork's unmodified copy of upstream)"
        scoop config scoop_branch $ScoopBranch
        scoop update
        $isFork = ((Get-Content $scoopCore -Raw) -match "function Url_Proxy")
        if (-not $isFork) { Write-Ok "Url_Proxy is gone after the branch switch" }
    }

    if ($isFork) {
        $currentProxy = ""
        try {
            $currentProxy = (scoop config url_proxy 2>$null | Out-String).Trim()
        }
        catch {
            $currentProxy = ""
        }

        if ($currentProxy -eq "none" -or $currentProxy -eq "'none'") {
            Write-Host "    url_proxy is 'none', which this fork treats as a literal prefix" -ForegroundColor Yellow
            Write-Host "    (it produces URLs like none/https://..., breaking every download and bucket add)" -ForegroundColor Yellow
            Write-Ok "scoop config url_proxy $UrlProxy"
            scoop config url_proxy $UrlProxy
        }
        elseif ($currentProxy -match "is not set") {
            Write-Ok "url_proxy not set, the fork falls back to its built-in default"
        }
        else {
            Write-Ok "url_proxy = $currentProxy"
        }
    }
}

# ---------- 3. bucket ----------
Write-Step "Add bucket: $BucketName -> $bucketUrl"
$bucketNames = @()
try {
    $bucketNames = @(scoop bucket list | ForEach-Object {
            if ($_ -match '^(\S+)') { $Matches[1] }
        })
}
catch {
    $bucketNames = @()
}

if ($bucketNames -contains $BucketName) {
    Write-Ok "bucket $BucketName already exists, running scoop update"
    scoop update
}
else {
    Write-Ok "scoop bucket add $BucketName $bucketUrl"
    $addOk = $true
    try {
        scoop bucket add $BucketName $bucketUrl
        if ($LASTEXITCODE -ne 0) { $addOk = $false }
    }
    catch {
        $addOk = $false
    }

    if (-not $addOk) {
        # scoop bucket add runs the URL through the url_proxy helper, which some
        # builds mangle. Cloning by hand and pointing scoop at the directory is
        # equivalent: any folder under $SCOOP\buckets is picked up as a bucket.
        Write-Host "    bucket add failed, falling back to a plain git clone" -ForegroundColor Yellow
        $bucketDir = Join-Path (Join-Path $env:SCOOP "buckets") $BucketName
        if (Test-Path $bucketDir) {
            Remove-Item $bucketDir -Recurse -Force
        }
        # git writes progress to stderr; with $ErrorActionPreference=Stop a
        # redirected native command would turn that into a terminating error.
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        git clone --depth 1 $bucketUrl $bucketDir
        $cloneExit = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($cloneExit -ne 0) {
            throw "git clone failed too. Check network access to $bucketUrl"
        }
        Write-Ok "cloned into $bucketDir"
    }
}

# ---------- 4. base apps ----------
if (-not $SkipBaseApps) {
    Write-Step "Install base apps"
    foreach ($app in $BaseApps) {
        $installed = @()
        try {
            $installed = @(scoop list $app | ForEach-Object {
                    if ($_ -match '^(\S+)') { $Matches[1] }
                })
        }
        catch {
            $installed = @()
        }
        if ($installed -contains $app) {
            Write-Ok "$app already installed"
            continue
        }
        Write-Ok "scoop install $app"
        scoop install $app
    }
}

# ---------- 5. summary ----------
Write-Step "Done"
Write-Host "    provider     : $Provider"
Write-Host "    bucket       : $BucketName"
Write-Host "    repo         : $bucketUrl"
Write-Host "    list apps    : scoop search $BucketName/"
Write-Host "    install demo : scoop install $BucketName/localsend"
