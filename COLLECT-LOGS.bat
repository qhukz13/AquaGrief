@echo off
setlocal DisableDelayedExpansion
chcp 65001 >nul
title AquaGrief COLLECT-LOGS
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell.exe"
if not exist "%~dp0scripts\collect-logs.ps1" goto nofiles
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\collect-logs.ps1" & echo. & pause & exit /b
:nofiles
echo Files are missing. Extract the whole ZIP archive first, then run this file again.
pause
exit /b 1
