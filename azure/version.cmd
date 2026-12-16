@echo off
rem Sets VERSION: the first argument (e.g. 1.0.1), else the newest release on GitHub.
set VERSION=%~1
if "%VERSION%"=="" for /f "usebackq delims=" %%v in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0latest-version.ps1"`) do set VERSION=%%v
if "%VERSION%"=="" (
  echo Could not find the newest release. Give the version as argument, e.g. 1.0.0
  exit /b 1
)
exit /b 0
