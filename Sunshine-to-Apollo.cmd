@echo off
rem Double-click this to move Sunshine to Apollo. It asks for admin rights, then shows two folder pickers.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Sunshine-to-Apollo.ps1" %*
if errorlevel 1 pause
