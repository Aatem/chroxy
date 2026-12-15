@echo off
chcp 65001 >nul
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "CHROXY_BAT=%~f0"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:CHROXY_BAT -Verb RunAs"
    exit /b
)
set "PS_SCRIPT=C:\ProgramData\Chroxy\scripts\uninstall.ps1"
if not exist "%PS_SCRIPT%" set "PS_SCRIPT=%~dp0scripts\uninstall.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%"
echo.
pause
