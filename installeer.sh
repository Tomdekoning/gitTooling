#!/usr/bin/env bash
# Zet de aliassen git-analyse, git-analyze en gla in ~/.bashrc, zodat je het
# script vanuit elke map kunt aanroepen. Het script blijft in deze map staan: na een git pull hier gebruik je
# meteen de nieuwe versie. Opnieuw draaien kan geen kwaad, bijvoorbeeld als je
# deze map hebt verplaatst.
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
regel="alias git-analyse=$q git-analyze=$q gla=$q  $markering"

# Eventuele oude regel weghalen en de nieuwe toevoegen.
touch "$rc"
tijdelijk=$(mktemp)
grep -v -F "$markering" "$rc" > "$tijdelijk" || true
echo "$regel" >> "$tijdelijk"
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
echo "  $regel"
echo
echo "Open een nieuw Git Bash-venster of typ: source ~/.bashrc"
echo "Daarna werken git-analyse, git-analyze en gla in elke map."
