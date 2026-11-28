#!/usr/bin/env bash
# fdeps: afhankelijkheden tussen de .NET-projecten onder een map, direct en getrapt.
# Leest de projectbestanden (ProjectReference, Reference met HintPath, PackageReference,
# shared projects) en de .sln/.slnx-bestanden (Web Site-projecten en bouwvolgorde).
# Bedoeld voor Git Bash op Windows (bash en gawk, geen PowerShell).
# Uitleg: fdeps.sh --help. Alias voor elke map: zie installeer.sh.

set -euo pipefail

# In Git Bash eerst de GNU-tools uit /usr/bin, zodat find en sort niet find.exe en
# sort.exe van Windows worden (dat gebeurt als bash vanuit cmd.exe wordt gestart).
case ${OSTYPE:-} in msys*|cygwin*) PATH="/usr/bin:$PATH" ;; esac

# Windows-pad (C:\Repos\X of .\src) naar Git Bash-pad (/c/Repos/X of ./src).
unixpad() { if command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s' "$1"; fi; }
# En terug, voor de kop van het resultaat dat je in Windows leest.
winpad() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }

gebruik() {
  cat <<EOF
Gebruik: $(basename "$0") [opties] [solution-map | bestand.sln]

Zoekt alle .NET-projecten onder de solution-map (standaard: de huidige map), op
elke diepte, en schrijft een tekstbestand met per project:
  - waar het direct van afhangt, en hoe (ProjectReference, dll, NuGet, ...);
  - waar het indirect (getrapt) van afhangt, en via welke directe afhankelijkheid;
  - welke projecten het direct en indirect gebruiken;
  - de laag: 0 = hangt nergens van af, anders 1 hoger dan zijn hoogste afhankelijkheid.
Daarnaast: bibliotheken die niemand gebruikt, projecten die in geen .sln staan,
cycli en verwijzingen die niet kloppen.

  solution-map         map waaronder de projecten staan (standaard: huidige map);
                       C:\Repos\X en /c/Repos/X werken allebei
  bestand.sln          gebruik alleen deze solution (mag ook .slnx); de projecten
                       staan onder de map van dat bestand
  -o, --uit BESTAND    schrijf het resultaat hierheen
                       (standaard: afhankelijkheden.txt in de huidige map)
  -k, --houd LIJST     de projecten die je onderhoudt: een bestand met een naam
                       per regel (# is commentaar), of namen met komma's ertussen.
                       Een naam is een projectnaam, assemblynaam, map of pad;
                       * mag als jokerteken, bijvoorbeeld 'Portaal.*'. Het
                       resultaat toont dan wat die projecten nodig hebben en wat
                       uit de solution kan.
  -h, --help           deze uitleg

De mappen bin, obj, packages, node_modules, .vs en .git worden overgeslagen.
Openen in Kladblok: fdeps && start afhankelijkheden.txt
EOF
}

fout() { echo "Fout: $*" >&2; exit 1; }

uit=afhankelijkheden.txt houd='' doel=.
while (( $# )); do
  case $1 in
    -o|--uit|-k|--houd)
      (( $# >= 2 )) || fout "$1 verwacht een waarde"
      case $1 in -o|--uit) uit=$2 ;; *) houd=$2 ;; esac
      shift 2 ;;
    -h|--help) gebruik; exit 0 ;;
    -*) echo "Onbekende optie: $1" >&2; gebruik >&2; exit 2 ;;
    *) doel=$1; shift ;;
  esac
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Paden van de gebruiker gelden vanaf de huidige map; straks gaan we naar de solution-map.
doel=$(unixpad "$doel")
uit=$(unixpad "$uit")
uitmap=$(dirname "$uit")
[[ -d $uitmap ]] || fout "map '$uitmap' voor het resultaat bestaat niet"
uit="$(cd "$uitmap" && pwd)/$(basename "$uit")"

# De te houden projecten, een naam per regel.
: > "$tmp/houd"
if [[ -n $houd ]]; then
  houdpad=$(unixpad "$houd")
  if [[ -f $houdpad ]]; then
    tr -d '\r' < "$houdpad" | sed -e 's/#.*//' > "$tmp/houd.ruw"
  else
    case $houd in *.txt|*.lst) fout "bestand '$houd' bestaat niet" ;; esac
    printf '%s\n' "$houd" | tr ',' '\n' > "$tmp/houd.ruw"
  fi
  sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$tmp/houd.ruw" | { grep -v '^$' || true; } > "$tmp/houd"
  [[ -s $tmp/houd ]] || fout "--houd bevat geen namen"
fi

enkel=''
if [[ -f $doel ]]; then
  case ${doel,,} in
    *.sln|*.slnx) ;;
    *) fout "'$doel' is geen .sln of .slnx" ;;
  esac
  map=$(dirname "$doel"); enkel=$(basename "$doel")
elif [[ -d $doel ]]; then
  map=$doel
else
  fout "'$doel' bestaat niet"
fi
cd "$map"

# Bestanden onder de solution-map die aan de voorwaarden voldoen, zonder build- en tool-mappen.
# -iname: Windows maakt geen onderscheid tussen hoofd- en kleine letters (Bin, Packages).
zoek() {
  find . \( -iname bin -o -iname obj -o -iname packages -o -iname node_modules \
    -o -iname .vs -o -iname .git \) -prune -o -type f "$@" -print
}
{ zoek -iname '*.*proj' || true; } | LC_ALL=C sort -f > "$tmp/projecten"
if [[ -n $enkel ]]; then
  printf '%s\n' "$enkel" > "$tmp/slns"
else
  { zoek \( -iname '*.sln' -o -iname '*.slnx' \) || true; } | LC_ALL=C sort -f > "$tmp/slns"
fi
[[ -s $tmp/projecten || -s $tmp/slns ]] || fout "geen .NET-projecten gevonden onder '$map'"

IFS= read -r -d '' programma <<'AWK' || true
function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
function spaties(n) { return sprintf("%" n "s", "") }
function streep(n,   s) { s = ""; while (length(s) < n) s = s "-"; return s }
function regel(s) { print s > uit }
function kop(s) { regel(""); regel(s); regel(streep(length(s))) }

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
function onder(d, p) { return d == "" ? p : d "/" p }
function bestaat(p,   x) { if ((getline x < p) >= 0) { close(p); return 1 } return 0 }

# Waarde van een XML-attribuut in de openingstag, met " of ' eromheen.
function attr(tag, a,   lt, q, rest, e) {
  lt = tolower(tag)
  if (!match(lt, "[ \t\r\n]" a "[ \t\r\n]*=[ \t\r\n]*[\"']")) return ""
  q = substr(tag, RSTART + RLENGTH - 1, 1)
  rest = substr(tag, RSTART + RLENGTH)
  e = index(rest, q)
  return e ? trim(substr(rest, 1, e - 1)) : ""
}

# Een project (of Web Site) toevoegen; geeft het volgnummer terug.
function nieuw(p,   k, b) {
  k = tolower(p)
  if (k in idx) return idx[k]
  idx[k] = ++N; sleutel[N] = k; pad[N] = p
  b = basis(p); ext[N] = ""
  if (b ~ /\./) { ext[N] = tolower(b); sub(/.*\./, "", ext[N]) }
  naam[N] = ext[N] == "" ? b : zonderext(b)
  return N
}
function nieuwsite(p, nm,   i) {
  i = nieuw(p); site[i] = 1; naam[i] = nm; ext[i] = "website"
  return i
}
function lid(i, s) {
  if ((i, s) in inslnset) return
  inslnset[i, s] = 1
  insln[i] = insln[i] (insln[i] == "" ? "" : ", ") basis(s)
}

function waarschuw(ws, tekst) {
  if ((ws, tekst) in wgezien) return
  wgezien[ws, tekst] = 1
  W++; wsoort[W] = ws; wtekst[W] = tekst
}

# Ruwe verwijzing uit een projectbestand; die lossen we op als alles is ingelezen.
function ruw(i, rs, waarde, hint) {
  R++; rvan[R] = i; rsoort[R] = rs; rwaarde[R] = trim(waarde); rhint[R] = trim(hint)
}
# Ruwe verwijzing uit een .sln: op GUID, op dll-naam of (.slnx) op pad.
function slnruw(s, i, g, dll, p) {
  SR++; srsln[SR] = s; srvan[SR] = i; srguid[SR] = g; srdll[SR] = trim(dll); srpad[SR] = p
}

# Een projectbestand lezen. RS = "<": elk record is een tag plus de tekst erachter,
# ook als een element over meer regels loopt. Commentaar <!-- ... --> slaan we over.
# NUL-tekens gaan eruit: dan is ook een UTF-16-bestand (oude Visual Studio) leesbaar.
function leesproject(i,   f, r, tag, gt, open, zelf, tekst, incom, refopen, refnm, refhint, v, xml) {
  f = pad[i]; RS = "<"; incom = 0; refopen = 0; xml = 0
  while ((getline r < f) > 0) {
    gsub(/\0/, "", r)
    if (incom) { if (index(r, "-->")) incom = 0; continue }
    if (substr(r, 1, 3) == "!--") { if (!index(r, "-->")) incom = 1; continue }
    if (!match(r, /^\/?[A-Za-z_][A-Za-z0-9_.:-]*/)) continue
    tag = tolower(substr(r, 1, RLENGTH))
    gt = index(r, ">")
    open = gt ? substr(r, 1, gt - 1) : r
    zelf = (open ~ /\/[ \t\r\n]*$/)
    tekst = gt ? trim(substr(r, gt + 1)) : ""
    if (tag == "project") { xml = 1; if (sdk[i] == "") sdk[i] = attr(open, "sdk") }
    else if (tag == "sdk") { if (sdk[i] == "") sdk[i] = attr(open, "name") }
    else if (tag == "projectreference") { v = attr(open, "include"); if (v != "") ruw(i, "project", v, "") }
    else if (tag == "reference") {
      if (refopen) ruw(i, "dll", refnm, refhint)
      refnm = attr(open, "include"); refhint = ""; refopen = (refnm != "")
      if (refopen && zelf) { ruw(i, "dll", refnm, ""); refopen = 0 }
    }
    else if (tag == "hintpath") { if (refopen) refhint = tekst }
    else if (tag == "/reference") { if (refopen) ruw(i, "dll", refnm, refhint); refopen = 0 }
    else if (tag == "packagereference") { v = attr(open, "include"); if (v != "") ruw(i, "nuget", v, "") }
    else if (tag == "import") { v = attr(open, "project"); if (tolower(v) ~ /\.projitems$/) ruw(i, "shared", v, "") }
    else if (tag == "assemblyname") { if (asmruw[i] == "") asmruw[i] = tekst }
    else if (tag == "packageid") { if (pkgruw[i] == "") pkgruw[i] = tekst }
    else if (tag == "outputtype") { if (uittype[i] == "") uittype[i] = tolower(tekst) }
    else if (tag == "projecttypeguids") guids[i] = guids[i] toupper(tekst)
    else if (tag == "azurefunctionsversion") functions[i] = 1
    else if (tag == "istestproject") { if (tolower(tekst) == "true") test[i] = 1 }
  }
  if (refopen) ruw(i, "dll", refnm, refhint)
  close(f); RS = "\n"
  if (!xml) waarschuw("leeg", pad[i])
}

# Een .sln lezen. Een project staat er zo in:
#   Project("{soort}") = "Naam", "pad\naar\Naam.csproj", "{GUID}"
# Een Web Site heeft geen projectbestand; zijn verwijzingen staan hier als
#   ProjectReferences = "{GUID}|Naam.dll;..."
# en de bouwvolgorde in ProjectSection(ProjectDependencies) als "{GUID} = {GUID}".
function leessln(s,   sd, r, f, type, nm, p, g, k, cur, sect, v, n, items, j, t, b) {
  sd = mapvan(s); cur = 0; sect = ""; RS = "\n"
  while ((getline r < s) > 0) {
    gsub(/\0/, "", r); sub(/\r$/, "", r)
    if (r ~ /^Project\(/) {
      split(r, f, "\"")
      type = toupper(f[2]); nm = f[4]; p = f[6]; g = toupper(f[8]); cur = 0; sect = ""
      if (index(type, SLNMAP)) continue
      if (index(type, WEBSITE)) {
        if (p !~ /^[A-Za-z]:[\\\/]/ && p !~ /^[A-Za-z]+:\/\//) p = norm(onder(sd, p))
        sub(/[\\\/]+$/, "", p)
        cur = nieuwsite(p, nm)
      } else {
        p = norm(onder(sd, p)); k = tolower(p)
        if (!(k in idx)) { waarschuw("slnmist", basis(s) ": " p); continue }
        cur = idx[k]
      }
      if (g != "") guid[s, g] = cur
      lid(cur, s)
      continue
    }
    if (r ~ /^EndProject[ \t]*$/) { cur = 0; sect = ""; continue }
    if (!cur) continue
    if (r ~ /ProjectSection\(ProjectDependencies\)/) { sect = "dep"; continue }
    if (r ~ /EndProjectSection/) { sect = ""; continue }
    if (sect == "dep") {
      if (match(r, /\{[0-9A-Fa-f-]+\}/)) slnruw(s, cur, toupper(substr(r, RSTART, RLENGTH)), "", "")
      continue
    }
    if (r ~ /^[ \t]*ProjectReferences[ \t]*=/) {
      v = r; sub(/^[^"]*"/, "", v); sub(/"[^"]*$/, "", v)
      n = split(v, items, ";")
      for (j = 1; j <= n; j++) {
        t = trim(items[j]); if (t == "") continue
        b = index(t, "|")
        if (b) slnruw(s, cur, toupper(substr(t, 1, b - 1)), substr(t, b + 1), "")
        else slnruw(s, cur, toupper(t), "", "")
      }
    }
  }
  close(s)
}

# Een .slnx lezen (XML): <Project Path="..."> met eventueel <BuildDependency Project="..."/>.
function leesslnx(s,   sd, r, tag, gt, open, zelf, v, k, cur, incom) {
  sd = mapvan(s); cur = 0; incom = 0; RS = "<"
  while ((getline r < s) > 0) {
    gsub(/\0/, "", r)
    if (incom) { if (index(r, "-->")) incom = 0; continue }
    if (substr(r, 1, 3) == "!--") { if (!index(r, "-->")) incom = 1; continue }
    if (!match(r, /^\/?[A-Za-z_][A-Za-z0-9_.:-]*/)) continue
    tag = tolower(substr(r, 1, RLENGTH))
    gt = index(r, ">"); open = gt ? substr(r, 1, gt - 1) : r
    zelf = (open ~ /\/[ \t\r\n]*$/)
    if (tag == "project") {
      cur = 0; v = attr(open, "path")
      if (v == "") continue
      v = norm(onder(sd, v)); k = tolower(v)
      if (!(k in idx)) { waarschuw("slnmist", basis(s) ": " v); continue }
      lid(idx[k], s)
      if (!zelf) cur = idx[k]
    }
    else if (tag == "/project") cur = 0
    else if (tag == "builddependency" && cur) {
      v = attr(open, "project")
      if (v != "") slnruw(s, cur, "", "", norm(onder(sd, v)))
    }
  }
  close(s); RS = "\n"
}

function naamistest(n) {
  n = tolower(n)
  return n ~ /(^|[._])((unit|integration|functional|acceptance|component|system|api|ui|e2e)[._]?)?tests?$/ \
      || n ~ /[a-z]tests$/ || n ~ /(^|[._])specs?$/
}

function bepaalsoort(   i, s, g, e, r, v) {
  for (r = 1; r <= R; r++) {
    v = tolower(rwaarde[r]); sub(/,.*/, "", v); v = trim(v)
    if (rsoort[r] == "nuget" && v ~ /^(microsoft\.net\.test\.sdk|xunit|xunit\.v3|xunit\.core|nunit|mstest|mstest\.testframework)$/) test[rvan[r]] = 1
    if (rsoort[r] == "dll" && v ~ /^(microsoft\.visualstudio\.qualitytools\.unittestframework|nunit\.framework|xunit|xunit\.core)$/) test[rvan[r]] = 1
  }
  for (i = 1; i <= N; i++) {
    s = tolower(sdk[i]); g = guids[i]; e = ext[i]
    if (site[i]) soort[i] = "web"
    else if (e != "csproj" && e != "vbproj" && e != "fsproj") soort[i] = e
    else if (test[i] || s ~ /^mstest\.sdk/ || index(g, "3AC096D0-A1C2-E12C-1390-A8335801FDAB") || naamistest(naam[i])) soort[i] = "test"
    else if (s ~ /^microsoft\.net\.sdk\.(web|blazorwebassembly)/ || index(g, "349C5851-65DF-11DA-9384-00065B846F21")) soort[i] = "web"
    else if (uittype[i] ~ /^(exe|winexe|appcontainerexe)$/ || s ~ /^microsoft\.net\.sdk\.worker/ || functions[i]) soort[i] = "app"
    else soort[i] = "lib"
  }
}

# Unieke naam om te tonen: de projectnaam, met de map erbij als die naam vaker voorkomt.
function toonnamen(   i, k, j, x, kx, d) {
  for (i = 1; i <= N; i++) aantalnaam[tolower(naam[i])]++
  for (i = 1; i <= N; i++) {
    toon[i] = naam[i]
    if (aantalnaam[tolower(naam[i])] > 1) {
      d = site[i] ? pad[i] : mapvan(pad[i])
      toon[i] = naam[i] " (" (d == "" ? "." : d) ")"
    }
  }
  # Volgorde op naam, voor alle lijsten.
  for (i = 1; i <= N; i++) orde[i] = i
  for (i = 2; i <= N; i++) {
    x = orde[i]; kx = tolower(toon[x])
    for (j = i - 1; j >= 1 && tolower(toon[orde[j]]) > kx; j--) orde[j + 1] = orde[j]
    orde[j + 1] = x
  }
  for (k = 1; k <= N; k++) rang[orde[k]] = k
}

# Welk project bouwt welke dll, en welk NuGet-pakket. De dll heet naar <AssemblyName>,
# en als dat er niet staat naar het projectbestand, niet naar de map.
function woordenboeken(   i, a, p, k, j, l) {
  for (i = 1; i <= N; i++) {
    if (site[i] || ext[i] !~ /^(cs|vb|fs|vcx)proj$/) continue
    a = asmruw[i]
    gsub(/\$\([Mm][Ss][Bb]uild[Pp]roject[Nn]ame\)/, naam[i], a)
    if (index(a, "$(")) { waarschuw("asmvar", pad[i] ": " a); a = "" }
    if (a == "") a = naam[i]
    asm[i] = a
    p = pkgruw[i]
    gsub(/\$\([Aa]ssembly[Nn]ame\)/, a, p)
    if (p == "" || index(p, "$(")) p = a
    pkg[i] = p
    k = tolower(a); nasm[k]++; asmkand[k, nasm[k]] = i
    k = tolower(p); npkg[k]++; pkgkand[k, npkg[k]] = i
  }
  for (k in nasm) if (nasm[k] > 1) {
    l = ""
    for (j = 1; j <= nasm[k]; j++) l = l (j > 1 ? ", " : "") pad[asmkand[k, j]]
    waarschuw("dubbel", asm[asmkand[k, 1]] ".dll: " l)
  }
}

# Het project dat dll a bouwt. Bouwen er meer projecten een dll met die naam, kies dan
# het project waar de HintPath in wijst, anders het eerste.
function kies(a, hint,   j, d) {
  if (!(a in nasm)) return 0
  if (nasm[a] > 1 && hint != "")
    for (j = 1; j <= nasm[a]; j++) {
      d = tolower(mapvan(pad[asmkand[a, j]]))
      if (d == "" || index(tolower(hint), d "/") == 1) return asmkand[a, j]
    }
  return asmkand[a, 1]
}

# Pad uit een projectbestand, relatief aan de map van dat project. Geeft "" bij een
# MSBuild-variabele die we niet kunnen invullen. $(SolutionDir) = de solution-map.
function padvan(d, v,   x, lx) {
  x = v; lx = tolower(x)
  if (index(lx, "$(solutiondir)") == 1) { x = substr(x, 15); d = "" }
  else if (match(lx, /^\$\((msbuildprojectdirectory|msbuildthisfiledirectory|projectdir)\)/)) x = substr(x, RLENGTH + 1)
  if (index(x, "$(")) return ""
  if (x ~ /^[A-Za-z]:[\\\/]/ || x ~ /^[\\\/]/) return norm(x)
  return norm(onder(d, x))
}

function verbind(a, b, s, info,   k) {
  if (a == b) return
  k = a SUBSEP b
  if (k in rel) { if (prio[s] < prio[rel[k]]) { rel[k] = s; rinfo[k] = info } return }
  rel[k] = s; rinfo[k] = info
  uitn[a]++; uitl[a, uitn[a]] = b
  inn[b]++
}
function volg(a, b) { return rel[a, b] != "nuget" }

function losop(r,   i, s, v, h, d, doel, k, a, j) {
  i = rvan[r]; s = rsoort[r]; v = rwaarde[r]; h = rhint[r]; d = mapvan(pad[i])
  if (s == "project" || s == "shared") {
    doel = padvan(d, v)
    if (doel == "") { waarschuw("var", pad[i] " -> " v); return }
    if (s == "shared") sub(/\.[Pp][Rr][Oo][Jj][Ii][Tt][Ee][Mm][Ss]$/, ".shproj", doel)
    k = tolower(doel)
    if (k in idx) { verbind(i, idx[k], s, ""); return }
    waarschuw(bestaat(doel) ? "buiten" : "mist", pad[i] " -> " doel)
    return
  }
  if (s == "dll") {
    a = tolower(v); sub(/,.*/, "", a); a = trim(a); sub(/\.(dll|exe)$/, "", a)
    h = h == "" ? "" : padvan(d, h)
    j = kies(a, h)
    if (!j && h != "") j = kies(tolower(zonderext(basis(h))), h)
    if (!j) {
      if (tolower(h) ~ /(^|\/)(bin|obj)\//) waarschuw("binmist", pad[i] " -> " h)
      return
    }
    if (j == i) return
    if (tolower(h) ~ /(^|\/)packages\//) { verbind(i, j, "nuget", h); return }
    verbind(i, j, "dll", h)
    waarschuw("dll", toon[i] " -> " toon[j] (h == "" ? "" : " (" h ")"))
    return
  }
  if (s == "nuget") {
    a = tolower(v)
    if (a in npkg) verbind(i, pkgkand[a, 1], "nuget", "PackageReference")
  }
}

function losopsln(r,   s, i, j, k) {
  s = srsln[r]; i = srvan[r]; j = 0
  if (srpad[r] != "") {
    k = tolower(srpad[r])
    if (k in idx) j = idx[k]
  } else if ((s, srguid[r]) in guid) j = guid[s, srguid[r]]
  else if (srdll[r] != "") j = kies(tolower(zonderext(srdll[r])), "")
  if (j) verbind(i, j, "sln", "")
  else waarschuw("slnguid", basis(s) ": " toon[i] " -> " (srpad[r] != "" ? srpad[r] : srguid[r] (srdll[r] == "" ? "" : "|" srdll[r])))
}

# Bereik per project (getrapt, zonder de NuGet-randen), de laag en de cycli.
function bereken(   s, j, c, x, qh, qt, n, m, ronde, veranderd, l, k) {
  for (s = 1; s <= N; s++) {
    qt = 0
    for (j = 1; j <= uitn[s]; j++) {
      c = uitl[s, j]
      if (volg(s, c) && !((s, c) in bereik)) { bereik[s, c] = 1; q[++qt] = c }
    }
    for (qh = 1; qh <= qt; qh++) {
      x = q[qh]
      for (j = 1; j <= uitn[x]; j++) {
        c = uitl[x, j]
        if (volg(x, c) && !((s, c) in bereik)) { bereik[s, c] = 1; q[++qt] = c }
      }
    }
    bn[s] = qt; for (j = 1; j <= qt; j++) bl[s, j] = q[j]
  }
  # Totaal = de directe afhankelijkheden (ook NuGet) plus alles wat getrapt bereikbaar is.
  for (n = 1; n <= N; n++) {
    for (j = 1; j <= uitn[n]; j++) zet(n, uitl[n, j])
    for (j = 1; j <= bn[n]; j++) if (bl[n, j] != n) zet(n, bl[n, j])
    incyc[n] = ((n, n) in bereik)
  }
  # Laag: langste pad naar beneden. Randen binnen een cyclus tellen niet mee.
  for (n = 1; n <= N; n++) laag[n] = 0
  ronde = 0
  do {
    veranderd = 0
    for (n = 1; n <= N; n++) for (j = 1; j <= uitn[n]; j++) {
      c = uitl[n, j]
      if (!volg(n, c) || ((c, n) in bereik)) continue
      if (laag[c] + 1 > laag[n]) { laag[n] = laag[c] + 1; veranderd = 1 }
    }
  } while (veranderd && ++ronde <= N)
  # Cycli: groepen projecten die elkaar (getrapt) gebruiken.
  for (k = 1; k <= N; k++) {
    n = orde[k]
    if (!incyc[n] || ingroep[n]) continue
    l = ""
    for (j = 1; j <= N; j++) {
      m = orde[j]
      if (((n, m) in bereik) && ((m, n) in bereik)) { ingroep[m] = 1; l = l (l == "" ? "" : ", ") toon[m] }
    }
    waarschuw("cyclus", l)
  }
}
function zet(n, m) {
  if ((n, m) in tot) return
  tot[n, m] = 1; totn[n]++
  gebr[m, n] = 1; gebrn[m]++
}

# Jokerteken (*, ?) naar een reguliere expressie.
function patroon(p,   i, c, re) {
  re = "^"
  for (i = 1; i <= length(p); i++) {
    c = substr(p, i, 1)
    if (c == "*") re = re ".*"
    else if (c == "?") re = re "."
    else if (c == "^") re = re "\\^"
    else if (index(".[]()+{}|$", c)) re = re "[" c "]"
    else re = re c
  }
  return re "$"
}

function houden(   p, re, i, hits, j, c, n, lp) {
  RS = "\n"
  while ((getline p < houdlijst) > 0) {
    if (p == "") continue
    NH++; lp = tolower(p); gsub(/\\/, "/", lp); sub(/\/+$/, "", lp)
    re = patroon(lp); hits = 0
    for (i = 1; i <= N; i++)
      if (tolower(naam[i]) ~ re || tolower(toon[i]) ~ re || tolower(asm[i]) ~ re || sleutel[i] ~ re ||
          (!site[i] && tolower(mapvan(pad[i])) ~ re) || tolower(basis(mapvan(pad[i]))) ~ re) { houd[i] = 1; hits++ }
    if (!hits) waarschuw("houd", p)
  }
  close(houdlijst)
  for (i = 1; i <= N; i++) if (houd[i]) {
    nodig[i] = 1
    for (j = 1; j <= bn[i]; j++) nodig[bl[i, j]] = 1
  }
  for (n = 1; n <= N; n++) {
    if (!nodig[n]) continue
    for (j = 1; j <= uitn[n]; j++) { c = uitl[n, j]; if (!nodig[c] && !volg(n, c)) alspakket[c] = 1 }
  }
  # Een test die alleen te houden projecten raakt, hoort er ook bij.
  for (n = 1; n <= N; n++) {
    if (nodig[n] || soort[n] != "test" || !uitn[n]) continue
    testbij[n] = 1
    for (j = 1; j <= uitn[n]; j++) { c = uitl[n, j]; if (volg(n, c) && !nodig[c]) testbij[n] = 0 }
  }
}

# Lijst van namen, met komma's, afgebroken op breedte; vervolgregels springen in.
function rij(prefix, items, breedte,   n, a, i, r, insp, uitv, leeg, stuk) {
  n = split(items, a, SUBSEP); insp = spaties(length(prefix))
  r = prefix; leeg = 1; uitv = ""
  for (i = 1; i <= n; i++) {
    stuk = a[i] (i < n ? "," : "")
    if (!leeg && length(r) + 1 + length(stuk) > breedte) { uitv = uitv r "\n"; r = insp; leeg = 1 }
    r = r (leeg ? "" : " ") stuk; leeg = 0
  }
  return uitv r
}
function plus(l, x) { return l == "" ? x : l SUBSEP x }
function telling(l,   a) { return l == "" ? 0 : split(l, a, SUBSEP) }
function lijstblok(titel, l) {
  if (l == "") { regel(titel ": geen"); return }
  regel(titel " (" telling(l) "):")
  regel(rij("  ", l, 100))
}

function schrijf(   i, k, n, m, s, l, w, f, y, j, c, sl, ws, wn, cat, titel, o2, srt, nsrt, regels, via, vn, t, info, kinden, groep) {
  printf "" > uit
  regel("Afhankelijkheden tussen .NET-projecten")
  regel(streep(38))
  regel("Solution-map:  " map)
  sl = ""; for (k = 1; k <= NSLN; k++) sl = sl (k > 1 ? ", " : "") slnnaam[k]
  regel("Solutions:     " (sl == "" ? "geen .sln gevonden" : sl))
  regel("Gemaakt:       " datum)
  for (i = 1; i <= N; i++) aantalsoort[soort[i]]++
  nsrt = 0; for (s in aantalsoort) srt[++nsrt] = s
  for (i = 2; i <= nsrt; i++) {
    y = srt[i]
    for (j = i - 1; j >= 1 && (aantalsoort[y] > aantalsoort[srt[j]] || (aantalsoort[y] == aantalsoort[srt[j]] && y < srt[j])); j--) srt[j + 1] = srt[j]
    srt[j + 1] = y
  }
  l = ""; for (i = 1; i <= nsrt; i++) l = l (i > 1 ? ", " : "") aantalsoort[srt[i]] " " srt[i]
  regel("Projecten:     " N (N ? " (" l ")" : ""))
  t = 0; for (k in rel) { t++; aantalrand[rel[k]]++ }
  l = ""; split("project shared dll sln nuget", kinden, " ")
  for (i = 1; i <= 5; i++) if (aantalrand[kinden[i]]) l = l (l == "" ? "" : ", ") aantalrand[kinden[i]] " " kinden[i]
  regel("Verwijzingen:  " t " tussen deze projecten" (t ? " (" l ")" : ""))

  kop("Leeswijzer")
  regel("Soort    lib = bibliotheek; app = exe, service of Azure Functions; web = webapplicatie")
  regel("         of Web Site; test = testproject; anders de extensie (sqlproj, esproj, ...).")
  regel("Laag     0 = hangt van geen ander project af; anders 1 hoger dan zijn hoogste")
  regel("         afhankelijkheid. Alles waar een project van afhangt, zit in een lagere laag.")
  regel("         Bevriezen (bijvoorbeeld als NuGet-pakket) kan dus van onderaf.")
  regel("Hoe      project  <ProjectReference> in het projectbestand")
  regel("         dll      <Reference> naar de dll die een project uit deze map bouwt")
  regel("         shared   shared project (<Import> van een .projitems)")
  regel("         sln      alleen in de .sln: verwijzing van een Web Site, of de bouwvolgorde")
  regel("         nuget    als NuGet-pakket (PackageReference of een dll uit packages/); dat is")
  regel("                  een vaste versie, niet de broncode, en wordt niet verder gevolgd")
  regel("Indirect afhankelijkheden van afhankelijkheden (getrapt), met erachter via welke")
  regel("         directe afhankelijkheid ze binnenkomen.")
  regel("Let op   Wat via reflectie, plugins, configuratie of DI-scanning geladen wordt, of")
  regel("         vanuit een andere repository wordt gebruikt, ziet dit script niet.")

  # Waarschuwingen, per soort, gesorteerd.
  split("cyclus mist buiten var slnmist slnguid dll binmist dubbel asmvar leeg houd", cat, " ")
  titel["cyclus"] = "Cycli: deze projecten hangen via elkaar van zichzelf af"
  titel["mist"] = "Verwijzing naar een projectbestand dat niet bestaat"
  titel["buiten"] = "Verwijzing naar een project buiten de solution-map (niet meegenomen)"
  titel["var"] = "Verwijzing met een MSBuild-variabele die het script niet kan invullen"
  titel["slnmist"] = "Staat in een .sln maar niet op schijf"
  titel["slnguid"] = "Verwijzing in een .sln naar een onbekend project"
  titel["dll"] = "Verwijst naar de dll van een project uit deze map in plaats van naar het project zelf (liever een ProjectReference; nu is de bouwvolgorde niet gegarandeerd)"
  titel["binmist"] = "Verwijst naar een dll in de bin- of obj-map van een project dat niet gevonden is"
  titel["dubbel"] = "Meer projecten bouwen een dll met dezelfde naam"
  titel["asmvar"] = "AssemblyName met een variabele; aangenomen is de naam van het projectbestand"
  titel["leeg"] = "Geen MSBuild-XML gevonden; niet gelezen"
  titel["houd"] = "--houd: geen project gevonden voor"
  kop("Waarschuwingen (" W ")")
  if (!W) regel("geen")
  for (c = 1; c <= 12; c++) {
    n = 0
    for (k = 1; k <= W; k++) if (wsoort[k] == cat[c]) regels[++n] = wtekst[k]
    if (!n) continue
    for (i = 2; i <= n; i++) { y = regels[i]; for (j = i - 1; j >= 1 && tolower(regels[j]) > tolower(y); j--) regels[j + 1] = regels[j]; regels[j + 1] = y }
    regel(""); regel(titel[cat[c]] " (" n "):")
    for (i = 1; i <= n; i++) regel("  " regels[i])
  }

  # Overzicht, per laag en dan op naam.
  for (i = 1; i <= N; i++) o2[i] = orde[i]
  for (i = 2; i <= N; i++) {
    y = o2[i]
    for (j = i - 1; j >= 1 && (laag[o2[j]] > laag[y] || (laag[o2[j]] == laag[y] && rang[o2[j]] > rang[y])); j--) o2[j + 1] = o2[j]
    o2[j + 1] = y
  }
  kop("Overzicht (per laag, dan op naam)")
  regel("Afh = hangt direct af van, Afh* = direct plus indirect;")
  regel("Gebr = direct gebruikt door, Gebr* = direct plus indirect.")
  regel("")
  wn = length("Project"); ws = length("Soort")
  for (i = 1; i <= N; i++) { if (length(toon[i]) > wn) wn = length(toon[i]); if (length(soort[i]) > ws) ws = length(soort[i]) }
  f = "%-" wn "s  %-" ws "s  %4s  %4s  %4s  %4s  %5s  %s\n"
  printf f, "Project", "Soort", "Laag", "Afh", "Afh*", "Gebr", "Gebr*", ".sln" > uit
  printf f, streep(wn), streep(ws), "----", "----", "----", "----", "-----", "----" > uit
  for (k = 1; k <= N; k++) {
    n = o2[k]
    printf f, toon[n], soort[n], laag[n], uitn[n] + 0, totn[n] + 0, inn[n] + 0, gebrn[n] + 0, \
      (NSLN ? (insln[n] != "" ? "ja" : "nee") : "-") > uit
  }

  # Door niemand gebruikt.
  split("", groep)
  for (k = 1; k <= N; k++) {
    n = orde[k]; s = soort[n]
    if (inn[n]) continue
    c = (s == "lib" || s == "shproj") ? 1 : (s == "app" || s == "web") ? 2 : (s == "test") ? 3 : 4
    groep[c] = plus(groep[c], toon[n])
  }
  kop("Door geen ander project gebruikt (" telling(groep[1]) + telling(groep[2]) + telling(groep[3]) + telling(groep[4]) ")")
  regel("Applicaties, websites en tests horen hier: die staan bovenaan. Een bibliotheek die")
  regel("niemand gebruikt, is een kandidaat om te verwijderen; lees eerst 'Let op' in de leeswijzer.")
  regel(""); lijstblok("Bibliotheken", groep[1])
  regel(""); lijstblok("Applicaties en websites", groep[2])
  regel(""); lijstblok("Tests", groep[3])
  if (groep[4] != "") { regel(""); lijstblok("Overig", groep[4]) }

  if (NSLN) {
    split("", groep)
    for (k = 1; k <= N; k++) {
      n = orde[k]
      if (insln[n] != "") continue
      # 1 = een project in een .sln hangt (getrapt) van de broncode af; 2 = alleen als
      # NuGet-pakket; 3 = geen enkel project in een .sln gebruikt het.
      c = 3
      for (j = 1; j <= N; j++) {
        m = orde[j]
        if (insln[m] == "") continue
        if ((m, n) in bereik) { c = 1; break }
        if ((n, m) in gebr) c = 2
      }
      groep[c] = plus(groep[c], toon[n])
    }
    kop("In geen enkele .sln (" telling(groep[1]) + telling(groep[2]) + telling(groep[3]) ")")
    regel("Deze projectbestanden staan op schijf, maar niet in een van de solutions hierboven.")
    regel("")
    lijstblok("Wel nodig voor een project dat in een .sln staat (verborgen afhankelijkheid)", groep[1])
    regel("")
    lijstblok("Alleen als NuGet-pakket gebruikt door een project in een .sln", groep[2])
    regel("")
    lijstblok("Niet gebruikt door een project in een .sln (kandidaat om te verwijderen)", groep[3])
  }

  if (NH) {
    kop("Te houden (--houd)")
    regel("Nodig is: wat je opgeeft plus alles waar dat getrapt van afhangt, behalve via NuGet.")
    split("", groep)
    for (k = 1; k <= N; k++) {
      n = orde[k]
      c = houd[n] ? 1 : nodig[n] ? 2 : testbij[n] ? 3 : alspakket[n] ? 4 : 5
      groep[c] = plus(groep[c], toon[n])
    }
    regel(""); lijstblok("Opgegeven", groep[1])
    regel(""); lijstblok("Ook nodig, omdat de opgegeven projecten ervan afhangen", groep[2])
    regel(""); lijstblok("Tests die alleen projecten raken die je houdt (houd ze erbij)", groep[3])
    regel(""); lijstblok("Alleen als NuGet-pakket nodig, niet als project in de solution", groep[4])
    regel(""); lijstblok("Niet nodig: kandidaat om uit de solution te halen", groep[5])
  }

  kop("Per project (op naam)")
  for (k = 1; k <= N; k++) {
    n = orde[k]
    regel("")
    regel(toon[n] "  (" soort[n] ", laag " laag[n] ")")
    regel((site[n] ? "  map:     " : "  bestand: ") pad[n])
    if (asm[n] != "" && tolower(asm[n]) != tolower(naam[n])) regel("  dll:     " asm[n] ".dll")
    if (NSLN) regel("  in:      " (insln[n] != "" ? insln[n] : "geen .sln"))
    if (houd[n]) regel("  houden:  opgegeven met --houd")
    else if (NH) regel("  houden:  " (nodig[n] ? "nodig" : testbij[n] ? "test bij wat je houdt" : alspakket[n] ? "alleen als NuGet-pakket" : "niet nodig"))

    # Directe afhankelijkheden, met hoe.
    w = 0; t = 0
    for (j = 1; j <= N; j++) { m = orde[j]; if ((n, m) in rel) { t++; if (length(toon[m]) > w) w = length(toon[m]) } }
    if (!t) regel("  hangt direct af van: niets")
    else {
      regel("  hangt direct af van (" t "):")
      for (j = 1; j <= N; j++) {
        m = orde[j]
        if (!((n, m) in rel)) continue
        info = rinfo[n, m]
        regel(sprintf("    %-" w "s  %s", toon[m], info == "" ? rel[n, m] : sprintf("%-7s  %s", rel[n, m], info)))
      }
    }

    # Indirecte afhankelijkheden, met via welke directe ze binnenkomen.
    split("", via); vn = 0; w = 0
    for (j = 1; j <= N; j++) {
      c = orde[j]
      if (!((n, c) in rel) || !volg(n, c)) continue
      for (i = 1; i <= bn[c]; i++) {
        m = bl[c, i]
        if (m == n || ((n, m) in rel)) continue
        via[m] = plus(via[m], toon[c])
      }
    }
    for (j = 1; j <= N; j++) { m = orde[j]; if (m in via) { vn++; if (length(toon[m]) > w) w = length(toon[m]) } }
    if (!vn) regel("  hangt indirect af van: niets")
    else {
      regel("  hangt indirect af van (" vn "):")
      for (j = 1; j <= N; j++) {
        m = orde[j]
        if (m in via) regel(rij(sprintf("    %-" w "s  via ", toon[m]), via[m], 100))
      }
    }

    l = ""; for (j = 1; j <= N; j++) { m = orde[j]; if ((m, n) in rel) l = plus(l, toon[m]) }
    if (l == "") regel("  direct gebruikt door: niemand")
    else { regel("  direct gebruikt door (" telling(l) "):"); regel(rij("    ", l, 100)) }
    l = ""; for (j = 1; j <= N; j++) { m = orde[j]; if ((n, m) in gebr) l = plus(l, toon[m]) }
    if (l == "") regel("  totaal gebruikt door: niemand")
    else { regel("  totaal gebruikt door (" telling(l) "):"); regel(rij("    ", l, 100)) }
    if (incyc[n]) {
      l = ""; for (j = 1; j <= N; j++) { m = orde[j]; if (m != n && ((n, m) in bereik) && ((m, n) in bereik)) l = plus(l, toon[m]) }
      regel(rij("  in een cyclus met: ", l, 100))
    }
  }
  close(uit)
}

BEGIN {
  lijst = ENVIRON["FD_PROJECTEN"]; slnlijst = ENVIRON["FD_SLNS"]; houdlijst = ENVIRON["FD_HOUD"]
  uit = ENVIRON["FD_UIT"]; map = ENVIRON["FD_MAP"]; datum = ENVIRON["FD_DATUM"]
  WEBSITE = "E24C65DC-7377-472B-9ABA-BC803B73C61A"
  SLNMAP = "2150E333-8FDC-42A3-9474-1A3956D46DE8"
  prio["project"] = 1; prio["shared"] = 2; prio["dll"] = 3; prio["sln"] = 4; prio["nuget"] = 5
  N = 0; R = 0; SR = 0; W = 0; NSLN = 0; NH = 0

  RS = "\n"
  while ((getline f < lijst) > 0) if (f != "") nieuw(norm(f))
  close(lijst)
  NP = N
  for (i = 1; i <= NP; i++) leesproject(i)

  RS = "\n"
  while ((getline f < slnlijst) > 0) if (f != "") slnnaam[++NSLN] = norm(f)
  close(slnlijst)
  for (k = 1; k <= NSLN; k++) {
    if (tolower(slnnaam[k]) ~ /\.slnx$/) leesslnx(slnnaam[k])
    else leessln(slnnaam[k])
  }

  toonnamen()
  bepaalsoort()
  woordenboeken()
  for (r = 1; r <= R; r++) losop(r)
  for (r = 1; r <= SR; r++) losopsln(r)
  bereken()
  houden()
  schrijf()

  # Korte samenvatting op het scherm.
  t = 0; for (k in rel) t++
  printf "%d projecten, %d verwijzingen tussen die projecten, %d waarschuwingen.\n", N, t, W
  a = 0; b = 0
  for (i = 1; i <= N; i++) if (!inn[i] && (soort[i] == "lib" || soort[i] == "shproj")) a++
  for (i = 1; i <= N; i++) if (incyc[i]) b++
  printf "Bibliotheken die door geen ander project gebruikt worden: %d.%s\n", a, b ? " Projecten in een cyclus: " b "." : ""
  if (NH) {
    a = 0; b = 0; c = 0; d = 0
    for (i = 1; i <= N; i++) { if (houd[i]) a++; else if (nodig[i]) b++; else if (testbij[i]) c++; else d++ }
    printf "Te houden: %d opgegeven, %d ook nodig, %d tests erbij; %d niet nodig.\n", a, b, c, d
  }
  print "Resultaat: " uit
}
AWK

FD_PROJECTEN="$tmp/projecten" FD_SLNS="$tmp/slns" FD_HOUD="$tmp/houd" FD_UIT="$uit" \
FD_MAP="$(winpad "$(pwd)")" FD_DATUM="$(date '+%Y-%m-%d %H:%M')" LC_ALL=C \
  "$(command -v gawk || command -v awk)" "$programma" </dev/null
