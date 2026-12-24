@echo off
setlocal EnableExtensions
title REA - No Recovery Disk Layout
echo ======================================================
echo REA UEFI / GPT partition preparation
echo WARNING: This will ERASE the selected disk completely.
echo It creates EFI + MSR + Windows partitions; no Recovery.
echo ======================================================
echo.
set "LIST=%TEMP%\rea-disk-list.txt"
(
  echo list disk
  echo exit
) > "%LIST%"
echo Available disks:
diskpart /s "%LIST%"
del "%LIST%" >nul 2>&1
echo.
set /p DISKNO=Enter the target disk number shown above: 
if not defined DISKNO exit /b 2
for /f "delims=0123456789" %%A in ("%DISKNO%") do (echo Invalid disk number.& exit /b 2)
set "DETAIL=%TEMP%\rea-disk-detail.txt"
(
  echo select disk %DISKNO%
  echo detail disk
  echo exit
) > "%DETAIL%"
echo.
echo Verifying selected disk. Check model and capacity carefully:
diskpart /s "%DETAIL%"
echo.
echo Type exactly ERASE DISK %DISKNO% to continue.
set /p CONFIRM=Confirmation: 
if not "%CONFIRM%"=="ERASE DISK %DISKNO%" (echo Cancelled. No changes made.& del "%DETAIL%" >nul 2>&1& exit /b 3)
set "SCRIPT=%TEMP%\rea-disk-layout.txt"
(
  echo select disk %DISKNO%
  echo clean
  echo convert gpt
  echo create partition efi size=260
  echo format quick fs=fat32 label=REA-EFI
  echo create partition msr size=16
  echo create partition primary
  echo format quick fs=ntfs label=REA-Windows
  echo assign letter=W
  echo list partition
  echo exit
) > "%SCRIPT%"
diskpart /s "%SCRIPT%"
set RESULT=%ERRORLEVEL%
del "%DETAIL%" "%SCRIPT%" >nul 2>&1
if not "%RESULT%"=="0" (echo DiskPart reported an error. Stop and inspect the disk before continuing.& exit /b %RESULT%)
echo.
echo REA-Windows partition is ready as W: in Setup.
echo Select that partition in Windows Setup. Do not delete EFI or MSR.
echo No Windows Recovery partition was created.
pause
exit /b 0
