@echo off
rem Car Reminders - double-click to start it.
rem Each time, this makes (or refreshes) the Car Reminders shortcut in this folder and in the Start menu,
rem then starts Car Reminders from it. After the first run you can use the shortcut, the Start menu or
rem a pinned taskbar button instead: they start Car Reminders without a console window.
rem The execution-policy bypass applies to Car Reminders' own run only; no Windows settings are changed.
rem If Car Reminders doesn't open, run   "Car Reminders.cmd" debug   to start it in this window and see any errors.
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if /i "%~1"=="debug" (
    "%PS%" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Car-Reminders.ps1"
    pause
    exit /b
)
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0New-CarRemindersShortcut.ps1" -Launch
if errorlevel 1 pause
