#Requires -Version 5.1
<#
    Thin CLI wrapper around Scoop for company usage.
    Does not change Scoop behavior; only adds convenience commands.
#>

$script:BucketName = "company"

function Set-CompanyScoopBucket {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    $script:BucketName = $Name
}

function Get-CompanyScoopRoot {
    if ($env:SCOOP) { return $env:SCOOP }
    return (Join-Path $env:USERPROFILE "scoop")
}

function Get-CompanyBucketPath {
    return (Join-Path (Get-CompanyScoopRoot) ("buckets\" + $script:BucketName + "\bucket"))
}

function Get-CompanyScoopApp {
    [CmdletBinding()]
    param([string]$Keyword = "")

    $dir = Get-CompanyBucketPath
    if (-not (Test-Path $dir)) {
        throw "Bucket directory not found: $dir. Run: scoop bucket add $script:BucketName <url>"
    }

    Get-ChildItem -Path $dir -Filter *.json -File |
        ForEach-Object {
            $json = Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            [pscustomobject]@{
                Name        = $_.BaseName
                Version     = $json.version
                Description = $json.description
            }
        } |
        Where-Object {
            (-not $Keyword) -or ($_.Name -like "*$Keyword*") -or ($_.Description -like "*$Keyword*")
        } |
        Sort-Object Name
}

function Install-CompanyScoopApp {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true, ValueFromPipeline = $true)][string]$Name)
    process {
        $full = "$script:BucketName/$Name"
        Write-Host "scoop install $full" -ForegroundColor Cyan
        scoop install $full
    }
}

function Update-CompanyScoopApp {
    [CmdletBinding()]
    param([string]$Name = "")
    if (-not $Name) {
        Write-Host "scoop update *" -ForegroundColor Cyan
        scoop update *
        return
    }
    $full = "$script:BucketName/$Name"
    Write-Host "scoop update $full" -ForegroundColor Cyan
    scoop update $full
}

function Get-CompanyScoopStatus {
    [CmdletBinding()]
    param()

    $apps = @(Get-CompanyScoopApp)
    $installed = @{}
    try {
        $listJson = scoop list --json 2>$null | ConvertFrom-Json
        foreach ($item in $listJson) {
            $installed[$item.Name] = $item.Version
        }
    }
    catch {
        Write-Warning "scoop list --json not supported, falling back to text parsing"
        scoop list | ForEach-Object {
            if ($_ -match '^(\S+)\s+(\S+)') {
                $installed[$Matches[1]] = $Matches[2]
            }
        }
    }

    foreach ($app in $apps) {
        $current = $installed[$app.Name]
        $state = "not-installed"
        if ($current) {
            if ($current -eq $app.Version) { $state = "up-to-date" } else { $state = "update-available" }
        }
        [pscustomobject]@{
            Name      = $app.Name
            Version   = $app.Version
            Installed = if ($current) { $current } else { "-" }
            State     = $state
        }
    }
}

Export-ModuleMember -Function Set-CompanyScoopBucket, Get-CompanyScoopApp, Install-CompanyScoopApp, Update-CompanyScoopApp, Get-CompanyScoopStatus
