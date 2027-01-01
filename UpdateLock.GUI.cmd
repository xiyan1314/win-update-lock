@echo off
setlocal EnableExtensions
rem Restrict module discovery before PowerShell starts; Core re-sanitizes from OS paths.
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
rem WinUpdateLock GUI launcher
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0UpdateLock.GUI.ps1"
