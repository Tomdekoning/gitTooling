# fpdb: pdb's voor code coverage

Krijgt een project bij het bouwen geen pdb, dan slaat de coverage-collector (VSTest met Microsoft Code Coverage) die assembly stil over. SonarQube toont dan 0% coverage voor het hele project, ook als de tests er gewoon zijn. Lokaal valt het niet op: in Visual Studio bouw je meestal Debug, en daar staat de pdb wel aan. In de pipeline bouw je Release, en oude projecten (vooral VB.NET) hebben daar vaak geen `DebugType`.

`fpdb` zoekt uit welke projecten het betreft, waarom, en welk script het oplost. Elke ingreep is een apart script, zodat je zelf kiest wat je doet. Het advies noemt eerst de oplossing per project (`fpdb-project`) en daarna, als alternatief, de generieke (`fpdb-props`, met `fpdb-import` of `fpdb-keten` waar nodig).

| Script | Wat het doet | Verandert |
|---|---|---|
| `fpdb` | advies: welke projecten geen pdb krijgen, waarom, en welk script het oplost | niets |
| `fpdb-project` | zet de pdb aan in het project zelf: `DebugSymbols` en `DebugType` in de groep van de configuratie | het project |
| `fpdb-meet` | meet met MSBuild of elk project echt een pdb krijgt | niets |
| *generiek:* | | |
| `fpdb-props` | `Directory.Build.props` in de solution-map: vult een lege `DebugType` en `DebugSymbols` aan | `Directory.Build.props` |
| `fpdb-import` | laat een oud project `Directory.Build.props` laden (import van `Microsoft.Common.props`) | het project |
| `fpdb-keten` | laat een `Directory.Build.props` in een submap ook die in de solution-map laden | die `Directory.Build.props` |

**Per project of generiek?** `fpdb-project` verandert alleen de Release-groep van de projecten die het nodig hebben: lokaal, zichtbaar in het project zelf, zonder bijwerkingen. De generieke route regelt het op één plek, en ook nieuwe projecten krijgen dan vanzelf een pdb. Maar een project dat je met `fpdb-import` of `fpdb-keten` laat meedoen, laadt de hele `Directory.Build.props`, met alles wat daar nu of later in staat, niet alleen de regel voor de pdb.

## Werkwijze

```bash
cd /c/Repos/MijnSolution
fpdb                        # het advies, met de commando's om te kopiëren
fpdb-project -n \
  'ACF.ClassLibrary/ACF.ClassLibrary.vbproj' \
  'Oud/Oud.vbproj'          # eerst kijken wat er verandert
fpdb-project \
  'ACF.ClassLibrary/ACF.ClassLibrary.vbproj' \
  'Oud/Oud.vbproj'
fpdb                        # nog eens: alles "met pdb"?
fpdb-meet                   # de controle met MSBuild
```

Alle scripts kennen `--help`. De scripts die iets veranderen, kennen `-n` (`--proef`): dan zie je alleen het verschil.

## fpdb

```
PDB-advies voor code coverage
-----------------------------
Map:           C:\Repos\MijnSolution
Configuratie:  Release; platform: wat elk project zelf kiest
Projecten:     13: 4 met pdb, 7 zonder, 1 onzeker, 1 embedded

Zonder pdb (7)
Project                                   DebugType  DebugSymbols  Oorzaak                                             Oplossing                       Of generiek
----------------------------------------  ---------  ------------  --------------------------------------------------  ------------------------------  -----------------------
ACF.ClassLibrary/ACF.ClassLibrary.vbproj  (leeg)     (leeg)        geen DebugType of DebugSymbols voor Release|AnyCPU  fpdb-project                    fpdb-props
Oud/Oud.vbproj                            (leeg)     (leeg)        geen DebugType of DebugSymbols voor Release|AnyCPU  fpdb-project                    fpdb-import, fpdb-props
src/Sub/Sub.vbproj                        (leeg)     (leeg)        geen DebugType of DebugSymbols voor Release|AnyCPU  fpdb-project                    fpdb-keten, fpdb-props
Uit/Uit.csproj                            none       false         DebugType=none in Uit/Uit.csproj [...]              fpdb-project                    -
Laat/Laat.vbproj                          none       (leeg)        DebugType=none in build/Uit.props [...]             met de hand in build/Uit.props  -
...

Advies, in deze volgorde
------------------------
1. fpdb-project: zet de pdb aan in het project zelf (6 projecten)
   Alleen de Release-groep van elk project verandert; verder niets.
   Is de oorzaak "DebugType=none" of "DebugSymbols=false", dan stond de pdb daar ooit bewust uit.
     fpdb-project \
       'ACF.ClassLibrary/ACF.ClassLibrary.vbproj' \
       'Oud/Oud.vbproj' \
       ...
2. Met de hand: een bestand dat na het project komt, zet de pdb weer uit (1)
     Laat/Laat.vbproj: pas build/Uit.props aan
3. fpdb-meet: controleer met MSBuild wat er echt uitkomt
     fpdb-meet

Liever generiek, in één keer? Via Directory.Build.props in de solution-map; lost 6 van de 7 op:
     fpdb-import 'Oud/Oud.vbproj'
     fpdb-keten 'src/Directory.Build.props'   (1 project)
     fpdb-props
   Dan krijgen ook nieuwe projecten vanzelf een pdb.
   Let op: wat je met fpdb-import of fpdb-keten laat meedoen, laadt de hele
   Directory.Build.props, niet alleen de regel voor de pdb.
```

De commando's kun je zo kopiëren. Wat er staat, is uitgerekend: `fpdb` rekent elk project nog een keer door met `fpdb-project`, en nog een keer met de generieke stappen. Helpt `fpdb-project` niet, omdat een bestand dat later komt de pdb weer uitzet, dan staat er welk bestand je met de hand aanpast. Een project in UTF-16 sla je eerst op als UTF-8 (in Sublime: File > Save with Encoding > UTF-8); `fpdb` noemt die apart.

| Commando | Wat het doet |
|---|---|
| `fpdb` | alle projecten onder de huidige map, voor Release |
| `fpdb -a` | hetzelfde, met een tabel van alle projecten |
| `fpdb MijnSolution.sln` | alleen de projecten in die solution |
| `fpdb -c Release -p 'Any CPU'` | met het platform van de build; `Any CPU` (zoals in de `.sln`) wordt `AnyCPU` |
| `fpdb src` | alleen onder de submap `src` |

Behalve "zonder pdb" kent `fpdb` nog drie lijsten:

- **Onzeker:** de waarde hangt af van iets dat `fpdb` niet kan uitrekenen, zoals `'$(BuildingInsideVisualStudio)' == 'true'`, of hij wordt pas in `Directory.Build.targets` gezet. Meet die met `fpdb-meet`.
- **Embedded:** `DebugType` is `embedded`. De pdb zit dan in de dll; er komt geen los `.pdb`-bestand. Of je coverage-tool dat leest, zie je in de `.coveragexml`.
- **Let op:** `AllowedReferenceRelatedFileExtensions` zonder `.pdb`. Dan komen de pdb's van verwezen projecten niet in de bin van dit project. Bij een testproject betekent dat geen coverage voor wat het test. Dit pas je met de hand aan.

### Hoe fpdb rekent

`fpdb` doet wat MSBuild bij het evalueren doet, maar alleen met bash en gawk:

- properties op volgorde, met hun voorwaarden (`==`, `!=`, `and`, `or`, `!`, haakjes, `Exists()`), ook binnen `<Choose>`;
- `Directory.Build.props` op de plek van de import van `Microsoft.Common.props`, en alleen de dichtstbijzijnde, tenzij die de volgende laadt (`GetPathOfFileAbove`);
- `Directory.Build.targets`, en imports met een vast of relatief pad;
- SDK-style projecten: die laden `Directory.Build.props` altijd en krijgen standaard `portable`;
- het resultaat zoals `_DebugSymbolsProduced` in `Microsoft.Common.CurrentVersion.targets`: `DebugType` `full`, `pdbonly` of `portable` geeft een pdb, `none` niet; zonder `DebugType` beslist `DebugSymbols`.

Imports van Visual Studio, MSBuild en NuGet volgt het niet; die zetten geen `DebugType`. Een import met een variabele die het niet kent (zoals `$(SolutionDir)`), staat bij het project vermeld. `fpdb-meet` laat zien wat MSBuild er echt van maakt.

## fpdb-props

De generieke oplossing. Maakt `Directory.Build.props` in de solution-map, of vult een bestaande aan:

```xml
<PropertyGroup Condition="'$(UsingMicrosoftNETSdk)' != 'true'">
  <DebugSymbols Condition="'$(DebugSymbols)' == ''">true</DebugSymbols>
  <DebugType Condition="'$(DebugType)' == ''">portable</DebugType>
</PropertyGroup>
```

MSBuild laadt dit bestand vóór de rest van het project. Wat een project zelf zet, gaat dus voor: de Debug-configuratie houdt `full`, een project met `none` houdt `none`. Alleen waar niets staat, komt `portable`. SDK-style projecten hebben dat al en blijven ongemoeid.

| Commando | Wat het doet |
|---|---|
| `fpdb-props` | in de huidige map |
| `fpdb-props -n` | alleen tonen wat er zou veranderen |
| `fpdb-props --waarde pdbonly` | `pdbonly` (een Windows-pdb) in plaats van `portable` |
| `fpdb-props /c/Repos/MijnSolution` | in een andere map |

Opnieuw draaien kan geen kwaad: een eerdere aanvulling wordt vervangen, niet verdubbeld. Een bestaand bestand houdt zijn regeleinden, inspringing en BOM.

**portable of pdbonly?** Microsoft Code Coverage leest beide. `portable` is kleiner, werkt ook met Coverlet en is wat SDK-style projecten al gebruiken. Eén ding om te weten: regelnummers in stacktraces op .NET Framework krijg je met `portable` pas vanaf .NET Framework 4.7.2. Draait productie op iets ouders en leveren jullie pdb's mee voor die regelnummers, neem dan `--waarde pdbonly` (een Windows-pdb).

## fpdb-import

Een project laadt `Directory.Build.props` alleen als het `Microsoft.Common.props` importeert. Visual Studio zet die regel sinds 2012 in elk nieuw project; oudere projecten missen hem vaak. `fpdb-import` zet hem bovenaan:

```xml
<Import Project="$(MSBuildExtensionsPath)\$(MSBuildToolsVersion)\Microsoft.Common.props" Condition="Exists('$(MSBuildExtensionsPath)\$(MSBuildToolsVersion)\Microsoft.Common.props')" />
```

| Commando | Wat het doet |
|---|---|
| `fpdb-import 'Oud/Oud.vbproj'` | dat project |
| `fpdb-import -n 'Oud/Oud.vbproj' 'Ouder/Ouder.vbproj'` | twee projecten, alleen tonen |

SDK-style projecten en projecten die de import al hebben, slaat het over.

## fpdb-keten

MSBuild laadt alleen de dichtstbijzijnde `Directory.Build.props`. Staat er een in `src`, dan zien de projecten daaronder die in de solution-map niet. `fpdb-keten` zet bovenaan die in `src` een import van de eerstvolgende erboven:

```xml
<Import Project="$([MSBuild]::GetPathOfFileAbove('Directory.Build.props', '$(MSBuildThisFileDirectory)../'))" Condition="..." />
```

Wat het bestand zelf zet, gaat daarna nog steeds voor.

| Commando | Wat het doet |
|---|---|
| `fpdb-keten 'src/Directory.Build.props'` | dat bestand |
| `fpdb-keten src` | hetzelfde: de map mag ook |

## fpdb-project

De eerste oplossing in het advies. Het zet in de PropertyGroup van de configuratie (standaard `Release|AnyCPU`, of het platform dat het project zelf kiest) `DebugSymbols` op `true` en `DebugType` op `portable` (met `--waarde pdbonly` een Windows-pdb). Staan die regels er al, dan krijgen ze die waarde; ontbreken ze, dan komen ze erbij. Is er geen groep voor de configuratie, dan komt er een bij, vóór de eerste ItemGroup en vóór de import van de build-targets. Debug en andere configuraties blijven zoals ze zijn.

Staat de pdb in een project expliciet uit (`DebugType none`), dan was dat misschien ooit bewust; `fpdb` laat die oorzaak zien.

| Commando | Wat het doet |
|---|---|
| `fpdb-project 'Oud/Oud.vbproj'` | Release, met het platform dat het project zelf kiest |
| `fpdb-project -n 'Oud/Oud.vbproj' 'Uit/Uit.csproj'` | twee projecten, alleen tonen |
| `fpdb-project -c Release -p x86 'X/X.vbproj'` | een andere configuratie of een ander platform |

## fpdb-meet

Vraagt MSBuild per project wat de evaluatie oplevert, zonder te bouwen (`-getProperty`, MSBuild 17.8 of nieuwer). Het meet meerdere projecten tegelijk. Pdb "ja" betekent: `_DebugSymbolsProduced` is `true`, dus de pdb komt naast de dll.

Een project met `<TargetFrameworks>` (meervoud, ook met één framework erin) meet het per framework, zoals MSBuild het ook bouwt. De buitenste evaluatie van zo'n project laadt `Microsoft.Common.CurrentVersion.targets` niet en kent `_DebugSymbolsProduced` dus niet. Het slechtste framework telt; de opmerking toont ze allemaal, zoals `per framework: netstandard2.0 ja, net48 nee`. Ontbreekt `_DebugSymbolsProduced` toch, dan rekent `fpdb-meet` het uit `DebugType` en `DebugSymbols` uit, en staat er "berekend" bij.

| Commando | Wat het doet |
|---|---|
| `fpdb-meet` | alle projecten onder de huidige map; toont de projecten zonder pdb |
| `fpdb-meet -a` | alle projecten |
| `fpdb-meet MijnSolution.sln -p 'Any CPU'` | de projecten in die solution, met dat platform |
| `fpdb-meet -j 4` | vier projecten tegelijk (standaard: het aantal processoren, maximaal 8) |

MSBuild zoekt het zelf: eerst de variabele `MSBUILD`, dan `msbuild` in het PATH, dan Visual Studio via `vswhere`, en als laatste `dotnet msbuild`. Vindt het niets, zet dan het pad:

```bash
export MSBUILD='C:\Program Files\Microsoft Visual Studio\18\Professional\MSBuild\Current\Bin\MSBuild.exe'
```

## Regeleinden en veiligheid

De scripts die iets veranderen, raken alleen de regels die ze toevoegen of aanpassen. Een bestand met CRLF blijft CRLF, een bestand met LF blijft LF; een BOM en een ontbrekend regeleinde aan het eind blijven ook zoals ze waren. De scripts tellen de regeleinden zelf en zetten ze bij het schrijven per regel terug, dus het maakt niet uit hoe awk op Windows met `\r` omgaat.

Daarnaast controleert elk script vóór het schrijven hoeveel bestaande regels er zouden veranderen. Zijn dat er meer dan de ingreep nodig heeft, dan schrijft het niets en meldt het dat. Bekijk dan wat git ervan vindt met `git ls-files --eol -- <bestand>`. Een bestand met CRLF en LF door elkaar passen de scripts niet aan.

## Wat fpdb niet doet

- **Bestanden in UTF-16** past geen enkel script aan. `fpdb` leest ze wel. Sla ze eerst op als UTF-8.
- **Een pdb in de build** is niet het hele verhaal. Draait de testassembly niet (patroon van de VSTest-task), of filtert de `.runsettings` de module weg (`ModulePaths`, attributen), dan blijft de coverage leeg. Kijk dan in de `.coveragexml` of de module erin staat.
