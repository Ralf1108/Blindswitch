@echo off
rem Emergency stop by hand: runs the Logic App that the budget calls at 100 % (budget.cmd).
rem The relay is taken off the internet: nobody reaches it, it scales to zero.
rem azure\update.cmd switches it on again.
setlocal
call "%~dp0settings.cmd"
call az account show >nul 2>&1 || call az login || exit /b 1
for /f "usebackq delims=" %%s in (`az account show --query id --output tsv`) do set SUB=%%s

echo Taking %NAME% off the internet ...
call az rest --method post --url "https://management.azure.com/subscriptions/%SUB%/resourceGroups/%GROUP%/providers/Microsoft.Logic/workflows/%NAME%-stop/triggers/budget/run?api-version=2019-05-01" || exit /b 1
echo Done: the Logic App runs now (a few seconds). Check with azure\status.cmd; switch it on again with azure\update.cmd.
