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
call :logcap

for /f "usebackq delims=" %%f in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.configuration.ingress.fqdn --output tsv`) do set FQDN=%%f
echo.
echo Done. Address of the relay (RunThemAll: Multiplayer, Server):
echo   wss://%FQDN%
echo Check: https://%FQDN%/healthz
exit /b 0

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
for /f "usebackq delims=" %%i in (`az monitor log-analytics workspace list --query "[?customerId=='%WORKSPACE%'].id" --output tsv`) do set WORKSPACE_ID=%%i
call az monitor log-analytics workspace update --ids "%WORKSPACE_ID%" --quota %LOG_GB_PER_DAY% --output none
if errorlevel 1 (
  echo WARNING: the daily cap of the log could not be set. Set it in the portal: workspace, Usage and estimated costs, Daily cap.
) else (
  echo Log: at most %LOG_GB_PER_DAY% GB a day are kept.
)
exit /b 0

:apply
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply.ps1" -Name %NAME% -Group %GROUP% -Image %IMAGE%:%VERSION% -Cpu %CPU% -Memory %MEMORY% -Min %MIN% -Max %MAX%
exit /b %errorlevel%
