@echo off
title AD Health Sentinel Launcher
cd /d "%~dp0"

if not exist "config.json" (
    copy "config.example.json" "config.json" >nul
    echo Created default config.json from template.
)

echo [1/4] Checking Python dependencies...
pip install -q -r requirements.txt

echo [2/4] Ensuring Ollama model (qwen2.5:1.5b) is ready...
ollama pull qwen2.5:1.5b  

echo [3/4] Starting FastAPI Web Server on http://127.0.0.1:8000 ...
start "AD-Sentinel-Backend" cmd /k "cd /d "%~dp0backend" && python -m uvicorn main:app --host 127.0.0.1 --port 8000"

timeout /t 3 /nobreak >nul

echo [4/4] Starting AD Telemetry Collector loop and opening browser...
start "" "http://127.0.0.1:8000"
start "AD-Sentinel-Collector" powershell -NoExit -ExecutionPolicy Bypass -Command "while($true) { & '%~dp0collector\Collect-ADHealth.ps1'; Start-Sleep -Seconds 30 }"