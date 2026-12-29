# shellcheck shell=bash
# Gedeelde functies voor de fpdb-scripts. Niet zelf draaien; de scripts lezen dit in met
#   . "$(dirname "${BASH_SOURCE[0]}")/gedeeld.sh"

# In Git Bash eerst de GNU-tools uit /usr/bin, zodat find en sort niet find.exe en
# sort.exe van Windows worden (dat gebeurt als bash vanuit cmd.exe wordt gestart).
case ${OSTYPE:-} in msys*|cygwin*) PATH="/usr/bin:$PATH" ;; esac

AWK=$(command -v gawk || command -v awk)

fout() { echo "Fout: $*" >&2; exit 1; }

# Windows-pad (C:\Repos\X of .\src) naar Git Bash-pad (/c/Repos/X of ./src), en terug.
unixpad() { if command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s' "$1"; fi; }
winpad() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }

# Tussen enkele quotes, om een commando te tonen dat je kunt kopiëren.
fp_quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }

# fp_projecten DOEL LIJST
# DOEL is een map, een .sln/.slnx of één projectbestand. Zet FP_MAP (absoluut) en schrijft
# de .csproj-, .vbproj- en .fsproj-bestanden naar LIJST, één per regel, relatief aan FP_MAP
# en beginnend met ./
fp_projecten() {
  local doel lijst=$2
  doel=$(unixpad "$1")
  if [[ -d $doel ]]; then
    FP_MAP=$(cd "$doel" && pwd)
    (cd "$FP_MAP" && find . \( -iname bin -o -iname obj -o -iname packages -o -iname node_modules \
        -o -iname .vs -o -iname .git \) -prune -o -type f \
        \( -iname '*.csproj' -o -iname '*.vbproj' -o -iname '*.fsproj' \) -print) |
      LC_ALL=C sort -f > "$lijst"
  elif [[ -f $doel ]]; then
    FP_MAP=$(cd "$(dirname "$doel")" && pwd)
    case ${doel,,} in
      *.csproj|*.vbproj|*.fsproj) printf './%s\n' "$(basename "$doel")" > "$lijst" ;;
      *.sln)
        # Project("{soort}") = "Naam", "pad\naar\Naam.vbproj", "{GUID}"
        "$AWK" '{ gsub(/\0/, ""); sub(/\r$/, "") }
          /^Project\(/ { n = split($0, f, "\""); p = f[6]
            if (tolower(p) ~ /\.(cs|vb|fs)proj$/) { gsub(/\\/, "/", p); print "./" p } }' "$doel" |
          LC_ALL=C sort -f -u > "$lijst" ;;
      *.slnx)
        # <Project Path="pad/naar/Naam.csproj" />
        "$AWK" '{ gsub(/\0/, ""); s = $0
            while (match(s, /<Project[ \t][^>]*[Pp]ath="[^"]*"/)) {
              t = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
              sub(/.*[Pp]ath="/, "", t); sub(/"$/, "", t)
              if (tolower(t) ~ /\.(cs|vb|fs)proj$/) { gsub(/\\/, "/", t); print "./" t } } }' "$doel" |
          LC_ALL=C sort -f -u > "$lijst" ;;
      *) fout "'$1' is geen map, .sln, .slnx of projectbestand" ;;
    esac
  else
    fout "'$1' bestaat niet"
  fi
  [[ -s $lijst ]] || fout "geen .csproj, .vbproj of .fsproj gevonden in '$1'"
}

# Waar: het bestand is UTF-16 (oude Visual Studio). Dat passen we niet aan.
fp_is_utf16() {
  local kop
  kop=$(head -c 2 "$1" | od -An -tx1 | tr -d ' \n')
  [[ $kop == fffe || $kop == feff ]] && return 0
  (( $(head -c 400 "$1" | tr -d -c '\000' | wc -c) > 0 ))
}

# Waar: SDK-style project (<Project Sdk="...">, <Sdk Name="..."> of <Import ... Sdk="...">).
fp_is_sdk() {
  grep -qiE '<Project[^>]*[[:space:]]Sdk[[:space:]]*=|<Sdk[[:space:]]+Name[[:space:]]*=|<Import[^>]*[[:space:]]Sdk[[:space:]]*=' "$1"
}

# fp_na_project BESTAND REGEL > nieuw
# Zet REGEL als eerste regel binnen <Project ...>, met dezelfde inspringing en dezelfde
# regeleinden (CRLF of LF) als de rest van het bestand. Een BOM blijft staan.
fp_na_project() {
  # Via de omgeving: awk -v zou de backslashes in de regel als escapes lezen.
  FP_NIEUW="$2" "$AWK" '
    BEGIN { nieuw = ENVIRON["FP_NIEUW"] }
    FNR == NR {
      if (insp == "" && match($0, /^[ \t]+</)) insp = substr($0, 1, RLENGTH - 1)
      next
    }
    {
      regel = $0; cr = ""
      if (sub(/\r$/, "", regel)) cr = "\r"
      if (!klaar) {
        if (!zoek && match(regel, /<Project([ \t>]|$)/)) { zoek = 1; start = RSTART }
        if (zoek) {
          vanaf = start ? start : 1; start = 0
          e = index(substr(regel, vanaf), ">")
          if (e) {
            pos = vanaf + e - 1; na = substr(regel, pos + 1)
            printf "%s%s\n", substr(regel, 1, pos), cr
            printf "%s%s%s\n", (insp == "" ? "  " : insp), nieuw, cr
            if (na ~ /[^ \t]/) printf "%s%s\n", na, cr
            klaar = 1; next
          }
        }
      }
      print
    }
    END { if (!klaar) exit 3 }' "$1" "$1"
}

# fp_schrijf BESTAND NIEUW PROEF
# Schrijft NIEUW over BESTAND heen, of toont met PROEF=1 alleen het verschil.
fp_schrijf() {
  local bestand=$1 nieuw=$2 proef=$3
  if [[ -f $bestand ]] && cmp -s "$bestand" "$nieuw"; then
    echo "  geen wijziging nodig"
    return
  fi
  if (( proef )); then
    if [[ -f $bestand ]]; then
      { diff -u --label "$bestand" --label "$bestand (na)" "$bestand" "$nieuw" || true; } | sed 's/\r$//'
    else
      echo "  nieuw bestand $bestand:"
      sed -e 's/\r$//' -e 's/^/    /' "$nieuw"
    fi
  else
    cat "$nieuw" > "$bestand"
    echo "  aangepast: $bestand"
  fi
}

# Regeleinde voor een nieuw bestand: CRLF op Windows (zoals Visual Studio), anders LF.
fp_nieuw_eol() { case ${OSTYPE:-} in msys*|cygwin*) printf '\r' ;; *) printf '' ;; esac; }
