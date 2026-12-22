#!/bin/sh
# E60 - lanceur UNIQUE (phase de test du menu de demarrage).
# rcS l'execute une seule fois puis le renomme customrun-DATE.sh : un menu defaillant
# ne se reproduit donc pas au demarrage suivant.
# Demarre, detaches (setsid + nohup), la console telnet et le menu de demarrage, puis rend
# la main tout de suite (ne bloque jamais le demarrage).
date > /home/Custom/0_customrun_lance.txt 2>&1
if [ -f /home/Custom/telnet.sh ]; then
  setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
fi
if [ -f /home/E60/menu_demarrage.sh ]; then
  setsid nohup /bin/sh /home/E60/menu_demarrage.sh < /dev/null > /dev/null 2>&1 &
fi
exit 0
