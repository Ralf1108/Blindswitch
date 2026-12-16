@echo off
rem Shows whether the relay runs on Azure right now, and its settings there.
rem   status.cmd          instances that run (none: scaled to zero, nobody plays)
rem   status.cmd health   also asks the relay itself (/healthz). That starts it when it is stopped!
setlocal
call "%~dp0settings.cmd"
call az account show >nul 2>&1 || call az login || exit /b 1

echo App:
call az containerapp show --name %NAME% --resource-group %GROUP% --output table ^
  --query "{image:properties.template.containers[0].image, min:properties.template.scale.minReplicas, max:properties.template.scale.maxReplicas, state:properties.runningStatus, address:properties.configuration.ingress.fqdn, public:properties.configuration.ingress.external}" || exit /b 1
echo.
echo Instances running now (empty: stopped, nobody plays):
call az containerapp replica list --name %NAME% --resource-group %GROUP% --output table ^
  --query "[].{instance:name, started:properties.createdTime, state:properties.runningState}"

if /i not "%~1"=="health" exit /b 0
for /f "usebackq delims=" %%f in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.configuration.ingress.fqdn --output tsv`) do set FQDN=%%f
echo.
echo The relay itself:
curl -s https://%FQDN%/healthz
echo.
