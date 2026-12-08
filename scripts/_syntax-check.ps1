$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$files = @()
$files += @(Get-ChildItem -Path $root -Filter *.ps1 -File)
$files += @(Get-ChildItem -Path $root -Filter *.psm1 -File)
$bad = 0
foreach ($f in $files) {
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        $bad++
        Write-Host ("FAIL " + $f.Name)
        foreach ($e in $errors) { Write-Host ("  L" + $e.Extent.StartLineNumber + ": " + $e.Message) }
    } else {
        Write-Host ("OK   " + $f.Name)
    }
}
if ($bad -gt 0) { exit 1 }
exit 0
