@echo off
rem WinUpdateLock GUI launcher
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0UpdateLock.GUI.ps1"
