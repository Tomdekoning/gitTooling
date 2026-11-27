# gitTooling

Scripts voor statistieken over git-repositories van .NET-solutions. Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.

## Installeren (eenmalig)

Haal de repo op in je home-map (in Git Bash is dat `C:\Users\<naam>`):

```bash
git clone https://github.com/Tomdekoning/gitTooling.git ~/gitTooling
```

Maak de aliassen aan, zodat je het script vanuit elke map kunt aanroepen. Je typt dan `git-analyse`, `git-analyze` of kort `gla`:

```bash
bash ~/gitTooling/installeer.sh
```

Open daarna een nieuw Git Bash-venster, of laad de alias in het huidige venster:

```bash
source ~/.bashrc
```

Het script blijft op één plek staan, in `~/gitTooling`. De aliassen verwijzen daarnaar. Verplaats je de map, draai `installeer.sh` dan opnieuw vanaf de nieuwe plek.

## Bijwerken

```bash
git -C ~/gitTooling pull
```

De aliassen gebruiken daarna meteen de nieuwe versie.

## git-analyse

Toont per project en per maand of per jaar hoeveel commits er waren en hoeveel regels code er zijn aangepast. Een project is hier elke submap van de solution-map. De meest actieve projecten staan bovenaan. Een periode zonder commits blijft leeg.

```
Project  | 2025-11 | 2025-12 | 2026-01 | ... |  Totaal
         | #c #loc | #c #loc | #c #loc | ... | #c #loc
-------------------------------------------------------
App.Core |  1   20 |         |  1    5 | ... |  3   27
App.Web  |  1    2 |         |         | ... |  2    6
```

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
git-analyse
```

Een Windows-pad als `C:\Repos\MijnSolution` schrijf je in Git Bash als `/c/Repos/MijnSolution`. Het script telt alleen de branch die uitgecheckt is.

Voorbeelden:

| Commando | Wat het doet |
|---|---|
| `git-analyse` | de laatste 13 maanden, projecten zijn de submappen van de huidige map |
| `git-analyse src` | de projecten staan in de submap `src` |
| `git-analyse --van 2025-01 --tot 2025-12` | een andere periode |
| `gla --per-jaar` | per jaar, over de laatste 10 jaar |
| `gla --per-jaar --van 2020 --tot 2024` | per jaar, over 2020 tot en met 2024 |
| `git-analyse --csv rapport.csv && start rapport.csv` | ook als CSV opslaan en in Excel openen |
| `git-analyse --help` | alle opties |

`git-analyse`, `git-analyze` en `gla` doen precies hetzelfde.

Opties:

| Optie | Betekenis |
|---|---|
| `solution-map` | map met de projecten als submappen (standaard: de huidige map) |
| `--van JJJJ-MM` | eerste maand (standaard: 12 maanden voor `--tot`) |
| `--tot JJJJ-MM` | laatste maand (standaard: deze maand) |
| `--per-jaar` | per jaar in plaats van per maand. `--van` en `--tot` zijn dan een jaar (`JJJJ`); standaard de laatste 10 jaar, inclusief het lopende jaar |
| `--csv BESTAND` | schrijf de tabel ook als CSV voor Excel (puntkomma's) |

De tabel wordt met 13 maanden zo'n 150 tot 200 tekens breed. Maak het venster breed of gebruik `--csv`.

Hoe er geteld wordt, en waarom, staat in [git-analyse-prompt.md](git-analyse-prompt.md).

### Problemen

| Melding | Oplossing |
|---|---|
| `git-analyse: command not found` (of `gla`) | De aliassen zijn nog niet geladen. Open een nieuw Git Bash-venster of typ `source ~/.bashrc`. Heb je `installeer.sh` gedraaid voordat `gla` en `git-analyze` bestonden, draai het dan opnieuw. |
| `No such file or directory` met een pad naar `git-analyse.sh` | De alias wijst naar een plek waar het script niet meer staat. Draai `installeer.sh` opnieuw vanaf de juiste plek. |
| Een melding met `$'\r'` of `bad interpreter` | Het script heeft Windows-regeleinden gekregen. Haal de repo opnieuw op met `git clone`; `.gitattributes` houdt de scripts dan op LF. |
