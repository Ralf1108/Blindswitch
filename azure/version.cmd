@echo off
rem Sets VERSION: the first argument (e.g. 1.0.1), else the newest release on GitHub.
set VERSION=%~1
if "%VERSION%"=="" for /f "usebackq delims=" %%v in (`powershell -NoProfile -Command "(Invoke-RestMethod https://api.github.com/repos/Ralf1108/Blindswitch/releases/latest).tag_name.TrimStart('v')"`) do set VERSION=%%v
if "%VERSION%"=="" (
  echo Could not find the newest release. Give the version as argument, e.g. 1.0.0
  exit /b 1
)
exit /b 0
