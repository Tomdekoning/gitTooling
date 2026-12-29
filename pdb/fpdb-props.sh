#!/usr/bin/env bash
# fpdb-props: zet in Directory.Build.props in de solution-map een aanvulling die een lege
# DebugType en DebugSymbols invult, zodat elk oud project een pdb krijgt (nodig voor code
# coverage). Wat een project zelf zet, gaat voor; SDK-style projecten blijven ongemoeid.
# Bestaat het bestand al, dan komt de aanvulling erbij. Opnieuw draaien kan geen kwaad.
# Uitleg: fpdb-props.sh --help. Hoort bij fpdb (advies).

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map]

Maakt Directory.Build.props in de solution-map (standaard: de huidige map), of vult
een bestaande aan, met:

  <PropertyGroup Condition="'\$(UsingMicrosoftNETSdk)' != 'true'">
    <DebugSymbols Condition="'\$(DebugSymbols)' == ''">true</DebugSymbols>
    <DebugType Condition="'\$(DebugType)' == ''">portable</DebugType>
  </PropertyGroup>

MSBuild laadt dit bestand vóór de rest van elk project. Een project dat zelf DebugType
of DebugSymbols zet, houdt dus zijn eigen waarde; alleen waar niets staat, komt
portable. SDK-style projecten hebben dat al en blijven zoals ze zijn.

  --waarde TYPE   portable (standaard), pdbonly of full
  -n, --proef     toon alleen wat er zou veranderen
  -h, --help      deze uitleg

Let op: een project laadt Directory.Build.props alleen als het Microsoft.Common.props
importeert (fpdb-import), en alleen de dichtstbijzijnde (fpdb-keten). fpdb vertelt
welke projecten dat nodig hebben.
EOF
}

waarde=portable proef=0 map=.
while (( $# )); do
  case $1 in
    --waarde)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      waarde=$2; shift 2 ;;
    -n|--proef) proef=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) map=$1; shift ;;
  esac
done
case $waarde in pdbonly|portable|full) ;; *) fout "--waarde moet portable, pdbonly of full zijn" ;; esac
map=$(unixpad "$map")
[[ -d $map ]] || fout "map '$map' bestaat niet"
map=$(cd "$map" && pwd)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Een bestaand bestand, ook als het met andere hoofdletters geschreven is.
bestand=''
for f in "$map"/*; do
  [[ -f $f && ${f##*/} == [Dd][Ii][Rr][Ee][Cc][Tt][Oo][Rr][Yy].[Bb][Uu][Ii][Ll][Dd].[Pp][Rr][Oo][Pp][Ss] ]] && bestand=$f
done

blok() {
  local eol=$1 insp=$2
  printf '%s%s\n' \
    "$insp<!-- gitTooling fpdb-props: een lege DebugType/DebugSymbols krijgt een waarde, zodat elk project een pdb krijgt (nodig voor code coverage). Wat een project zelf zet, gaat voor. -->" "$eol" \
    "$insp<PropertyGroup Condition=\"'\$(UsingMicrosoftNETSdk)' != 'true'\">" "$eol" \
    "$insp$insp<DebugSymbols Condition=\"'\$(DebugSymbols)' == ''\">true</DebugSymbols>" "$eol" \
    "$insp$insp<DebugType Condition=\"'\$(DebugType)' == ''\">$waarde</DebugType>" "$eol" \
    "$insp</PropertyGroup>" "$eol"
}

if [[ -z $bestand ]]; then
  bestand="$map/Directory.Build.props"
  eol=$(fp_nieuw_eol)
  { printf '<Project>%s\n' "$eol"; blok "$eol" '  '; printf '</Project>%s\n' "$eol"; } > "$tmp/nieuw"
  echo "Directory.Build.props in $(winpad "$map")"
  fp_schrijf "$bestand" "$tmp/nieuw" "$proef"
else
  fp_is_utf16 "$bestand" && fout "$bestand is UTF-16; sla het op als UTF-8 en draai fpdb-props opnieuw"
  eol=$(fp_regeleinde "$bestand") || fout "$bestand heeft gemengde regeleinden (CRLF en LF door elkaar); maak ze eerst gelijk"
  insp=$("$AWK" 'match($0, /^[ \t]+</) { print substr($0, 1, RLENGTH - 1); exit }' "$bestand")
  [[ -n $insp ]] || insp='  '
  blok "$eol" "$insp" > "$tmp/blok"
  # Een eerdere aanvulling (van fpdb-props) eruit, de nieuwe vóór de laatste </Project>.
  # \r gaat er bij het lezen af; elk regeleinde wordt CR (\r of leeg) plus \n.
  FP_CR="$eol" "$AWK" -v BINMODE=3 -v blokbestand="$tmp/blok" '
    BEGIN { CR = ENVIRON["FP_CR"] }
    { regel = $0; sub(/\r$/, "", regel) }
    FNR == NR { if (regel ~ /<\/Project>/) laatste = FNR; next }
    oud && regel ~ /<\/PropertyGroup>/ { oud = 0; next }
    oud { next }
    regel ~ /gitTooling fpdb-props/ { oud = 1; next }
    FNR == laatste {
      p = 0; s = regel
      while ((i = index(s, "</Project>")) > 0) { p += i; s = substr(s, i + 1) }
      voor = substr(regel, 1, p - 1)
      if (voor ~ /[^ \t]/) printf "%s%s\n", voor, CR
      while ((getline b < blokbestand) > 0) { sub(/\r$/, "", b); printf "%s%s\n", b, CR }
      close(blokbestand)
      printf "%s%s\n", substr(regel, p), CR
      next
    }
    { printf "%s%s\n", regel, CR }
    END { if (!laatste) exit 3 }' "$bestand" "$bestand" > "$tmp/nieuw" ||
    fout "geen </Project> gevonden in $bestand"
  echo "Directory.Build.props in $(winpad "$map") (bestond al)"
  fp_schrijf "$bestand" "$tmp/nieuw" "$proef" 8 || exit 1
fi

if (( ! proef )); then
  echo
  echo "Controleer met fpdb welke projecten nu een pdb krijgen, en met fpdb-meet wat MSBuild ervan maakt."
fi
