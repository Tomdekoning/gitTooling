#!/usr/bin/env bash
# fpdb: welke .NET-projecten krijgen geen pdb, waarom niet, en welk script lost het op.
# Zonder pdb slaat de coverage-collector (VSTest/Microsoft Code Coverage) een assembly
# stil over, en toont SonarQube 0% coverage voor het hele project.
# Leest de projectbestanden, Directory.Build.props/.targets en gewone imports, en rekent na
# wat MSBuild doet. Verandert niets; het advies verwijst eerst naar fpdb-project (per
# project) en fpdb-meet, en als alternatief naar fpdb-props, fpdb-import en fpdb-keten.
# Bedoeld voor Git Bash op Windows (bash en gawk, geen PowerShell, geen MSBuild).
# Uitleg: fpdb.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail
hier=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$hier/gedeeld.sh"

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map | bestand.sln | project]

Zoekt alle .csproj-, .vbproj- en .fsproj-bestanden onder de solution-map (standaard:
de huidige map) en rekent per project uit of het bij het bouwen een pdb krijgt. Voor
elk project zonder pdb staat erbij waarom niet en welk script het oplost. Eerst de
oplossing per project, dan de generieke:

  fpdb-project  zet de pdb aan in het project zelf (DebugType/DebugSymbols in de groep
                van de configuratie); lokaal en zonder bijwerkingen
  fpdb-meet     meet met MSBuild wat er echt uitkomt (de controle achteraf)

  Of generiek, voor alle projecten tegelijk:
  fpdb-props    Directory.Build.props in de solution-map: vult een lege DebugType en
                DebugSymbols aan (portable)
  fpdb-import   een oud project laadt Directory.Build.props niet: voegt de import van
                Microsoft.Common.props toe
  fpdb-keten    een Directory.Build.props in een submap houdt die in de solution-map
                tegen: laat hem die ook laden

  -c, --configuratie NAAM  configuratie zoals de build die gebruikt (standaard: Release)
  -p, --platform NAAM      platform; standaard het platform dat elk project zelf kiest.
                           'Any CPU' (zoals in de .sln) wordt AnyCPU
  -a, --alles              toon ook de projecten die wel een pdb krijgen
  -h, --help               deze uitleg

fpdb verandert niets. Het volgt imports met een vast of relatief pad; imports met
een variabele die het niet kent, staan bij het project vermeld. Twijfelt fpdb, dan
staat het project onder "Onzeker": meet die met fpdb-meet.
EOF
}

conf=Release plat='' alles=0 doel=.
while (( $# )); do
  case $1 in
    -c|--configuratie|-p|--platform)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in -c|--configuratie) conf=$2 ;; *) plat=$2 ;; esac
      shift 2 ;;
    -a|--alles) alles=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) doel=$1; shift ;;
  esac
done
[[ ${plat,,} == 'any cpu' ]] && plat=AnyCPU

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fp_projecten "$doel" "$tmp/projecten"

# Staat de aanvulling van fpdb-props al in Directory.Build.props in de solution-map?
heeftfix=0
for f in "$FP_MAP"/[Dd]irectory.[Bb]uild.props; do
  [[ -f $f ]] && grep -q 'gitTooling fpdb-props' "$f" && heeftfix=1
done

# Voor de commando's in het advies: dezelfde configuratie, platform en solution.
extra=''
[[ $conf != Release ]] && extra+=" -c $(fp_quote "$conf")"
[[ -n $plat ]] && extra+=" -p $(fp_quote "$plat")"
doelarg=''
case ${doel,,} in
  *.sln|*.slnx|*.csproj|*.vbproj|*.fsproj) doelarg=" $(fp_quote "$(basename "$doel")")" ;;
esac
cdregel=''
[[ $FP_MAP != "$(pwd)" ]] && cdregel="cd $(fp_quote "$FP_MAP")"

IFS= read -r -d '' programma <<'AWK' || true
function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
function streep(n,   s) { s = ""; while (length(s) < n) s = s "-"; return s }
function unxml(s) {
  gsub(/&apos;/, "'", s); gsub(/&quot;/, "\"", s); gsub(/&lt;/, "<", s); gsub(/&gt;/, ">", s)
  gsub(/&amp;/, "\\&", s); return s
}
function plus(l, x) { return l == "" ? x : l ", " x }
function q(s) { gsub(/'/, "'\\''", s); return "'" s "'" }

# Pad netjes maken: backslashes, "./", "map/../" en dubbele slashes weg (zoals in fnet.sh).
function norm(p,   n, i, s, st, d, res, abs) {
  gsub(/\\/, "/", p)
  abs = (substr(p, 1, 1) == "/")
  n = split(p, s, "/"); d = 0
  for (i = 1; i <= n; i++) {
    if (s[i] == "" || s[i] == ".") continue
    if (s[i] == ".." && d > 0 && st[d] != "..") { d--; continue }
    st[++d] = s[i]
  }
  res = ""
  for (i = 1; i <= d; i++) res = res (i > 1 ? "/" : "") st[i]
  if (abs) res = "/" res
  return res == "" ? "." : res
}
function mapvan(p) { return match(p, /\/[^\/]*$/) ? substr(p, 1, RSTART - 1) : "" }
function basis(p) { sub(/.*\//, "", p); return p }
function zonderext(b) { sub(/\.[^.]*$/, "", b); return b }
function padabs(p, d) {
  gsub(/\\/, "/", p)
  if (p ~ /^[A-Za-z]:\// || substr(p, 1, 1) == "/") return norm(p)
  return norm(d "/" p)
}
function bestaat(p,   x) { if ((getline x < p) >= 0) { close(p); return 1 } return 0 }
function onderroot(d) { return index(d, ROOT "/") == 1 }
function kort(f) { return index(f, ROOT "/") == 1 ? substr(f, length(ROOT) + 2) : f }

# Waarde van een XML-attribuut in de openingstag, met " of ' eromheen (zoals in fdeps.sh).
function attr(tag, a,   lt, qt, rest, e) {
  lt = tolower(tag)
  if (!match(lt, "[ \t\r\n]" a "[ \t\r\n]*=[ \t\r\n]*[\"']")) return ""
  qt = substr(tag, RSTART + RLENGTH - 1, 1)
  rest = substr(tag, RSTART + RLENGTH)
  e = index(rest, qt)
  return e ? unxml(trim(substr(rest, 1, e - 1))) : ""
}

# Een XML-bestand eenmalig in stukken lezen: per tag de naam, de openingstag, of hij
# zichzelf sluit, en de tekst erachter. RS = "<", commentaar overslaan, NUL-tekens weg
# (dan is ook UTF-16 leesbaar). Geeft 0 als het bestand niet te lezen is.
function lees(f,   r, n, incom, gt, open, ok) {
  if (f in GELEZEN) return GELEZEN[f]
  RS = "<"; n = 0; incom = 0; ok = 0
  while ((getline r < f) > 0) {
    ok = 1
    if (gsub(/\0/, "", r)) UTF16[f] = 1
    if (incom) { if (index(r, "-->")) incom = 0; continue }
    if (substr(r, 1, 3) == "!--") { if (!index(r, "-->")) incom = 1; continue }
    if (!match(r, /^\/?[A-Za-z_][A-Za-z0-9_.:-]*/)) continue
    n++
    T[f, n] = tolower(substr(r, 1, RLENGTH))
    gt = index(r, ">")
    open = gt ? substr(r, 1, gt - 1) : r
    O[f, n] = open
    Z[f, n] = (open ~ /\/[ \t\r\n]*$/)
    X[f, n] = gt ? trim(substr(r, gt + 1)) : ""
  }
  close(f); RS = "\n"
  NREC[f] = n; GELEZEN[f] = ok
  return ok
}

# $(Naam) invullen met wat we weten. Een onbekende variabele of property-functie zet
# ONBEKEND; MSBuild zou die misschien wel kennen (omgeving, een import die we niet volgen).
function expand(s,   uit, naam) {
  uit = ""
  while (match(s, /\$\([A-Za-z_][A-Za-z0-9_.-]*\)/)) {
    naam = tolower(substr(s, RSTART + 2, RLENGTH - 3))
    uit = uit substr(s, 1, RSTART - 1)
    if (naam in P) uit = uit P[naam]; else ONBEKEND = 1
    s = substr(s, RSTART + RLENGTH)
  }
  uit = uit s
  if (uit ~ /\$\(|@\(|%\(/) ONBEKEND = 1
  return uit
}

# Voorwaarden van MSBuild: ==, !=, and, or, !, haakjes en Exists(). Geeft 1 (waar),
# 0 (onwaar) of -1 (niet te bepalen). imp = 1 bij een import: Exists() met een
# onbekend pad telt dan als waar.
function splits(c, w, A,   i, n, ch, qt, d, start, lc, L) {
  n = 0; qt = 0; d = 0; start = 1; lc = tolower(c); L = length(w)
  for (i = 1; i <= length(c); i++) {
    ch = substr(c, i, 1)
    if (ch == "'") { qt = !qt; continue }
    if (qt) continue
    if (ch == "(") d++
    else if (ch == ")") d--
    else if (d == 0 && substr(lc, i, L + 2) == " " w " ") {
      A[++n] = substr(c, start, i - start); start = i + L + 2; i = start - 1
    }
  }
  A[++n] = substr(c, start)
  return n
}
function haakjes(c,   i, d, ch, qt) {
  if (c !~ /^\(.*\)$/) return 0
  d = 0; qt = 0
  for (i = 1; i <= length(c); i++) {
    ch = substr(c, i, 1)
    if (ch == "'") qt = !qt
    if (qt) continue
    if (ch == "(") d++
    else if (ch == ")") { d--; if (d == 0 && i < length(c)) return 0 }
  }
  return 1
}
function zoekop(c,   i, ch, qt, d, twee) {
  qt = 0; d = 0
  for (i = 1; i < length(c); i++) {
    ch = substr(c, i, 1)
    if (ch == "'") { qt = !qt; continue }
    if (qt) continue
    if (ch == "(") d++
    else if (ch == ")") d--
    else if (d == 0) { twee = substr(c, i, 2); if (twee == "==" || twee == "!=") { OP = twee; return i } }
  }
  return 0
}
function operand(s) {
  s = trim(s)
  if (s ~ /^'.*'$/) s = substr(s, 2, length(s) - 2)
  return expand(s)
}
function voorwaarde(c, imp,   n, A, i, v, onb, p, a, b, lc) {
  c = trim(c)
  if (c == "") return 1
  while (haakjes(c)) c = trim(substr(c, 2, length(c) - 2))
  n = splits(c, "or", A)
  if (n > 1) {
    onb = 0
    for (i = 1; i <= n; i++) { v = voorwaarde(A[i], imp); if (v == 1) return 1; if (v < 0) onb = 1 }
    return onb ? -1 : 0
  }
  n = splits(c, "and", A)
  if (n > 1) {
    onb = 0
    for (i = 1; i <= n; i++) { v = voorwaarde(A[i], imp); if (v == 0) return 0; if (v < 0) onb = 1 }
    return onb ? -1 : 1
  }
  if (substr(c, 1, 1) == "!") { v = voorwaarde(substr(c, 2), imp); return v < 0 ? -1 : !v }
  lc = tolower(c)
  if (lc ~ /^exists[ \t]*\(/) {
    a = c; sub(/^[^(]*\(/, "", a); sub(/\)[ \t]*$/, "", a)
    ONBEKEND = 0; a = operand(a)
    if (ONBEKEND) return imp ? 1 : -1
    return bestaat(padabs(a, HUIDIGEMAP))
  }
  p = zoekop(c)
  if (p) {
    ONBEKEND = 0
    a = operand(substr(c, 1, p - 1)); b = operand(substr(c, p + 2))
    if (ONBEKEND) return -1
    v = (tolower(trim(a)) == tolower(trim(b)))
    return OP == "==" ? v : !v
  }
  if (lc == "true" || lc == "'true'") return 1
  if (lc == "false" || lc == "'false'") return 0
  return -1
}
function en(a, b) { return (a == 0 || b == 0) ? 0 : ((a < 0 || b < 0) ? -1 : 1) }

function interessant(n) {
  return n ~ /^(debugtype|debugsymbols|allowedreferencerelatedfileextensions|platform|importdirectorybuildprops|importdirectorybuildtargets|usingmicrosoftnetsdk)$/
}
function zet(n, w, bron) {
  if (n in G) return
  P[n] = w; BRON[n] = bron; delete ONZ[n]
  if (INTARGETS && (n == "debugtype" || n == "debugsymbols")) LAAT = bron
}

# Een bestand verwerken zoals MSBuild het evalueert: properties op volgorde, imports op
# de plek waar ze staan. Properties in een <Target> tellen niet (die zijn pas bij het bouwen).
function verwerk(f, diepte,   n, k, tag, open, c, w, pg, pgv, pgc, igv, v, oudmap, chd,
                 chact, chgek, chonb, cheff, intarget, lp, pad, sdk, bron, el, cond) {
  if (diepte > 15 || (f in BEZIG)) return
  if (!lees(f)) return
  BEZIG[f] = 1
  oudmap = HUIDIGEMAP; HUIDIGEMAP = mapvan(f)
  P["msbuildthisfiledirectory"] = HUIDIGEMAP "/"
  n = NREC[f]; pg = 0; pgv = 1; pgc = ""; igv = 1; chd = 0; cheff[0] = 1; intarget = 0
  for (k = 1; k <= n; k++) {
    tag = T[f, k]; open = O[f, k]
    if (tag == "target") { if (!Z[f, k]) intarget = 1; continue }
    if (tag == "/target") { intarget = 0; continue }
    if (intarget) continue
    if (SIM == 2 && diepte == 0 && !PROJGEDAAN && !chd && !pg &&
        (tag == "itemgroup" || (tag == "import" && tolower(open) ~ /\.targets/))) simproj()

    # <Choose><When Condition="..."> ... <Otherwise> ... </Choose>
    if (tag == "choose" && !Z[f, k]) { chd++; chgek[chd] = 0; chonb[chd] = 0; cheff[chd] = 0; continue }
    if (tag == "/choose") { if (chd) chd--; continue }
    if (tag == "when" && chd) {
      v = voorwaarde(attr(open, "condition"), 0)
      if (chgek[chd]) chact[chd] = 0
      else if (v == 1) { chact[chd] = chonb[chd] ? -1 : 1; chgek[chd] = 1 }
      else if (v == 0) chact[chd] = 0
      else { chact[chd] = -1; chonb[chd] = 1 }
      cheff[chd] = en(cheff[chd - 1], chact[chd]); continue
    }
    if (tag == "otherwise" && chd) {
      chact[chd] = chgek[chd] ? 0 : (chonb[chd] ? -1 : 1)
      cheff[chd] = en(cheff[chd - 1], chact[chd]); continue
    }
    if ((tag == "/when" || tag == "/otherwise") && chd) { cheff[chd] = 0; continue }

    if (tag == "propertygroup") {
      if (!Z[f, k]) { pg = 1; pgc = attr(open, "condition"); pgv = voorwaarde(pgc, 0) }
      continue
    }
    if (tag == "/propertygroup") { pg = 0; continue }
    if (tag == "importgroup") { if (!Z[f, k]) igv = voorwaarde(attr(open, "condition"), 1); continue }
    if (tag == "/importgroup") { igv = 1; continue }

    if (tag == "import") {
      v = en(en(cheff[chd], igv), voorwaarde(attr(open, "condition"), 1))
      if (v == 0) continue
      pad = attr(open, "project"); sdk = attr(open, "sdk")
      lp = tolower(pad); gsub(/\\/, "/", lp)
      if (sdk != "") { if (lp ~ /sdk\.props$/) sdkprops(); else if (lp ~ /sdk\.targets$/) sdktargets(); continue }
      if (lp ~ /(^|\/)microsoft\.common\.props$/) { CPSEEN = 1; dbprops(); continue }
      if (lp ~ /(^|\/)microsoft\.(csharp|visualbasic|fsharp|common)(\.currentversion)?\.targets$/) { dbtargets(); continue }
      if (lp ~ /fileabove\(.*directory\.build\.props/) { KETEN[f] = 1; zoekboven(mapvan(HUIDIGEMAP), "props"); continue }
      if (lp ~ /fileabove\(.*directory\.build\.targets/) { zoekboven(mapvan(HUIDIGEMAP), "targets"); continue }
      # Imports van Visual Studio, MSBuild en NuGet zetten geen DebugType: niet volgen.
      if (lp ~ /^\$\((msbuildextensionspath(32|64)?|msbuildtoolspath|msbuildbinpath|vstoolspath|msbuildsdkspath|nugetpackageroot|msbuildframeworktoolspath|msbuildprojectextensionspath|msbuildprogramfiles32|programfiles)\)/ ||
          lp ~ /\.nuget\.g\.(props|targets)$/) continue
      ONBEKEND = 0; w = expand(pad)
      if (ONBEKEND || w ~ /[*?]/) {
        if (!(pad in NG)) { NG[pad] = 1; NIETGEVOLGD = plus(NIETGEVOLGD, pad) }
        continue
      }
      w = padabs(w, HUIDIGEMAP)
      if (bestaat(w)) verwerk(w, diepte + 1)
      continue
    }

    if (pg && substr(tag, 1, 1) != "/") {
      c = attr(open, "condition")
      el = voorwaarde(c, 0)
      v = en(en(cheff[chd], pgv), el)
      if (v == 0) continue
      cond = trim(c != "" ? c : pgc)
      bron = kort(f) (cond != "" ? " [" cond "]" : "")
      ONBEKEND = 0; w = expand(Z[f, k] ? "" : X[f, k])
      if (v == 1) {
        zet(tag, w, bron)
        if (ONBEKEND && interessant(tag) && !(tag in G)) ONZ[tag] = "waarde " X[f, k] " in " kort(f)
      } else if (interessant(tag) && !(tag in G)) ONZ[tag] = "voorwaarde " cond " in " kort(f)
    }
  }
  if (SIM == 2 && diepte == 0 && !PROJGEDAAN) simproj()
  HUIDIGEMAP = oudmap; P["msbuildthisfiledirectory"] = oudmap "/"
  delete BEZIG[f]
}

# Directory.Build.props/.targets: MSBuild neemt de eerste die het vindt, van de projectmap
# naar boven. In de generieke simulatie (SIM 1) staat de aanvulling van fpdb-props in de
# solution-map, en laadt elke Directory.Build.props in een submap ook die erboven (wat
# fpdb-keten doet).
function dbprops() {
  if (tolower(P["importdirectorybuildprops"]) == "false" || DBPGEDAAN) return
  DBPGEDAAN = 1
  zoekboven(PROJMAP, "props")
}
function dbtargets() {
  if (tolower(P["importdirectorybuildtargets"]) == "false" || DBTGEDAAN) return
  DBTGEDAAN = 1
  zoekboven(PROJMAP, "targets")
}
function zoekboven(d, soort,   f) {
  while (1) {
    if (soort == "props" && d == ROOT) REACH = 1
    f = d "/" (soort == "props" ? "Directory.Build.props" : "Directory.Build.targets")
    if (bestaat(f)) {
      if (soort == "props") { if (NEAR == "") NEAR = f; if (onderroot(d)) LASTBELOW = f }
      else INTARGETS++
      verwerk(f, 1)
      if (soort == "targets") { INTARGETS--; return }
      if (SIM == 1 && d == ROOT) simfix()
      if (SIM == 1 && !KETEN[f] && onderroot(d)) { d = mapvan(d); continue }
      return
    }
    if (soort == "props" && SIM == 1 && d == ROOT) { simfix(); return }
    if (d == "") return
    d = mapvan(d)
  }
}
function simfix() {
  if (tolower(P["usingmicrosoftnetsdk"]) == "true") return
  if (P["debugsymbols"] == "" && !("debugsymbols" in ONZ)) zet("debugsymbols", "true", "fpdb-props")
  if (P["debugtype"] == "" && !("debugtype" in ONZ)) zet("debugtype", WAARDE, "fpdb-props")
}
# Wat fpdb-project doet (SIM 2): DebugSymbols en DebugType in het project zelf, vóór de
# eerste ItemGroup of import van de build-targets.
function simproj() {
  PROJGEDAAN = 1
  zet("debugsymbols", "true", "fpdb-project"); zet("debugtype", WAARDE, "fpdb-project")
}
function sdkprops() { P["usingmicrosoftnetsdk"] = "true"; CPSEEN = 1; dbprops() }
function sdktargets() { if (P["debugtype"] == "") zet("debugtype", "portable", "SDK-standaard"); dbtargets() }

# Wat het compileren oplevert, zoals Microsoft.Common.CurrentVersion.targets dat bepaalt
# (_DebugSymbolsProduced): DebugType wint van DebugSymbols.
function beoordeel(   dt, ds) {
  dt = tolower(trim(P["debugtype"])); ds = tolower(trim(P["debugsymbols"]))
  REDEN = ""
  if ("debugtype" in ONZ) { REDEN = ONZ["debugtype"]; return "onzeker" }
  if (("debugsymbols" in ONZ) && dt == "") { REDEN = ONZ["debugsymbols"]; return "onzeker" }
  if (LAAT != "") { REDEN = "gezet in " LAAT "; of dat meetelt, laat fpdb-meet zien"; return "onzeker" }
  if (dt == "none") return "nee"
  if (dt == "embedded") return "embedded"
  if (dt == "full" || dt == "pdbonly" || dt == "portable") return "ja"
  if (dt == "") return ds == "true" ? "ja" : "nee"
  REDEN = "onbekende DebugType: " P["debugtype"]
  return "onzeker"
}

# SDK-style of oud, en importeert het project zelf Microsoft.Common.props?
function scan(i,   f, k, n, lp) {
  f = ABS[i]
  if (!lees(f)) { KAPOT[i] = 1; return }
  n = NREC[f]
  for (k = 1; k <= n; k++) {
    if (T[f, k] == "project" && attr(O[f, k], "sdk") != "") { SDK[i] = 1; SDKIMPL[i] = 1 }
    else if (T[f, k] == "sdk") { SDK[i] = 1; SDKIMPL[i] = 1 }
    else if (T[f, k] == "import") {
      if (attr(O[f, k], "sdk") != "") SDK[i] = 1
      lp = tolower(attr(O[f, k], "project")); gsub(/\\/, "/", lp)
      if (lp ~ /(^|\/)microsoft\.common\.props$/) HASCP[i] = 1
    }
  }
}

function evalueer(i, sim) {
  delete P; delete G; delete ONZ; delete BRON; delete KETEN; delete BEZIG; delete NG
  SIM = sim; REACH = 0; NEAR = ""; LASTBELOW = ""; CPSEEN = 0; LAAT = ""; NIETGEVOLGD = ""
  INTARGETS = 0; DBPGEDAAN = 0; DBTGEDAAN = 0; PROJGEDAAN = 0
  P["configuration"] = CONF; G["configuration"] = 1
  P["platform"] = PLAT; if (PLAT != "") G["platform"] = 1
  P["debugtype"] = ""; P["debugsymbols"] = ""; P["allowedreferencerelatedfileextensions"] = ""
  P["importdirectorybuildprops"] = ""; P["importdirectorybuildtargets"] = ""; P["usingmicrosoftnetsdk"] = ""
  PROJMAP = mapvan(ABS[i]); HUIDIGEMAP = PROJMAP
  P["msbuildprojectdirectory"] = PROJMAP
  P["msbuildprojectfullpath"] = ABS[i]
  P["msbuildprojectfile"] = basis(ABS[i])
  P["msbuildprojectname"] = zonderext(basis(ABS[i]))
  if (SDKIMPL[i]) sdkprops()
  else if (sim == 1 && !SDK[i] && !HASCP[i]) dbprops()
  verwerk(ABS[i], 0)
  if (SDKIMPL[i]) sdktargets()
  return beoordeel()
}

# Een commando met de geselecteerde projecten, om te kopiëren; bij meer dan één over
# meerdere regels met een \ erachter.
function cmdlijst(prefix, SEL, n,   i, k) {
  if (n == 1) { for (i = 1; i <= NP; i++) if (SEL[i]) print "     " prefix " " q(TOON[i]); return }
  print "     " prefix " \\"
  k = 0
  for (i = 1; i <= NP; i++) if (SEL[i]) { k++; print "       " q(TOON[i]) (k < n ? " \\" : "") }
}
function bronbestand(b) { sub(/ \[.*$/, "", b); return b }
function toonw(w) { return trim(w) == "" ? "(leeg)" : trim(w) }

BEGIN {
  ROOT = ENVIRON["FP_ROOT"]; CONF = ENVIRON["FP_CONF"]; PLAT = ENVIRON["FP_PLAT"]
  ALLES = ENVIRON["FP_ALLES"] + 0; WAARDE = "portable"; HEEFTFIX = ENVIRON["FP_HEEFTFIX"] + 0
  EXTRA = ENVIRON["FP_EXTRA"]; DOELARG = ENVIRON["FP_DOELARG"]; CDREGEL = ENVIRON["FP_CD"]
  lijst = ENVIRON["FP_LIJST"]

  RS = "\n"
  while ((getline r < lijst) > 0) { sub(/\r$/, "", r); if (r != "") { NP++; ABS[NP] = norm(ROOT "/" r) } }
  close(lijst)

  for (i = 1; i <= NP; i++) {
    scan(i)
    TOON[i] = kort(ABS[i])
    if (KAPOT[i]) { ST[i] = "onzeker"; WAAROM[i] = "kan het projectbestand niet lezen"; continue }
    ST[i] = evalueer(i, 0)
    DT[i] = P["debugtype"]; DS[i] = P["debugsymbols"]; PL[i] = P["platform"]; WAAROM[i] = REDEN
    BDT[i] = BRON["debugtype"]; BDS[i] = BRON["debugsymbols"]
    a = tolower(P["allowedreferencerelatedfileextensions"])
    if (trim(a) != "" && a !~ /\.pdb/) { ARR[i] = bronbestand(BRON["allowedreferencerelatedfileextensions"]); ARV[i] = trim(P["allowedreferencerelatedfileextensions"]) }
    reach = REACH; lb = LASTBELOW; ng = NIETGEVOLGD
    if (ST[i] != "nee") continue

    # Waarom niet.
    dtl = tolower(trim(DT[i])); dsl = tolower(trim(DS[i]))
    noimp = (!SDK[i] && !HASCP[i]); keten = (!noimp && !reach && lb != "")
    if (dtl == "none") { oorz = "DebugType=none in " BDT[i]; nbewust++ }
    else if (dtl == "" && dsl == "false") { oorz = "DebugSymbols=false in " BDS[i] ", geen DebugType"; nbewust++ }
    else if (BDT[i] != "") oorz = "DebugType staat leeg in " BDT[i]
    else oorz = "geen DebugType of DebugSymbols voor " CONF "|" (PL[i] == "" ? "(geen platform)" : PL[i])
    if (ng != "") oorz = oorz " (let op: import " ng " niet gevolgd)"
    OORZ[i] = oorz

    # Eerst: de pdb in het project zelf aanzetten (fpdb-project). Helpt dat niet, dan zet
    # een bestand dat later komt hem weer uit, en moet het daar met de hand.
    if (evalueer(i, 2) == "ja") {
      if (ABS[i] in UTF16) { OPL[i] = "UTF-8, dan fpdb-project"; EERSTUTF8[i] = 1; nutf8++ }
      else { OPL[i] = "fpdb-project"; PROJECT[i] = 1; nproject++ }
    }
    else {
      b = bronbestand(BRON["debugtype"] != "" ? BRON["debugtype"] : BRON["debugsymbols"])
      if (b == "" || b == "fpdb-project") b = TOON[i]
      OPL[i] = "met de hand in " b; HAND[i] = b; nhand++
    }

    # Of generiek: Directory.Build.props, met fpdb-import of fpdb-keten waar nodig.
    gen = ""
    if (evalueer(i, 1) == "ja") {
      if (noimp) { gen = "fpdb-import"; IMPORT[i] = 1; nimport++ }
      else if (keten) {
        gen = "fpdb-keten"
        if (!(lb in KETENSET)) { KETENSET[lb] = 1; KETEN_L[++nketen] = lb }
        KETENN[lb]++
      }
      if (!HEEFTFIX) gen = plus(gen, "fpdb-props")
      if (gen != "") ngen++
    }
    GEN[i] = gen == "" ? "-" : gen
  }

  for (i = 1; i <= NP; i++) aantal[ST[i]]++
  print "PDB-advies voor code coverage"
  print streep(29)
  print "Map:           " ENVIRON["FP_MAPWIN"]
  print "Configuratie:  " CONF (PLAT != "" ? ", platform " PLAT : "; platform: wat elk project zelf kiest")
  printf "Projecten:     %d: %d met pdb, %d zonder, %d onzeker%s\n", NP, aantal["ja"], aantal["nee"],
    aantal["onzeker"], aantal["embedded"] ? ", " aantal["embedded"] " embedded" : ""

  if (ALLES) {
    w1 = length("Project"); w2 = length("Platform"); w3 = length("DebugType"); w4 = length("DebugSymbols")
    for (i = 1; i <= NP; i++) {
      if (length(TOON[i]) > w1) w1 = length(TOON[i])
      if (length(toonw(PL[i])) > w2) w2 = length(toonw(PL[i]))
      if (length(toonw(DT[i])) > w3) w3 = length(toonw(DT[i]))
      if (length(toonw(DS[i])) > w4) w4 = length(toonw(DS[i]))
    }
    f = "%-" w1 "s  %-" w2 "s  %-" w3 "s  %-" w4 "s  %s\n"
    print ""; print "Alle projecten"
    printf f, "Project", "Platform", "DebugType", "DebugSymbols", "Pdb"
    printf f, streep(w1), streep(w2), streep(w3), streep(w4), streep(8)
    for (i = 1; i <= NP; i++) printf f, TOON[i], toonw(PL[i]), toonw(DT[i]), toonw(DS[i]), ST[i]
  }

  if (aantal["nee"]) {
    w1 = length("Project"); w2 = length("DebugType"); w3 = length("DebugSymbols"); w4 = length("Oorzaak")
    w5 = length("Oplossing")
    for (i = 1; i <= NP; i++) if (ST[i] == "nee") {
      if (length(TOON[i]) > w1) w1 = length(TOON[i])
      if (length(toonw(DT[i])) > w2) w2 = length(toonw(DT[i]))
      if (length(OORZ[i]) > w4) w4 = length(OORZ[i])
      if (length(OPL[i]) > w5) w5 = length(OPL[i])
    }
    f = "%-" w1 "s  %-" w2 "s  %-" w3 "s  %-" w4 "s  %-" w5 "s  %s\n"
    print ""; print "Zonder pdb (" aantal["nee"] ")"
    printf f, "Project", "DebugType", "DebugSymbols", "Oorzaak", "Oplossing", "Of generiek"
    printf f, streep(w1), streep(w2), streep(w3), streep(w4), streep(w5), streep(11)
    for (i = 1; i <= NP; i++) if (ST[i] == "nee") printf f, TOON[i], toonw(DT[i]), toonw(DS[i]), OORZ[i], OPL[i], GEN[i]
  }

  if (aantal["onzeker"]) {
    print ""; print "Onzeker (" aantal["onzeker"] "): fpdb kan het niet zeker zeggen; meet deze met fpdb-meet"
    for (i = 1; i <= NP; i++) if (ST[i] == "onzeker") print "  " TOON[i] ": " WAAROM[i]
  }
  if (aantal["embedded"]) {
    print ""; print "Embedded (" aantal["embedded"] "): de pdb zit in de dll zelf, er komt geen los .pdb-bestand"
    print "  Of je coverage-tool die leest, zie je in de .coveragexml (staat de module erin?)."
    for (i = 1; i <= NP; i++) if (ST[i] == "embedded") print "  " TOON[i]
  }
  narr = 0; for (i in ARR) narr++
  if (narr) {
    print ""; print "Let op (" narr "): AllowedReferenceRelatedFileExtensions zonder .pdb"
    print "  De pdb's van verwezen projecten komen dan niet in de bin van dit project. Voor een"
    print "  testproject betekent dat: geen coverage voor wat het test. Voeg .pdb toe of haal de"
    print "  regel weg; dat gaat met de hand."
    for (i = 1; i <= NP; i++) if (i in ARR) print "  " TOON[i] ": " ARV[i] (ARR[i] == TOON[i] ? "" : " (uit " ARR[i] ")")
  }

  print ""
  if (!aantal["nee"] && !aantal["onzeker"]) {
    print "Alle projecten krijgen een pdb voor " CONF "."
    print "Controleer met MSBuild wat er echt uitkomt:"
    if (CDREGEL != "") print "  " CDREGEL
    print "  fpdb-meet" DOELARG EXTRA
    exit
  }
  print "Advies, in deze volgorde"
  print streep(24)
  if (CDREGEL != "") { print "Vanuit de solution-map:"; print "  " CDREGEL; print "" }
  s = 0
  if (nproject) {
    printf "%d. fpdb-project: zet de pdb aan in het project zelf (%d %s)\n", ++s, nproject, nproject == 1 ? "project" : "projecten"
    print "   Alleen de " CONF "-groep van elk project verandert; verder niets."
    if (nbewust) print "   Is de oorzaak \"DebugType=none\" of \"DebugSymbols=false\", dan stond de pdb daar ooit bewust uit."
    cmdlijst("fpdb-project" EXTRA, PROJECT, nproject)
  }
  if (nutf8) {
    printf "%d. Eerst opslaan als UTF-8, dan fpdb-project (%d): fpdb-project past UTF-16 niet aan\n", ++s, nutf8
    print "   In Sublime: File > Save with Encoding > UTF-8. In Visual Studio: File > Save As >"
    print "   pijltje bij Save > Save with Encoding > UTF-8."
    cmdlijst("fpdb-project" EXTRA, EERSTUTF8, nutf8)
  }
  if (nhand) {
    printf "%d. Met de hand: een bestand dat na het project komt, zet de pdb weer uit (%d)\n", ++s, nhand
    for (i = 1; i <= NP; i++) if (i in HAND) print "     " TOON[i] ": pas " HAND[i] " aan"
  }
  printf "%d. fpdb-meet: controleer met MSBuild wat er echt uitkomt%s\n", ++s, aantal["onzeker"] ? ", ook voor de onzekere projecten" : ""
  print "     fpdb-meet" DOELARG EXTRA
  if (ngen) {
    print ""
    printf "Liever generiek, in één keer? Via Directory.Build.props in de solution-map; lost %d van de %d op:\n", ngen, aantal["nee"]
    if (nimport) cmdlijst("fpdb-import", IMPORT, nimport)
    for (k = 1; k <= nketen; k++) printf "     fpdb-keten %s   (%d %s)\n", q(kort(KETEN_L[k])), KETENN[KETEN_L[k]], KETENN[KETEN_L[k]] == 1 ? "project" : "projecten"
    if (!HEEFTFIX) print "     fpdb-props"
    print "   Dan krijgen ook nieuwe projecten vanzelf een pdb."
    if (nimport || nketen) {
      print "   Let op: wat je met fpdb-import of fpdb-keten laat meedoen, laadt de hele"
      print "   Directory.Build.props, niet alleen de regel voor de pdb."
    }
  }
  print ""
  print "Draai daarna fpdb" DOELARG EXTRA " opnieuw."
}
AWK

FP_LIJST="$tmp/projecten" FP_ROOT="$FP_MAP" FP_MAPWIN="$(winpad "$FP_MAP")" FP_CONF="$conf" \
FP_PLAT="$plat" FP_ALLES="$alles" FP_HEEFTFIX="$heeftfix" FP_EXTRA="$extra" FP_DOELARG="$doelarg" \
FP_CD="$cdregel" LC_ALL=C "$AWK" "$programma" </dev/null
