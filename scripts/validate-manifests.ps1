#Requires -Version 5.1
<#
    Static validation of every manifest under bucket/.
    No network access, no install.

    Accepts both shapes:
      - flat:         url / hash at the top level
      - architecture: url / hash nested under "architecture".<arch>
#>
$ErrorActionPreference = "Stop"

$bucketDir = Join-Path $PSScriptRoot "..\bucket"
$files = @(Get-ChildItem -Path $bucketDir -Filter *.json -File)
if ($files.Count -eq 0) {
    throw "No manifest found in: $bucketDir"
}

$required = @("version", "description", "homepage", "license")
$failed = 0

function Test-UrlHash {
    param($node, [string]$label, [string]$file)
    $url = [string]$node.url
    $hash = [string]$node.hash
    if (-not $url) {
        Write-Host ("[FAIL] {0} {1}: missing url" -f $file, $label) -ForegroundColor Red
        return $false
    }
    if ($url -notmatch '^https?://') {
        Write-Host ("[FAIL] {0} {1}: url must be http(s): {2}" -f $file, $label, $url) -ForegroundColor Red
        return $false
    }
    if (-not $hash) {
        Write-Host ("[FAIL] {0} {1}: missing hash" -f $file, $label) -ForegroundColor Red
        return $false
    }
    if ($hash -notmatch '^(sha256:)?[a-fA-F0-9]{64}$') {
        Write-Host ("[FAIL] {0} {1}: hash must be 64 hex chars, optional sha256: prefix" -f $file, $label) -ForegroundColor Red
        return $false
    }
    return $true
}

foreach ($file in $files) {
    try {
        $json = Get-Content $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        Write-Host ("[FAIL] {0} JSON parse error: {1}" -f $file.Name, $_.Exception.Message) -ForegroundColor Red
        $failed++
        continue
    }

    $props = @($json.PSObject.Properties.Name)
    $missing = @($required | Where-Object { $props -notcontains $_ })
    if ($missing.Count -gt 0) {
        Write-Host ("[FAIL] {0} missing fields: {1}" -f $file.Name, ($missing -join ", ")) -ForegroundColor Red
        $failed++
        continue
    }

    if ($file.BaseName -notmatch '^[a-z0-9][a-z0-9-]*$') {
        Write-Host ("[FAIL] {0} package name must be lowercase letters, digits and hyphens" -f $file.Name) -ForegroundColor Red
        $failed++
        continue
    }

    $ok = $true
    $count = 0
    if ($props -contains "architecture") {
        foreach ($arch in @($json.architecture.PSObject.Properties)) {
            $count++
            if (-not (Test-UrlHash -node $arch.Value -label ("architecture." + $arch.Name) -file $file.Name)) { $ok = $false }
        }
    }
    else {
        $count++
        if (-not (Test-UrlHash -node $json -label "url/hash" -file $file.Name)) { $ok = $false }
    }

    if (-not $ok) { $failed++; continue }

    Write-Host ("[OK]   {0} {1} ({2} arch)" -f $file.Name, $json.version, $count) -ForegroundColor Green
}

Write-Host ""
if ($failed -gt 0) {
    throw "$failed manifest(s) failed validation"
}
Write-Host "All $($files.Count) manifest(s) passed" -ForegroundColor Green
