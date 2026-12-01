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

call :waitenv || exit /b 1

echo Creating %NAME% with %IMAGE%:%VERSION% in %LOCATION% ...
call az containerapp up --name %NAME% --resource-group %GROUP% --location %LOCATION% ^
  --image %IMAGE%:%VERSION% --ingress external --target-port 8090 || exit /b 1
call :apply || exit /b 1
call :logcap

for /f "usebackq delims=" %%f in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.configuration.ingress.fqdn --output tsv`) do set FQDN=%%f
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0wait-version.ps1" -Address %FQDN% -Version %VERSION% || exit /b 1
echo.
echo Done. Address of the relay (RunThemAll: Multiplayer, Server):
echo   wss://%FQDN%
echo Check: https://%FQDN%/healthz
exit /b 0

rem An environment from an earlier run that Azure is still creating or deleting: wait for it (up to
rem 30 minutes). "az containerapp up" would fail with ManagedEnvironmentNotProvisioned.
:waitenv
set TRIES=0
:waitenv_again
set ENVSTATE=
for /f "usebackq delims=" %%s in (`az containerapp env list --resource-group %GROUP% --query "[0].properties.provisioningState" --output tsv 2^>nul`) do set ENVSTATE=%%s
if "%ENVSTATE%"=="" exit /b 0
if /i "%ENVSTATE%"=="Succeeded" exit /b 0
if /i "%ENVSTATE%"=="Failed" goto :waitenv_failed
if /i "%ENVSTATE%"=="Canceled" goto :waitenv_failed
set /a TRIES+=1
if %TRIES% gtr 60 (
  echo The environment is still "%ENVSTATE%" after 30 minutes. Try again later, or delete the resource group %GROUP% and start again.
  exit /b 1
)
echo Azure is still working on the environment ^(%ENVSTATE%^): waiting ...
powershell -NoProfile -Command "Start-Sleep -Seconds 30"
goto :waitenv_again
:waitenv_failed
echo The environment in %GROUP% is "%ENVSTATE%". Delete it and start again:
echo   az containerapp env list --resource-group %GROUP% --output table
echo   az containerapp env delete --resource-group %GROUP% --name NAME
exit /b 1

rem Daily cap of the Log Analytics workspace: over LOG_GB_PER_DAY it takes no more log data that
rem day, so the log can never cost money (the first 5 GB a month are free).
:logcap
set WORKSPACE=
for /f "usebackq delims=" %%e in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.environmentId --output tsv`) do set ENVIRONMENT=%%e
for /f "usebackq delims=" %%w in (`az containerapp env show --ids "%ENVIRONMENT%" --query properties.appLogsConfiguration.logAnalyticsConfiguration.customerId --output tsv`) do set WORKSPACE=%%w
if "%WORKSPACE%"=="" (
  echo No Log Analytics workspace found: no daily cap set.
  exit /b 0
)
set WORKSPACE_NAME=
for /f "usebackq delims=" %%i in (`az monitor log-analytics workspace list --resource-group %GROUP% --query "[?customerId=='%WORKSPACE%'].name" --output tsv`) do set WORKSPACE_NAME=%%i
if "%WORKSPACE_NAME%"=="" (
  echo WARNING: the Log Analytics workspace is not in %GROUP%: no daily cap set.
  exit /b 0
)
call az monitor log-analytics workspace update --resource-group %GROUP% --workspace-name %WORKSPACE_NAME% --quota %LOG_GB_PER_DAY% --output none
if errorlevel 1 (
  echo WARNING: the daily cap of the log could not be set. Set it in the portal: workspace, Usage and estimated costs, Daily cap.
) else (
  echo Log: at most %LOG_GB_PER_DAY% GB a day are kept.
)
exit /b 0

:apply
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply.ps1" -Name %NAME% -Group %GROUP% -Image %IMAGE%:%VERSION% -Cpu %CPU% -Memory %MEMORY% -Min %MIN% -Max %MAX%
exit /b %errorlevel%
