# gitTooling

Scripts voor .NET-solutions in git: statistieken over wijzigingen, een overzicht van alle projecten, en een check of elk project een pdb krijgt (nodig voor code coverage). Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.

## Shortcuts

Na de installatie werken deze commando's in elke map:

| Shortcut | Wat het doet | Script |
|---|---|---|
| `gla` | activiteit per project: commits en aangepaste regels per maand, kwartaal of jaar | `git-analyse.sh` |
| `git-analyse`, `git-analyze` | hetzelfde als `gla` | `git-analyse.sh` |
| `gca` | committers per map: commits en aangepaste regels per committer, per maand, kwartaal of jaar | `git-committers.sh` |
| `fnet` | alle .NET-projecten onder de huidige map, met hun map | `fnet.sh` |
| `fdeps` | afhankelijkheden tussen die projecten, direct en getrapt, naar een `.txt` | `fdeps.sh` |
| `fast` | een kleine `fast.sln` met alleen een project, zijn tests en wat die nodig hebben | `fast.sh` |
| `fpdb` | welke projecten geen pdb krijgen (dan geen code coverage), waarom, en welk script het oplost | `pdb/fpdb.sh` |
| `fpdb-project`, `fpdb-props`, `fpdb-import`, `fpdb-keten` | de stappen uit dat advies, één script per ingreep | `pdb/` |
| `fpdb-meet` | met MSBuild meten of elk project echt een pdb krijgt | `pdb/fpdb-meet.sh` |
| `gpi` | gitTooling bijwerken en de shortcuts opnieuw installeren | `bijwerken.sh` |

Elk commando kent `--help`.

## Installeren (eenmalig)

Haal de repo op in je home-map (in Git Bash is dat `C:\Users\<naam>`):

```bash
git clone https://github.com/Tomdekoning/gitTooling.git ~/gitTooling
```

Maak de shortcuts aan (aliassen in `~/.bashrc`), zodat je de scripts vanuit elke map kunt aanroepen:

```bash
bash ~/gitTooling/installeer.sh
```

Open daarna een nieuw Git Bash-venster, of laad de aliassen in het huidige venster:

```bash
source ~/.bashrc
```

De scripts blijven op één plek staan, in `~/gitTooling`. De aliassen verwijzen daarnaar. Verplaats je de map, draai `installeer.sh` dan opnieuw vanaf de nieuwe plek.

## Bijwerken

```bash
gpi
```

`gpi` haalt de nieuwe versie op (`git pull` in `~/gitTooling`). Alleen als er iets nieuws binnenkomt, draait het `installeer.sh` opnieuw, zodat nieuwe aliassen erbij komen. Aan het eind laadt het altijd `~/.bashrc` opnieuw, zodat de aliassen in het huidige venster weer kloppen.

Bestaat `gpi` bij jou nog niet, omdat je hebt geïnstalleerd voordat die alias er was? Doe het dan één keer met de hand:

```bash
git -C ~/gitTooling pull && bash ~/gitTooling/installeer.sh && source ~/.bashrc
```

## git-analyse

Toont per project en per periode (maand, kwartaal of jaar) hoeveel commits er waren en hoeveel regels code er zijn aangepast. Een project is hier elke submap van de solution-map. De meest actieve projecten over de hele periode staan bovenaan.

```
Project  #c  #loc | 25 nov | 25 dec | 26 jan | ... | 26 nov
-----------------------------------------------------------
App.Core          |  1  20 |        |  1   5 | ... |
App.Web           |  1   2 |        |        | ... |
(root)            |        |        |        | ... |  1   7
```

Elke cel bevat twee getallen: links het aantal commits (`#c`), rechts het aantal aangepaste regels, toegevoegd plus verwijderd (`#loc`). Met `--commit` of `--loc` zie je er maar één. Een periode zonder commits blijft leeg.

Alleen broncode telt mee: `.cs`, `.vb`, `.cshtml`, `.vbhtml`, `.razor`, `.aspx`, `.ascx`, `.master`, `.js`, `.ts`, `.html`, `.htm` en `.sql`.

### Gebruik

Ga naar de map van de solution, zorg dat master actueel is en draai de analyse:

```bash
cd /c/Repos/MijnSolution
```

```bash
git checkout master && git pull
```

```bash
gla
```

Een Windows-pad als `C:\Repos\MijnSolution` schrijf je in Git Bash als `/c/Repos/MijnSolution`. Het script telt alleen de branch die uitgecheckt is.

Voorbeelden. De opties mogen in elke volgorde staan, en de map mag ertussen.

**Per maand, kwartaal of jaar**

| Commando | Wat het doet | Kolommen |
|---|---|---|
| `gla` | per maand, de laatste 13 maanden | `25 nov`, `25 dec`, ... |
| `gla -q` | per kwartaal, de laatste 3 jaar | `24 q1`, `24 q2`, ... |
| `gla -y` | per jaar, de laatste 10 jaar | `17`, `18`, ... |

**Eén getal in plaats van twee**

| Commando | Wat het doet |
|---|---|
| `gla --commit` | per maand, alleen het aantal commits |
| `gla --loc` | per maand, alleen de aangepaste regels; de meeste regels bovenaan |
| `gla -q --commit` | per kwartaal, alleen het aantal commits |
| `gla -q --loc` | per kwartaal, alleen de aangepaste regels |
| `gla -y --commit` | per jaar, alleen het aantal commits |
| `gla -y --loc` | per jaar, alleen de aangepaste regels |

**Een eigen begin en eind**

| Commando | Wat het doet |
|---|---|
| `gla --van 2025-01 --tot 2025-12` | per maand over 2025 |
| `gla --van 2026-01` | per maand vanaf januari 2026 tot nu |
| `gla --tot 2025-12` | per maand, de 13 maanden tot en met december 2025 |
| `gla --van 2026-01 --loc` | per maand vanaf januari 2026, alleen de aangepaste regels |
| `gla -q --van 2023-Q1` | per kwartaal vanaf 2023 tot nu |
| `gla -q --van 2024-Q1 --tot 2024-Q4` | per kwartaal over 2024 |
| `gla -q --van 2024-Q1 --commit` | per kwartaal vanaf 2024, alleen het aantal commits |
| `gla -y --van 2020 --tot 2024` | per jaar over 2020 tot en met 2024 |
| `gla -y --van 2015 --loc` | per jaar vanaf 2015, alleen de aangepaste regels |

Zonder `--van` geldt de standaardlengte: 13 maanden, 12 kwartalen of 10 jaar, eindigend bij `--tot` of bij vandaag.

**Een andere map**

| Commando | Wat het doet |
|---|---|
| `gla src` | de projecten staan in de submap `src` |
| `gla -q src` | hetzelfde, per kwartaal |
| `gla -y --loc src` | hetzelfde, per jaar en alleen de aangepaste regels |
| `gla /c/Repos/MijnSolution` | een andere solution, zonder er naartoe te gaan |
| `gla -y /c/Repos/MijnSolution` | hetzelfde, per jaar |

**Naar Excel**

| Commando | Wat het doet |
|---|---|
| `gla --csv rapport.csv` | de tabel ook als CSV opslaan |
| `gla --csv rapport.csv && start rapport.csv` | hetzelfde, en meteen in Excel openen |
| `gla -q --csv kwartalen.csv && start kwartalen.csv` | per kwartaal naar Excel |
| `gla -y --csv jaren.csv && start jaren.csv` | per jaar naar Excel |
| `gla --van 2025-01 --tot 2025-12 --csv 2025.csv` | alleen 2025, naar CSV |
| `gla -y --loc src --csv regels.csv` | per jaar, alleen regels, map `src`, naar CSV |

Met `gla --help` zie je alle opties.

`git-analyse`, `git-analyze` en `gla` doen precies hetzelfde.

Opties:

| Optie | Betekenis |
|---|---|
| `solution-map` | map met de projecten als submappen (standaard: de huidige map) |
| `-q`, `--per-kwartaal` | per kwartaal; standaard de laatste 3 jaar (12 kwartalen, inclusief het lopende) |
| `-y`, `--per-jaar` | per jaar; standaard de laatste 10 jaar, inclusief het lopende |
| `--commit` | toon alleen het aantal commits (mag ook als `-commit`) |
| `--loc` | toon alleen het aantal aangepaste regels (mag ook als `-loc`); de projecten met de meeste regels staan dan bovenaan |
| `--van PERIODE` | eerste periode: `JJJJ-MM`, bij `-q` `JJJJ-Qn` en bij `-y` `JJJJ` |
| `--tot PERIODE` | laatste periode, in dezelfde vorm (standaard: de huidige) |
| `--csv BESTAND` | schrijf de tabel ook als CSV voor Excel (puntkomma's). Elke kolom krijgt daar een eigen kop, zoals `26 jan #c` en `26 jan #loc` |

Zonder `-q` of `-y` is het per maand, standaard de laatste 13 maanden.

Per maand wordt de tabel zo'n 150 tot 200 tekens breed. Maak het venster breed of gebruik `--csv`.

Hoe er geteld wordt, en waarom, staat in [git-analyse-prompt.md](git-analyse-prompt.md).

## gca: committers per map

Toont per map wie er gecommit heeft, met per periode het aantal commits en het aantal aangepaste regels code. Het werkt net als `gla`: dezelfde opties (`-q`, `-y`, `--commit`, `--loc`, `--van`, `--tot`, `--csv`), dezelfde bestandstypes en dezelfde telling. Het verschil is dat elke map een totaalregel krijgt, met daaronder een regel per committer.

```
Map / committer  #c  #loc | 26 jan | 26 feb | 26 mrt | ... | 26 nov
--------------------------------------------------------------------
App.Core                  |  1  10 |        |  1  20 | ... |
  Piet                    |        |        |  1  20 | ... |
  Jan Jansen              |  1  10 |        |        | ... |

App.Web                   |  1   5 |        |        | ... |  1   2
  Jan Jansen              |  1   5 |        |        | ... |
  Piet                    |        |        |        | ... |  1   2
```

De meest actieve mappen staan bovenaan, en binnen een map de meest actieve committers. Een committer is de auteur van de commit. Staat er een `.mailmap` in de repo, dan worden de namen daarmee samengevoegd (handig als iemand onder twee namen of e-mailadressen commit).

Een map is standaard een submap van de solution-map, net als een project bij `gla`. Met `-d 2` (`--diepte 2`) kijk je een niveau dieper, bijvoorbeeld `src/App.Core` in plaats van `src`. Een bestand dat minder diep ligt, telt bij de map waar het in staat; een bestand in de solution-map zelf bij `(root)`.

Voorbeelden. Net als bij `gla` mogen de opties in elke volgorde staan.

**Per maand, kwartaal of jaar**

| Commando | Wat het doet |
|---|---|
| `gca` | per maand, de laatste 13 maanden |
| `gca -q` | per kwartaal, de laatste 3 jaar |
| `gca -y` | per jaar, de laatste 10 jaar |

**Eén getal in plaats van twee**

| Commando | Wat het doet |
|---|---|
| `gca --commit` | per maand, alleen het aantal commits |
| `gca --loc` | per maand, alleen de aangepaste regels; de meeste regels bovenaan |
| `gca -q --commit` | per kwartaal, alleen het aantal commits |
| `gca -q --loc` | per kwartaal, alleen de aangepaste regels |
| `gca -y --commit` | per jaar, alleen het aantal commits |
| `gca -y --loc` | per jaar, alleen de aangepaste regels |

**Een eigen begin en eind**

| Commando | Wat het doet |
|---|---|
| `gca --van 2025-01 --tot 2025-12` | per maand over 2025 |
| `gca --van 2026-01` | per maand vanaf januari 2026 tot nu |
| `gca --tot 2025-12` | per maand, de 13 maanden tot en met december 2025 |
| `gca -q --van 2024-Q1 --tot 2024-Q4` | per kwartaal over 2024 |
| `gca -y --van 2020 --tot 2024` | per jaar over 2020 tot en met 2024 |
| `gca -y --van 2015 --commit` | per jaar vanaf 2015, alleen het aantal commits |

**Dieper of een andere map**

| Commando | Wat het doet |
|---|---|
| `gca -d 2` | twee niveaus diep, bijvoorbeeld `src/App.Core` |
| `gca -d 2 -q` | twee niveaus diep, per kwartaal |
| `gca -d 2 -y --loc` | twee niveaus diep, per jaar, alleen de aangepaste regels |
| `gca -d 3 --commit` | drie niveaus diep, alleen het aantal commits |
| `gca src` | de mappen staan in de submap `src` |
| `gca -q src` | hetzelfde, per kwartaal |
| `gca /c/Repos/MijnSolution` | een andere solution, zonder er naartoe te gaan |

**Naar Excel**

| Commando | Wat het doet |
|---|---|
| `gca --csv committers.csv` | de tabel ook als CSV opslaan |
| `gca -y --csv committers.csv && start committers.csv` | per jaar naar Excel |
| `gca -q --loc --csv regels.csv && start regels.csv` | per kwartaal, alleen regels, naar Excel |
| `gca -d 2 -y --csv diep.csv` | twee niveaus diep, per jaar, naar CSV |
| `gca --van 2025-01 --tot 2025-12 --csv 2025.csv` | alleen 2025, naar CSV |

Met `gca --help` zie je alle opties.

De CSV heeft een rij per map en committer, met de kolommen `Map` en `Committer` vooraan en zonder totaalregels. Zo kun je in Excel filteren of een draaitabel maken.

Telt een commit in een map voor meerdere committers? Nee: een commit heeft één auteur. De totaalregel van een map is dus de som van de committers eronder. Raakt een commit meerdere mappen, dan telt hij net als bij `gla` in elke map als 1 commit.

## fnet

Toont alle .NET-projecten onder de map waar je staat, met de map waarin elk project staat:

```
Map                        Project             Soort
-------------------------  ------------------  -------
client                     client.esproj       esproj
db/Allman.Db               Allman.Db.sqlproj   sqlproj
http://localhost:8080/Oud  localhost_8080      website
src/Allman.Core            Allman.Core.csproj  csproj
src/Allman.Web             Allman.Web.csproj   csproj
src/Oud Project            Oud.VBPROJ          vbproj
WebSites/Portaal           Portaal             website

7 projecten: 2 csproj, 2 website, 1 esproj, 1 sqlproj, 1 vbproj
```

`fnet` zoekt op twee manieren:

- **Projectbestanden:** alles wat op `*.*proj` eindigt, dus ook nieuwere soorten. Bijvoorbeeld `.csproj`, `.vbproj` en `.fsproj` (ook SDK-style, Blazor, Aspire en MAUI), `.sqlproj` (database), `.esproj` (JavaScript/TypeScript-frontend), `.shproj` (shared project) en `.dcproj` (Docker Compose).
- **Web Site-projecten:** die hebben geen projectbestand en staan alleen in een `.sln`. `fnet` leest daarom alle `.sln`-bestanden. Een site die in meerdere `.sln`-bestanden staat, komt maar één keer in de lijst. Een site die in IIS draait, staat erin met zijn URL.

De mappen `bin`, `obj`, `packages`, `node_modules`, `.vs` en `.git` worden overgeslagen.

| Commando | Wat het doet |
|---|---|
| `fnet` | alle projecten onder de huidige map |
| `fnet src` | alleen onder de submap `src` |
| `fnet ~/source` | in al je repos tegelijk |

## fdeps

Zoekt alle .NET-projecten onder de solution-map, op elke diepte, en schrijft in `afhankelijkheden.txt` hoe ze van elkaar afhangen. Bedoeld om te zien wat je uit een grote solution kunt halen, en wat je eerst kunt bevriezen.

Per project staat erin:

- **hangt direct af van:** de projecten waar het naar verwijst, en hoe;
- **hangt indirect af van:** de getrapte afhankelijkheden, met erachter via welke directe afhankelijkheid ze binnenkomen;
- **direct en totaal gebruikt door:** de andere richting, wie dit project nodig heeft;
- **laag:** 0 als het nergens van afhangt, anders 1 hoger dan zijn hoogste afhankelijkheid.

```
Web  (web, laag 3)
  bestand: Web/Web.csproj
  in:      MijnSolution.sln
  hangt direct af van (2):
    Data  project
    Deep  project
  hangt indirect af van (3):
    Common  via Data
    Core    via Data
    Shared  via Data
  direct gebruikt door (1):
    Web.Tests
  totaal gebruikt door (1):
    Web.Tests
```

Bovenaan het bestand staan een overzicht per laag, de bibliotheken die geen ander project gebruikt, de projecten die in geen `.sln` staan en de waarschuwingen. Op het scherm komt een korte samenvatting.

Geef je met `--houd` op welke applicaties je onderhoudt, dan berekent `fdeps` wat die nodig hebben, getrapt. De rest is een kandidaat om uit de solution te halen. Tests die alleen projecten raken die je houdt, staan apart.

| Commando | Wat het doet |
|---|---|
| `fdeps` | alle projecten onder de huidige map, naar `afhankelijkheden.txt` |
| `fdeps && start afhankelijkheden.txt` | hetzelfde, en het resultaat openen in Kladblok |
| `fdeps 'C:\Repos\MijnSolution'` | een andere map; `/c/Repos/MijnSolution` mag ook |
| `fdeps src` | alleen onder de submap `src` |
| `fdeps MijnSolution.sln` | alleen de projecten in die solution tellen als "in de .sln" |
| `fdeps -o deps.txt` | het resultaat in `deps.txt` |
| `fdeps --houd 'Portaal.Web,Beheer.*'` | wat die applicaties nodig hebben, en wat weg kan |
| `fdeps --houd houden.txt` | hetzelfde, met een naam per regel in `houden.txt` (`#` is commentaar) |
| `fdeps --houd houden.txt -o deps.txt` | hetzelfde, naar `deps.txt` |
| `fdeps src --houd 'Portaal.*'` | alleen onder `src`, en alleen `Portaal.*` houden |
| `fdeps MijnSolution.sln --houd houden.txt -o deps.txt && start deps.txt` | één solution, wat weg kan, en het resultaat openen |

Een naam bij `--houd` is een projectnaam, assemblynaam, map of pad; `*` mag als jokerteken.

`fdeps` herkent deze verwijzingen:

| Hoe | Waar het staat |
|---|---|
| `project` | `<ProjectReference>` in het projectbestand, ook met backslashes, andere hoofdletters of `$(SolutionDir)` |
| `dll` | `<Reference>` naar een dll die een project uit deze map bouwt. Die dll heet naar `<AssemblyName>`, niet naar de map |
| `shared` | een shared project (`<Import>` van een `.projitems`) |
| `sln` | alleen in de `.sln`: de verwijzingen van een Web Site-project, en de bouwvolgorde (`ProjectDependencies`) |
| `nuget` | `<PackageReference>` naar een pakket dat een project uit deze map bouwt, of een dll uit `packages\`. Dat is een vaste versie, geen broncode: `fdeps` volgt die verwijzing niet verder |

Verwijzingen in XML-commentaar tellen niet mee. De mappen `bin`, `obj`, `packages`, `node_modules`, `.vs` en `.git` worden overgeslagen, ook als ze met een hoofdletter geschreven zijn (`Bin`, `Packages`). Projectbestanden en `.sln`-bestanden mogen Windows-regeleinden hebben en UTF-8 of UTF-16 zijn.

`fdeps` gebruikt alleen wat in Git Bash zit: bash, gawk, find en sort. Geen PowerShell, geen `dotnet`.

Waarschuwingen staan bovenaan het bestand: cycli, verwijzingen naar projecten die niet bestaan of buiten de map liggen, projecten in een `.sln` die niet op schijf staan, twee projecten die dezelfde dll bouwen, en `<Reference>`s naar de dll van een ander project. Die laatste horen een `<ProjectReference>` te zijn, anders is de bouwvolgorde niet gegarandeerd.

Wat `fdeps` niet ziet: assemblies die via reflectie, plugins, configuratie of DI-scanning worden geladen, en gebruik vanuit andere repositories. "Door niemand gebruikt" betekent dus: kandidaat, niet zeker.

## fast: een snelle solution

Maakt uit een grote solution een kleine `fast.sln`, met alleen:

- het project dat je opgeeft;
- de testprojecten die er direct naar verwijzen;
- alles waar die projecten direct of indirect van afhangen, ook VB.NET.

Databaseprojecten (`.sqlproj`, `.dbproj`, SSIS, SSRS) gaan nooit mee. De grote solution en de projecten zelf veranderen niet.

```bash
cd /c/Repos/MijnSolution
fast App.Core && start fast.sln
```

```
fast.sln gemaakt: 10 projecten, uit de 171 van Groot.sln.

  App.Core        gevraagd
  Vb.A            via App.Core
  Vb.B            via App.Core
  ...
  App.Core.Tests  test van App.Core, neemt nog 1 project mee
  TestHulp        via App.Core.Tests
```

| Commando | Wat het doet |
|---|---|
| `fast App.Core` | het project, zijn tests en alles wat die nodig hebben |
| `fast App.Core --zonder-tests` | zonder testprojecten |
| `fast App.Core App.Core.Tests --zonder-tests` | alleen deze ene test erbij, bijvoorbeeld als een integratietest veel projecten meetrekt |
| `fast App.Core Plugin.X` | meer projecten, bijvoorbeeld een plugin die pas tijdens het draaien geladen wordt |
| `fast App.Core --sln Groot.sln` | een bepaalde solution, als er meer in de map staan |
| `fast App.Core --uit fast-core.sln` | een andere bestandsnaam |
| `fast App.Core --volgorde` | ook projecten die alleen in de bouwvolgorde van de solution staan (Project Dependencies) |

`fast` zoekt de solution in de huidige map en daarboven; bestanden die met `fast` beginnen, tellen niet mee. `fast.sln` komt naast de grote solution, want dan kloppen de paden, `$(SolutionDir)` en de map `packages`. Configuraties en solution-mappen blijven zoals ze waren. Een nodig project dat niet in de grote solution stond, komt er wel in.

Het volgt `<ProjectReference>` (ook in `Directory.Build.props` en `.targets`), een `<Reference>` naar een dll die een project uit de solution bouwt, shared projects en de verwijzingen van een Web Site. Onder "Let op" staat wat het niet kon volgen of heeft weggelaten.

Wat `fast` niet ziet: assemblies die via reflectie, plugins, configuratie of DI-scanning geladen worden. Mis je er een, geef dat project dan ook op. Een `.slnx` kan het niet lezen.

`fast.sln` is een wegwerpbestand: draai `fast` opnieuw als verwijzingen veranderen. Zo houd je het in je eigen kopie buiten git: `echo 'fast*.sln' >> .git/info/exclude`.

## fpdb: pdb's voor code coverage

Zonder pdb slaat de coverage-collector (VSTest met Microsoft Code Coverage) een assembly stil over, en toont SonarQube 0% coverage voor het hele project. Lokaal valt het niet op, want Debug heeft wel een pdb; in de pipeline bouw je Release, en oude projecten hebben daar vaak geen `DebugType`.

`fpdb` rekent per project uit of het een pdb krijgt, en zo niet, waarom niet en welk script het oplost. Het verandert zelf niets. Elke ingreep is een apart script; het advies noemt eerst de oplossing per project, dan de generieke:

| Script | Wanneer |
|---|---|
| `fpdb-project` | eerste keus: zet de pdb aan in het project zelf (`DebugType` in de Release-groep); lokaal, zonder bijwerkingen |
| `fpdb-meet` | de controle achteraf, met MSBuild |
| `fpdb-props` | generiek: een aanvulling in `Directory.Build.props` voor een lege `DebugType`/`DebugSymbols`, voor alle projecten tegelijk |
| `fpdb-import` | generiek: een oud project laadt `Directory.Build.props` niet |
| `fpdb-keten` | generiek: een `Directory.Build.props` in een submap houdt die in de solution-map tegen |

```bash
fpdb                       # het advies, met de commando's om te kopiëren
fpdb-project 'A/A.vbproj'  # bijvoorbeeld
fpdb && fpdb-meet          # controleren
```

Alle scripts kennen `--help`; de scripts die iets veranderen, kennen `-n` om eerst te zien wat er verandert. Hoe het werkt en wat elk script precies doet: [pdb/README.md](pdb/README.md).

## work.html: workitems uit Azure DevOps

Een pagina met de workitems uit een DevOps-query: links de lijst per epic, feature en workitem met de totalen in Effort, rechts de Title, Description, Effort en Sprint van het gekozen item, die je kunt aanpassen en met één Save opslaan. Het is één bestand zonder installatie:

```bash
start ~/gitTooling/work.html
```

Klik de eerste keer op het tandwiel en vul in:

| Instelling | Wat |
|---|---|
| Url van de query | de url uit de adresbalk van een opgeslagen query, zoals `https://dev.azure.com/org/project/_queries/query/<id>/` |
| Url van DevOps | wordt ingevuld vanuit de query-url |
| Personal access token | een token voor deze organisatie, met alleen de scope Work Items (Read & write) |
| Veld voor Effort | standaard `Microsoft.VSTS.Scheduling.Effort` (Scrum); kies `StoryPoints` bij Agile of `Size` bij CMMI |

De instellingen staan in localStorage van je browser, ook het token, en dat is daar leesbaar. Zet het vinkje uit als je het token niet wilt bewaren; dan vul je het in elk nieuw tabblad opnieuw in.

**Zonder token.** Onder het tandwiel staat een snelkoppeling "Work". Sleep die naar je bladwijzerbalk (Edge of Chrome), open je query in DevOps en klik erop. De pagina opent in een nieuw tabblad, neemt de query van de pagina waar je was en gebruikt je aanmelding bij DevOps. Liever de console? Plak de inhoud van `work-console.js` in de console van een DevOps-pagina; met `clip < ~/gitTooling/work-console.js` staat die op je klembord. Na een nieuwe versie van `work.html` sleep je de snelkoppeling opnieuw.

De lange string in `work-console.js` is `work.html` met de drie bibliotheken, ingepakt met gzip en base64. De eigen code erin is versluierd met terser (minify en mangle), zodat de gedeelde versie niet zomaar te lezen is. Dat is geen versleuteling, dus zet er nooit wachtwoorden of tokens in. `node unobfuscate.js` maakt er het leesbare (voor de bibliotheken) en draaibare `work-console-unzipped.js` van. `node unobfuscate.js --controleer` vergelijkt de bibliotheken met de officiële packages op npm, de opmaak met `work.html`, en de versluierde eigen code met `work.html` door die opnieuw te versluieren (terser nodig). Bovenin `unobfuscate.js` staat welke packages en versies het zijn en hoe je het met de hand controleert. Komt er een nieuwe versie van een bibliotheek in `work.html`, pas dan ook de lijst in `unobfuscate.js` aan.

`work-console.js` is de versie om te delen en wordt gemaakt met `node maak-console.js` (Node 18+, playwright met Chromium en terser; `npm install` en eenmalig `npx playwright install chromium`). Pas het niet met de hand aan; draai na elke wijziging in `work.html` opnieuw `node maak-console.js`. Dat schrijft ook `work-console.js.sha256`; controleer het gedeelde bestand met `sha256sum -c work-console.js.sha256`. De knop "Code voor de console kopiëren" in de instellingen geeft een leesbare versie, alleen voor jezelf; die is niet versluierd.

**Export.** De knop [Export] rechtsboven downloadt een tekstbestand (`workitems-<datum>.txt`) met alle epics en hun workitems, in de volgorde van de lijst en ook als ze ingeklapt zijn. Taken en features staan er niet in. Per epic: title, effort, start date en end date; per workitem: title, effort en de startdatum van de sprint. De datums van een epic lopen van het begin van de eerste tot het einde van de laatste sprint waarin een workitem van de gekozen teams staat. De uitleg staat ook bovenin het bestand, zodat Copilot er een Excel van kan maken.

**Splash.** `node maak-console.js` maakt altijd twee versies, elk met een SHA-bestand: `work-console.js` zonder splash (180 kB) en `work-console-splash.js` met (850 kB). Bij het starten toont de laatste een splash met beelden uit de spot "Voor ieder begin" van ABN AMRO. Het eerste beeld staat er meteen, na een seconde begint het filmpje, en intussen haalt de pagina alles op. Na het eindbeeld verschijnt een knop; de splash blijft staan tot je op "2027, let's go!" klikt of op Enter of Esc drukt; eerder sluiten kan ook. De splash staat apart in de map `splash` (`splash.js` en `beelden.json`) en `maak-console.js` voegt hem toe. De snelkoppeling en `work.html` zelf hebben geen splash. Loopt de console vast bij het plakken (met splash is het script 850 kB), zet het dan in Edge of Chrome bij DevTools onder Sources > Snippets en start het daar met Ctrl + Enter.

De SHA bewijst dat het bestand onveranderd is. Dat het bij deze `work.html` hoort, blijkt uit `node unobfuscate.js --controleer`. Let op: in `work.html` is de eigen code gewoon leesbaar. Zolang deze repo openbaar is, kan iedereen die daar lezen.

- Klik op de Description om die te bewerken; links erin openen gewoon. De comments staan eronder, de nieuwste bovenaan (alleen lezen).
- Klik op de titel boven de Description om die aan te passen. Hij gaat mee met dezelfde Save; Enter in de titel slaat ook op.
- Klik op een rij voor de Description; klik op het id om het item in DevOps te openen. De kleur voor het id is het type (de naam staat in de tooltip).
- Het totaal van een feature is de som van de workitems eronder, dat van een epic de som van zijn features. Effort die op de epic of feature zelf staat, telt niet mee.
- Alleen workitems uit de query tellen mee. Bovenliggende items die niet in de query zitten, haalt de pagina er zelf bij.
- Een item zonder feature staat direct onder zijn epic; een item zonder epic staat onder "Zonder epic".
- Klik op Effort of Sprint in de kop om te sorteren, binnen elke epic en feature. Een epic of feature zonder eigen sprint telt als de eerste sprint van wat eronder hangt.
- Van een titel zie je de eerste 65 tekens. Is het venster 1800 px of breder, dan zijn het er hooguit 105 en is de lijst breder, ook in de roadmap.
- Bij een epic toont de lijst geen sprint en geen State. De sprint van een epic zie en wijzig je rechts, als je de epic opent.
- Pijltje omhoog en omlaag kiezen het vorige en volgende item. Het gekozen item is geel (#cbba44) en staat altijd minstens een kwart van de lijst boven de onderkant. Zoek op een deel van de titel; elke Enter springt naar de volgende treffer.
- Ctrl + , (komma) opent een lijst met de 15 laatst geopende workitems, Ctrl + . (punt) een lijst met de epics; in beide staat het laatst geopende item bovenaan. Typ om te zoeken op titel of nummer; Ctrl + , zoekt dan in alle workitems. Overgeslagen letters en een tikfout mogen. Je ziet de beste 15 resultaten; het venster blijft even groot en op dezelfde plek. Kies met pijltje omhoog en omlaag, open met Enter, sluit met Esc. Dit werkt in beide tabs; het gekozen item opent in Work.
- De sprints worden één keer opgehaald, bij het openen van de pagina en bij Vernieuwen. De keuzelijst toont de namen zoals ze in DevOps staan. Staan er teams aan onder het tandwiel, dan zie je alleen sprints waarvan de naam met 2027 begint, zonder die van andere teams. Staan de sprints in mappen, zoals `2027\IP21\Sprint 3\IP21 S3 BLK0005542`, dan telt het hele pad en staan de mappen zelf er niet in. Staat er geen team aan, dan zie je alles vanaf 2027. De lijst staat op naam. Valt de sprint van het workitem buiten het filter, dan staat die er toch bij, op zijn plek in de volgorde.
- Sprint kiezen: naast de keuzelijst staat een tekstvak met de sprint die bij het workitem hoort. Wat in dat tekstvak staat, wordt opgeslagen. Kies je een andere sprint in de lijst, dan komt die in het tekstvak. Je mag er ook zelf een naam in typen. Een naam die niet in DevOps bestaat, krijgt een oranje stippelrand; DevOps weigert die dan bij het opslaan.
- De knop "+ pbi" bij een epic (of de toets +, voor de epic van het gekozen item) opent een venster voor een nieuw pbi: titel, description (Markdown), effort en sprint. Alle velden zijn verplicht; er gaat pas iets naar DevOps als alles is ingevuld. Het krijgt het gebied van de epic. Valt het buiten je query, dan blijft het staan (cursief) tot je de pagina sluit.
- De kleur in de kolom State (readiness) zegt hoeveel regels de Description heeft: rood tot en met 3, oranje tot en met 10, geel tot en met 15, daarboven groen. De grenzen en kleuren pas je aan onder het tandwiel. Een lange alinea telt voor elke 120 tekens als een regel. Bij epics staat geen State.
- Een workitem zonder effort heeft een rood vakje met (!) in de kolom Effort. Dat geldt niet voor taken onder een pbi.
- Met "reviewed ok" markeer je een item als af: groen met een vinkje. Dat staat alleen in localStorage van je browser, niet in DevOps.
- Een oranje stip is een wijziging die nog niet is opgeslagen. Die blijft staan als je een ander item kiest of vernieuwt, maar niet als je de pagina sluit.
- Heeft iemand anders een veld dat jij aanpaste intussen ook gewijzigd, dan slaat Save niets op en vraagt de pagina wat je wilt.
- Een Description in Markdown blijft Markdown. Afbeeldingen toevoegen kan alleen in DevOps zelf.

**Stijl.** Onder het tandwiel kies je tussen de stijl ABN AMRO (donkergroen, lichter groen en geel), DevOps en Neutraal. DevOps volgt het standaardthema van Azure DevOps (de kleuren uit het npm-package `azure-devops-ui`): wit, grijs en blauw. De escalatiekleuren (rood, oranje, geel) zijn gelijk aan die van de stijl ABN AMRO, en het actieve item is een tint donkerder dan in DevOps, met een blauwe streep ervoor. Daarna kun je elke kleur nog zelf aanpassen, ook de signaalkleuren. In de stijl ABN AMRO gebruikt de pagina het lettertype ABN AMRO Sans als dat op je computer staat.

**Tab Roadmap.** De sprints van de gekozen kwartalen van 2027 staan naast elkaar, daaronder dezelfde lijst als in de tab Work: gegroepeerd per epic en feature, in dezelfde volgorde en met dezelfde in- en uitgeklapte rijen. Taken staan er niet in en tellen in de roadmap niet mee. Welke kwartalen je ziet, kies je onder het tandwiel (standaard Q1); een sprint die deels in een kwartaal valt, telt mee.

- Op de rij van een epic staat de effort per sprint, met een groen verloop: hoe voller, hoe meer effort. Gaat de effort op en neer, dan zie je meerdere pieken. Sprints van teams die niet meedoen in de epic tellen niet als dal.
- Om elke epic staat een kader met een okergele buitenrand en een donkerblauwe binnenrand. Het begint bij de eerste sprint waarin een workitem van de epic staat. Is alles gepland, dan sluit het na de laatste sprint, met een felle lichtgroene streep als einde. Is er nog iets niet gepland, dan loopt het door tot de rechterkant en blijft het daar open. Achter de titel staat "klaar" met de datum, of hoeveel workitems nog gepland moeten worden.
- De ruimte tussen de epics kies je onder het tandwiel, van 0 tot 40 px in stappen van 5.
- Niet gepland is een workitem zonder sprint, of in een sprint zonder teamcode of zonder datums. Begint of eindigt een epic buiten de getoonde sprints, dan is het kader aan die kant ook open.
- De kleur van een blok is de effort: lichtgroen tot en met 3, donkergroen tot en met 8, daarboven lichtrood. Een gestippeld blok heeft geen effort.
- Een rij is lichtrood als het workitem geen effort of geen sprint heeft. Een workitem in een sprint die niet in beeld is, toont de naam van die sprint in grijs.
- Bovenaan staat het totaal per sprint. De kleur vergelijkt een sprint met het gemiddelde van de getoonde sprints waarin effort gepland is: lichtgroen tot 50%, geel bij 100%, oranje bij 125% en fel rood vanaf 150%. Een sprint zonder effort is paars. De percentages en kleuren pas je aan onder het tandwiel.
- Eindigt de naam van een sprint op een teamcode, zoals `2027 - IP21 - Sprint 3 - IP21 S3 - BLK0005542`, dan kies je onder het tandwiel met vinkjes welke teams je ziet. Standaard zijn dat de teams met workitems in je query. Geef je een team een naam, dan zie je `5542 Naam` in plaats van de code, ook in de tab Work.
- De teamcode mag ook zonder streepje ervoor staan (`IP21 S1 BLK0005467`), of met nog iets erachter. Een sprint zonder teamcode, zoals `2027 - IP21 - Sprint 3`, krijgt geen kolom. Staan er in de gekozen kwartalen toch workitems in, dan hebben die een rood id.
- Klik op een blok om het item in de tab Work te openen.
- Sleep een blok naar een andere sprint om het te verplaatsen. Loslaten slaat de sprint meteen op in DevOps, zonder Save. Onderaan kun je de laatste verplaatsing ongedaan maken. Ook een item zonder sprint kun je zo inplannen.
- Weigert DevOps, of heeft iemand anders de sprint intussen gewijzigd, dan gaat het blok terug en staat onderaan waarom. Staat er in Work nog een niet opgeslagen sprint voor dat item, dan kun je het niet slepen; andere niet opgeslagen wijzigingen blijven gewoon staan.
- De indeling volgt de begin- en einddatum van de sprints in DevOps.

## Problemen

| Melding | Oplossing |
|---|---|
| `gla: command not found` (of `gca`, `fnet`, `fdeps`, `fast`, `fpdb`, `gpi`) | De aliassen zijn nog niet geladen. Open een nieuw Git Bash-venster of typ `source ~/.bashrc`. Heb je `installeer.sh` gedraaid voordat die alias bestond, werk dan bij zoals onder "Bijwerken" staat. |
| `No such file or directory` met een pad naar `git-analyse.sh`, `git-committers.sh`, `fnet.sh`, `fdeps.sh`, `fast.sh` of een script in `pdb/` | De alias wijst naar een plek waar het script niet meer staat. Draai `installeer.sh` opnieuw vanaf de juiste plek. |
| Een melding met `$'\r'` of `bad interpreter` | Het script heeft Windows-regeleinden gekregen. Haal de repo opnieuw op met `git clone`; `.gitattributes` houdt de scripts dan op LF. |
