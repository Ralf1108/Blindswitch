@echo off
rem Updates the Azure Container App: new image and the settings from config.json in this folder.
rem Running games end: rooms are in memory.
rem   update.cmd          newest release
rem   update.cmd 1.0.1    this version
setlocal
call "%~dp0settings.cmd"
call "%~dp0version.cmd" %1 || exit /b 1

call az account show >nul 2>&1 || call az login || exit /b 1

echo Updating %NAME% to %IMAGE%:%VERSION% with azure\config.json ...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply.ps1" -Name %NAME% -Group %GROUP% -Image %IMAGE%:%VERSION% -Cpu %CPU% -Memory %MEMORY% -Min %MIN% -Max %MAX% || exit /b 1

for /f "usebackq delims=" %%f in (`az containerapp show --name %NAME% --resource-group %GROUP% --query properties.configuration.ingress.fqdn --output tsv`) do set FQDN=%%f
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0wait-version.ps1" -Address %FQDN% -Version %VERSION% || exit /b 1
echo Done.
