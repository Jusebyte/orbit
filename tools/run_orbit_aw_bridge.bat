@echo off
setlocal
py -3 "%~dp0orbit_aw_bridge.py" %*
if errorlevel 1 (
  echo.
  echo Orbit AW Bridge stopped with an error. Check that Python 3.9+ is installed.
  pause
)
