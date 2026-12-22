#!/bin/sh
# Assemble src/ en un seul fichier : Convertir_Notes_E60.command
cd "$(dirname "$0")" || exit 1
{ sed '/^@@MOTEUR@@$/,$d' src/lanceur.zsh; cat src/logique.js src/mac.js; sed '1,/^@@MOTEUR@@$/d' src/lanceur.zsh; } > Convertir_Notes_E60.command
chmod +x Convertir_Notes_E60.command
