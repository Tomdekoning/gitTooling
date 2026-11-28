# aop/instrument: dode code vinden met SmokeLog

SmokeLog laat elke methode en constructor uit je solution bij de eerste aanroep één regel schrijven. Na een paar volledige regressietests weet je wat er nooit geraakt is. Dat zijn de kandidaten voor dode code.

- **Taal:** werkt op de gecompileerde DLL's (IL-weaving met Mono.Cecil), dus voor C#, VB.NET en F#, en voor zowel de oude projectstijl als SDK-style.
- **Alleen als je het aanzet:** zonder `SmokeLog=true` verandert er niets aan de build of aan de DLL's.
- **Overhead:** na de eerste aanroep kost een methode alleen het lezen van een `static bool`. Gemeten: ongeveer 0,05 ns per aanroep.
- **Eigen bestand:** de hits komen in een eigen bestand per proces, niet in je applicatielog. Elke methode staat er hooguit één keer in.

## Inhoud

| Bestand | Wat het doet |
|---|---|
| `install.bat "<solutionmap>"` | zet SmokeLog in een solution en loopt alle projecten langs |
| `uninstall.bat "<solutionmap>"` | haalt alles weer weg |
| `rapport.bat <hits-map> <map> ...` | rapport: wat is nooit geraakt |
| `vm-voorbereiden.bat` | eenmalig per VM: maakt `C:\smokelog` en geeft schrijfrechten |
| `weef-map.bat <map> <prefix> ...` | weeft gebouwde DLL's zonder build, bijvoorbeeld een voorgecompileerde Web Site |
| `src/SmokeLog` | de tool: installeren, weven, rapport (.NET 8) |
| `src/SmokeLog.Runtime` | gaat mee met de applicatie en schrijft de hits (netstandard2.0) |

De `.bat`-bestanden bouwen de tool zelf, naar `.build` in deze map. Daarvoor heb je de .NET SDK 8 of nieuwer nodig, en toegang tot nuget.org (of een feed die het doorgeeft) voor Mono.Cecil.

## 1. Installeren in een solution

```bat
install.bat "C:\Repos\MijnSolution"
```

Vanuit Git Bash kan dat ook: `./install.bat 'C:\Repos\MijnSolution'`.

Wat `install.bat` doet:

1. Het zet de tool, de runtime en `SmokeLog.targets` in `C:\Repos\MijnSolution\.smokelog`.
2. Het zet in `Directory.Build.targets` in de hoofdmap één `Import` naar `SmokeLog.targets`. Bestaat dat bestand nog niet, dan maakt het het aan.
3. Het loopt alle projecten langs. Heeft een project een eigen `Directory.Build.targets` in een submap, dan kijkt MSBuild niet verder omhoog. In dat bestand komt de `Import` dan ook.
4. Het meldt wat er wel en niet gekoppeld is:

```
Projecten: 182, waarvan 179 C#/VB/F# (41 in de oude projectstijl).
   176 gekoppeld via Directory.Build.targets in de hoofdmap
     3 gekoppeld via een eigen Directory.Build.targets:
         Legacy/Oud.Web/Oud.Web.vbproj  (via Legacy/Directory.Build.targets: koppeling toegevoegd)
     3 geen C#/VB/F# (niet van toepassing):
         Database/Db.sqlproj
     1 Web Site-projecten (niet tijdens de build te weven; zie README, weef-map.bat):
         Portaal
```

De projectbestanden zelf veranderen niet. Opnieuw draaien kan geen kwaad, bijvoorbeeld na een nieuwe versie van gitTooling: de bestanden in `.smokelog` worden dan bijgewerkt.

## 2. Lokaal draaien

Bouw met de vlag aan:

```bat
dotnet build MijnSolution.sln -p:SmokeLog=true
```

Bij projecten in de oude projectstijl doe je dat in de Developer Command Prompt:

```bat
msbuild MijnSolution.sln /p:SmokeLog=true /t:Rebuild
```

In Visual Studio: start Visual Studio vanuit een prompt waarin de variabele staat. Bouwen en F5 gebruiken dan de geweven versie.

```bat
set SmokeLog=true
devenv MijnSolution.sln
```

In de build-uitvoer zie je per project een regel als `SmokeLog: Contoso.Orders.dll: 412 members`. Start de applicatie en klik door de schermen. De hits komen in `C:\smokelog`:

```
C:\smokelog\MIJNPC_Contoso.Web_18244_20261128-101500.hits
```

Daarna het rapport:

```bat
rapport.bat C:\smokelog C:\Repos\MijnSolution
```

Bouw je later weer zonder de vlag, dan compileert MSBuild de projecten opnieuw en zijn de DLL's weer gewoon.

## 3. In de repo zetten

Commit wat `install.bat` heeft neergezet. Zonder de vlag doet het niets, dus het kan gewoon op de hoofdbranch.

```bash
git add .smokelog Directory.Build.targets
git commit -m "SmokeLog voor dode-code-meting (alleen actief met SmokeLog=true)"
```

Meldde `install.bat` ook een `Directory.Build.targets` in een submap, voeg die dan ook toe. `.smokelog` heeft een eigen `.gitignore` met `!*`, zodat de DLL's erin ook meegaan als de repo `*.dll` negeert. De build-agent heeft ze nodig.

## 4. Azure DevOps

De koppeling leest de MSBuild-property `SmokeLog`. MSBuild leest ook omgevingsvariabelen, en een pipeline-variabele wordt een omgevingsvariabele. **Je hoeft dus geen build-stap aan te passen.** Dit werkt voor `VSBuild@1`, `MSBuild@1`, `DotNetCoreCLI@2` en een gewone `dotnet build` in een script.

### YAML-pipeline

Voeg bovenaan een parameter toe, en de variabele die eruit volgt:

```yaml
parameters:
- name: smokeLog
  displayName: 'SmokeLog: instrumenteren voor dode-code-meting'
  type: boolean
  default: false

variables:
- name: SmokeLog
  value: ${{ parameters.smokeLog }}
```

Staan de variabelen in je pipeline in de korte vorm (`naam: waarde`), schrijf het dan ook zo:

```yaml
variables:
  BuildConfiguration: Release
  SmokeLog: ${{ parameters.smokeLog }}
```

Bij **Run pipeline** staat er dan een vinkje. Zonder vinkje bouwt de pipeline precies zoals nu.

Aanbevolen, zodat je een geïnstrumenteerde build herkent en hem niet per ongeluk naar productie zet. Zet dit bij de eerste stappen:

```yaml
- ${{ if parameters.smokeLog }}:
  - script: echo ##vso[build.addbuildtag]smokelog
    displayName: Markeer als SmokeLog-build
```

Publiceert de pipeline NuGet-pakketten, sla die stap dan over bij een SmokeLog-build. Een geweven DLL verwijst naar `SmokeLog.Runtime`, en die zit niet in het pakket.

```yaml
- task: NuGetCommand@2
  condition: and(succeeded(), ne(variables['SmokeLog'], 'True'))
```

### Klassieke pipeline

Ga naar **Variables** en voeg `SmokeLog` toe met waarde `false`. Vink **Settable at queue time** aan. Bij **Queue** zet je hem op `true`.

### Build-agent

De weaver draait met `dotnet` en heeft .NET 8 of nieuwer nodig. Microsoft-hosted agents (`windows-latest`) hebben dat al. Op een self-hosted agent zonder recente .NET voeg je vóór de build toe:

```yaml
- task: UseDotNet@2
  inputs:
    packageType: runtime
    version: 8.x
```

Een build met SmokeLog duurt iets langer. Per project start één keer de weaver, wat een paar tienden van een seconde kost.

Draaien de unittests in dezelfde pipeline, dan gebruiken ze ook de geweven DLL's. Dat werkt gewoon. De hits komen dan op de agent terecht en verdwijnen met de agent.

### Release

Deploy het artifact van de SmokeLog-run naar de test-VM's zoals altijd. Filter in een klassieke release op de build-tag `smokelog`, of start die release met de hand. Zet zo'n build nooit door naar productie.

## 5. Op de VM's

Eenmalig per VM, als administrator:

```bat
vm-voorbereiden.bat
```

Dit maakt `C:\smokelog` aan en geeft IIS-apppools (IIS_IUSRS), Authenticated Users, NETWORK SERVICE en LOCAL SERVICE schrijfrechten. Een omgevingsvariabele is niet nodig, want `C:\smokelog` is de standaard.

Wil je een andere map, geef die dan mee. Het script zet dan `SMOKELOG_DIR`, en IIS en de services moeten daarna herstart worden. Gebruik niet de D:-schijf: op een Azure-VM is dat de tijdelijke schijf, en die wordt gewist bij deallocate of redeploy.

```bat
vm-voorbereiden.bat E:\logs\smokelog
```

Daarna:

1. Deploy de SmokeLog-build.
2. Draai de regressietests. Elk proces (w3wp, service, console) schrijft zijn eigen `.hits`-bestand. De runtime schrijft elke 5 seconden en bij het afsluiten. Wacht dus even, of recycle de apppool, voordat je verzamelt.
3. Kopieer `C:\smokelog` van elke VM naar één map. Een submap per VM mag. Dubbele regels geven niet.

Kan het proces niet in `C:\smokelog` schrijven, dan wijkt de runtime uit naar `%TEMP%\smokelog` van dat account. Bij een apppool is dat meestal `C:\Windows\Temp\smokelog`. Kan het nergens, dan schrijft het niets en draait de applicatie gewoon door.

## 6. Rapport

```bat
rapport.bat C:\verzameld\hits C:\drop\MijnApp
```

De tweede map bevat de geweven DLL's: het build-artifact, een publish-map, een bin-map of de hele solution-map na een lokale SmokeLog-build. Meerdere mappen mag ook. Dezelfde DLL op meerdere plekken telt één keer. Het rapport leest alleen metadata en voert geen code uit.

Je krijgt twee bestanden in de huidige map:

- `smoke-rapport.txt`: eerst de types waarvan niets geraakt is (de hele class is dan een kandidaat), daarna de losse members;
- `smoke-dood.csv`: dezelfde lijst voor Excel.

Ook zonder gitTooling kan het, vanuit de solution:

```bat
dotnet .smokelog\SmokeLog.dll report C:\verzameld\hits C:\drop\MijnApp
```

"Nooit geraakt" betekent kandidaat, niet zeker dood. Denk aan reflectie, plugins, maand- en jaarafsluiting, foutafhandeling en features die de regressietest niet raakt. Leg de lijst naast `fdeps` en naast de kennis van het team.

## 7. Opruimen

```bat
uninstall.bat "C:\Repos\MijnSolution"
```

Dit haalt het volgende weg:

- `.smokelog`;
- de `Import`-regels (bestaande `Directory.Build.targets` worden weer zoals ze waren; een bestand dat `install.bat` heeft aangemaakt, gaat weg);
- geweven DLL's in de `obj`-mappen.

Bouw daarna opnieuw en commit de verwijdering. Laat je het staan, dan kan dat ook: zonder `SmokeLog=true` doet het niets.

## Wat wel en niet gemeten wordt

**Wel:**

- alle methodes: ook static, private, async, iterators, operators, VB-Modules en `Handles`-methodes;
- alle constructors, ook de impliciete default constructor. Je ziet dus of een class ooit wordt aangemaakt.

**Niet:**

- properties en events;
- static constructors;
- lambda's en local functions (die horen bij hun methode);
- compiler-gegenereerde code: records, state machines, de VB `My`-namespace;
- interfaces en abstracte methodes;
- testprojecten: `IsTestProject`, of een naam die eindigt op `.Test`, `.Tests` of `.UnitTests`.

**Een project overslaan:** zet `<SmokeLogSkip>true</SmokeLogSkip>` in het projectbestand.

**Web Site-projecten** (zonder projectbestand, alleen in de `.sln`) worden pas op de server gecompileerd. De build kan ze dus niet weven. Wordt de site in de pipeline voorgecompileerd (`aspnet_compiler`), weef dan de bin-map van het resultaat:

```bat
weef-map.bat C:\drop\Portaal\bin App_ Portaal.
```

## Aandachtspunten

- **Strong names:** een project met `SignAssembly` en een `.snk` wordt na het weven opnieuw gesigneerd. De handtekening is dan weer geldig (getest). Met een `.pfx` of delay signing gaat dat niet; je krijgt dan waarschuwing `SMOKE002` en een ongeldige handtekening. Voor DLL's in de app-map maakt dat niet uit: .NET negeert de handtekening, en .NET Framework ook (strong-name bypass, standaard aan). Alleen voor de GAC moet je opnieuw signeren met `sn -R`.
- **Mislukt weven** stopt de build niet. Je krijgt waarschuwing `SMOKE001` en dat ene project wordt niet gemeten.
- **Mixed-mode** (C++/CLI) wordt overgeslagen.
- **ReadyToRun:** in de build is dat geen probleem, want het weven gebeurt vóór ReadyToRun. Gebruik `weef-map.bat` wel alleen op gewone IL-DLL's, niet op een map die al met ReadyToRun gepubliceerd is.
- **De runtime** is netstandard2.0. Hij draait in .NET Framework 4.7.2 of nieuwer en in .NET 6 of nieuwer.

## Problemen

| Melding | Oplossing |
|---|---|
| `dotnet niet gevonden` | Installeer de .NET SDK 8 of nieuwer. |
| `Bouwen van de SmokeLog-tool is mislukt` | Meestal geen toegang tot nuget.org. Zorg voor een NuGet-feed die Mono.Cecil en System.Reflection.MetadataLoadContext levert. |
| Geen `SmokeLog:`-regels in de build-uitvoer | De vlag staat niet aan (`-p:SmokeLog=true`), of het project is niet gekoppeld. Draai `install.bat` opnieuw en lees het overzicht. |
| `Could not load file or assembly 'SmokeLog.Runtime'` | De runtime staat niet naast de applicatie. Bouw opnieuw met de vlag aan, en deploy de hele output, niet alleen de eigen DLL's. |
| Geen `.hits`-bestanden op de VM | Draai `vm-voorbereiden.bat`, of kijk in `C:\Windows\Temp\smokelog`. Een bestand verschijnt pas na de eerste aanroep van een geweven methode. |
| `Geen geïnstrumenteerde DLL's gevonden` bij het rapport | De map bevat geen geweven DLL's. Gebruik het artifact van de SmokeLog-build, niet van een gewone build. |
