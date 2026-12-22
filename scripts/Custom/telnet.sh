#!/bin/sh
# E60 - etape B (v4) : console a distance (telnetd) lancee DES le demarrage.
# telnetd ecoute sur toutes les interfaces : le Wi-Fi peut se connecter plus tard.
# Surveillance 60 min : relance telnetd s'il s'arrete, note l'etat du reseau.
# Tourne depuis /tmp et y ecrit son journal (/tmp/telnet_info.txt) : lance depuis /home,
# il gardait /home occupe et la liseuse ne pouvait plus partager son disque USB.
# ATTENTION : console SANS mot de passe, a n'utiliser que sur un reseau domestique.
trap '' HUP
cd /
if [ "$0" != /tmp/telnet.sh ]; then
  cp "$0" /tmp/telnet.sh && exec /bin/sh /tmp/telnet.sh
fi
OUT=/tmp/telnet_info.txt
log() {
  echo "$(date) $*" >> "$OUT"
}
echo "=== v4" > "$OUT"
log "demarrage"
telnetd -l /bin/sh -p 23 >> "$OUT" 2>&1
log "telnetd lance, code retour : $?"
log "pid telnetd : $(pidof telnetd)"
LAST=""
i=0
while [ $i -lt 360 ]; do
  if ! pidof telnetd > /dev/null 2>&1; then
    telnetd -l /bin/sh -p 23 >> "$OUT" 2>&1
    log "telnetd relance, code retour : $?"
  fi
  NET=$(ifconfig 2>/dev/null | grep -E "^[a-z]|inet addr" | tr -s ' ' | tr '\n' ' ')
  if [ "$NET" != "$LAST" ]; then
    log "reseau : $NET"
    LAST="$NET"
  fi
  sleep 10
  i=$((i+1))
done
log "fin de la surveillance (60 min), telnetd reste actif"
