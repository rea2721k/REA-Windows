@echo off
setlocal
cd /d "%~dp0"
title REA MAX LEAN 26H2 Builder

where powershell.exe >nul 2>&1
if errorlevel 1 (
  echo [REA] Windows PowerShell 5.1 is required.
  pause
  exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Start-Build-REA.ps1"
set "REA_EXIT=%ERRORLEVEL%"
if not "%REA_EXIT%"=="0" (
  echo.
  echo [REA] BUILD FAILED. Review the console output and REA-Build logs.
  pause
)
exit /b %REA_EXIT%
