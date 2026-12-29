#!/usr/bin/env bash
# fpdb-keten: laat een Directory.Build.props in een submap ook de Directory.Build.props
# erboven laden. MSBuild neemt alleen de dichtstbijzijnde; zonder deze regel zien de
# projecten onder die submap de aanvulling van fpdb-props in de solution-map niet.
# Uitleg: fpdb-keten.sh --help. Hoort bij fpdb (advies).

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

BOVEN="\$([MSBuild]::GetPathOfFileAbove('Directory.Build.props', '\$(MSBuildThisFileDirectory)../'))"
IMPORT="<Import Project=\"$BOVEN\" Condition=\"'$BOVEN' != ''\" />"

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] Directory.Build.props...

Voegt in elke opgegeven Directory.Build.props (of de map waarin die staat), als eerste
regel binnen <Project>, een import toe van de eerstvolgende Directory.Build.props erboven:

  $IMPORT

Die regel staat bovenaan, dus wat dit bestand zelf zet, gaat voor op wat erboven staat.
Bestanden die al zo'n import hebben, slaat het over. De voorwaarde zorgt dat het ook
goed gaat als er boven geen Directory.Build.props meer is.

  -n, --proef   toon alleen wat er zou veranderen
  -h, --help    deze uitleg
EOF
}

proef=0 bestanden=()
while (( $# )); do
  case $1 in
    -n|--proef) proef=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) bestanden+=("$1"); shift ;;
  esac
done
(( ${#bestanden[@]} )) || { gebruik >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mislukt=0

for b in "${bestanden[@]}"; do
  bestand=$(unixpad "$b")
  [[ -d $bestand ]] && bestand="${bestand%/}/Directory.Build.props"
  echo "$b"
  if [[ ! -f $bestand ]]; then echo "  bestaat niet: $bestand" >&2; mislukt=1; continue; fi
  if fp_is_utf16 "$bestand"; then echo "  UTF-16: sla het eerst op als UTF-8" >&2; mislukt=1; continue; fi
  if grep -qiE 'FileAbove\(.*Directory\.Build\.props' "$bestand"; then echo "  laadt de Directory.Build.props erboven al"; continue; fi
  if ! cr=$(fp_regeleinde "$bestand"); then echo "  gemengde regeleinden (CRLF en LF door elkaar): pas het met de hand aan" >&2; mislukt=1; continue; fi
  if ! fp_na_project "$bestand" "$IMPORT" "$cr" > "$tmp/nieuw"; then echo "  geen <Project> gevonden" >&2; mislukt=1; continue; fi
  fp_schrijf "$bestand" "$tmp/nieuw" "$proef" 1 || mislukt=1
done

if (( ! proef )); then
  echo
  echo "Daarna: fpdb-props (als die er nog niet is) en fpdb ter controle."
fi
exit "$mislukt"
