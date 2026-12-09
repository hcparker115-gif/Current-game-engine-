@echo off
cd /d "%~dp0"
AshenCourt.exe --resolution 1920x1080 -- --gpu-check "%~dp0AC-GPU-001-results"
echo.
echo Done. Send back AC-GPU-001-results.zip from this folder.
pause
