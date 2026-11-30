@echo off
rem Creates the relay as an Azure Container App (once). Needs the Azure CLI (az).
rem Settings of the relay: config.json in this folder; of the app: settings.cmd.
rem   deploy.cmd          newest release
rem   deploy.cmd 1.0.0    this version
setlocal
call "%~dp0settings.cmd"
call "%~dp0version.cmd" %1 || exit /b 1

call az account show >nul 2>&1 || call az login || exit /b 1
call az extension add --name containerapp --upgrade --only-show-errors || exit /b 1

echo Creating %NAME% with %IMAGE%:%VERSION% in %LOCATION% ...
call az containerapp up --name %NAME% --resource-group %GROUP% --location %LOCATION% ^
  --image %IMAGE%:%VERSION% --ingress external --target-port 8090 || exit /b 1
call :apply || exit /b 1

for /f "usebackq delims=" %%f in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.configuration.ingress.fqdn --output tsv`) do set FQDN=%%f
echo.
echo Done. Address of the relay (RunThemAll: Multiplayer, Server):
echo   wss://%FQDN%
echo Check: https://%FQDN%/healthz
exit /b 0

:apply
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply.ps1" -Name %NAME% -Group %GROUP% -Image %IMAGE%:%VERSION% -Cpu %CPU% -Memory %MEMORY% -Min %MIN% -Max %MAX%
exit /b %errorlevel%
