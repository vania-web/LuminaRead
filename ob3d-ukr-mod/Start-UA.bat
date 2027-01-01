@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ob3d-ukr.ps1"
if errorlevel 1 pause
