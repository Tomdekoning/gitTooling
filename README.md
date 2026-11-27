# gitTooling

Scripts voor statistieken over git-repositories van .NET-solutions.

## git-analyse.sh

Toont per project en per maand hoeveel commits er waren en hoeveel regels code er zijn aangepast. Een project is hier elke submap van de solution-map. De meest actieve projecten staan bovenaan.

```
Project  | 2025-11 | 2025-12 | 2026-01 | ... |  Totaal
         | #c #loc | #c #loc | #c #loc | ... | #c #loc
-------------------------------------------------------
App.Core |  1   20 |  -    - |  1    5 | ... |  3   27
App.Web  |  1    2 |  -    - |  -    - | ... |  2    6
```

Alleen broncode telt mee: `.cs`, `.vb`, `.cshtml`, `.vbhtml`, `.razor`, `.aspx`, `.ascx`, `.master`, `.js`, `.ts`, `.html`, `.htm` en `.sql`.

### Gebruik

Draai het in Git Bash, op Windows of elders, vanuit de map van de solution:

```bash
cd /c/repos/MijnSolution
/pad/naar/gitTooling/git-analyse.sh
```

Opties:

| Optie | Betekenis |
|---|---|
| `solution-map` | map met de projecten als submappen (standaard: de huidige map) |
| `--van JJJJ-MM` | eerste maand (standaard: 12 maanden voor `--tot`) |
| `--tot JJJJ-MM` | laatste maand (standaard: deze maand) |
| `--csv BESTAND` | schrijf de tabel ook als CSV voor Excel (puntkomma's) |

Hoe er geteld wordt, en waarom, staat in [git-analyse-prompt.md](git-analyse-prompt.md).
