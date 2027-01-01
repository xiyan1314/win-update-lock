@echo off
setlocal EnableExtensions
rem Restrict module discovery before PowerShell starts; Core re-sanitizes from OS paths.
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
rem WinUpdateLock uninstaller
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall.ps1" %*
