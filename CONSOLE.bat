@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
title AquaGrief CONSOLE
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell.exe"
if not exist "%~dp0scripts\console.ps1" goto nofiles
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\console.ps1"
set "RC=%ERRORLEVEL%"
echo.
pause
exit /b %RC%
:nofiles
echo Files are missing. Extract the whole ZIP archive first, then run this file again.
pause
exit /b 1
