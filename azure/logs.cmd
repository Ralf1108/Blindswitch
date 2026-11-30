@echo off
rem Shows the log of the relay on Azure.
rem   logs.cmd            the relay's log, live (only while the relay runs)
rem   logs.cmd system     Azure's log about the app, live: started, stopped, scaled
rem   logs.cmd history    the relay's log of the last 24 hours from Log Analytics (also when it is stopped)
rem   logs.cmd history 72 ... of the last 72 hours
setlocal
call "%~dp0settings.cmd"
call az account show >nul 2>&1 || call az login || exit /b 1

if /i "%~1"=="history" goto :history
set TYPE=console
if /i "%~1"=="system" set TYPE=system
call az containerapp logs show --name %NAME% --resource-group %GROUP% --type %TYPE% --tail 100 --follow
if errorlevel 1 echo No live log: the relay is probably stopped (nobody plays). Try: logs.cmd history
exit /b 0

:history
set HOURS=%~2
if "%HOURS%"=="" set HOURS=24
for /f "usebackq delims=" %%e in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.environmentId --output tsv`) do set ENVIRONMENT=%%e
for /f "usebackq delims=" %%w in (`az containerapp env show --ids "%ENVIRONMENT%" --query properties.appLogsConfiguration.logAnalyticsConfiguration.customerId --output tsv`) do set WORKSPACE=%%w
if "%WORKSPACE%"=="" (
  echo This app has no Log Analytics workspace: only the live log exists.
  exit /b 1
)
call az monitor log-analytics query --workspace %WORKSPACE% --output tsv --analytics-query "ContainerAppConsoleLogs_CL | where ContainerAppName_s == '%NAME%' and TimeGenerated > ago(%HOURS%h) | order by TimeGenerated asc | project TimeGenerated, Log_s"
exit /b %errorlevel%
