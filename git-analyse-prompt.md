# Git-analyse: statistieken over een .NET-repository

## Doel

Een git-script dat statistieken genereert over de wijzigingen in een repository, gericht op de code die je in een .NET-solution tegenkomt.

## Bestandstypes

We beginnen alleen met de eigen broncode:

| Extensie | Wat |
|---|---|
| `.cs` | C# (ook code-behind zoals `.aspx.cs`) |
| `.vb` | VB.NET (ook code-behind) |
| `.cshtml`, `.vbhtml` | Razor views (MVC en Razor Pages) |
| `.razor` | Blazor-componenten |
| `.aspx`, `.ascx`, `.master` | WebForms: pagina's, user controls en master pages |
| `.js` | JavaScript |
| `.ts` | TypeScript |
| `.html`, `.htm` | HTML |
| `.sql` | Stored procedures, migratiescripts en SSDT-databaseprojecten |

Bewust niet: `.css`, `.scss`, `.sass` en `.less`.

## Rapport 1: activiteit per project per maand

Uitgewerkt in `git-analyse.sh`. Draait in Git Bash op Windows.

- Een solution staat in een map; elke submap daarvan is een project.
- Per project en per maand twee cellen: het aantal commits en het aantal aangepaste regels (toegevoegd + verwijderd).
- Periode: standaard de laatste 13 maanden, van dezelfde maand vorig jaar tot en met nu (`--van`, `--tot`).
- Projecten als rijen en maanden als kolommen. De meest actieve projecten staan bovenaan (meeste commits, bij gelijkstand de meeste regels).
- Uitvoer: een tabel in de terminal, en met `--csv` ook een CSV-bestand voor Excel. In de terminal blijft een maand zonder commits leeg; de CSV bevat dan nullen.
- Het script draait tegen master.
- Met `-y` of `--per-jaar` hetzelfde overzicht per jaar: standaard de laatste 10 jaar, inclusief het lopende jaar.
- Met `installeer.sh` komen er bash-aliassen `git-analyse`, `git-analyze` en `gla`, zodat het script vanuit elke map werkt terwijl het op één plek staat.

### Telling

- Elke rij is op zichzelf correct: zoveel commits en regels kreeg dat project in die maand. Een totaalrij voor de hele solution is bewust weggelaten.
- Een commit telt mee voor een project als hij daar minstens één bestand van de bovenstaande types wijzigt. Andere wijzigingen tellen niet, zoals CSS of een `.csproj`.
- Raakt een commit meerdere projecten, dan telt hij bij elk project als 1 commit. De regels worden verdeeld: elk project krijgt alleen de regels uit zijn eigen bestanden. Over een maandkolom kun je de regels dus wel optellen, de commits niet.
- `#loc` is het aantal toegevoegde plus verwijderde regels.
- De losse commits van branches die in master gemerged zijn, tellen mee, in de maand waarin ze gemaakt zijn. De merge-commit zelf telt niet, want anders telt het werk dubbel.
- Een verplaatst of hernoemd bestand telt alleen met de regels die echt veranderd zijn.

### Script

```bash
#!/usr/bin/env bash
# Activiteit per project per maand of jaar: aantal commits en aangepaste regels code.
# Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.
# Uitleg: git-analyse.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# Bestandstypes die meetellen (zie git-analyse-prompt.md). Hoofdletters maken niet uit.
EXTENSIES='cs|vb|cshtml|vbhtml|razor|aspx|ascx|master|js|ts|html|htm|sql'

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map]

Toont per project (elke submap van de solution-map) en per maand of per jaar
het aantal commits en het aantal aangepaste regels code (toegevoegd +
verwijderd). De meest actieve projecten staan bovenaan.

  solution-map     map met de projecten als submappen (standaard: huidige map)
  --van JJJJ-MM    eerste maand (standaard: 12 maanden voor --tot)
  --tot JJJJ-MM    laatste maand (standaard: deze maand)
  -y, --per-jaar   per jaar in plaats van per maand; --van en --tot zijn dan
                   een jaar (JJJJ), standaard de laatste 10 jaar
  --csv BESTAND    schrijf de tabel ook als CSV voor Excel (puntkomma's)
  -h, --help       deze uitleg

Alleen commits op de huidige branch tellen, zonder merge-commits, en alleen
wijzigingen in deze bestandstypes: .${EXTENSIES//|/ .}
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

# Maand "JJJJ-MM" <-> volgnummer, zodat we kunnen rekenen zonder date -d.
maandnr()   { echo $(( 10#${1%-*} * 12 + 10#${1#*-} - 1 )); }
maandnaam() { printf '%04d-%02d' $(( $1 / 12 )) $(( $1 % 12 + 1 )); }

van='' tot='' csv='' map='.' perjaar=0
while (( $# )); do
  case $1 in
    --van|--tot|--csv)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in --van) van=$2 ;; --tot) tot=$2 ;; --csv) csv=$2 ;; esac
      shift 2 ;;
    -y|--per-jaar) perjaar=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) map=$1; shift ;;
  esac
done

# Periodes zijn volgnummers: maanden (jaar * 12 + maand - 1) of gewone jaartallen.
if (( perjaar )); then
  patroon='^[0-9]{4}$'; vorm='JJJJ'
  [[ -n $tot ]] || tot=$(date +%Y)
else
  patroon='^[0-9]{4}-(0[1-9]|1[0-2])$'; vorm='JJJJ-MM'
  [[ -n $tot ]] || tot=$(date +%Y-%m)
fi
[[ $tot =~ $patroon ]] || fout "--tot moet de vorm $vorm hebben, niet '$tot'"
[[ -z $van || $van =~ $patroon ]] || fout "--van moet de vorm $vorm hebben, niet '$van'"

if (( perjaar )); then
  periodenaam() { printf '%04d' "$1"; }
  eind=$(( 10#$tot ))
  if [[ -n $van ]]; then begin=$(( 10#$van )); else begin=$(( eind - 9 )); fi
  sinds="$(( begin - 1 ))-12-01"
  sleutellengte=4
else
  periodenaam() { maandnaam "$1"; }
  eind=$(maandnr "$tot")
  if [[ -n $van ]]; then begin=$(maandnr "$van"); else begin=$(( eind - 12 )); fi
  sinds="$(maandnaam $(( begin - 1 )))-01"
  sleutellengte=7
fi
van=$(periodenaam "$begin")
(( begin <= eind )) || fout "--van ($van) ligt na --tot ($tot)"

periodes=''
for (( i = begin; i <= eind; i++ )); do periodes+="$(periodenaam "$i") "; done

[[ -d $map ]] || fout "map '$map' bestaat niet"
git -C "$map" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
  || fout "'$map' ligt niet in een git-repository"
branch=$(git -C "$map" rev-parse --abbrev-ref HEAD 2>/dev/null) \
  || fout "de repository in '$map' heeft nog geen commits"

echo "Solution: $(cd "$map" && pwd)"
echo "Branch:   $branch"
echo "Periode:  $van t/m $tot"
echo

# git log levert per commit een regel "@@JJJJ-MM-DD" (auteursdatum), gevolgd door
# regels "toegevoegd<TAB>verwijderd<TAB>pad". --relative maakt de paden relatief
# aan de solution-map. --since neemt een maand speling; awk filtert exact op de
# periode: de eerste 7 tekens van de datum (JJJJ-MM) of de eerste 4 (JJJJ).
git -C "$map" -c core.quotepath=off log --no-merges -M --relative --numstat \
    --date=short --format='@@%ad' --since="$sinds 00:00:00" -- . |
awk -v periodes="$periodes" -v sleutellengte="$sleutellengte" -v ext="$EXTENSIES" -v csv="$csv" '
BEGIN {
  FS = "\t"
  n = split(periodes, M, " ")
  for (i = 1; i <= n; i++) kol[M[i]] = i
  patroon = "\\.(" ext ")$"
}

# Pad na een rename: git toont "oud => nieuw" of "map/{oud => nieuw}/bestand".
function nieuw_pad(p,   i, j, mid) {
  if (index(p, " => ") == 0) return p
  i = index(p, "{"); j = index(p, "}")
  if (i > 0 && j > i) {
    mid = substr(p, i + 1, j - i - 1)
    p = substr(p, 1, i - 1) substr(mid, index(mid, " => ") + 4) substr(p, j + 1)
    gsub(/\/\/+/, "/", p)
    sub(/^\//, "", p)
    return p
  }
  return substr(p, index(p, " => ") + 4)
}

# Telt de vorige commit mee bij elk project waarin hij broncode raakte.
function commit_afsluiten(   d) {
  for (d in geraakt) { c[d, k]++; tc[d]++ }
  split("", geraakt)
}

# Sorteervolgorde: meeste commits, dan meeste regels, dan naam.
function eerder(a, b) {
  if (tc[a] != tc[b]) return tc[a] > tc[b]
  if (tl[a] != tl[b]) return tl[a] > tl[b]
  return a < b
}

function cel(cc, ll) {
  return (cc + 0 == 0) ? sprintf(fc, "", "") : sprintf(fc, cc, ll + 0)
}

/^@@/ {
  commit_afsluiten()
  m = substr($0, 3, sleutellengte)
  k = (m in kol) ? kol[m] : 0
  next
}

# Numstat-regel van een commit binnen de periode; binaire bestanden ("-") overslaan.
k && NF == 3 && $1 != "-" {
  p = nieuw_pad($3)
  if (tolower(p) !~ patroon) next
  s = index(p, "/")
  d = s ? substr(p, 1, s - 1) : "(root)"
  geraakt[d] = 1
  l[d, k] += $1 + $2
  tl[d] += $1 + $2
}

END {
  commit_afsluiten()
  aantal = 0
  for (d in tc) P[++aantal] = d
  if (aantal == 0) {
    print "Geen wijzigingen in broncode gevonden in deze periode."
    exit
  }
  for (i = 2; i <= aantal; i++) {
    x = P[i]
    for (j = i - 1; j >= 1 && eerder(x, P[j]); j--) P[j + 1] = P[j]
    P[j + 1] = x
  }

  # Kolombreedtes; de totalen zijn de grootste getallen.
  wn = length("Project"); wc = 2; wl = 4
  for (i = 1; i <= aantal; i++) {
    d = P[i]
    if (length(d) > wn) wn = length(d)
    if (length(tc[d] "") > wc) wc = length(tc[d] "")
    if (length(tl[d] "") > wl) wl = length(tl[d] "")
  }
  fn = "%-" wn "s"; fp = "%" (wc + 1 + wl) "s"; fc = "%" wc "s %" wl "s"

  kop1 = sprintf(fn, "Project"); kop2 = sprintf(fn, "")
  for (i = 1; i <= n + 1; i++) {
    kop1 = kop1 " | " sprintf(fp, (i <= n ? M[i] : "Totaal"))
    kop2 = kop2 " | " sprintf(fc, "#c", "#loc")
  }
  streep = kop1; gsub(/./, "-", streep)
  print kop1; print kop2; print streep
  for (i = 1; i <= aantal; i++) {
    d = P[i]; regel = sprintf(fn, d)
    for (j = 1; j <= n; j++) regel = regel " | " cel(c[d, j], l[d, j])
    print regel " | " cel(tc[d], tl[d])
  }
  print ""
  print "#c = aantal commits, #loc = aangepaste regels (toegevoegd + verwijderd)"

  if (csv != "") {
    r1 = "Project"; r2 = ""
    for (i = 1; i <= n; i++) { r1 = r1 ";" M[i] ";"; r2 = r2 ";#commits;#loc" }
    print r1 ";Totaal;" > csv
    print r2 ";#commits;#loc" > csv
    for (i = 1; i <= aantal; i++) {
      d = P[i]; regel = "\"" d "\""
      for (j = 1; j <= n; j++) regel = regel ";" (c[d, j] + 0) ";" (l[d, j] + 0)
      print regel ";" tc[d] ";" tl[d] > csv
    }
    close(csv)
    print "CSV geschreven naar " csv
  }
}'
```

## Open punten

- Gegenereerde bestanden binnen deze types (`*.Designer.cs`, `*.g.cs`, `*.min.js`, vendor-mappen zoals `wwwroot/lib/`) wel of niet uitsluiten.
