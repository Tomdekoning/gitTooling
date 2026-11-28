@echo off
setlocal
rem Rapport: welke methodes en constructors zijn nooit geraakt.
rem Schrijft smoke-rapport.txt en smoke-dood.csv in de huidige map.
rem
rem Gebruik: rapport.bat <hits-map> <map> [<map> ...]
rem   hits-map  map met de verzamelde .hits-bestanden (submappen mogen, bv. een per VM)
rem   map       de geweven DLL's: een bin-, publish- of hele solutionmap
rem Voorbeeld: rapport.bat C:\smokelog C:\Repos\MijnSolution
rem Zet geen \ aan het eind van een pad tussen aanhalingstekens.
if "%~2"=="" goto :gebruik
call "%~dp0_bouw.bat" || exit /b 1
dotnet "%~dp0.build\SmokeLog.dll" report %*
exit /b %errorlevel%

:gebruik
echo Gebruik: rapport.bat ^<hits-map^> ^<map^> [^<map^> ...]
echo Voorbeeld: rapport.bat C:\smokelog C:\Repos\MijnSolution
exit /b 1
