@echo off
rem Lets you type `lca` in cmd.exe or PowerShell on Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lca.ps1" %*
