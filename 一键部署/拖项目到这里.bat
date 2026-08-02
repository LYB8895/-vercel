@echo off
chcp 65001 >nul
if "%~1"=="" (
    echo Please drag a project folder onto this file.
    pause
    exit /b
)
if not exist "%~1\" (
    echo Project folder not found: %~1
    pause
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0one-click-deploy.ps1" -ProjectPath "%~1" -OpenBrowser
pause
