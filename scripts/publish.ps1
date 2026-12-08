#Requires -Version 5.1
<#
.SYNOPSIS
    Publish an app to the bucket: hash, manifest, optional upload, branch, push.

.DESCRIPTION
    Two modes:

    1) The installer is already hosted (GitHub Releases, Gitea Releases,
       Nexus, MinIO, nginx). Pass -ArtifactUrl; the script only writes
       the manifest.

    2) You only have a local file. Pass -Upload with -Provider plus the
       repository coordinates and a token in GH_TOKEN (GitHub) or
       GITEA_TOKEN (Gitea). The script creates a release, uploads the
       asset, and derives ArtifactUrl from the download URL.

.PARAMETER Path
    Local installer path: used for SHA256 and, with -Upload, for the upload.

.PARAMETER Name
    Package name: lowercase letters, digits and hyphens.

.PARAMETER Version
    Version string, e.g. 1.2.3

.PARAMETER ArtifactUrl
    http(s) download URL. Required unless -Upload is used.

.PARAMETER Upload
    Upload Path to a release and derive ArtifactUrl automatically.

.PARAMETER Provider
    github (default) or gitea.

.PARAMETER Owner
    Account or organization hosting the artifacts repository.

.PARAMETER ArtifactRepo
    Repository that stores release assets.

.PARAMETER GiteaBase
    Gitea base URL. Only used when -Provider gitea.

.PARAMETER Token
    API token. Defaults to GH_TOKEN for GitHub, GITEA_TOKEN for Gitea.

.PARAMETER NoPush
    Only write the manifest; do not create a branch or push.

.EXAMPLE
    .\publish.ps1 -Path .\tool-1.2.3.zip -Name tool -Version 1.2.3 -Bin tool.exe -ArtifactUrl https://github.com/KUAZIJINE/artifacts/releases/download/v1.2.3/tool-1.2.3.zip

.EXAMPLE
    $env:GH_TOKEN = "ghp_xxx"
    .\publish.ps1 -Path .\tool-1.2.3.zip -Name tool -Version 1.2.3 -Bin tool.exe -Upload -Owner KUAZIJINE -ArtifactRepo artifacts
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$ArtifactUrl = "",
    [string]$Description = "",
    [string]$Bin = "",
    [string]$ExtractDir = "",
    [string]$Homepage = "",
    [string]$License = "Proprietary",
    [string]$BucketDir = "",
    [switch]$Upload,
    [ValidateSet("github", "gitea")]
    [string]$Provider = "github",
    [string]$Owner = "KUAZIJINE",
    [string]$ArtifactRepo = "artifacts",
    [string]$GiteaBase = "https://gitea.example.local",
    [string]$Token = "",
    [switch]$NoPush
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

# ---------- validate input ----------
if ($Name -notmatch "^[a-z0-9][a-z0-9-]*$") {
    throw "Invalid package name. Use lowercase letters, digits and hyphens."
}
if ($Version -notmatch "^[0-9]+\.[0-9]+") {
    throw "Invalid version. Expected something like 1.2.3"
}
if ((-not $Upload) -and (-not $ArtifactUrl)) {
    throw "Provide -ArtifactUrl, or use -Upload to push the file to a release first."
}
if ($ArtifactUrl -and ($ArtifactUrl -notmatch "^https?://")) {
    throw "ArtifactUrl must be an http(s) URL."
}

$file = Get-Item -Path $Path -ErrorAction Stop
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
if (-not $BucketDir) {
    $BucketDir = Join-Path $repoRoot "bucket"
}
if (-not (Test-Path $BucketDir)) {
    throw "Bucket directory not found: $BucketDir"
}
if (-not $Homepage) {
    if ($Provider -eq "gitea") { $Homepage = "$GiteaBase/$Owner/$ArtifactRepo" }
    else { $Homepage = "https://github.com/$Owner/$ArtifactRepo" }
}

# ---------- optional upload ----------
if ($Upload) {
    if (-not $Token) {
        if ($Provider -eq "gitea") { $Token = $env:GITEA_TOKEN }
        else { $Token = $env:GH_TOKEN }
    }
    if (-not $Token) {
        $envName = if ($Provider -eq "gitea") { "GITEA_TOKEN" } else { "GH_TOKEN" }
        throw ("Upload requires a token. Pass -Token or set the " + $envName + " environment variable.")
    }
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curl) {
        throw "Upload requires curl.exe (bundled with Windows 10 1803 and later)."
    }

    $tag = "v" + $Version

    if ($Provider -eq "gitea") {
        $api = $GiteaBase + "/api/v1/repos/" + $Owner + "/" + $ArtifactRepo + "/releases"
        $authHeader = "Authorization: token " + $Token
        $uploadBase = $api
    }
    else {
        $api = "https://api.github.com/repos/" + $Owner + "/" + $ArtifactRepo + "/releases"
        $authHeader = "Authorization: Bearer " + $Token
        $uploadBase = "https://uploads.github.com/repos/" + $Owner + "/" + $ArtifactRepo + "/releases"
    }

    Write-Step "Create release $tag in $Owner/$ArtifactRepo ($Provider)"
    $bodyObj = @{ tag_name = $tag; name = $tag; draft = $false; prerelease = $false }
    $bodyJson = $bodyObj | ConvertTo-Json -Compress
    $bodyFile = Join-Path $env:TEMP "release-body.json"
    [System.IO.File]::WriteAllText($bodyFile, $bodyJson, (New-Object System.Text.UTF8Encoding($false)))

    $releaseJson = & curl.exe -sS -X POST $api -H $authHeader -H "Content-Type: application/json" -H "Accept: application/vnd.github+json" --data-binary ("@" + $bodyFile)
    $release = $null
    try { $release = $releaseJson | ConvertFrom-Json } catch { }
    if (-not $release -or -not $release.id) {
        throw "Failed to create release. Response: $releaseJson"
    }
    Write-Ok ("release id = " + $release.id)

    Write-Step ("Upload " + $file.Name)
    $uploadUrl = $uploadBase + "/" + $release.id + "/assets?name=" + $file.Name
    $assetJson = & curl.exe -sS -X POST $uploadUrl -H $authHeader -H "Accept: application/vnd.github+json" -H "Content-Type: application/octet-stream" --data-binary ("@" + $file.FullName)
    $asset = $null
    try { $asset = $assetJson | ConvertFrom-Json } catch { }
    if (-not $asset -or -not $asset.browser_download_url) {
        throw "Upload failed. Response: $assetJson"
    }
    $ArtifactUrl = $asset.browser_download_url
    Write-Ok ("url = " + $ArtifactUrl)
}

# ---------- hash ----------
Write-Step "Compute SHA256"
$hash = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLower()
Write-Ok $hash

# ---------- manifest ----------
Write-Step "Write manifest"
$manifest = [ordered]@{
    version     = $Version
    description = $Description
    homepage    = $Homepage
    license     = $License
    url         = $ArtifactUrl
    hash        = "sha256:" + $hash
}
if ($ExtractDir) { $manifest["extract_dir"] = $ExtractDir }
if ($Bin) { $manifest["bin"] = $Bin }

$target = Join-Path $BucketDir ($Name + ".json")
$json = $manifest | ConvertTo-Json -Depth 6
# Write without BOM so Scoop and JSON parsers stay happy and diffs stay clean.
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($target, $json, $utf8NoBom)
Write-Ok ("written: " + $target)

if ($NoPush) {
    Write-Step "Skip push (-NoPush)"
    Write-Host ("    review " + $target + " and commit manually")
    return
}

# ---------- commit ----------
Write-Step "Commit and push"
Push-Location $repoRoot
try {
    $branch = "publish/" + $Name + "-" + $Version
    $current = git rev-parse --abbrev-ref HEAD
    git checkout -b $branch
    git add ("bucket/" + $Name + ".json")
    git commit -m ("feat(bucket): add " + $Name + " " + $Version)
    git push -u origin $branch
    Write-Host ""
    Write-Host ("Pushed branch: " + $branch) -ForegroundColor Green
    Write-Host "Open a pull request and merge into main."
    Write-Host ("Switch back with: git checkout " + $current)
}
finally {
    Pop-Location
}
