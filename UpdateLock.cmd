@echo off
setlocal EnableExtensions
rem Restrict module discovery before PowerShell starts; Core re-sanitizes from OS paths.
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
rem WinUpdateLock launcher (ASCII only)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateLock.ps1" %*
