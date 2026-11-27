#!/usr/bin/env bash
# fnet: vindt alle .NET-projecten onder een map.
#   - projectbestanden: .csproj, .vbproj, .fsproj, .sqlproj, .esproj, ... (alles *.*proj)
#   - Web Site-projecten: die hebben geen projectbestand en staan alleen in een .sln
# Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.
# Uitleg: fnet.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# Type-ID waarmee een .sln een Web Site-project aanduidt.
WEBSITE='E24C65DC-7377-472B-9ABA-BC803B73C61A'

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [map]

Toont alle .NET-projecten onder de map (standaard: de huidige map), met per
project de map waarin het staat, het projectbestand en de soort:
  - projectbestanden: .csproj, .vbproj, .fsproj, .sqlproj, .esproj, .shproj
    enzovoort (alles wat op *.*proj eindigt);
  - Web Site-projecten: die hebben geen projectbestand en staan alleen in een
    .sln; fnet leest daarom ook alle .sln-bestanden.

De mappen bin, obj, packages, node_modules, .vs en .git worden overgeslagen.
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

map=.
while (( $# )); do
  case $1 in
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) map=$1; shift ;;
  esac
done
[[ -d $map ]] || fout "map '$map' bestaat niet"

# Bestanden onder $map die aan de voorwaarden voldoen, zonder build- en tool-mappen.
zoek() {
  find "$map" \( -name bin -o -name obj -o -name packages -o -name node_modules \
    -o -name .vs -o -name .git \) -prune -o -type f "$@" -print
}

# Pad netjes maken: backslashes, "./", "map/../" en dubbele slashes weg.
NORM='
function norm(p,   n, i, s, st, d, uit, abs) {
  gsub(/\\/, "/", p)
  abs = (substr(p, 1, 1) == "/")
  n = split(p, s, "/"); d = 0
  for (i = 1; i <= n; i++) {
    if (s[i] == "" || s[i] == ".") continue
    if (s[i] == ".." && d > 0 && st[d] != "..") { d--; continue }
    st[++d] = s[i]
  }
  uit = ""
  for (i = 1; i <= d; i++) uit = uit (i > 1 ? "/" : "") st[i]
  if (abs) uit = "/" uit
  return uit == "" ? "." : uit
}'

{
  # Projectbestanden. Elke regel: map<TAB>bestand<TAB>soort.
  zoek -iname '*.*proj' | awk "$NORM"'
  {
    n = split($0, d, "/"); bestand = d[n]
    soort = tolower(bestand); sub(/.*\./, "", soort)
    print norm(substr($0, 1, length($0) - length(bestand))) "\t" bestand "\t" soort
  }'

  # Web Site-projecten uit de .sln-bestanden. In een .sln staat zo een regel als
  #   Project("{E24C65DC-...}") = "Naam", "pad\naar\site\", "{...}"
  # Het pad is relatief aan de .sln, of absoluut, of een URL (IIS).
  zoek -iname '*.sln' | while IFS= read -r sln; do
    awk -v id="$WEBSITE" -v sln="$sln" "$NORM"'
    index(toupper($0), "PROJECT(\"{" id "}\")") == 1 {
      split($0, f, "\"")
      naam = f[4]; pad = f[6]
      if (pad !~ /^[A-Za-z]:[\\\/]/ && pad !~ /^[A-Za-z]+:\/\//) {
        slnmap = sln; sub(/[^\/]*$/, "", slnmap)
        pad = norm(slnmap pad)
      }
      sub(/[\\\/]+$/, "", pad)
      print pad "\t" naam "\twebsite"
    }' "$sln"
  done
} | LC_ALL=C sort -f -u | awk -F '\t' -v map="$map" '
{ M[NR] = $1; B[NR] = $2; S[NR] = $3; aantal[$3]++ }
END {
  if (NR == 0) { print "Geen .NET-projecten gevonden onder " map "."; exit }
  wm = length("Map"); wb = length("Project")
  for (i = 1; i <= NR; i++) {
    if (length(M[i]) > wm) wm = length(M[i])
    if (length(B[i]) > wb) wb = length(B[i])
  }
  f = "%-" wm "s  %-" wb "s  %s\n"
  printf f, "Map", "Project", "Soort"
  printf f, streep(wm), streep(wb), streep(7)
  for (i = 1; i <= NR; i++) printf f, M[i], B[i], S[i]

  # Samenvatting, de meest voorkomende soort eerst.
  k = 0
  for (s in aantal) T[++k] = s
  for (i = 2; i <= k; i++) {
    x = T[i]
    for (j = i - 1; j >= 1 && (aantal[x] > aantal[T[j]] || (aantal[x] == aantal[T[j]] && x < T[j])); j--) T[j + 1] = T[j]
    T[j + 1] = x
  }
  regel = ""
  for (i = 1; i <= k; i++) regel = regel (i > 1 ? ", " : "") aantal[T[i]] " " T[i]
  print ""
  print NR " projecten: " regel
}
function streep(n,   s) { s = ""; while (length(s) < n) s = s "-"; return s }'
