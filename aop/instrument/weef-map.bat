@echo off
setlocal enabledelayedexpansion
rem Weeft gebouwde DLL's in een map ter plekke, zonder build. Voor wat de build niet kan weven:
rem een voorgecompileerde Web Site (App_Code.dll, App_Web_*.dll) of DLL's zonder broncode.
rem Alleen DLL's waarvan de naam begint met een van de prefixen worden geweven.
rem
rem Gebruik: weef-map.bat <map> <prefix> [<prefix> ...]
rem Voorbeeld: weef-map.bat C:\publish\Portaal\bin App_ Contoso.
if "%~2"=="" goto :gebruik
set "MAP=%~f1"
if "%MAP:~-1%"=="\" set "MAP=%MAP:~0,-1%"
set "INCLUDES="
:lus
shift
if "%~1"=="" goto :klaar
set INCLUDES=!INCLUDES! --include "%~1"
goto :lus
:klaar
call "%~dp0_bouw.bat" || exit /b 1
dotnet "%~dp0.build\SmokeLog.dll" weave-dir "%MAP%" !INCLUDES!
exit /b %errorlevel%

:gebruik
echo Gebruik: weef-map.bat ^<map^> ^<prefix^> [^<prefix^> ...]
echo Voorbeeld: weef-map.bat C:\publish\Portaal\bin App_ Contoso.
exit /b 1
