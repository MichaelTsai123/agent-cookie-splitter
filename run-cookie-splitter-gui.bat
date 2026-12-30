@echo off
rem Double-click launcher for the GUI (cookie-splitter-gui.ps1).
rem -STA is required by WinForms; -ExecutionPolicy Bypass applies
rem to this run only and does not change system settings.
cd /d "%~dp0"
powershell -STA -ExecutionPolicy Bypass -File "%~dp0cookie-splitter-gui.ps1" %*
