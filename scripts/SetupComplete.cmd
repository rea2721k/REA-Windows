@echo off
setlocal
if exist C:\rea-installer\Apply-PostInstall.ps1 (
  powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File C:\rea-installer\Apply-PostInstall.ps1 -FromSetup
  exit /b %errorlevel%
)
exit /b 0
