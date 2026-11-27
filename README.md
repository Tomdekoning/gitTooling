# gitTooling

Scripts voor .NET-solutions in git: statistieken over wijzigingen en een overzicht van alle projecten. Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.

## Shortcuts

Na de installatie werken deze commando's in elke map:

| Shortcut | Wat het doet | Script |
|---|---|---|
| `gla` | activiteit per project: commits en aangepaste regels per maand, kwartaal of jaar | `git-analyse.sh` |
| `git-analyse`, `git-analyze` | hetzelfde als `gla` | `git-analyse.sh` |
| `fnet` | alle .NET-projecten onder de huidige map, met hun map | `fnet.sh` |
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

Voorbeelden:

| Commando | Wat het doet | Kolommen |
|---|---|---|
| `gla` | per maand, de laatste 13 maanden | `25 nov`, `25 dec`, ... |
| `gla -q` | per kwartaal, de laatste 3 jaar | `24 q1`, `24 q2`, ... |
| `gla -y` | per jaar, de laatste 10 jaar | `17`, `18`, ... |
| `gla --commit` | alleen het aantal commits | |
| `gla -q --loc` | per kwartaal, alleen de aangepaste regels; de meeste regels bovenaan | |
| `gla src` | de projecten staan in de submap `src` | |
| `gla --van 2025-01 --tot 2025-12` | per maand over 2025 | |
| `gla -q --van 2023-Q1` | per kwartaal vanaf 2023 | |
| `gla -y --van 2020 --tot 2024` | per jaar over 2020 tot en met 2024 | |
| `gla --csv rapport.csv && start rapport.csv` | ook als CSV opslaan en in Excel openen | |
| `gla --help` | alle opties | |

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

## Problemen

| Melding | Oplossing |
|---|---|
| `gla: command not found` (of `fnet`, `gpi`) | De aliassen zijn nog niet geladen. Open een nieuw Git Bash-venster of typ `source ~/.bashrc`. Heb je `installeer.sh` gedraaid voordat die alias bestond, werk dan bij zoals onder "Bijwerken" staat. |
| `No such file or directory` met een pad naar `git-analyse.sh` of `fnet.sh` | De alias wijst naar een plek waar het script niet meer staat. Draai `installeer.sh` opnieuw vanaf de juiste plek. |
| Een melding met `$'\r'` of `bad interpreter` | Het script heeft Windows-regeleinden gekregen. Haal de repo opnieuw op met `git clone`; `.gitattributes` houdt de scripts dan op LF. |
