@echo off
rem Hulpscript: bouwt de tool naar .build. Wordt aangeroepen door de andere .bat-bestanden.
where dotnet >nul 2>nul
if errorlevel 1 (
  echo dotnet niet gevonden. Installeer de .NET SDK 8 of nieuwer: https://dotnet.microsoft.com/download
  exit /b 1
)
dotnet publish "%~dp0src\SmokeLog\SmokeLog.csproj" -c Release -o "%~dp0.build" --nologo -v:q -p:SmokeLog=false
if errorlevel 1 (
  echo Bouwen van de SmokeLog-tool is mislukt. Zie de melding hierboven.
  exit /b 1
)
exit /b 0
