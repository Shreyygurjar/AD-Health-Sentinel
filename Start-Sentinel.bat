@echo off
title AD Health Sentinel Launcher
cd /d "%~dp0"

echo ========================================
echo   AD Health Sentinel - Starting Up
echo ========================================
echo.

REM [1/4] Ensure config.json exists
if not exist "config.json" (
    if exist "config.example.json" (
        echo [1/4] Creating config.json from config.example.json...
        copy "config.example.json" "config.json" >nul
    ) else (
        echo [ERROR] config.example.json not found!
        pause
        exit /b 1
    )
) else (
    echo [1/4] config.json found.
)
REM [1.5/4] Ensure Python dependencies are installed
python -m pip show fastapi >nul 2>&1
if errorlevel 1 (
    echo [Setup] Installing required Python packages from requirements.txt...
    python -m pip install -r requirements.txt
) else (
    echo [Setup] Python dependencies already installed.
)
REM [2/4] Read ollama_model dynamically and pull it
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "(Get-Content 'config.json' | ConvertFrom-Json).ollama_model"`) do set OLLAMA_MODEL=%%i
echo [2/4] Ensuring Ollama model "%OLLAMA_MODEL%" is available...
ollama pull %OLLAMA_MODEL%

REM [3/4] Start FastAPI backend
echo [3/4] Starting AD-Sentinel-Backend on http://127.0.0.1:8000 ...
start "AD-Sentinel-Backend" cmd /k "cd /d "%~dp0backend" && python -m uvicorn main:app --host 127.0.0.1 --port 8000 --reload"
REM [4/4] Start PowerShell Collector and open dashboard
echo [4/4] Starting AD-Sentinel-Collector and opening browser...
timeout /t 3 /nobreak >nul
start "AD-Sentinel-Collector" powershell -NoExit -ExecutionPolicy Bypass -File "%~dp0collector\Collect-ADHealth.ps1"
start http://127.0.0.1:8000

echo.
echo All services launched. You can minimize this window.