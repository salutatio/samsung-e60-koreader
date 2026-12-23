#!/bin/sh
# E60 - A FAIRE SEULEMENT APRES VALIDATION DE SSH. Arrete telnet pour ce demarrage.
# Refuse s'il n'est pas lance depuis une session SSH, ou si la voie de retour par USB manque.
# N'empeche rien de definitif : telnet revient avec E60/TELNET_ON ou Custom/customrun.sh.
refus() { echo "REFUSE : $*"; exit 1; }
[ -n "$SSH_CONNECTION" ] || refus "a lancer depuis une session SSH (preuve que SSH marche)"
[ -f /home/Custom/telnet.sh ] || refus "/home/Custom/telnet.sh absent (ou disque USB branche)"
grep -q 'E60/TELNET_ON' /home/Custom/permarun.sh 2>/dev/null \
  || refus "installer d'abord APRES_VALIDATION/Custom/permarun.sh (voie de retour TELNET_ON)"
# le surveillant d'abord, sinon il relance telnetd
for P in /proc/[0-9]*; do
  if tr '\0' ' ' < $P/cmdline 2>/dev/null | grep -q '^/bin/sh /tmp/telnet.sh'; then kill "${P#/proc/}"; fi
done
sleep 1
killall telnetd 2>/dev/null
sleep 1
if netstat -ltn 2>/dev/null | grep -q ':23 '; then echo "ERREUR : le port 23 est encore ouvert"; exit 1; fi
echo "Telnet arrete (port 23 ferme). Retour possible : fichier E60/TELNET_ON puis redemarrage."
