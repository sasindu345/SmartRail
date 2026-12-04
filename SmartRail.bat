@echo off
setlocal
cd /d "%~dp0"
title SmartRail
echo Starting SmartRail...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start-control-center.ps1"
if errorlevel 1 (
  echo.
  echo SmartRail could not start. See the message above and logs\control-center.log
  pause
)
