@echo off
rem Advanced: double-click launcher for the CLI (split-cookie.ps1)
rem with the file picker + clipboard flow. Most users should use
rem ..\run-cookie-splitter-gui.bat instead.
rem -STA lets the Windows file picker open; -ExecutionPolicy Bypass
rem applies to this run only and does not change system settings.
cd /d "%~dp0.."
powershell -STA -ExecutionPolicy Bypass -File "%~dp0..\split-cookie.ps1" %*
pause
