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

# fp_regeleinde BESTAND: geeft \r (CRLF) of niets (LF) terug, en faalt bij gemengde
# regeleinden. Telt de bytes zelf met tr en wc, dus los van hoe awk, grep of sed op
# Windows met \r omgaan. De scripts halen \r bij het lezen weg en zetten bij het
# schrijven elk regeleinde zelf terug, zodat een bestand nooit van CRLF naar LF gaat.
fp_regeleinde() {
  local cr lf
  cr=$(tr -cd '\r' < "$1" | wc -c | tr -d ' ')
  lf=$(tr -cd '\n' < "$1" | wc -c | tr -d ' ')
  if (( cr == 0 )); then printf ''
  elif (( cr == lf || cr == lf + 1 )); then printf '\r'
  else return 1
  fi
}

# fp_na_project BESTAND REGEL CR > nieuw
# Zet REGEL als eerste regel binnen <Project ...>, met dezelfde inspringing als de rest van
# het bestand. Elke regel krijgt regeleinde CR + LF (CR = \r of leeg, van fp_regeleinde).
fp_na_project() {
  # Via de omgeving: awk -v zou de backslashes in de regel als escapes lezen.
  FP_NIEUW="$2" FP_CR="$3" "$AWK" -v BINMODE=3 '
    BEGIN { nieuw = ENVIRON["FP_NIEUW"]; CR = ENVIRON["FP_CR"] }
    FNR == NR {
      if (insp == "" && match($0, /^[ \t]+</)) insp = substr($0, 1, RLENGTH - 1)
      next
    }
    {
      regel = $0; sub(/\r$/, "", regel)
      if (!klaar) {
        if (!zoek && match(regel, /<Project([ \t>]|$)/)) { zoek = 1; start = RSTART }
        if (zoek) {
          vanaf = start ? start : 1; start = 0
          e = index(substr(regel, vanaf), ">")
          if (e) {
            pos = vanaf + e - 1; na = substr(regel, pos + 1)
            printf "%s%s\n", substr(regel, 1, pos), CR
            printf "%s%s%s\n", (insp == "" ? "  " : insp), nieuw, CR
            if (na ~ /[^ \t]/) printf "%s%s\n", na, CR
            klaar = 1; next
          }
        }
      }
      printf "%s%s\n", regel, CR
    }
    END { if (!klaar) exit 3 }' "$1" "$1"
}

# fp_schrijf BESTAND NIEUW PROEF [MAX]
# Schrijft NIEUW over BESTAND heen, of toont met PROEF=1 alleen het verschil.
# MAX: zoveel bestaande regels mag de ingreep hooguit veranderen. Zijn het er meer (dan
# klopt er iets niet, zoals de regeleinden), dan schrijft het niets en geeft het 1 terug.
fp_schrijf() {
  local bestand=$1 nieuw=$2 proef=$3 max=${4:-} weg grootte n
  if [[ -f $bestand ]]; then
    # Eindigde het origineel niet op een regeleinde, dan het resultaat ook niet.
    if [[ -s $bestand && $(tail -c 1 "$bestand" | od -An -tx1 | tr -d ' \n') != 0a ]]; then
      n=1
      [[ $(tail -c 2 "$nieuw" | od -An -tx1 | tr -d ' \n') == 0d0a ]] && n=2
      grootte=$(wc -c < "$nieuw" | tr -d ' ')
      head -c $(( grootte - n )) "$nieuw" > "$nieuw.eind" && cat "$nieuw.eind" > "$nieuw" && rm -f "$nieuw.eind"
    fi
    if cmp -s "$bestand" "$nieuw"; then
      echo "  geen wijziging nodig"
      return 0
    fi
    if [[ -n $max ]]; then
      weg=$(diff "$bestand" "$nieuw" | grep -c '^<' || true)
      if (( weg > max )); then
        echo "  NIET aangepast: dit zou $weg bestaande regels veranderen, terwijl hooguit $max nodig is." >&2
        echo "  Meestal zijn dat de regeleinden of de codering. Laat zien wat git ervan vindt met:" >&2
        echo "    git ls-files --eol -- $(fp_quote "$bestand")" >&2
        return 1
      fi
    fi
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
