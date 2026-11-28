@echo off
setlocal
rem Haalt SmokeLog weer uit een solution: .smokelog, de Import-regels en geweven DLL's in obj.
rem
rem Gebruik: uninstall.bat "C:\pad\naar\solutionmap"
if "%~1"=="" goto :gebruik
set "MAP=%~f1"
if "%MAP:~-1%"=="\" set "MAP=%MAP:~0,-1%"
if not exist "%MAP%\" (
  echo Map niet gevonden: %MAP%
  exit /b 1
)
call "%~dp0_bouw.bat" || exit /b 1
dotnet "%~dp0.build\SmokeLog.dll" uninstall "%MAP%"
exit /b %errorlevel%

:gebruik
echo Gebruik: uninstall.bat "C:\pad\naar\solutionmap"
exit /b 1
