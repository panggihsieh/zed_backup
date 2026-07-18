[CmdletBinding()]
param(
    [ValidateSet("Menu", "Backup", "Verify", "Restore")]
    [string]$Action = "Menu",

    [ValidateSet("Config", "Full")]
    [string]$Mode = "Full",

    [string]$Archive,

    [string]$BackupDirectory = (Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Zed Backups"),

    [switch]$Yes
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"

$script:ToolVersion = "1.0.0"
$script:RoamingZed = Join-Path $env:APPDATA "Zed"
$script:LocalZed = Join-Path $env:LOCALAPPDATA "Zed"

function Write-Title {
    param([string]$Text)
    Write-Host ""
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

function Assert-ZedIsClosed {
    $zedProcesses = @(Get-Process -Name "Zed" -ErrorAction SilentlyContinue)
    if ($zedProcesses.Count -gt 0) {
        throw "Zed is running. Close Zed completely, then run this tool again."
    }
}

function Copy-DirectoryContent {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    if (Test-Path -LiteralPath $Source -PathType Container) {
        Get-ChildItem -LiteralPath $Source -Force | Copy-Item -Destination $Destination -Recurse -Force
    }
}

function Get-DirectoryStats {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return [ordered]@{ FileCount = 0; TotalBytes = 0 }
    }

    $files = @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue)
    $totalBytes = ($files | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $totalBytes) { $totalBytes = 0 }

    return [ordered]@{
        FileCount = $files.Count
        TotalBytes = [long]$totalBytes
    }
}

function Test-ZedArchive {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [switch]$Quiet
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Backup archive not found: $Path"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = $null
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Path).Path)
        $entryNames = @($zip.Entries | ForEach-Object { $_.FullName.Replace("\", "/") })
        foreach ($entryName in $entryNames) {
            if ($entryName.StartsWith("/") -or $entryName -match '(^|/)\.\.(/|$)') {
                throw "Unsafe path found in ZIP: $entryName"
            }
        }
        if ($entryNames -notcontains "manifest.json") {
            throw "This is not a Zed backup created by this tool: manifest.json is missing."
        }

        foreach ($entry in $zip.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $inputStream = $null
            try {
                $inputStream = $entry.Open()
                $inputStream.CopyTo([System.IO.Stream]::Null)
            }
            finally {
                if ($null -ne $inputStream) { $inputStream.Dispose() }
            }
        }
    }
    catch {
        throw "Backup verification failed: $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $zip) { $zip.Dispose() }
    }

    if (-not $Quiet) {
        Write-Host "Backup verified: $Path" -ForegroundColor Green
    }
    return $true
}

function New-ZedBackup {
    param(
        [ValidateSet("Config", "Full")][string]$BackupMode,
        [string]$DestinationDirectory,
        [switch]$SkipClosedCheck,
        [string]$NamePrefix = "Zed-Backup"
    )

    if (-not $SkipClosedCheck) { Assert-ZedIsClosed }
    if (-not (Test-Path -LiteralPath $script:RoamingZed -PathType Container)) {
        throw "Zed configuration directory not found: $script:RoamingZed"
    }

    New-Item -ItemType Directory -Path $DestinationDirectory -Force | Out-Null
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $archivePath = Join-Path $DestinationDirectory "$NamePrefix-$BackupMode-$timestamp.zip"
    $staging = Join-Path ([System.IO.Path]::GetTempPath()) ("ZedBackup-" + [guid]::NewGuid().ToString("N"))

    try {
        New-Item -ItemType Directory -Path $staging | Out-Null
        Copy-DirectoryContent -Source $script:RoamingZed -Destination (Join-Path $staging "RoamingZed")

        $localIncluded = $false
        if ($BackupMode -eq "Full" -and (Test-Path -LiteralPath $script:LocalZed -PathType Container)) {
            Copy-DirectoryContent -Source $script:LocalZed -Destination (Join-Path $staging "LocalZed")
            $localIncluded = $true
        }

        $manifest = [ordered]@{
            SchemaVersion = 1
            ToolVersion = $script:ToolVersion
            CreatedAtUtc = (Get-Date).ToUniversalTime().ToString("o")
            ComputerName = $env:COMPUTERNAME
            WindowsVersion = [Environment]::OSVersion.VersionString
            BackupMode = $BackupMode
            RoamingSource = $script:RoamingZed
            LocalSource = $script:LocalZed
            LocalIncluded = $localIncluded
            RoamingStats = Get-DirectoryStats -Path (Join-Path $staging "RoamingZed")
            LocalStats = Get-DirectoryStats -Path (Join-Path $staging "LocalZed")
        }
        $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $staging "manifest.json") -Encoding UTF8

        Compress-Archive -Path (Join-Path $staging "*") -DestinationPath $archivePath -CompressionLevel Optimal
        Test-ZedArchive -Path $archivePath -Quiet | Out-Null
        Write-Host "Backup completed: $archivePath" -ForegroundColor Green
        return $archivePath
    }
    finally {
        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
    }
}

function Confirm-Restore {
    param([string]$Path)

    if ($Yes) { return }
    Write-Host ""
    Write-Host "The following archive will replace the current Zed data:" -ForegroundColor Yellow
    Write-Host $Path
    Write-Host "A safety backup will be created before restore."
    $answer = Read-Host "Type RESTORE to continue"
    if ($answer -cne "RESTORE") {
        throw "Restore cancelled."
    }
}

function Restore-OneDirectory {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.ArrayList]$Operations
    )

    $parent = Split-Path -Parent $Target
    $leaf = Split-Path -Leaf $Target
    if ($leaf -ne "Zed") {
        throw "Refusing to restore to an unexpected directory: $Target"
    }

    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $rollback = Join-Path $parent ("Zed.restore-rollback-" + [guid]::NewGuid().ToString("N"))
    if (Test-Path -LiteralPath $Target) {
        Move-Item -LiteralPath $Target -Destination $rollback
    }

    [void]$Operations.Add([pscustomobject]@{ Target = $Target; Rollback = $rollback })
    Copy-DirectoryContent -Source $Source -Destination $Target
}

function Restore-ZedBackup {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$SafetyBackupDirectory
    )

    Assert-ZedIsClosed
    $resolvedArchive = (Resolve-Path -LiteralPath $Path).Path
    Test-ZedArchive -Path $resolvedArchive | Out-Null
    Confirm-Restore -Path $resolvedArchive

    $extractDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ("ZedRestore-" + [guid]::NewGuid().ToString("N"))
    $operations = New-Object System.Collections.ArrayList
    try {
        Expand-Archive -LiteralPath $resolvedArchive -DestinationPath $extractDirectory
        $manifestPath = Join-Path $extractDirectory "manifest.json"
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        $roamingSource = Join-Path $extractDirectory "RoamingZed"
        if (-not (Test-Path -LiteralPath $roamingSource -PathType Container)) {
            throw "RoamingZed is missing from the backup."
        }

        Write-Host "Creating a safety backup before restore..."
        $safetyArchive = New-ZedBackup -BackupMode "Full" -DestinationDirectory $SafetyBackupDirectory -SkipClosedCheck -NamePrefix "Before-Restore"

        Restore-OneDirectory -Source $roamingSource -Target $script:RoamingZed -Operations $operations
        $localSource = Join-Path $extractDirectory "LocalZed"
        if ($manifest.LocalIncluded -and (Test-Path -LiteralPath $localSource -PathType Container)) {
            Restore-OneDirectory -Source $localSource -Target $script:LocalZed -Operations $operations
        }

        foreach ($operation in $operations) {
            if (Test-Path -LiteralPath $operation.Rollback) {
                try {
                    Remove-Item -LiteralPath $operation.Rollback -Recurse -Force
                }
                catch {
                    Write-Warning "Restore succeeded, but a rollback directory could not be removed: $($operation.Rollback)"
                }
            }
        }

        Write-Host "Restore completed. Start Zed again." -ForegroundColor Green
        Write-Host "Pre-restore safety backup: $safetyArchive"
    }
    catch {
        Write-Host "Restore failed. Rolling back the original data..." -ForegroundColor Red
        for ($index = $operations.Count - 1; $index -ge 0; $index--) {
            $operation = $operations[$index]
            if (Test-Path -LiteralPath $operation.Target) {
                Remove-Item -LiteralPath $operation.Target -Recurse -Force
            }
            if (Test-Path -LiteralPath $operation.Rollback) {
                Move-Item -LiteralPath $operation.Rollback -Destination $operation.Target
            }
        }
        throw
    }
    finally {
        if (Test-Path -LiteralPath $extractDirectory) {
            Remove-Item -LiteralPath $extractDirectory -Recurse -Force
        }
    }
}

function Read-ArchivePath {
    $value = Read-Host "Enter the full path to a Zed backup ZIP"
    return $value.Trim().Trim('"')
}

function Show-Menu {
    while ($true) {
        Write-Title "Zed Backup and Restore v$script:ToolVersion"
        Write-Host "1. Back up configuration only (%APPDATA%\Zed)"
        Write-Host "2. Full backup (configuration + %LOCALAPPDATA%\Zed)"
        Write-Host "3. Verify a backup ZIP"
        Write-Host "4. Restore a backup ZIP"
        Write-Host "0. Exit"
        $choice = Read-Host "Select an option"

        try {
            switch ($choice) {
                "1" { New-ZedBackup -BackupMode "Config" -DestinationDirectory $BackupDirectory | Out-Null }
                "2" { New-ZedBackup -BackupMode "Full" -DestinationDirectory $BackupDirectory | Out-Null }
                "3" { Test-ZedArchive -Path (Read-ArchivePath) | Out-Null }
                "4" { Restore-ZedBackup -Path (Read-ArchivePath) -SafetyBackupDirectory (Join-Path $BackupDirectory "Before Restore") }
                "0" { return }
                default { Write-Host "Invalid option." -ForegroundColor Yellow }
            }
        }
        catch {
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
    }
}

try {
    switch ($Action) {
        "Menu" { Show-Menu }
        "Backup" { New-ZedBackup -BackupMode $Mode -DestinationDirectory $BackupDirectory | Out-Null }
        "Verify" {
            if ([string]::IsNullOrWhiteSpace($Archive)) { throw "Verify requires the -Archive parameter." }
            Test-ZedArchive -Path $Archive | Out-Null
        }
        "Restore" {
            if ([string]::IsNullOrWhiteSpace($Archive)) { throw "Restore requires the -Archive parameter." }
            Restore-ZedBackup -Path $Archive -SafetyBackupDirectory (Join-Path $BackupDirectory "Before Restore")
        }
    }
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
