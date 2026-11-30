@echo off
if "%~1"=="" (
  echo Usage: move-to m^|main ^| a^|apollo ^| ^<display number^>  [-List]
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Move-Windows.ps1" %*
