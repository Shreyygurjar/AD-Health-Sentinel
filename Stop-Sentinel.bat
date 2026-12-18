@echo off
title Stopping AD Health Sentinel...

echo [1/2] Stopping Backend on port 8000...
for /f "tokens=5" %%a in ('netstat -aon ^| findstr ":8000" ^| findstr "LISTENING"') do (
    taskkill /F /T /PID %%a >nul 2>&1
)

echo [2/2] Stopping Collector (Collect-ADHealth.ps1)...
powershell -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*Collect-ADHealth.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"

REM Fallback: close any matching cmd windows by title
taskkill /F /FI "WINDOWTITLE eq AD-Sentinel-Backend*" >nul 2>&1
taskkill /F /FI "WINDOWTITLE eq AD-Sentinel-Collector*" >nul 2>&1

echo AD Health Sentinel stopped cleanly.
timeout /t 2 /nobreak >nul