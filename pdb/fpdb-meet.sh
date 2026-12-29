#!/usr/bin/env bash
# fpdb-meet: vraagt MSBuild per project of het bij het bouwen een pdb oplevert
# (_DebugSymbolsProduced), met de echte evaluatie: Directory.Build.props/.targets,
# imports en voorwaarden. De controle achteraf voor fpdb en de fpdb-stappen.
# Zoekt MSBuild zelf (vswhere); bouwt niets, evalueert alleen.
# Uitleg: fpdb-meet.sh --help. Hoort bij fpdb (advies).

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map | bestand.sln | project]

Vraagt MSBuild voor elk .csproj, .vbproj en .fsproj onder de solution-map (standaard:
de huidige map) wat de evaluatie oplevert, zonder te bouwen:

  msbuild project -p:Configuration=Release -getProperty:DebugType ...

Toont de projecten die geen pdb krijgen (of alle met -a) en een telling. Pdb "ja"
betekent: _DebugSymbolsProduced is true, de pdb komt naast de dll in de bin.

  -c, --configuratie NAAM  configuratie (standaard: Release)
  -p, --platform NAAM      platform; standaard wat elk project zelf kiest.
                           'Any CPU' (zoals in de .sln) wordt AnyCPU
  -j, --tegelijk N         zoveel projecten tegelijk (standaard: aantal processoren, max 8)
  -a, --alles              toon alle projecten
  -h, --help               deze uitleg

MSBuild zoekt het in deze volgorde: de variabele MSBUILD (pad naar MSBuild.exe), msbuild
in het PATH, Visual Studio via vswhere, en als laatste dotnet msbuild. Nodig: MSBuild
17.8 of nieuwer (Visual Studio 2022 17.8+), vanwege -getProperty.
EOF
}

conf=Release plat='' alles=0 doel=. tegelijk=''
while (( $# )); do
  case $1 in
    -c|--configuratie|-p|--platform|-j|--tegelijk)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in -c|--configuratie) conf=$2 ;; -p|--platform) plat=$2 ;; *) tegelijk=$2 ;; esac
      shift 2 ;;
    -a|--alles) alles=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) doel=$1; shift ;;
  esac
done
[[ ${plat,,} == 'any cpu' ]] && plat=AnyCPU
if [[ -z $tegelijk ]]; then
  tegelijk=$(nproc 2>/dev/null || echo 4)
  (( tegelijk > 8 )) && tegelijk=8
fi
[[ $tegelijk =~ ^[1-9][0-9]*$ ]] || fout "--tegelijk verwacht een getal"

# MSBuild vinden. msb is een array, zodat ook "dotnet msbuild" kan.
msb=()
if [[ -n ${MSBUILD:-} ]]; then
  msb=("$(unixpad "$MSBUILD")")
elif command -v msbuild >/dev/null 2>&1; then
  msb=(msbuild)
elif command -v MSBuild.exe >/dev/null 2>&1; then
  msb=(MSBuild.exe)
else
  pf86=$(printenv 'ProgramFiles(x86)' 2>/dev/null || true)
  vswhere="$(unixpad "${pf86:-C:\\Program Files (x86)}")/Microsoft Visual Studio/Installer/vswhere.exe"
  if [[ -x $vswhere ]]; then
    gevonden=$("$vswhere" -latest -prerelease -products '*' -requires Microsoft.Component.MSBuild \
      -find 'MSBuild\**\Bin\MSBuild.exe' 2>/dev/null | tr -d '\r' | head -n 1 || true)
    [[ -n $gevonden ]] && msb=("$(unixpad "$gevonden")")
  fi
  if (( ! ${#msb[@]} )) && command -v dotnet >/dev/null 2>&1; then msb=(dotnet msbuild); fi
fi
(( ${#msb[@]} )) || fout "MSBuild niet gevonden. Zet het pad in MSBUILD, bijvoorbeeld:
  export MSBUILD='C:\\Program Files\\Microsoft Visual Studio\\18\\Professional\\MSBuild\\Current\\Bin\\MSBuild.exe'"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fp_projecten "$doel" "$tmp/projecten"
totaal=$(wc -l < "$tmp/projecten" | tr -d ' ')

echo "MSBuild: ${msb[*]}" >&2

# Eén evaluatie door MSBuild. Schrijft per property "naam<TAB>waarde" (naam in kleine
# letters); faalt met de foutregel van MSBuild. Extra argumenten gaan mee, zoals
# -p:TargetFramework=net48.
vraag() {
  local rel=$1 uit; shift
  local args=(-nologo "-p:Configuration=$conf")
  [[ -n $plat ]] && args+=("-p:Platform=$plat")
  args+=("$@" -getProperty:Platform -getProperty:DebugType -getProperty:DebugSymbols
         -getProperty:_DebugSymbolsProduced -getProperty:AllowedReferenceRelatedFileExtensions
         -getProperty:TargetFramework -getProperty:TargetFrameworks)
  if ! uit=$("${msb[@]}" "$(winpad "$FP_MAP/${rel#./}")" "${args[@]}" 2>&1); then
    { grep -m1 -iE 'error|fout' <<< "$uit" || echo "MSBuild faalde"; } | tr -d '\r\t'
    return 1
  fi
  "$AWK" '{ sub(/\r$/, "") }
    match($0, /^[ \t]*"[A-Za-z_]+"[ \t]*:[ \t]*"/) {
      k = $0; sub(/^[ \t]*"/, "", k); sub(/".*/, "", k)
      v = substr($0, RSTART + RLENGTH); sub(/"[ \t]*,?[ \t]*$/, "", v)
      print tolower(k) "\t" v
    }' <<< "$uit"
}

# Uit de properties van één evaluatie: platform, DebugType, DebugSymbols, pdb, opmerking.
# Pdb komt uit _DebugSymbolsProduced. Ontbreekt die (dan was Microsoft.Common.CurrentVersion
# .targets niet geladen), dan rekenen we hem uit zoals dat bestand het doet.
samenvat() {
  "$AWK" -F '\t' '{ W[$1] = $2 }
    END {
      p = tolower(W["_debugsymbolsproduced"]); dt = tolower(W["debugtype"]); ds = tolower(W["debugsymbols"])
      opm = ""
      if (p == "true") st = "ja"
      else if (p == "false") st = (dt == "embedded" ? "embedded" : "nee")
      else {
        opm = "berekend: _DebugSymbolsProduced ontbreekt"
        if (dt == "none") st = "nee"
        else if (dt == "embedded") st = "embedded"
        else if (dt == "full" || dt == "pdbonly" || dt == "portable") st = "ja"
        else st = (ds == "true" ? "ja" : "nee")
      }
      a = tolower(W["allowedreferencerelatedfileextensions"])
      if (a != "" && a !~ /\.pdb/) opm = (opm == "" ? "" : opm "; ") "geen .pdb in AllowedReferenceRelatedFileExtensions"
      printf "%s\t%s\t%s\t%s\t%s\n", W["platform"], W["debugtype"], W["debugsymbols"], st, opm
    }'
}
waarde() { "$AWK" -F '\t' -v k="$1" '$1 == k { print $2; exit }'; }

# Eén project meten; schrijft een regel: pad, platform, DebugType, DebugSymbols, pdb, opmerking.
# Een project met <TargetFrameworks> (meervoud) meten we per framework: de buitenste
# evaluatie laadt Microsoft.Common.CurrentVersion.targets niet, en kent
# _DebugSymbolsProduced dus niet. Zo bouwt MSBuild het ook: per framework.
meet() {
  local n=$1 rel=$2 uit w tf tfs t rij st opm per='' slecht='' eerste=''
  uit="$tmp/meting.$n"
  rel=${rel#./}
  if ! w=$(vraag "$rel"); then printf '%s\t\t\t\tfout\t%s\n' "$rel" "$w" > "$uit"; return; fi
  tf=$(waarde targetframework <<< "$w"); tfs=$(waarde targetframeworks <<< "$w")
  if [[ -n $tf || -z $tfs ]]; then
    printf '%s\t%s\n' "$rel" "$(samenvat <<< "$w")" > "$uit"
    return
  fi
  for t in ${tfs//;/ }; do
    if ! w=$(vraag "$rel" "-p:TargetFramework=$t"); then
      printf '%s\t\t\t\tfout\t%s: %s\n' "$rel" "$t" "$w" > "$uit"; return
    fi
    rij=$(samenvat <<< "$w")
    [[ -z $eerste ]] && eerste=$rij
    st=$(cut -f4 <<< "$rij")
    per+="${per:+, }$t $st"
    # Het slechtste resultaat telt: nee, dan embedded, dan ja.
    case $st in
      nee) slecht=$rij ;;
      embedded) [[ $(cut -f4 <<< "${slecht:-x}") == nee ]] || slecht=$rij ;;
    esac
  done
  rij=${slecht:-$eerste}
  opm=$(cut -f5 <<< "$rij")
  printf '%s\t%s\t%s\n' "$rel" "$(cut -f1-4 <<< "$rij")" "per framework: $per${opm:+; $opm}" > "$uit"
}

n=0
while IFS= read -r rel; do
  rel=${rel%$'\r'}
  [[ -n $rel ]] || continue
  n=$((n + 1))
  meet "$n" "$rel" &
  while (( $(jobs -rp | wc -l) >= tegelijk )); do wait -n 2>/dev/null || true; done
  [[ -t 2 ]] && printf '\rGemeten: %d van %d' "$n" "$totaal" >&2
done < "$tmp/projecten"
wait
[[ -t 2 ]] && printf '\r%*s\r' 40 '' >&2

for (( i = 1; i <= n; i++ )); do [[ -f $tmp/meting.$i ]] && cat "$tmp/meting.$i"; done > "$tmp/alles"

FP_ALLES="$alles" FP_CONF="$conf" FP_PLAT="$plat" FP_MAPWIN="$(winpad "$FP_MAP")" LC_ALL=C "$AWK" -F '\t' '
function streep(n,   s) { s = ""; while (length(s) < n) s = s "-"; return s }
function toon(w) { return w == "" ? "(leeg)" : w }
{ N++; P[N] = $1; PL[N] = $2; DT[N] = $3; DS[N] = $4; ST[N] = $5; OPM[N] = $6; aantal[$5]++ }
END {
  print "Pdb volgens MSBuild"
  print streep(19)
  print "Map:           " ENVIRON["FP_MAPWIN"]
  print "Configuratie:  " ENVIRON["FP_CONF"] (ENVIRON["FP_PLAT"] != "" ? ", platform " ENVIRON["FP_PLAT"] : "; platform: wat elk project zelf kiest")
  printf "Projecten:     %d: %d met pdb, %d zonder%s%s\n", N, aantal["ja"], aantal["nee"],
    aantal["embedded"] ? ", " aantal["embedded"] " embedded" : "", aantal["fout"] ? ", " aantal["fout"] " met een fout" : ""
  w1 = length("Project"); w2 = length("Platform"); w3 = length("DebugType"); w4 = length("DebugSymbols")
  for (i = 1; i <= N; i++) if (ENVIRON["FP_ALLES"] == 1 || ST[i] != "ja" || OPM[i] != "") {
    toonen[i] = 1; k++
    if (length(P[i]) > w1) w1 = length(P[i])
    if (length(toon(PL[i])) > w2) w2 = length(toon(PL[i]))
    if (length(toon(DT[i])) > w3) w3 = length(toon(DT[i]))
    if (length(toon(DS[i])) > w4) w4 = length(toon(DS[i]))
  }
  if (k) {
    f = "%-" w1 "s  %-" w2 "s  %-" w3 "s  %-" w4 "s  %-8s  %s\n"
    print ""
    printf f, "Project", "Platform", "DebugType", "DebugSymbols", "Pdb", "Opmerking"
    printf f, streep(w1), streep(w2), streep(w3), streep(w4), streep(8), streep(9)
    for (i = 1; i <= N; i++) if (toonen[i]) printf f, P[i], toon(PL[i]), toon(DT[i]), toon(DS[i]), ST[i], OPM[i]
  }
  print ""
  if (aantal["nee"] || aantal["fout"]) print "Waarom niet, en welk script het oplost: fpdb."
  else print "Elk project krijgt een pdb."
}' "$tmp/alles"
