@echo off
if not exist "%~dp0app\Harness Bridge.exe" (
  powershell.exe -NoProfile -File "%~dp0Build Launcher.ps1"
  if errorlevel 1 exit /b 1
)
start "" "%~dp0app\Harness Bridge.exe"
