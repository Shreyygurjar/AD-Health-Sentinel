@echo off
setlocal EnableDelayedExpansion
title AD Health Sentinel Launcher

echo ========================================
echo    AD Health Sentinel - Offline Ready
echo ========================================
echo.

REM [0/4] Check config.json exists
if not exist "%~dp0config.json" (
    if exist "%~dp0config.example.json" (
        echo [Setup] Creating config.json from config.example.json...
        copy "%~dp0config.example.json" "%~dp0config.json" >nul
    ) else (
        echo [Error] config.json not found!
        pause
        exit /b 1
    )
)

REM [1/4] Check Python dependencies (supports offline_packages folder)
echo [1/4] Checking Python dependencies...
python -c "import fastapi, uvicorn, pydantic" >nul 2>&1
if errorlevel 1 (
    if exist "%~dp0offline_packages" (
        echo [Setup] Installing Python packages offline from offline_packages...
        pip install --no-index --find-links="%~dp0offline_packages" -r "%~dp0requirements.txt"
    ) else (
        echo [Warning] Dependencies missing and offline_packages folder not found.
        echo [Setup] Attempting normal pip install...
        pip install -r "%~dp0requirements.txt"
    )
) else (
    echo [Setup] Python dependencies already installed.
)
echo.

REM [2/4] Read ollama_model dynamically and verify locally (no internet pull)
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "(Get-Content '%~dp0config.json' | ConvertFrom-Json).ollama_model"`) do set "OLLAMA_MODEL=%%i"
echo [2/4] Checking local Ollama model "%OLLAMA_MODEL%"...
ollama list | findstr /I "%OLLAMA_MODEL%" >nul
if errorlevel 1 (
    echo [Warning] Model "%OLLAMA_MODEL%" not found locally.
    echo [Warning] Copy your models folder to %USERPROFILE%\.ollama\models before running offline.
) else (
    echo [Setup] Local Ollama model "%OLLAMA_MODEL%" found.
)
echo.

REM [3/4] Start FastAPI backend
echo [3/4] Starting AD-Sentinel-Backend on http://127.0.0.1:8000 ...
start "AD-Sentinel-Backend" cmd /k "cd /d "%~dp0backend" && python -m uvicorn main:app --host 127.0.0.1 --port 8000"
timeout /t 2 /nobreak >nul

REM [4/4] Start PowerShell Collector and open dashboard
echo [4/4] Starting AD-Sentinel-Collector and opening browser...
start "AD-Sentinel-Collector" cmd /k "cd /d "%~dp0collector" && powershell -NoProfile -ExecutionPolicy Bypass -File Collect-ADHealth.ps1"
start http://127.0.0.1:8000

echo.
echo All services launched. You can minimize this window.