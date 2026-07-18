$ErrorActionPreference = "Stop"

$tool = Join-Path $PSScriptRoot "Zed-Backup-Restore.ps1"
$originalAppData = $env:APPDATA
$originalLocalAppData = $env:LOCALAPPDATA
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ZedBackupTest-" + [guid]::NewGuid().ToString("N"))

try {
    $env:APPDATA = Join-Path $testRoot "Roaming"
    $env:LOCALAPPDATA = Join-Path $testRoot "Local"
    $backupDirectory = Join-Path $testRoot "Backups"

    New-Item -ItemType Directory -Path (Join-Path $env:APPDATA "Zed\snippets") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $env:LOCALAPPDATA "Zed\extensions") -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $env:APPDATA "Zed\settings.json") -Value '{"theme":"original"}' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $env:APPDATA "Zed\snippets\test.json") -Value '{"snippet":"original"}' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $env:LOCALAPPDATA "Zed\extensions\state.txt") -Value "original-state" -Encoding ASCII

    function global:Get-Process {
        param([string]$Name, [object]$ErrorAction)
        return @()
    }

    & $tool -Action Backup -Mode Full -BackupDirectory $backupDirectory
    $archive = (Get-ChildItem -LiteralPath $backupDirectory -Filter "Zed-Backup-Full-*.zip" | Select-Object -First 1).FullName
    if ([string]::IsNullOrWhiteSpace($archive)) { throw "Backup archive was not created." }

    Set-Content -LiteralPath (Join-Path $env:APPDATA "Zed\settings.json") -Value '{"theme":"changed"}' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $env:APPDATA "Zed\stale.txt") -Value "must-be-removed" -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $env:LOCALAPPDATA "Zed\extensions\state.txt") -Value "changed-state" -Encoding ASCII

    & $tool -Action Verify -Archive $archive
    & $tool -Action Restore -Archive $archive -BackupDirectory $backupDirectory -Yes

    if ((Get-Content -LiteralPath (Join-Path $env:APPDATA "Zed\settings.json") -Raw) -notmatch "original") {
        throw "Roaming restore mismatch."
    }
    if (Test-Path -LiteralPath (Join-Path $env:APPDATA "Zed\stale.txt")) {
        throw "A stale file was not removed during restore."
    }
    if ((Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA "Zed\extensions\state.txt") -Raw) -notmatch "original-state") {
        throw "Local restore mismatch."
    }
    if (-not (Get-ChildItem -LiteralPath (Join-Path $backupDirectory "Before Restore") -Filter "Before-Restore-Full-*.zip")) {
        throw "Pre-restore safety backup was not created."
    }

    Write-Host "Integration test passed." -ForegroundColor Green
}
finally {
    Remove-Item Function:\Get-Process -ErrorAction SilentlyContinue
    $env:APPDATA = $originalAppData
    $env:LOCALAPPDATA = $originalLocalAppData
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
