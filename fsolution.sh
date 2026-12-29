#!/usr/bin/env bash
# fsolution: maakt uit een grote .sln een kleine fast.sln, met alleen het project waar je
# aan werkt, de tests daarvan, en alles waar die (getrapt) van afhangen.
# Databaseprojecten gaan er nooit in mee.
# Bedoeld voor Git Bash op Windows; werkt ook in bash op macOS en Linux.
# Uitleg: fsolution.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# In Git Bash eerst de GNU-tools uit /usr/bin, niet find.exe en sort.exe van Windows.
case ${OSTYPE:-} in msys*|cygwin*) PATH="/usr/bin:$PATH" ;; esac

unixpad() { if command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s' "$1" | tr '\\' '/'; fi; }

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] project [project ...]

Maakt naast de grote solution een fast.sln met alleen:
  - het opgegeven project (of meer projecten);
  - de testprojecten die er direct naar verwijzen;
  - alles waar die projecten direct of indirect van afhangen (C#, VB.NET, ...).
Databaseprojecten (.sqlproj, .dbproj, SSIS, SSRS) gaan nooit mee. De grote solution en
de projecten zelf veranderen niet. Een bestaande fast.sln wordt overschreven.

  project              projectnaam (App.Core), projectbestand of map; hoofdletters
                       maken niet uit
  -s, --sln BESTAND    de grote solution (standaard: de .sln in de huidige map, of
                       anders in de eerste map daarboven die er een heeft)
  -o, --uit NAAM       bestandsnaam van het resultaat (standaard: fast.sln); het komt
                       altijd naast de grote solution, want daar kloppen de paden
  -z, --zonder-tests   geen testprojecten erbij zoeken
  -v, --volgorde       ook projecten meenemen die alleen in de bouwvolgorde van de .sln
                       staan (Project Dependencies in Visual Studio)
  -h, --help           deze uitleg

Voorbeeld: fsolution App.Core && start fast.sln
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

sln='' uit=fast.sln tests=1 volgorde=0
projecten=()
while (( $# )); do
  case $1 in
    -s|--sln|-o|--uit)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in -s|--sln) sln=$2 ;; *) uit=$2 ;; esac
      shift 2 ;;
    -z|--zonder-tests) tests=0; shift ;;
    -v|--volgorde) volgorde=1; shift ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) projecten+=("$1"); shift ;;
  esac
done
(( ${#projecten[@]} )) || { gebruik >&2; exit 2; }
case $uit in
  */*|*\\*) fout "--uit is een bestandsnaam zonder map; het resultaat komt naast de grote solution" ;;
  *.[sS][lL][nN]) ;;
  *) uit=$uit.sln ;;
esac

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Wat de gebruiker opgaf, een per regel: de naam, en het volledige pad als het bestaat.
for p in "${projecten[@]}"; do
  u=$(unixpad "$p"); u=${u%/}; vol=''
  if [[ -d $u ]]; then vol=$(cd "$u" && pwd)
  elif [[ -f $u ]]; then vol="$(cd "$(dirname "$u")" && pwd)/$(basename "$u")"
  fi
  printf '%s\t%s\n' "$u" "$vol" >> "$tmp/vraag"
done

# Staat het eerste project (op naam) in deze .sln?
eerste=$(basename "$(unixpad "${projecten[0]}")")
case $eerste in *.*[pP][rR][oO][jJ]) eerste=${eerste%.*} ;; esac
noemt() { grep -qiF -e "\\$eerste." -e "\"$eerste." -e "\"$eerste\"" "$1"; }

if [[ -n $sln ]]; then
  sln=$(unixpad "$sln")
  [[ -f $sln ]] || fout "'$sln' bestaat niet"
else
  # De .sln in deze map, of anders in de eerste map daarboven. fast*.sln telt niet mee.
  d=$PWD
  while :; do
    kandidaten=()
    for f in "${d%/}"/*.[sS][lL][nN]; do
      [[ -f $f ]] || continue
      case $(basename "$f" | tr '[:upper:]' '[:lower:]') in fast*) continue ;; esac
      kandidaten+=("$f")
    done
    (( ${#kandidaten[@]} )) && break
    [[ $d == / || -z $d ]] && fout "geen .sln gevonden in deze map of daarboven; geef hem op met --sln"
    d=$(dirname "$d")
  done
  if (( ${#kandidaten[@]} > 1 )); then
    met=()
    for f in "${kandidaten[@]}"; do if noemt "$f"; then met+=("$f"); fi; done
    if (( ${#met[@]} != 1 )); then
      echo "Fout: er staan meer solutions in $d; kies er een met --sln:" >&2
      printf '  %s\n' "${kandidaten[@]}" >&2
      exit 1
    fi
    kandidaten=("${met[0]}")
  fi
  sln=${kandidaten[0]}
fi
case $sln in
  *.[sS][lL][nN]) ;;
  *) fout "'$sln' is geen .sln (een .slnx of .slnf kan fsolution niet lezen)" ;;
esac
cd "$(dirname "$sln")"
sln=$(basename "$sln")
[[ "$(printf %s "$sln" | tr '[:upper:]' '[:lower:]')" != "$(printf %s "$uit" | tr '[:upper:]' '[:lower:]')" ]] ||
  fout "het resultaat zou de solution zelf overschrijven; kies een andere naam met --uit"

IFS= read -r -d '' programma <<'AWK' || true
function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
function mapvan(p) { return match(p, /\/[^\/]*$/) ? substr(p, 1, RSTART - 1) : "" }
function basis(p) { sub(/.*\//, "", p); return p }
function onder(d, p) { return d == "" ? p : d "/" p }
function bestaat(p,   x) { if ((getline x < p) >= 0) { close(p); return 1 } return 0 }
function winpad(p) { gsub(/\//, "\\", p); return p }
function isabs(p) { return p ~ /^[A-Za-z]:[\\\/]/ || p ~ /^[\\\/]/ }

# Pad netjes maken: backslashes, "./", "map/../" en dubbele slashes weg. Een pad dat eerst
# uit de solution-map gaat en er dan weer in ("../Repo/src/A"), wordt "src/A".
function norm(p,   n, i, s, st, d, res, abs, op) {
  gsub(/\\/, "/", p)
  abs = (substr(p, 1, 1) == "/")
  n = split(p, s, "/"); d = 0; op = 0
  for (i = 1; i <= n; i++) {
    if (s[i] == "" || s[i] == ".") continue
    if (s[i] == "..") {
      if (d > 0) d--
      else if (!abs) op++
      continue
    }
    if (d == 0 && op > 0 && op <= NHIER && tolower(s[i]) == tolower(hierdeel[NHIER - op + 1])) { op--; continue }
    st[++d] = s[i]
  }
  res = ""
  for (i = 1; i <= op; i++) res = res (res == "" ? "" : "/") ".."
  for (i = 1; i <= d; i++) res = res (res == "" ? "" : "/") st[i]
  if (abs) res = "/" res
  return res == "" ? "." : res
}
function volledig(p) { return isabs(p) ? norm(p) : norm(hier "/" p) }

# Een volledig pad (ook C:\...) omzetten naar een pad vanaf de solution-map: zo is een project
# altijd hetzelfde project, en staat er nooit een Git Bash-pad (/c/...) in fast.sln.
function relatief(p,   n, s, i, g, res) {
  if (match(p, /^[A-Za-z]:\//)) { if (length(hierdeel[1]) != 1) return p; p = "/" substr(p, 1, 1) substr(p, 3) }
  if (substr(p, 1, 1) != "/") return p
  n = split(substr(p, 2), s, "/"); g = 0
  while (g < n && g < NHIER && tolower(s[g + 1]) == tolower(hierdeel[g + 1])) g++
  if (!g) {  # een andere schijf: weer als D:/..., want /d/... kent Visual Studio niet
    if (length(hierdeel[1]) == 1 && p ~ /^\/[A-Za-z]\//) return toupper(substr(p, 2, 1)) ":" substr(p, 3)
    return p
  }
  res = ""
  for (i = g; i < NHIER; i++) res = res (res == "" ? "" : "/") ".."
  for (i = g + 1; i <= n; i++) res = res (res == "" ? "" : "/") s[i]
  return res == "" ? "." : res
}

# Waarde van een XML-attribuut in de openingstag, met " of ' eromheen.
function attr(tag, a,   lt, q, rest, e) {
  lt = tolower(tag)
  if (!match(lt, "[ \t\r\n]" a "[ \t\r\n]*=[ \t\r\n]*[\"']")) return ""
  q = substr(tag, RSTART + RLENGTH - 1, 1)
  rest = substr(tag, RSTART + RLENGTH)
  e = index(rest, q)
  return e ? trim(substr(rest, 1, e - 1)) : ""
}

function waarschuw(t) { if (!(t in wgezien)) { wgezien[t] = 1; wtekst[++W] = t } }
function nieuw(p,   k, b) {
  k = tolower(p)
  if (k in idx) return idx[k]
  idx[k] = ++N; pad[N] = p; b = basis(p)
  ext[N] = tolower(b); if (!sub(/.*\./, "", ext[N])) ext[N] = ""
  naam[N] = b; if (ext[N] != "") sub(/\.[^.]*$/, "", naam[N])
  return N
}

# ---- De grote .sln inlezen ----
# L[1..NL] zijn de regels; van[r] is het project waar regel r bij hoort (0 = geen).
function leessln(   r, f, cur, sect, type, p, g, v, n, items, j, t, i) {
  RS = "\n"; cur = 0; sect = ""; NL = 0
  while ((getline r < sln) > 0) {
    sub(/\r$/, "", r)
    if (NL == 0 && substr(r, 1, 2) == "\377\376") stop_("'" sln "' is UTF-16; sla hem in Visual Studio op als UTF-8")
    L[++NL] = r
    if (r ~ /^[ \t]*Project\(/) {
      split(r, f, "\""); type = toupper(f[2]); g = toupper(f[8])
      if (index(type, SLNMAP)) { cur = nieuw("map:" g); slnmap[cur] = 1; naam[cur] = f[4] }
      else if (index(type, WEBSITE)) {
        p = f[6]; if (!isabs(p) && p !~ /^[A-Za-z]+:\/\//) p = norm(p)
        sub(/[\\\/]+$/, "", p); cur = nieuw(p); site[cur] = 1; ext[cur] = "website"; naam[cur] = f[4]
      } else cur = nieuw(relatief(norm(f[6])))
      insln[cur] = 1; slnguid[cur] = g; opguid[g] = cur; van[NL] = cur; sect = ""
      continue
    }
    if (cur) {
      van[NL] = cur
      if (r ~ /^[ \t]*EndProject[ \t]*$/) { cur = 0; continue }
      if (r ~ /ProjectSection\(ProjectDependencies\)/) sect = "dep"
      else if (r ~ /EndProjectSection/) sect = ""
      else if (sect == "dep") {
        if (match(r, /\{[0-9A-Fa-f-]+\}/)) { NV++; vvan[NV] = cur; vnaar[NV] = toupper(substr(r, RSTART, RLENGTH)) }
      } else if (r ~ /^[ \t]*ProjectReferences[ \t]*=/) {
        # Web Site: "{GUID}|Naam.dll;{GUID}|..."
        v = r; sub(/^[^"]*"/, "", v); sub(/"[^"]*$/, "", v)
        n = split(v, items, ";")
        for (j = 1; j <= n; j++) {
          t = trim(items[j]); sub(/\|.*/, "", t)
          if (t != "") { NW++; wvan[NW] = cur; wnaar[NW] = toupper(t) }
        }
      }
      continue
    }
    if (r ~ /GlobalSection\(SolutionConfigurationPlatforms\)/) sect = "cfg"
    else if (r ~ /GlobalSection\(NestedProjects\)/) sect = "nest"
    else if (r ~ /EndGlobalSection/) sect = ""
    else if (sect == "cfg" && index(r, "=")) { v = r; sub(/=.*/, "", v); cfg[++NCFG] = trim(v) }
    else if (sect == "nest" && index(r, "=")) { split(toupper(r), f, "="); ouder[trim(f[1])] = trim(f[2]) }
  }
  close(sln); NSLN = N
  for (i = 1; i <= N; i++) if (!slnmap[i]) inzet++
}

# ---- Projectbestanden inlezen ----
# RS = "<": elk record is een tag plus de tekst erachter. Commentaar telt niet mee.
# NUL-tekens gaan eruit: dan is ook een UTF-16-bestand leesbaar.
function lees(i, f,   r, tag, gt, open, zelf, tekst, incom, refopen, refnm, refhint, v, xml, d) {
  RS = "<"; incom = 0; refopen = 0; xml = 0; d = mapvan(f)
  while ((getline r < f) > 0) {
    gsub(/\0/, "", r)
    if (incom) { if (index(r, "-->")) incom = 0; continue }
    if (substr(r, 1, 3) == "!--") { if (!index(r, "-->")) incom = 1; continue }
    if (!match(r, /^\/?[A-Za-z_][A-Za-z0-9_.:-]*/)) continue
    tag = tolower(substr(r, 1, RLENGTH))
    gt = index(r, ">"); open = gt ? substr(r, 1, gt - 1) : r
    zelf = (open ~ /\/[ \t\r\n]*$/)
    tekst = gt ? trim(substr(r, gt + 1)) : ""
    if (tag == "project") { xml = 1; if (sdk[i] == "") sdk[i] = attr(open, "sdk") }
    else if (tag == "sdk") { if (sdk[i] == "") sdk[i] = attr(open, "name") }
    else if (tag == "propertygroup") {
      v = attr(open, "condition")
      if (match(v, /['"][A-Za-z0-9_ .-]+\|[A-Za-z0-9_ .-]+['"]/)) pcfg[i] = pcfg[i] substr(v, RSTART + 1, RLENGTH - 2) "\n"
    }
    else if (tag == "projectreference") { v = attr(open, "include"); if (v != "") ruw(i, "project", v, "", d) }
    else if (tag == "reference") {
      if (refopen) ruw(i, "dll", refnm, refhint, d)
      refnm = attr(open, "include"); refhint = ""; refopen = (refnm != "")
      if (refopen && zelf) { ruw(i, "dll", refnm, "", d); refopen = 0 }
    }
    else if (tag == "hintpath") { if (refopen) refhint = tekst }
    else if (tag == "/reference") { if (refopen) ruw(i, "dll", refnm, refhint, d); refopen = 0 }
    else if (tag == "packagereference") {
      if (tolower(attr(open, "include")) ~ /^(microsoft\.net\.test\.sdk|xunit|xunit\.v3|xunit\.core|nunit|mstest|mstest\.testframework)$/) test[i] = 1
    }
    else if (tag == "import") { v = attr(open, "project"); if (tolower(v) ~ /\.projitems$/) ruw(i, "shared", v, "", d) }
    else if (tag == "assemblyname") { if (asm[i] == "") asm[i] = tekst }
    else if (tag == "projectguid") { if (pguid[i] == "") pguid[i] = toupper(tekst) }
    else if (tag == "projecttypeguids") { if (index(toupper(tekst), "3AC096D0-A1C2-E12C-1390-A8335801FDAB")) test[i] = 1 }
    else if (tag == "istestproject") { if (tolower(tekst) == "true") test[i] = 1 }
  }
  if (refopen) ruw(i, "dll", refnm, refhint, d)
  close(f); RS = "\n"
  return xml
}
function ruw(i, s, waarde, hint, d,   n, a, j) {
  n = s == "dll" ? 1 : split(waarde, a, ";")
  if (s == "dll") a[1] = waarde
  for (j = 1; j <= n; j++) {
    if (trim(a[j]) == "") continue
    RN++; rvan[RN] = i; rsoort[RN] = s; rwaarde[RN] = trim(a[j]); rhint[RN] = trim(hint); rmap[RN] = d
    ruwn[i]++; ruwl[i, ruwn[i]] = RN
  }
}

# De dichtstbijzijnde Directory.Build.props of .targets, zoals MSBuild die zoekt.
function buildbestand(d, nm,   k, f) {
  k = d SUBSEP nm
  if (k in bcache) return bcache[k]
  if (bestaat(d "/" nm)) f = d "/" nm
  else if (d == "" || index(d, "/") == 0) f = ""
  else f = buildbestand(mapvan(d), nm)
  bcache[k] = f
  return f
}
function leesproject(i,   d, f, n, eigen, a) {
  if (gelezen[i] || slnmap[i] || site[i]) return
  gelezen[i] = 1
  if (!bestaat(pad[i])) { weg[i] = 1; return }
  if (!lees(i, pad[i])) waarschuw("Geen MSBuild-XML; verwijzingen niet gelezen: " pad[i])
  eigen = sdk[i]; d = mapvan(volledig(pad[i]))
  if (f = buildbestand(d, "Directory.Build.props")) lees(i, f)
  if (f = buildbestand(d, "Directory.Build.targets")) lees(i, f)
  sdk[i] = eigen
  a = asm[i]; gsub(/\$\([Mm][Ss][Bb]uild[Pp]roject[Nn]ame\)/, naam[i], a)
  if (a == "" || index(a, "$(")) a = naam[i]
  asm[i] = a
}

function isdb(i) {
  return ext[i] ~ /^(sqlproj|dbproj|dbp|dtproj|dwproj|rptproj|smproj|ssmssqlproj)$/ \
      || tolower(sdk[i]) ~ /^(msbuild\.sdk\.sqlproj|microsoft\.build\.sql)/
}
function istest(i,   n, r, j, v) {
  n = tolower(naam[i])
  if (test[i] || tolower(sdk[i]) ~ /^mstest\.sdk/) return 1
  if (n ~ /(^|[._])((unit|integration|functional|acceptance|component|system|api|ui|e2e)[._]?)?tests?$/ || n ~ /[a-z]tests$/ || n ~ /unittest$/ || n ~ /(^|[._])specs?$/) return 1
  for (j = 1; j <= ruwn[i]; j++) {
    r = ruwl[i, j]; if (rsoort[r] != "dll") continue
    v = tolower(rwaarde[r]); sub(/,.*/, "", v)
    if (trim(v) ~ /^(microsoft\.visualstudio\.(qualitytools\.unittestframework|testplatform\.testframework)|nunit\.framework|xunit|xunit\.core)$/) return 1
  }
  return 0
}

# ---- Verwijzingen oplossen ----
# Pad uit een projectbestand. d = map van het project, dit = map van het bestand waar de
# verwijzing in staat. "" bij een MSBuild-variabele die we niet kunnen invullen.
function padvan(d, dit, v,   lv) {
  lv = tolower(v)
  if (match(lv, /^\$\(solutiondir\)/)) d = ""
  else if (match(lv, /^\$\((msbuildprojectdirectory|projectdir)\)/)) ;
  else if (match(lv, /^\$\(msbuildthisfiledirectory\)/)) d = dit
  else RLENGTH = 0
  if (RLENGTH > 0) { v = substr(v, RLENGTH + 1); sub(/^[\\\/]+/, "", v) }
  if (index(v, "$(") || v ~ /[*?]/) return ""
  return relatief(norm(isabs(v) ? v : onder(d, v)))
}
function verbind(a, b, s) {
  if (a == b || ((a, b) in rel)) return
  rel[a, b] = s; un[a]++; ul[a, un[a]] = b
}
# De verwijzingen van project i. Een project dat niet in de .sln staat, komt er hier bij.
function losop(i,   j, r, s, v, p, k, a, h, b, c) {
  if (opgelost[i]) return
  opgelost[i] = 1; leesproject(i)
  for (j = 1; j <= ruwn[i]; j++) {
    r = ruwl[i, j]; s = rsoort[r]; v = rwaarde[r]
    if (s != "dll") {
      p = padvan(mapvan(pad[i]), rmap[r], v)
      if (p == "") {
        # Onbekende variabele: zoek op bestandsnaam, als die in de .sln maar een keer voorkomt.
        b = v; gsub(/\\/, "/", b); b = tolower(basis(b))
        if (opbestand[b] > 0) { verbind(i, opbestand[b], s); continue }
        waarschuw("Verwijzing met een variabele of jokerteken, niet gevolgd: " naam[i] " -> " v); continue
      }
      if (s == "shared") sub(/\.[Pp][Rr][Oo][Jj][Ii][Tt][Ee][Mm][Ss]$/, ".shproj", p)
      k = tolower(p)
      if (!(k in idx)) {
        if (!bestaat(p)) { if (s != "shared") waarschuw("Verwijzing naar een project dat niet bestaat: " naam[i] " -> " p); continue }
        nieuw(p); leesproject(idx[k])
      }
      verbind(i, idx[k], s)
      continue
    }
    # <Reference>: alleen interessant als een project uit de .sln die dll bouwt. Een dll uit
    # packages/ is een vaste versie, dus daar is de broncode niet voor nodig.
    h = rhint[r]; gsub(/\\/, "/", h); h = tolower(h)
    if (h ~ /(^|\/)packages\//) continue
    a = tolower(v); sub(/,.*/, "", a); a = trim(a); sub(/\.(dll|exe)$/, "", a)
    c = bouwer(a, i, rhint[r], rmap[r])
    if (!c && h != "") { a = basis(h); sub(/\.[^.]*$/, "", a); c = bouwer(a, i, rhint[r], rmap[r]) }
    if (c) verbind(i, c, "dll")
  }
  for (j = 1; j <= NW; j++) if (wvan[j] == i) {
    if (wnaar[j] in opguid) verbind(i, opguid[wnaar[j]], "project")
    else waarschuw("Web Site " naam[i] " verwijst naar een onbekend project " wnaar[j])
  }
  for (j = 1; j <= NV; j++) if (vvan[j] == i && (vnaar[j] in opguid)) verbind(i, opguid[vnaar[j]], "volgorde")
}
# Het project dat dll a bouwt; bij meer kandidaten het project waar de HintPath in wijst.
function bouwer(a, i, hint, dit,   j, h, d) {
  if (!nasm[a]) return 0
  if (nasm[a] > 1 && hint != "") {
    h = tolower(padvan(mapvan(pad[i]), dit, hint))
    for (j = 1; j <= nasm[a]; j++) {
      d = tolower(mapvan(pad[asml[a, j]]))
      if (d != "" && index(h, d "/") == 1) return asml[a, j]
    }
  }
  return asml[a, 1]
}

# ---- Kiezen ----
# Neem project i mee, met alles wat het nodig heeft. Geeft het aantal projecten dat erbij kwam.
function neem(i, reden,   q, h, t, x, j, c) {
  if (mee[i]) return 0
  mee[i] = 1; via[i] = reden; volg[++M] = i; q[1] = i; t = 1
  for (h = 1; h <= t; h++) {
    x = q[h]; losop(x)
    if (weg[x]) waarschuw("Staat in de .sln maar niet op schijf: " pad[x])
    for (j = 1; j <= un[x]; j++) {
      c = ul[x, j]
      if (mee[c] || slnmap[c]) continue
      if (isdb(c)) { if (rel[x, c] != "volgorde") dbref[naam[c]] = naam[x]; continue }
      if (rel[x, c] == "volgorde" && !VOLGORDE) { alleenvolg[c] = x; continue }
      mee[c] = 1; volg[++M] = c; q[++t] = c
      via[c] = "via " naam[x] (rel[x, c] == "project" ? "" : " (" rel[x, c] ")")
      if (rel[x, c] == "dll") dllref[++ND] = naam[x] " -> " naam[c]
    }
  }
  return t
}

function stop_(t) { print "Fout: " t > "/dev/stderr"; gestopt = 1; exit 1 }

# Het project dat de gebruiker bedoelt. Eerst op volledig pad, dan op naam, dan op assembly.
function zoek(v, vol,   lv, i, ronde, n, hit, l, k) {
  lv = tolower(v); sub(/^\.\//, "", lv); vol = tolower(vol)
  for (ronde = 1; ronde <= 4; ronde++) {
    n = 0; l = ""
    for (i = 1; i <= NSLN; i++) {
      if (slnmap[i]) continue
      k = tolower(pad[i])
      if ((ronde == 1 && vol != "" && tolower(volledig(pad[i])) == vol) ||
          (ronde == 2 && (tolower(naam[i]) == lv || basis(k) == lv || k == lv || (index(lv, "/") && substr("/" k, length(k) - length(lv) + 1) == "/" lv))) ||
          (ronde == 3 && !site[i] && tolower(asm[i]) == lv) ||
          (ronde == 4 && vol != "" && tolower(mapvan(volledig(pad[i]))) == vol)) { n++; hit = i; l = l "\n  " pad[i] }
    }
    if (n == 1) return hit
    if (n > 1) stop_("'" v "' past op meer projecten; geef het pad op:" l)
  }
  n = 0; l = ""
  for (i = 1; i <= NSLN && n < 10; i++) if (!slnmap[i] && index(tolower(naam[i]), basis(lv))) { n++; l = l "\n  " naam[i] }
  stop_("project '" v "' staat niet in " sln (n ? ". Bedoel je:" l : ""))
}

# ---- fast.sln schrijven ----
function schrijf(s) { printf "%s\r\n", s > doel }
function hex8(s, zaad,   i, h) {
  h = zaad
  for (i = 1; i <= length(s); i++) h = (h * 31 + index(TEKENS, substr(s, i, 1)) + 1) % 4294967291
  return sprintf("%04X%04X", int(h / 65536), h % 65536)
}
function maakguid(s,   a, b) {
  a = hex8(s, 7) hex8(s, 1013); b = hex8(s, 65537) hex8(s, 99991)
  return "{" substr(a, 1, 8) "-" substr(a, 9, 4) "-4" substr(a, 14, 3) "-A" substr(b, 2, 3) "-" substr(b, 5, 12) "}"
}
function typeguid(i,   s) {
  s = (sdk[i] != "")
  if (ext[i] == "csproj") return s ? "9A19103F-16F7-4668-BE54-9A1E7A4F7556" : "FAE04EC0-301F-11D3-BF4B-00C04F79EFBC"
  if (ext[i] == "vbproj") return s ? "778DAE3C-4631-46EA-AA77-85C1314464D9" : "F184B08F-C81C-45F6-A57F-5ABD9991F28F"
  if (ext[i] == "fsproj") return s ? "6EC3EE1D-3C4E-46DD-8F32-0CC8E7565705" : "F2A71F9B-5D33-465A-A702-920D77279786"
  if (ext[i] == "shproj") return "D954291E-2A0B-460D-934E-DC6B0785DB48"
  if (ext[i] == "vcxproj") return "8BC9CEB8-8B4A-11D0-8D11-00A0C91BC942"
  return ""
}
# Projecten die nodig zijn maar niet in de grote .sln staan: als nieuw blok toevoegen.
function schrijfextra(   j, i) {
  for (j = 1; j <= M; j++) {
    i = volg[j]; if (insln[i]) continue
    if (typeguid(i) == "") { waarschuw("Nodig, maar deze soort kan fsolution niet zelf toevoegen: " pad[i]); overgeslagen++; continue }
    slnguid[i] = pguid[i]
    if (slnguid[i] !~ /^\{[0-9A-F-]+\}$/ || (slnguid[i] in opguid)) slnguid[i] = maakguid(tolower(pad[i]))
    opguid[slnguid[i]] = i; extra[++NX] = i
    schrijf("Project(\"{" typeguid(i) "}\") = \"" naam[i] "\", \"" winpad(pad[i]) "\", \"" slnguid[i] "\"")
    schrijf("EndProject")
  }
}
# Welke configuratie een toegevoegd project krijgt bij solution-configuratie c ("Debug|x86").
function projectcfg(i, c,   a, n, l, j, b, k, best, score, x) {
  split(c, a, "|"); k = tolower(a[2]); gsub(/ /, "", k)
  if (pcfg[i] == "") {
    b = tolower(a[1])
    return (b == "debug" || b == "release" ? a[1] : index(b, "release") ? "Release" : "Debug") "|Any CPU"
  }
  n = split(pcfg[i], l, "\n"); score = -1
  for (j = 1; j < n; j++) {
    split(l[j], b_, "|"); x = 0
    if (tolower(b_[1]) == tolower(a[1])) x += 4
    if (tolower(b_[2]) == k) x += 2
    else if (tolower(b_[2]) == "anycpu") x += 1
    if (x > score) { score = x; best = l[j] }
  }
  sub(/\|AnyCPU$/, "|Any CPU", best)
  return best
}
function schrijfcfg(   j, c, i, p) {
  for (j = 1; j <= NX; j++) {
    i = extra[j]; if (ext[i] == "shproj") continue
    for (c = 1; c <= NCFG; c++) {
      p = projectcfg(i, cfg[c])
      schrijf("\t\t" slnguid[i] "." cfg[c] ".ActiveCfg = " p)
      schrijf("\t\t" slnguid[i] "." cfg[c] ".Build.0 = " p)
    }
  }
}
# Noemt deze regel een project dat niet meegaat?
function noemtweg(r,   g) {
  while (match(r, /\{[0-9A-Fa-f-]+\}/)) {
    g = toupper(substr(r, RSTART, RLENGTH)); r = substr(r, RSTART + RLENGTH)
    if (!(g in opguid) || !mee[opguid[g]]) return 1
  }
  return 0
}
function maaksln(   r, j, g, n, sect, houd, cfggehad, klaar) {
  # De solution-mappen waar een gekozen project in zit, ook getrapt.
  for (j = 1; j <= M; j++) {
    g = slnguid[volg[j]]; n = 0
    while (g != "" && (g in ouder) && n++ < 100) { g = ouder[g]; if (g in opguid) mee[opguid[g]] = 1 }
  }
  sect = ""
  for (r = 1; r <= NL; r++) {
    if (van[r]) {
      if (!mee[van[r]]) continue
      if (L[r] ~ /ProjectSection\(ProjectDependencies\)/) { sect = "dep"; n = 0; g = L[r]; continue }
      if (sect == "dep") {
        # Een sectie die leeg raakt, laten we helemaal weg.
        if (L[r] ~ /EndProjectSection/) { if (n) schrijf(L[r]); sect = "" }
        else if (!noemtweg(L[r])) { if (!n++) schrijf(g); schrijf(L[r]) }
        continue
      }
      schrijf(L[r]); continue
    }
    if (L[r] ~ /^[ \t]*Global[ \t]*$/ && !klaar) { klaar = 1; schrijfextra() }
    if (match(L[r], /^[ \t]*GlobalSection\([^)]*\)/)) {
      sect = L[r]; sub(/^[^(]*\(/, "", sect); sub(/\).*/, "", sect)
      # Andere secties (zoals broncodebeheer in TFS) tellen projecten en kloppen niet meer.
      houd = (sect ~ /^(SolutionConfigurationPlatforms|ProjectConfigurationPlatforms|SolutionProperties|NestedProjects|ExtensibilityGlobals|SharedMSBuildProjectFiles)$/)
      if (houd) schrijf(L[r])
      continue
    }
    if (L[r] ~ /^[ \t]*EndGlobalSection/) {
      if (sect == "ProjectConfigurationPlatforms") schrijfcfg()
      if (houd) schrijf(L[r])
      sect = ""; continue
    }
    if (sect != "" && !houd) continue
    if (sect ~ /^(ProjectConfigurationPlatforms|NestedProjects|SharedMSBuildProjectFiles)$/ && noemtweg(L[r])) continue
    schrijf(L[r])
  }
  close(doel)
}

BEGIN {
  WEBSITE = "E24C65DC-7377-472B-9ABA-BC803B73C61A"; SLNMAP = "2150E333-8FDC-42A3-9474-1A3956D46DE8"
  TEKENS = " !#$%&'()+,-./0123456789:;=@[]^_`abcdefghijklmnopqrstuvwxyz{}~"
  sln = ENVIRON["FS_SLN"]; uit = ENVIRON["FS_UIT"]; doel = ENVIRON["FS_DOEL"]; hier = ENVIRON["FS_HIER"]; vraag = ENVIRON["FS_VRAAG"]
  NHIER = split(substr(hier, 2), hierdeel, "/")

  leessln()
  if (!inzet) stop_("geen projecten gevonden in " sln)
  for (i = 1; i <= NSLN; i++) {
    if (slnmap[i]) continue
    leesproject(i)
    b = tolower(basis(pad[i])); if (b in opbestand) opbestand[b] = -1; else opbestand[b] = i
    if (site[i] || weg[i] || ext[i] !~ /^(cs|vb|fs|vcx)proj$/ || isdb(i)) continue
    a = tolower(asm[i]); nasm[a]++; asml[a, nasm[a]] = i
  }

  while ((getline r < vraag) > 0) {
    split(r, f, "\t"); i = zoek(f[1], f[2])
    if (isdb(i)) stop_("'" naam[i] "' is een databaseproject; die gaan niet mee in de snelle solution")
    if (weg[i]) stop_("'" pad[i] "' staat in " sln " maar niet op schijf")
    gevraagd[++NG] = i
  }
  for (j = 1; j <= NG; j++) neem(gevraagd[j], "gevraagd")
  # Bij een gevraagd testproject zoeken we geen tests van de test.
  basisaantal = M
  if (TESTS) for (i = 1; i <= NSLN; i++) {
    if (slnmap[i] || mee[i] || isdb(i) || weg[i] || !istest(i)) continue
    losop(i)
    for (j = 1; j <= NG; j++) if (!istest(gevraagd[j]) && ((i, gevraagd[j]) in rel) && rel[i, gevraagd[j]] != "volgorde") {
      n = neem(i, "test van " naam[gevraagd[j]]); ntests++
      if (n > 1) via[i] = via[i] ", neemt nog " n - 1 " project" (n == 2 ? "" : "en") " mee"
      break
    }
  }
  maaksln()

  w = 0
  for (j = 1; j <= M; j++) if (length(naam[volg[j]]) > w) w = length(naam[volg[j]])
  print uit " gemaakt: " M - overgeslagen " project" (M - overgeslagen == 1 ? "" : "en") ", uit de " inzet " van " sln "."
  print ""
  for (j = 1; j <= M; j++) printf "  %-" w "s  %s%s\n", naam[volg[j]], via[volg[j]], insln[volg[j]] ? "" : "; stond niet in " sln
  for (k in dbref) waarschuw("Databaseproject niet meegenomen, terwijl er wel naar verwezen wordt: " dbref[k] " -> " k)
  for (j = 1; j <= ND; j++) waarschuw("Verwijst naar de dll in plaats van het project, dus de bouwvolgorde staat niet vast: " dllref[j])
  for (k in alleenvolg) if (!mee[k]) waarschuw("Staat alleen in de bouwvolgorde en is weggelaten (meenemen: --volgorde): " naam[k] ", voor " naam[alleenvolg[k]])
  if (ntests > 1) printf "\nNiet alle %d tests nodig? Noem alleen de test die je wilt: fsolution --zonder-tests %s <test>\n", ntests, naam[gevraagd[1]]
  if (W) { print ""; print "Let op:"; for (j = 1; j <= W; j++) print "  " wtekst[j] }
}
AWK

# LC_ALL=C: bytes gaan ongewijzigd door, welke tekenset een oud projectbestand ook heeft.
# Eerst naar een tijdelijk bestand, zodat een fout een bestaande fast.sln heel laat.
FS_SLN=$sln FS_UIT=$uit FS_DOEL=$tmp/uit FS_HIER=$PWD FS_VRAAG=$tmp/vraag LC_ALL=C \
  "$(command -v gawk || command -v awk)" -v BINMODE=3 -v TESTS="$tests" -v VOLGORDE="$volgorde" "$programma" </dev/null > "$tmp/verslag"
cat "$tmp/uit" > "$uit"
cat "$tmp/verslag"
echo
echo "Staat in: $(if command -v cygpath >/dev/null 2>&1; then cygpath -w "$PWD/$uit"; else printf '%s' "$PWD/$uit"; fi)"
