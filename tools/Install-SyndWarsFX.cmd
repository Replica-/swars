@echo off
rem Starts the installer of the fork; the script is next to this file
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-fork.ps1" %*
echo.
pause
