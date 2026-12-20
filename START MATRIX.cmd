@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flutter Motion Lab - Four engines
pushd "%~dp0" || exit /b 1
set "SERIES=matrix-%RANDOM%-%RANDOM%"
set "OUT=Results\%SERIES%"
if exist "%OUT%" goto failed
for %%F in ("flutter_motion_lab.exe" "flutter_windows.dll" "data\app.so" "PresentMon-2.6.1-x64.exe" "engines\B\flutter_windows.dll" "engines\C\flutter_windows.dll" "engines\D\flutter_windows.dll") do if not exist "%%~F" goto failed
mkdir "%OUT%" || goto failed
echo Keep the test in focus for about five minutes.
echo Results in %OUT%
for %%V in (A B C D) do (
  echo Starting engine %%V ...
  start "" /wait "%CD%\flutter_motion_lab.exe" --matrix=%%V --series=%SERIES% --etw
  if errorlevel 1 goto failed
  if not exist "%OUT%\%%V\metrics.csv" goto failed
)
echo All four engines finished. Check the last column of matrix.csv for warnings.
echo Review "%CD%\%OUT%\matrix.csv" before sharing.
popd
pause
exit /b 0
:failed
echo Incomplete series. Keep existing results. Check that the entire ZIP was extracted to a writable folder.
popd
pause
exit /b 1
