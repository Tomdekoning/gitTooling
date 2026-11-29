#!/usr/bin/env bash
# Committers per map per maand, kwartaal of jaar: aantal commits en aangepaste regels code.
# Broertje van git-analyse.sh (gla), met dezelfde opties en dezelfde telling.
# Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.
# Uitleg: git-committers.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# Bestandstypes die meetellen, gelijk aan git-analyse.sh. Hoofdletters maken niet uit.
EXTENSIES='cs|vb|cshtml|vbhtml|razor|aspx|ascx|master|js|ts|html|htm|sql'

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map]

Toont per map (elke submap van de solution-map) wie er committe, en per periode
het aantal commits en het aantal aangepaste regels code (toegevoegd + verwijderd).
De meest actieve mappen staan bovenaan, en daarbinnen de meest actieve committers.

  solution-map        map met de projecten als submappen (standaard: huidige map)
  -q, --per-kwartaal  per kwartaal; standaard de laatste 3 jaar (12 kwartalen)
  -y, --per-jaar      per jaar; standaard de laatste 10 jaar
  -d, --diepte N      hoe diep een map gaat: 1 = submap (standaard, zoals gla),
                      2 = submap/subsubmap, enzovoort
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

Een committer is de auteur van de commit, met de namen uit .mailmap als die er is.
Alleen commits op de huidige branch tellen, zonder merge-commits, en alleen
wijzigingen in deze bestandstypes: .${EXTENSIES//|/ .}
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

soort=maand toon=beide van='' tot='' csv='' map='.' diepte=1
while (( $# )); do
  case $1 in
    --van|--tot|--csv|-d|--diepte)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in
        --van) van=$2 ;; --tot) tot=$2 ;; --csv) csv=$2 ;; -d|--diepte) diepte=$2 ;;
      esac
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
[[ $diepte =~ ^[1-9][0-9]*$ ]] || fout "--diepte moet een getal vanaf 1 zijn, niet '$diepte'"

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

# git log levert per commit een regel "@@JJJJ-MM-DD<TAB>auteur" (auteursdatum en
# naam volgens .mailmap), gevolgd door regels "toegevoegd<TAB>verwijderd<TAB>pad".
# --relative maakt de paden relatief aan de solution-map.
git -C "$map" -c core.quotepath=off log --no-merges -M --relative --numstat \
    --date=short --format='@@%ad%x09%aN' --since="$sinds 00:00:00" -- . |
awk -v soort="$soort" -v toon="$toon" -v periodes="$periodes" -v ext="$EXTENSIES" \
    -v csv="$csv" -v diepte="$diepte" '
BEGIN {
  FS = "\t"; SUBSEP = "\034"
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

# De map van een bestand: de eerste "diepte" mappen van het pad. Ligt het
# bestand minder diep, dan de map waar het in staat; in de solution-map zelf "(root)".
function map_van(p,   delen, m, i, r) {
  m = split(p, delen, "/") - 1
  if (m <= 0) return "(root)"
  if (m > diepte) m = diepte
  r = delen[1]
  for (i = 2; i <= m; i++) r = r "/" delen[i]
  return r
}

# Telt de vorige commit mee bij elke map waarin hij broncode raakte, voor de
# map als geheel en voor de auteur in die map.
function commit_afsluiten(   d) {
  for (d in geraakt) {
    c[d, k]++; tc[d]++
    c[d, wie, k]++; tc[d, wie]++
    if (!((d, wie) in bekend)) { bekend[d, wie] = 1; aantal_wie[d]++; WIE[d, aantal_wie[d]] = wie }
  }
  split("", geraakt)
}

# Sorteervolgorde over de hele periode: meeste commits, dan meeste regels, dan
# naam. Met --loc eerst de meeste regels. a en b zijn sleutels in tc en tl.
function eerder(a, b, na, nb) {
  if (toon == "loc" && tl[a] != tl[b]) return tl[a] > tl[b]
  if (tc[a] != tc[b]) return tc[a] > tc[b]
  if (tl[a] != tl[b]) return tl[a] > tl[b]
  return na < nb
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

# Breedtes bijwerken voor de getallen van sleutel s (map, of map SUBSEP auteur).
function meet(s,   j) {
  for (j = 1; j <= n; j++) {
    if (length(c[s, j] "") > wc) wc = length(c[s, j] "")
    if (length(l[s, j] "") > wl) wl = length(l[s, j] "")
  }
}

function csv_tekst(t) { gsub(/"/, "\"\"", t); return "\"" t "\"" }

/^@@/ {
  commit_afsluiten()
  per = periode(substr($1, 3, 10))
  k = (per in kol) ? kol[per] : 0
  wie = $2
  if (wie == "") wie = "(onbekend)"
  next
}

# Numstat-regel van een commit binnen de periode; binaire bestanden ("-") overslaan.
k && NF == 3 && $1 != "-" {
  p = nieuw_pad($3)
  if (tolower(p) !~ patroon) next
  d = map_van(p)
  geraakt[d] = 1
  l[d, k] += $1 + $2; tl[d] += $1 + $2
  l[d, wie, k] += $1 + $2; tl[d, wie] += $1 + $2
}

END {
  commit_afsluiten()
  aantal = 0
  for (d in aantal_wie) P[++aantal] = d
  if (aantal == 0) {
    print "Geen wijzigingen in broncode gevonden in deze periode."
    exit
  }
  for (i = 2; i <= aantal; i++) {
    x = P[i]
    for (j = i - 1; j >= 1 && eerder(x, P[j], x, P[j]); j--) P[j + 1] = P[j]
    P[j + 1] = x
  }
  # Per map de auteurs sorteren, in A[map, i].
  for (i = 1; i <= aantal; i++) {
    d = P[i]; m = aantal_wie[d]
    for (a = 1; a <= m; a++) A[d, a] = WIE[d, a]
    for (a = 2; a <= m; a++) {
      x = A[d, a]
      for (b = a - 1; b >= 1 && eerder(d SUBSEP x, d SUBSEP A[d, b], x, A[d, b]); b--) A[d, b + 1] = A[d, b]
      A[d, b + 1] = x
    }
  }

  # Kolombreedtes: breed genoeg voor de namen, de getallen en de kolomkop.
  if (toon == "commits") legenda = "#c"
  else if (toon == "loc") legenda = "#loc"
  else legenda = "#c  #loc"
  titel = "Map / committer"
  wn = length(titel) + 2 + length(legenda); wc = 1; wl = 1
  for (i = 1; i <= aantal; i++) {
    d = P[i]
    if (length(d) > wn) wn = length(d)
    meet(d)
    for (a = 1; a <= aantal_wie[d]; a++) {
      if (length(A[d, a]) + 2 > wn) wn = length(A[d, a]) + 2
      meet(d SUBSEP A[d, a])
    }
  }
  wp = (toon == "commits") ? wc : (toon == "loc") ? wl : wc + 2 + wl
  for (j = 1; j <= n; j++) if (length(kop(T[j])) > wp) wp = length(kop(T[j]))
  fn = "%-" wn "s"; fc = "%" wc "s  %" wl "s"; fp = "%" wp "s"

  # Kop: alleen de periodes; de legenda staat eenmaal vooraan.
  regel = sprintf("%-" (wn - length(legenda)) "s", titel) legenda
  for (j = 1; j <= n; j++) regel = regel " | " sprintf(fp, kop(T[j]))
  streep = regel; gsub(/./, "-", streep)
  print regel; print streep
  for (i = 1; i <= aantal; i++) {
    d = P[i]
    if (i > 1) print ""
    regel = sprintf(fn, d)
    for (j = 1; j <= n; j++) regel = regel " | " cel(c[d, j], l[d, j])
    print regel
    for (a = 1; a <= aantal_wie[d]; a++) {
      s = d SUBSEP A[d, a]; regel = sprintf(fn, "  " A[d, a])
      for (j = 1; j <= n; j++) regel = regel " | " cel(c[s, j], l[s, j])
      print regel
    }
  }
  uitleg = ""
  if (toon != "loc") uitleg = "#c = aantal commits"
  if (toon != "commits") uitleg = uitleg (uitleg == "" ? "" : ", ") "#loc = aangepaste regels (toegevoegd + verwijderd)"
  print ""
  print uitleg
  print "De regel van een map is het totaal van die map; daaronder staan de committers."

  # CSV: een rij per map en committer, zonder totaalrijen, zodat je in Excel
  # kunt filteren en een draaitabel maken. Elke kolom een eigen kop.
  if (csv != "") {
    regel = "Map;Committer"
    for (j = 1; j <= n; j++) {
      if (toon != "loc") regel = regel ";" kop(T[j]) " #c"
      if (toon != "commits") regel = regel ";" kop(T[j]) " #loc"
    }
    print regel > csv
    for (i = 1; i <= aantal; i++) {
      d = P[i]
      for (a = 1; a <= aantal_wie[d]; a++) {
        s = d SUBSEP A[d, a]; regel = csv_tekst(d) ";" csv_tekst(A[d, a])
        for (j = 1; j <= n; j++) {
          if (toon != "loc") regel = regel ";" (c[s, j] + 0)
          if (toon != "commits") regel = regel ";" (l[s, j] + 0)
        }
        print regel > csv
      }
    }
    close(csv)
    print "CSV geschreven naar " csv
  }
}'
