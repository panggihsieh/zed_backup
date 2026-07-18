@echo off
title Zed Backup and Restore
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Zed-Backup-Restore.ps1"
echo.
pause
