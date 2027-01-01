@echo off
rem WinUpdateLock launcher (ASCII only)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateLock.ps1" %*
