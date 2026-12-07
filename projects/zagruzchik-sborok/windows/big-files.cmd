@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0big-files.ps1" %*
pause
