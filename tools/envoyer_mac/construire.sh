#!/bin/sh
# Assemble src/ en un seul fichier : Envoyer_E60.command
cd "$(dirname "$0")" || exit 1
{ sed '/^@@MOTEUR@@$/,$d' src/lanceur.zsh; cat src/logique.js src/mac.js; sed '1,/^@@MOTEUR@@$/d' src/lanceur.zsh; } > Envoyer_E60.command
chmod +x Envoyer_E60.command
