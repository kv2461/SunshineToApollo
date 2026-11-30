@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Move-Windows.ps1" -To apollo %*
