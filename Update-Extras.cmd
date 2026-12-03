@echo off
rem Already moved to Apollo? Double-click this to install or update only the extras (move-to hotkeys, AutoHotkey v2).
rem Sunshine and Apollo are not touched. It asks for admin rights.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Sunshine-to-Apollo.ps1" -ExtrasOnly %*
if errorlevel 1 pause
