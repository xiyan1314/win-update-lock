@echo off
rem WinUpdateLock launcher (ASCII only)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0UpdateLock.ps1" %*
