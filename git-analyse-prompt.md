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

## Rapport 1: activiteit per project per periode

Uitgewerkt in `git-analyse.sh`. Draait in Git Bash op Windows.

- Een solution staat in een map; elke submap daarvan is een project.
- Per project en per periode twee getallen: het aantal commits en het aantal aangepaste regels (toegevoegd + verwijderd).
- Periodes, met `--van` en `--tot` aan te passen:
  - standaard per maand: de laatste 13 maanden, van dezelfde maand vorig jaar tot en met nu;
  - `-q` (`--per-kwartaal`): per kwartaal, de laatste 3 jaar (12 kwartalen, inclusief het lopende);
  - `-y` (`--per-jaar`): per jaar, de laatste 10 jaar, inclusief het lopende.
- Projecten als rijen en periodes als kolommen. De meest actieve projecten staan bovenaan: de meeste commits over de hele periode, bij gelijkstand de meeste regels.
- Kolomkoppen bevatten alleen de periode: maanden als `26 jan`, kwartalen als `26 q1`, jaren als `26`. De legenda `#c  #loc` staat eenmaal vooraan in de kop, voor de eerste kolom.
- Geen totaalkolom. De sortering gebruikt het totaal wel.
- `--commit` toont alleen het aantal commits, `--loc` alleen het aantal aangepaste regels (ook met één streepje). Met `--loc` sorteert de tabel eerst op regels. De legenda en de CSV tonen dan ook alleen dat getal.
- Uitvoer: een tabel in de terminal, en met `--csv` ook een CSV-bestand voor Excel. In de terminal blijft een periode zonder commits leeg; de CSV bevat dan nullen. In de CSV heeft elke kolom een eigen kop (`26 jan #c`, `26 jan #loc`), ook omdat Excel `26 jan` anders als datum leest.
- Het script draait tegen master.
- Met `installeer.sh` komen er bash-aliassen `git-analyse`, `git-analyze` en `gla`, zodat het script vanuit elke map werkt terwijl het op één plek staat. De alias `gpi` werkt gitTooling bij: `git pull`, alleen bij iets nieuws `installeer.sh` opnieuw draaien, en daarna altijd `~/.bashrc` herladen.

### Telling

- Elke rij is op zichzelf correct: zoveel commits en regels kreeg dat project in die periode. Een totaalrij voor de hele solution is bewust weggelaten.
- Een commit telt mee voor een project als hij daar minstens één bestand van de bovenstaande types wijzigt. Andere wijzigingen tellen niet, zoals CSS of een `.csproj`.
- Raakt een commit meerdere projecten, dan telt hij bij elk project als 1 commit. De regels worden verdeeld: elk project krijgt alleen de regels uit zijn eigen bestanden. Over een kolom kun je de regels dus wel optellen, de commits niet.
- `#loc` is het aantal toegevoegde plus verwijderde regels.
- De losse commits van branches die in master gemerged zijn, tellen mee, in de periode waarin ze gemaakt zijn. De merge-commit zelf telt niet, want anders telt het werk dubbel.
- Een verplaatst of hernoemd bestand telt alleen met de regels die echt veranderd zijn.

### Script

```bash
#!/usr/bin/env bash
# Activiteit per project per maand, kwartaal of jaar: aantal commits en aangepaste regels code.
# Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.
# Uitleg: git-analyse.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# Bestandstypes die meetellen (zie git-analyse-prompt.md). Hoofdletters maken niet uit.
EXTENSIES='cs|vb|cshtml|vbhtml|razor|aspx|ascx|master|js|ts|html|htm|sql'

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map]

Toont per project (elke submap van de solution-map) en per periode het aantal
commits en het aantal aangepaste regels code (toegevoegd + verwijderd).
De meest actieve projecten staan bovenaan.

  solution-map        map met de projecten als submappen (standaard: huidige map)
  -q, --per-kwartaal  per kwartaal; standaard de laatste 3 jaar (12 kwartalen)
  -y, --per-jaar      per jaar; standaard de laatste 10 jaar
  --commit            toon alleen het aantal commits
  --loc               toon alleen het aantal aangepaste regels; de meeste
                      regels staan dan bovenaan
  --van PERIODE       eerste periode
  --tot PERIODE       laatste periode (standaard: de huidige)
  --csv BESTAND       schrijf de tabel ook als CSV voor Excel (puntkomma's)
  -h, --help          deze uitleg

Zonder -q of -y is het per maand, standaard de laatste 13 maanden.
Een periode schrijf je als JJJJ-MM (maand), JJJJ-Qn (kwartaal) of JJJJ (jaar).
--commit en --loc mogen ook met één streepje: -commit, -loc.

Alleen commits op de huidige branch tellen, zonder merge-commits, en alleen
wijzigingen in deze bestandstypes: .${EXTENSIES//|/ .}
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

soort=maand toon=beide van='' tot='' csv='' map='.'
while (( $# )); do
  case $1 in
    --van|--tot|--csv)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in --van) van=$2 ;; --tot) tot=$2 ;; --csv) csv=$2 ;; esac
      shift 2 ;;
    -q|--per-kwartaal) soort=kwartaal; shift ;;
    -y|--per-jaar) soort=jaar; shift ;;
    -commit|--commit) toon=commits; shift ;;
    -loc|--loc) toon=loc; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) map=$1; shift ;;
  esac
done

# Elke periode krijgt een volgnummer, zodat we kunnen rekenen zonder date -d:
# maand = jaar*12 + maand-1, kwartaal = jaar*4 + kwartaal-1, jaar = jaar.
nu_jaar=$(date +%Y); nu_maand=$(date +%m)
case $soort in
  maand)    patroon='^[0-9]{4}-(0[1-9]|1[0-2])$'; vorm='JJJJ-MM'; standaard=13
            nu="$nu_jaar-$nu_maand" ;;
  kwartaal) patroon='^[0-9]{4}-[Qq][1-4]$';        vorm='JJJJ-Qn'; standaard=12
            nu="$nu_jaar-Q$(( (10#$nu_maand - 1) / 3 + 1 ))" ;;
  jaar)     patroon='^[0-9]{4}$';                  vorm='JJJJ';    standaard=10
            nu=$nu_jaar ;;
esac

nummer() {
  case $soort in
    maand)    echo $(( 10#${1%-*} * 12 + 10#${1#*-} - 1 )) ;;
    kwartaal) echo $(( 10#${1%-*} * 4 + ${1##*[Qq]} - 1 )) ;;
    jaar)     echo $(( 10#$1 )) ;;
  esac
}
naam() {
  case $soort in
    maand)    printf '%04d-%02d' $(( $1 / 12 )) $(( $1 % 12 + 1 )) ;;
    kwartaal) printf '%04d-Q%d' $(( $1 / 4 )) $(( $1 % 4 + 1 )) ;;
    jaar)     printf '%04d' "$1" ;;
  esac
}
# Volgnummer (jaar*12 + maand-1) van de eerste maand van een periode.
eerste_maand() {
  case $soort in
    maand)    echo "$1" ;;
    kwartaal) echo $(( $1 / 4 * 12 + $1 % 4 * 3 )) ;;
    jaar)     echo $(( $1 * 12 )) ;;
  esac
}

[[ -n $tot ]] || tot=$nu
[[ $tot =~ $patroon ]] || fout "--tot moet de vorm $vorm hebben, niet '$tot'"
[[ -z $van || $van =~ $patroon ]] || fout "--van moet de vorm $vorm hebben, niet '$van'"
eind=$(nummer "$tot")
if [[ -n $van ]]; then begin=$(nummer "$van"); else begin=$(( eind - standaard + 1 )); fi
van=$(naam "$begin"); tot=$(naam "$eind")
(( begin <= eind )) || fout "--van ($van) ligt na --tot ($tot)"

periodes=''
for (( i = begin; i <= eind; i++ )); do periodes+="$(naam "$i") "; done

# --since met een maand speling; awk filtert daarna exact op periode.
s=$(( $(eerste_maand "$begin") - 1 ))
sinds=$(printf '%04d-%02d-01' $(( s / 12 )) $(( s % 12 + 1 )))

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
# aan de solution-map.
git -C "$map" -c core.quotepath=off log --no-merges -M --relative --numstat \
    --date=short --format='@@%ad' --since="$sinds 00:00:00" -- . |
awk -v soort="$soort" -v toon="$toon" -v periodes="$periodes" -v ext="$EXTENSIES" -v csv="$csv" '
BEGIN {
  FS = "\t"
  n = split(periodes, T, " ")
  for (i = 1; i <= n; i++) kol[T[i]] = i
  patroon = "\\.(" ext ")$"
  split("jan feb mrt apr mei jun jul aug sep okt nov dec", MND, " ")
}

# Periode van een datum JJJJ-MM-DD, in dezelfde vorm als in periodes.
function periode(d) {
  if (soort == "jaar") return substr(d, 1, 4)
  if (soort == "kwartaal") return substr(d, 1, 4) "-Q" (int((substr(d, 6, 2) - 1) / 3) + 1)
  return substr(d, 1, 7)
}

# Kolomkop van een periode: "26 jan", "26 q1" of "26".
function kop(p) {
  if (soort == "jaar") return substr(p, 3, 2)
  if (soort == "kwartaal") return substr(p, 3, 2) " q" substr(p, 7, 1)
  return substr(p, 3, 2) " " MND[substr(p, 6, 2) + 0]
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

# Sorteervolgorde over de hele periode: meeste commits, dan meeste regels, dan
# naam. Met --loc eerst de meeste regels.
function eerder(a, b) {
  if (toon == "loc" && tl[a] != tl[b]) return tl[a] > tl[b]
  if (tc[a] != tc[b]) return tc[a] > tc[b]
  if (tl[a] != tl[b]) return tl[a] > tl[b]
  return a < b
}

# Een cel, rechts uitgelijnd: "#c  #loc", of alleen #c of #loc. Leeg als er
# geen commits waren.
function cel(cc, ll,   w) {
  if (cc + 0 == 0) w = ""
  else if (toon == "commits") w = cc
  else if (toon == "loc") w = ll + 0
  else w = sprintf(fc, cc, ll + 0)
  return sprintf(fp, w)
}

/^@@/ {
  commit_afsluiten()
  per = periode(substr($0, 3, 10))
  k = (per in kol) ? kol[per] : 0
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

  # Kolombreedtes: breed genoeg voor de getallen en voor de kolomkop.
  if (toon == "commits") legenda = "#c"
  else if (toon == "loc") legenda = "#loc"
  else legenda = "#c  #loc"
  wn = length("Project") + 2 + length(legenda); wc = 1; wl = 1
  for (i = 1; i <= aantal; i++) {
    d = P[i]
    if (length(d) > wn) wn = length(d)
    for (j = 1; j <= n; j++) {
      if (length(c[d, j] "") > wc) wc = length(c[d, j] "")
      if (length(l[d, j] "") > wl) wl = length(l[d, j] "")
    }
  }
  wp = (toon == "commits") ? wc : (toon == "loc") ? wl : wc + 2 + wl
  for (j = 1; j <= n; j++) if (length(kop(T[j])) > wp) wp = length(kop(T[j]))
  fn = "%-" wn "s"; fc = "%" wc "s  %" wl "s"; fp = "%" wp "s"

  # Kop: alleen de periodes; de legenda staat eenmaal vooraan.
  regel = sprintf("%-" (wn - length(legenda)) "s", "Project") legenda
  for (j = 1; j <= n; j++) regel = regel " | " sprintf(fp, kop(T[j]))
  streep = regel; gsub(/./, "-", streep)
  print regel; print streep
  for (i = 1; i <= aantal; i++) {
    d = P[i]; regel = sprintf(fn, d)
    for (j = 1; j <= n; j++) regel = regel " | " cel(c[d, j], l[d, j])
    print regel
  }
  uitleg = ""
  if (toon != "loc") uitleg = "#c = aantal commits"
  if (toon != "commits") uitleg = uitleg (uitleg == "" ? "" : ", ") "#loc = aangepaste regels (toegevoegd + verwijderd)"
  print ""
  print uitleg

  # CSV: elke kolom een eigen kop, zoals "26 jan #c" en "26 jan #loc".
  if (csv != "") {
    regel = "Project"
    for (j = 1; j <= n; j++) {
      if (toon != "loc") regel = regel ";" kop(T[j]) " #c"
      if (toon != "commits") regel = regel ";" kop(T[j]) " #loc"
    }
    print regel > csv
    for (i = 1; i <= aantal; i++) {
      d = P[i]; regel = "\"" d "\""
      for (j = 1; j <= n; j++) {
        if (toon != "loc") regel = regel ";" (c[d, j] + 0)
        if (toon != "commits") regel = regel ";" (l[d, j] + 0)
      }
      print regel > csv
    }
    close(csv)
    print "CSV geschreven naar " csv
  }
}'
```

## Open punten

- Gegenereerde bestanden binnen deze types (`*.Designer.cs`, `*.g.cs`, `*.min.js`, vendor-mappen zoals `wwwroot/lib/`) wel of niet uitsluiten.
