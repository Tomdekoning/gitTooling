@echo off
setlocal
rem Maakt op een VM de map voor SmokeLog aan en geeft IIS-apppools en services schrijfrechten.
rem Als administrator draaien. Eenmalig per VM; daarna is er niets meer in te stellen.
rem
rem Gebruik: vm-voorbereiden.bat                       (C:\smokelog, de standaard)
rem          vm-voorbereiden.bat E:\logs\smokelog      (andere map: zet ook SMOKELOG_DIR)
set "MAP=%~1"
if "%MAP%"=="" set "MAP=%SystemDrive%\smokelog"
if not exist "%MAP%\" mkdir "%MAP%"
if not exist "%MAP%\" (
  echo Kon %MAP% niet aanmaken. Draai dit als administrator.
  exit /b 1
)
rem SID's in plaats van namen, zodat het ook op een Nederlandstalige Windows werkt:
rem   S-1-5-32-568 IIS_IUSRS (alle apppools), S-1-5-11 Authenticated Users,
rem   S-1-5-20 NETWORK SERVICE, S-1-5-19 LOCAL SERVICE
icacls "%MAP%" /grant *S-1-5-32-568:(OI)(CI)M *S-1-5-11:(OI)(CI)M *S-1-5-20:(OI)(CI)M *S-1-5-19:(OI)(CI)M >nul
if errorlevel 1 (
  echo Rechten zetten is mislukt. Draai dit als administrator.
  exit /b 1
)
if /i not "%MAP%"=="%SystemDrive%\smokelog" (
  setx SMOKELOG_DIR "%MAP%" /M >nul
  echo SMOKELOG_DIR=%MAP% gezet voor de hele machine.
  echo Herstart IIS ^(iisreset^) en de Windows-services, anders zien ze de variabele niet.
)
echo Klaar: %MAP% is schrijfbaar voor IIS-apppools en services.
echo Niet op de D:-schijf van een Azure-VM: die tijdelijke schijf wordt gewist bij deallocate of redeploy.
exit /b 0
