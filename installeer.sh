#!/usr/bin/env bash
# Zet de aliassen voor gitTooling in ~/.bashrc:
#   git-analyse, git-analyze, gla   het analysescript, vanuit elke map
#   gca                             committers per map (git-committers.sh)
#   fnet                            alle .NET-projecten onder de huidige map vinden
#   fdeps                           afhankelijkheden tussen die projecten, direct en getrapt
#   fsolution                       een snelle fast.sln met alleen wat een project nodig heeft
#   fpdb                            welke projecten geen pdb krijgen (nodig voor code coverage),
#                                   met per project het script dat het oplost:
#   fpdb-props, fpdb-import,        de stappen uit dat advies (map pdb/)
#   fpdb-keten, fpdb-project
#   fpdb-meet                       met MSBuild meten of elk project een pdb krijgt
#   gpi                             gitTooling bijwerken (bijwerken.sh): git pull,
#                                   alleen bij iets nieuws dit script opnieuw,
#                                   en daarna altijd de aliassen herladen
# De scripts blijven in deze map staan; de aliassen verwijzen hiernaar.
# Opnieuw draaien kan geen kwaad, bijvoorbeeld als je deze map hebt verplaatst.
#
# Gebruik: bash installeer.sh

set -euo pipefail

map=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
rc="$HOME/.bashrc"
markering='# gitTooling: git-analyse'

# Twee keer quoten: bash haalt de quotes weg bij het inlezen van de alias en
# leest de waarde opnieuw bij het aanroepen. Zo werkt ook een pad met spaties.
pad=$(printf '%q' "$map/git-analyse.sh")
q=$(printf '%q' "$pad")
analyse="alias git-analyse=$q git-analyze=$q gla=$q  $markering"
gca="alias gca=$(printf '%q' "$(printf '%q' "$map/git-committers.sh")")  $markering"
fnet="alias fnet=$(printf '%q' "$(printf '%q' "$map/fnet.sh")")  $markering"
fdeps="alias fdeps=$(printf '%q' "$(printf '%q' "$map/fdeps.sh")")  $markering"
fsolution="alias fsolution=$(printf '%q' "$(printf '%q' "$map/fsolution.sh")")  $markering"
pdb=()
for s in fpdb fpdb-props fpdb-import fpdb-keten fpdb-project fpdb-meet; do
  pdb+=("alias $s=$(printf '%q' "$(printf '%q' "$map/pdb/$s.sh")")  $markering")
done

bijwerken="bash $(printf '%q' "$map/bijwerken.sh"); source ~/.bashrc"
case $bijwerken in
  *\'*) bijwerken=$(printf '%q' "$bijwerken") ;;
  *)    bijwerken="'$bijwerken'" ;;
esac
gpi="alias gpi=$bijwerken  $markering"

# Oude regels weghalen en de nieuwe toevoegen.
touch "$rc"
tijdelijk=$(mktemp)
grep -v -F "$markering" "$rc" > "$tijdelijk" || true
printf '%s\n' "$analyse" "$gca" "$fnet" "$fdeps" "$fsolution" "${pdb[@]}" "$gpi" >> "$tijdelijk"
cat "$tijdelijk" > "$rc"
rm -f "$tijdelijk"

# Git Bash start als login-shell en leest dan ~/.bash_profile, niet ~/.bashrc.
# Is er nog geen profiel, maak er dan een dat ~/.bashrc laadt.
if [[ ! -e $HOME/.bash_profile && ! -e $HOME/.bash_login && ! -e $HOME/.profile ]]; then
  printf '%s\n' '# Aangemaakt door gitTooling/installeer.sh: laad ~/.bashrc ook in een login-shell.' \
    'test -f ~/.bashrc && . ~/.bashrc' > "$HOME/.bash_profile"
  echo "~/.bash_profile aangemaakt, zodat ~/.bashrc geladen wordt."
fi

echo "Aliassen staan in $rc:"
echo "  $analyse"
echo "  $gca"
echo "  $fnet"
echo "  $fdeps"
echo "  $fsolution"
for a in "${pdb[@]}"; do echo "  $a"; done
echo "  $gpi"
echo
echo "Laad ze met een nieuw Git Bash-venster of met: source ~/.bashrc (gpi doet dat zelf)."
echo "Daarna werken gla (git-analyse, git-analyze), gca, fnet, fdeps, fsolution en fpdb (met fpdb-project, fpdb-props,"
echo "fpdb-import, fpdb-keten en fpdb-meet) in elke map, en werk je gitTooling bij met gpi."
