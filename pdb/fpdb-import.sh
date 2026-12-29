#!/usr/bin/env bash
# fpdb-import: laat een oud projectbestand (geen SDK-style) Directory.Build.props laden,
# door bovenaan de import van Microsoft.Common.props toe te voegen. Die regel staat in elk
# project dat met Visual Studio 2012 of later is aangemaakt; oudere projecten missen hem.
# Uitleg: fpdb-import.sh --help. Hoort bij fpdb (advies).

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

IMPORT='<Import Project="$(MSBuildExtensionsPath)\$(MSBuildToolsVersion)\Microsoft.Common.props" Condition="Exists('"'"'$(MSBuildExtensionsPath)\$(MSBuildToolsVersion)\Microsoft.Common.props'"'"')" />'

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] project...

Voegt in elk opgegeven .vbproj, .csproj of .fsproj, als eerste regel binnen <Project>,
de import toe die Visual Studio sinds 2012 in elk nieuw project zet:

  $IMPORT

Microsoft.Common.props laadt Directory.Build.props. Zonder die import ziet het project
de aanvulling van fpdb-props niet. SDK-style projecten laden hem al en slaat het over,
net als projecten die de import al hebben.

  -n, --proef   toon alleen wat er zou veranderen
  -h, --help    deze uitleg

Regeleinden (CRLF of LF), inspringing en een BOM blijven zoals ze waren. UTF-16-bestanden
past het niet aan; sla die eerst op als UTF-8.
EOF
}

proef=0 projecten=()
while (( $# )); do
  case $1 in
    -n|--proef) proef=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) projecten+=("$1"); shift ;;
  esac
done
(( ${#projecten[@]} )) || { gebruik >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mislukt=0

for p in "${projecten[@]}"; do
  bestand=$(unixpad "$p")
  echo "$p"
  if [[ ! -f $bestand ]]; then echo "  bestaat niet" >&2; mislukt=1; continue; fi
  case ${bestand,,} in *.csproj|*.vbproj|*.fsproj) ;; *) echo "  geen .csproj, .vbproj of .fsproj" >&2; mislukt=1; continue ;; esac
  if fp_is_utf16 "$bestand"; then echo "  UTF-16: sla het eerst op als UTF-8" >&2; mislukt=1; continue; fi
  if fp_is_sdk "$bestand"; then echo "  SDK-style: laadt Directory.Build.props al"; continue; fi
  if grep -qiE '<Import[^>]*Microsoft\.Common\.props' "$bestand"; then echo "  importeert Microsoft.Common.props al"; continue; fi
  if ! cr=$(fp_regeleinde "$bestand"); then echo "  gemengde regeleinden (CRLF en LF door elkaar): pas het met de hand aan" >&2; mislukt=1; continue; fi
  if ! fp_na_project "$bestand" "$IMPORT" "$cr" > "$tmp/nieuw"; then echo "  geen <Project> gevonden" >&2; mislukt=1; continue; fi
  fp_schrijf "$bestand" "$tmp/nieuw" "$proef" 1 || mislukt=1
done

if (( ! proef )); then
  echo
  echo "Daarna: fpdb-props (als die er nog niet is) en fpdb ter controle."
fi
exit "$mislukt"
