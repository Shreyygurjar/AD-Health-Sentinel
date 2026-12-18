@echo off
title AD Health Sentinel Stopper

echo ========================================
echo   AD Health Sentinel - Shutting Down
echo ========================================
echo.

echo [1/2] Stopping AD-Sentinel-Backend...
taskkill /FI "WINDOWTITLE eq AD-Sentinel-Backend*" /T /F >nul 2>&1

echo [2/2] Stopping AD-Sentinel-Collector...
taskkill /FI "WINDOWTITLE eq AD-Sentinel-Collector*" /T /F >nul 2>&1

echo.
echo All AD Health Sentinel services have been stopped.
timeout /t 2 /nobreak >nul