#!/bin/sh
# E60 - A INSTALLER SEULEMENT APRES VALIDATION DE SSH (remplace /home/Custom/permarun.sh).
# A chaque demarrage : menu KOReader/Samsung + SSH. Telnet n'est plus lance.
#
# VOIE DE RETOUR par USB : creer le fichier vide E60/TELNET_ON sur le disque de la liseuse,
# ejecter, redemarrer : telnet revient pour ce demarrage-la (le fichier est alors efface).
# Seconde voie, independante de celle-ci : reposer Custom/customrun.sh (telnet + ssh).
# E60/SSH_OFF empeche SSH, E60/MENU_OFF empeche le menu. Rien ne bloque le demarrage.
if [ -f /home/E60/menu_demarrage.sh ] && [ ! -e /home/E60/MENU_OFF ]; then
  setsid nohup /bin/sh /home/E60/menu_demarrage.sh < /dev/null > /dev/null 2>&1 &
fi
for F in /home/E60/TELNET_ON*; do
  [ -e "$F" ] || continue
  rm -f "$F"
  if [ -f /home/Custom/telnet.sh ]; then
    setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
  else
    (cd /; telnetd -l /bin/sh -p 23)
  fi
  break
done
if [ -f /home/E60/ssh.sh ]; then
  setsid nohup /bin/sh /home/E60/ssh.sh < /dev/null > /dev/null 2>&1 &
fi
exit 0
