#!/usr/bin/env bash
# Werkt gitTooling bij met git pull. Alleen als er iets nieuws is binnengekomen,
# draait installeer.sh opnieuw. De alias gpi roept dit script aan en herlaadt
# daarna altijd ~/.bashrc; dat kan een script niet zelf voor je shell doen.
#
# Gebruik: gpi (of: bash bijwerken.sh && source ~/.bashrc)

# Alles tussen { } wordt eerst helemaal ingelezen. Zo gaat het ook goed als
# git pull dit bestand vervangt terwijl het draait.
{
  set -euo pipefail
  map=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

  voor=$(git -C "$map" rev-parse HEAD)
  git -C "$map" pull --ff-only
  na=$(git -C "$map" rev-parse HEAD)

  if [[ $voor == "$na" ]]; then
    echo "Niets nieuws; installeer.sh hoeft niet opnieuw."
  else
    bash "$map/installeer.sh"
  fi
  exit
}
