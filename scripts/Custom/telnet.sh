#!/bin/sh
# E60 - etape B (v3) : console a distance (telnetd) lancee DES le demarrage.
# telnetd ecoute sur toutes les interfaces : le Wi-Fi peut se connecter plus tard.
# Surveillance 60 min : relance telnetd s'il s'arrete, note l'etat du reseau.
# Journal dans /home (lisible par USB) les 5 premieres minutes, puis dans /tmp.
# ATTENTION : console SANS mot de passe, a n'utiliser que sur un reseau domestique.
trap '' HUP
OUT=/home/Custom/telnet_info.txt
log() {
  echo "$(date) $*" >> "$OUT"
  sync
}
echo "=== v3" > "$OUT"
log "demarrage"
telnetd -l /bin/sh -p 23 >> "$OUT" 2>&1
log "telnetd lance, code retour : $?"
log "pid telnetd : $(pidof telnetd)"
LAST=""
i=0
while [ $i -lt 360 ]; do
  if [ $i -eq 30 ]; then
    log "5 minutes ecoulees, suite du journal dans /tmp/telnet_info.txt"
    OUT=/tmp/telnet_info.txt
  fi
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
