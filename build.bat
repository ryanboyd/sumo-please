@echo off
rem builds the game. double click it, or type build in a terminal.
rem
rem all it does is find python and run tools\build.py, which does the real work. everything ends
rem up in the build folder.

cd /d "%~dp0"

rem windows has a fake python.exe that only opens the store, so we don't just look if it's there.
rem we ask each one for its version, and take the first one that answers and is new enough.
set "PY="
for %%P in ("py -3" "python" "python3") do (
    if not defined PY (
        %%~P -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>nul && set "PY=%%~P"
    )
)

if not defined PY (
    echo you need python 3.8 or newer for this, and I can't find it.
    echo get it from https://www.python.org/downloads/ and try again.
    set "RESULT=1"
    goto done
)

rem -B is so python doesn't leave a __pycache__ folder behind.
%PY% -B tools\build.py
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" (
    echo that didn't work. it says why up there.
    goto done
)
echo done!
echo   play it             build\web\index.html
echo   for a calculator    build\sumopls.8xk
echo   for ticalc.org      ticalc\sumopls.zip

:done
rem if somebody double clicked this, the window would be gone before you could read anything. the
rem explorer puts a quote, a space and another quote behind the name, and terminals don't.
setlocal enabledelayedexpansion
set "HOW=!cmdcmdline!"
set "REST=!HOW:%~nx0" "=!"
if not "!REST!"=="!HOW!" pause
endlocal & exit /b %RESULT%
