#!/bin/sh
# E60 - PHASE 2 (installation permanente du menu de demarrage) : NE PAS installer avant
# d'avoir valide le menu avec le lanceur unique customrun.sh.
# Installation : copier ce fichier en /home/Custom/permarun.sh (rcS l'execute a CHAQUE demarrage,
# au premier plan, avant le son de demarrage et MainApp : il doit rendre la main tout de suite).
# Desinstallation : supprimer /home/Custom/permarun.sh (par USB), ou creer le fichier
# /home/E60/MENU_OFF (le menu sort alors immediatement, sans rien toucher).
# Telnet : decommenter la ligne telnet pour avoir aussi la console a chaque demarrage
# (console SANS mot de passe : reseau domestique uniquement).
if [ -f /home/E60/menu_demarrage.sh ] && [ ! -e /home/E60/MENU_OFF ]; then
  setsid nohup /bin/sh /home/E60/menu_demarrage.sh < /dev/null > /dev/null 2>&1 &
fi
#[ -f /home/Custom/telnet.sh ] && setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
exit 0
