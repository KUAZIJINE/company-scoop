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
    scoop bucket add $BucketName $bucketUrl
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
