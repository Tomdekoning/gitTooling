#!/usr/bin/env bash
# fpdb-project: zet in een projectbestand de pdb aan voor één configuratie (standaard
# Release): DebugSymbols true en DebugType portable in de PropertyGroup van die
# configuratie. De eerste oplossing die fpdb adviseert: lokaal, zichtbaar in het project,
# zonder bijwerkingen. Staat de pdb ergens expliciet uit, dan was dat misschien bewust.
# Uitleg: fpdb-project.sh --help. Hoort bij fpdb (advies).

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] project...

Zet in elk opgegeven .vbproj, .csproj of .fsproj de PropertyGroup van de configuratie
(standaard Release) op:

  <DebugSymbols>true</DebugSymbols>
  <DebugType>portable</DebugType>

Staan die regels er al, dan krijgen ze deze waarde; ontbreken ze, dan komen ze erbij.
Heeft het project geen PropertyGroup voor de configuratie, dan komt er een bij, na de
laatste PropertyGroup en vóór de eerste ItemGroup of import van de build-targets.
Debug en andere configuraties blijven zoals ze zijn.

  -c, --configuratie NAAM  configuratie (standaard: Release)
  -p, --platform NAAM      platform; standaard het platform dat het project zelf kiest
                           (<Platform Condition="'\$(Platform)' == ''">), anders AnyCPU
  --waarde TYPE            portable (standaard), pdbonly of full
  -n, --proef              toon alleen wat er zou veranderen
  -h, --help               deze uitleg

Regeleinden en inspringing blijven zoals ze waren. UTF-16-bestanden past het niet aan.
EOF
}

conf=Release plat='' waarde='' proef=0 projecten=()
while (( $# )); do
  case $1 in
    -c|--configuratie|-p|--platform|--waarde)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in -c|--configuratie) conf=$2 ;; -p|--platform) plat=$2 ;; *) waarde=$2 ;; esac
      shift 2 ;;
    -n|--proef) proef=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) projecten+=("$1"); shift ;;
  esac
done
(( ${#projecten[@]} )) || { gebruik >&2; exit 2; }
[[ ${plat,,} == 'any cpu' ]] && plat=AnyCPU
case $waarde in ''|pdbonly|portable|full) ;; *) fout "--waarde moet portable, pdbonly of full zijn" ;; esac

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mislukt=0

IFS= read -r -d '' programma <<'AWK' || true
function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
function attr(tag, a,   lt, q, rest, e) {
  lt = tolower(tag)
  if (!match(lt, "[ \t]" a "[ \t]*=[ \t]*[\"']")) return ""
  q = substr(tag, RSTART + RLENGTH - 1, 1); rest = substr(tag, RSTART + RLENGTH)
  e = index(rest, q)
  return e ? substr(rest, 1, e - 1) : ""
}
# Geldt de voorwaarde van een PropertyGroup voor deze configuratie (en dit platform)?
function past(c,   n, d, l, r) {
  gsub(/&apos;/, "'", c); c = tolower(c); gsub(/[ \t]/, "", c)
  if (!match(c, /^'[^']*'=='[^']*'$/)) return 0
  n = index(c, "=="); l = substr(c, 2, n - 3); r = substr(c, n + 3, length(c) - n - 3)
  if (l == "$(configuration)|$(platform)") return r == tolower(CONF) "|" tolower(PLATFORM)
  if (l == "$(configuration)") return r == tolower(CONF)
  return 0
}
# \r is bij het lezen weggehaald; elk regeleinde wordt CR (\r of leeg) plus \n.
function regel(i) { return L[i] }
function eind(i) { return CR }
BEGIN {
  CONF = ENVIRON["FP_CONF"]; PLATFORM = ENVIRON["FP_PLAT"]; WAARDE = ENVIRON["FP_WAARDE"]
  SDK = ENVIRON["FP_SDK"] + 0; logf = ENVIRON["FP_LOG"]; CR = ENVIRON["FP_CR"]
}
{ r = $0; sub(/\r$/, "", r); L[++N] = r }
END {
  # Inspringing, standaardplatform, PropertyGroups en de plek voor een nieuwe groep.
  for (i = 1; i <= N; i++) {
    r = regel(i)
    if (insp == "" && match(r, /^[ \t]+</)) insp = substr(r, 1, RLENGTH - 1)
    if (PLATFORM == "" && tolower(r) ~ /<platform[ \t][^>]*condition[^>]*\$\(platform\)[^>]*''[^>]*>[^<]*<\/platform>/) {
      p = r; sub(/^.*<[Pp][Ll][Aa][Tt][Ff][Oo][Rr][Mm][^>]*>/, "", p); sub(/<.*$/, "", p); PLATFORM = trim(p)
    }
    lr = tolower(r)
    if (lr ~ /<propertygroup([ \t>]|$)/ && lr !~ /<propertygroup[^>]*\/>/) { g++; gs[g] = i; gc[g] = attr(r, "condition"); ing = g }
    if (lr ~ /<\/propertygroup>/ && ing) { ge[ing] = i; ing = 0; if (!stop) naLaatste = i }
    if (ing && lr ~ /<debugtype[ \t>]/) { gdt[ing] = i; if (lr ~ /<debugtype[ \t][^>]*condition/) gvw[ing] = 1 }
    if (ing && lr ~ /<debugsymbols[ \t>]/) { gds[ing] = i; if (lr ~ /<debugsymbols[ \t][^>]*condition/) gvw[ing] = 1 }
    if (ing && kind[ing] == "" && lr ~ /^[ \t]*<[a-z]/ && i > gs[ing]) { kind[ing] = r; sub(/<.*$/, "", kind[ing]) }
    if (!stop && (lr ~ /<itemgroup([ \t>]|$)/ || lr ~ /<import[^>]*\.targets/)) { stop = i }
  }
  if (insp == "") insp = "  "
  if (PLATFORM == "") PLATFORM = "AnyCPU"
  if (WAARDE == "") WAARDE = "portable"
  label = SDK ? CONF : CONF "|" PLATFORM

  laatst = 0
  for (k = 1; k <= g; k++) if (past(gc[k]) && ge[k]) { pas[k] = 1; laatst = k }
  for (k = 1; k <= g; k++) if (pas[k]) {
    if (gvw[k]) printf "  let op: regel %d of %d heeft een eigen voorwaarde; niet aangepast\n", gdt[k], gds[k] > logf
    if (gdt[k] && !gvw[k]) VERV[gdt[k]] = "DebugType"
    if (gds[k] && !gvw[k]) VERV[gds[k]] = "DebugSymbols"
  }
  if (laatst) {
    sp = kind[laatst] != "" ? kind[laatst] : insp insp
    if (!gdt[laatst]) VOOR[ge[laatst]] = VOOR[ge[laatst]] sp "<DebugType>" WAARDE "</DebugType>" eind(ge[laatst]) "\n"
    if (!gds[laatst]) VOOR[ge[laatst]] = sp "<DebugSymbols>true</DebugSymbols>" eind(ge[laatst]) "\n" VOOR[ge[laatst]]
    printf "  PropertyGroup %s: DebugSymbols true, DebugType %s\n", trim(gc[laatst]), WAARDE > logf
  } else {
    # Nieuwe groep: na de laatste PropertyGroup vóór de eerste ItemGroup of targets-import.
    plek = naLaatste ? naLaatste + 1 : (stop ? stop : N)
    e = eind(plek <= N ? plek : N)
    c = SDK ? "'$(Configuration)' == '" CONF "'" : "'$(Configuration)|$(Platform)' == '" CONF "|" PLATFORM "'"
    VOOR[plek] = insp "<PropertyGroup Condition=\"" c "\">" e "\n" \
      insp insp "<DebugSymbols>true</DebugSymbols>" e "\n" \
      insp insp "<DebugType>" WAARDE "</DebugType>" e "\n" \
      insp "</PropertyGroup>" e "\n"
    printf "  nieuwe PropertyGroup voor %s: DebugSymbols true, DebugType %s\n", label, WAARDE > logf
  }

  for (i = 1; i <= N + 1; i++) {
    if (i in VOOR) printf "%s", VOOR[i]
    if (i > N) break
    if (i in VERV) {
      r = L[i]
      if (VERV[i] == "DebugType") {
        oud = r; sub(/^[^>]*>/, "", oud); sub(/<.*$/, "", oud)
        sub(/>[^<]*</, ">" WAARDE "<", r)
        if (tolower(trim(oud)) != WAARDE) printf "  DebugType %s -> %s (regel %d)\n", (trim(oud) == "" ? "(leeg)" : trim(oud)), WAARDE, i > logf
      } else {
        oud = r; sub(/^[^>]*>/, "", oud); sub(/<.*$/, "", oud)
        sub(/>[^<]*</, ">true<", r)
        if (tolower(trim(oud)) != "true") printf "  DebugSymbols %s -> true (regel %d)\n", (trim(oud) == "" ? "(leeg)" : trim(oud)), i > logf
      }
      printf "%s%s\n", r, CR
    } else printf "%s%s\n", L[i], CR
  }
}
AWK

for p in "${projecten[@]}"; do
  bestand=$(unixpad "$p")
  echo "$p"
  if [[ ! -f $bestand ]]; then echo "  bestaat niet" >&2; mislukt=1; continue; fi
  case ${bestand,,} in *.csproj|*.vbproj|*.fsproj) ;; *) echo "  geen .csproj, .vbproj of .fsproj" >&2; mislukt=1; continue ;; esac
  if fp_is_utf16 "$bestand"; then echo "  UTF-16: sla het eerst op als UTF-8" >&2; mislukt=1; continue; fi
  if ! cr=$(fp_regeleinde "$bestand"); then echo "  gemengde regeleinden (CRLF en LF door elkaar): pas het met de hand aan" >&2; mislukt=1; continue; fi
  sdk=0; fp_is_sdk "$bestand" && sdk=1
  : > "$tmp/log"
  FP_CONF="$conf" FP_PLAT="$plat" FP_WAARDE="$waarde" FP_SDK="$sdk" FP_LOG="$tmp/log" FP_CR="$cr" \
    "$AWK" -v BINMODE=3 "$programma" "$bestand" > "$tmp/nieuw"
  if ! cmp -s "$bestand" "$tmp/nieuw"; then cat "$tmp/log"; fi
  fp_schrijf "$bestand" "$tmp/nieuw" "$proef" 8 || mislukt=1
done

if (( ! proef )); then
  echo
  echo "Controleer met fpdb, en met fpdb-meet wat MSBuild ervan maakt."
fi
exit "$mislukt"
