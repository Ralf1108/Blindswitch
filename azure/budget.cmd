@echo off
rem Sets up a monthly cost budget for the relay (BUDGET in settings.cmd): mails at 50 % and 100 %,
rem and at 100 % the relay is taken off the internet. azure\update.cmd switches it on again.
rem Run it once after deploy.cmd; running it again is harmless.
setlocal
call "%~dp0settings.cmd"
call az account show >nul 2>&1 || call az login || exit /b 1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0budget.ps1" -Name %NAME% -Group %GROUP% -Location %LOCATION% -Amount %BUDGET% || exit /b 1
