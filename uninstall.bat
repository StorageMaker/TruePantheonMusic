@echo off
setlocal
rem TruePantheonMusic one-click uninstaller. Runs install.bat -Uninstall in the same folder.
if not exist "%~dp0install.bat" (
    echo [ERROR] install.bat not found next to uninstall.bat. Keep both files in the same folder.
    echo.
    pause
    exit /b 1
)
call "%~dp0install.bat" -Uninstall %*
exit /b %ERRORLEVEL%
