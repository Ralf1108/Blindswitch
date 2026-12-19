@echo off
rem Settings of the Azure Container App, used by the other scripts in this folder.
set NAME=blindswitch
set GROUP=blindswitch-de-rg
set LOCATION=germanywestcentral
set IMAGE=ghcr.io/ralf1108/blindswitch
rem 0.25 vCPU and 0.5 GB: the free grant of a subscription lasts about 200 hours a month.
set CPU=0.25
set MEMORY=0.5Gi
rem MIN 0: stops when nobody plays (free, the first player waits up to about 25 seconds); 1: always on.
rem MAX must stay 1: rooms are in memory, two instances would not see each other's rooms.
set MIN=0
set MAX=1
rem Most log data Azure keeps per day, in GB (at least 0.023). The relay writes a few MB at most.
set LOG_GB_PER_DAY=0.1
rem Budget a month, in the currency of the subscription (budget.cmd): mails at 50 % and 100 %,
rem and at 100 % the relay is taken off the internet until update.cmd switches it on again.
set BUDGET=5
exit /b 0
