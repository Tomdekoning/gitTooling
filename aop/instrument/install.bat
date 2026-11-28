@echo off
setlocal
rem Zet SmokeLog (dode-code-meting) in een solution:
rem   - de tool en de runtime naar <solutionmap>\.smokelog
rem   - een Import in Directory.Build.targets, zodat elk C#-, VB- en F#-project meedoet
rem   - loopt alle projecten langs en meldt wat er wel en niet gekoppeld is
rem Daarna doet de build pas iets anders met SmokeLog=true.
rem
rem Gebruik: install.bat "C:\pad\naar\solutionmap"
if "%~1"=="" goto :gebruik
set "MAP=%~f1"
if "%MAP:~-1%"=="\" set "MAP=%MAP:~0,-1%"
if not exist "%MAP%\" (
  echo Map niet gevonden: %MAP%
  exit /b 1
)
call "%~dp0_bouw.bat" || exit /b 1
dotnet "%~dp0.build\SmokeLog.dll" install "%MAP%"
exit /b %errorlevel%

:gebruik
echo Gebruik: install.bat "C:\pad\naar\solutionmap"
exit /b 1
