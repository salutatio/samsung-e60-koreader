#!/bin/sh
# E60 - acces SSH par cle (v1), sans mot de passe possible.
#
#   sh ssh.sh [demarrer [minutes]]  lance le serveur en arriere-plan (60 min par defaut)
#   sh ssh.sh arret                 ferme le port ; les sessions ouvertes continuent
#   sh ssh.sh etat                  dit si le port est ouvert et pour combien de temps
#   sh ssh.sh empreinte             empreinte de la cle d'hote (a comparer sur l'ordinateur)
#   sh ssh.sh cle-ajouter FICHIER   autorise la ou les cles publiques de FICHIER (.pub)
#   sh ssh.sh cle-lister            numero, empreinte et commentaire des cles autorisees
#   sh ssh.sh cle-retirer NUMERO    retire une cle (jamais la derniere)
#
# Tourne entierement depuis /tmp : rien n'occupe /home, sinon le disque USB disparait.
# Refuse de demarrer sans cle autorisee valide, ou si le fichier E60/SSH_OFF existe.
# Duree : argument, sinon fichier E60/ssh/DUREE (minutes ; 0 = jusqu'a l'extinction), sinon 60.
# Passe ce delai, plus aucune nouvelle connexion ; les sessions ouvertes ne sont pas coupees.
# Journal : /tmp/ssh_info.txt. Cles : /root/ssh_e60 (jamais /home, visible par USB).
trap '' HUP
cd /
PATH=/sbin:/usr/sbin:/bin:/usr/bin
export PATH

PORT=22
MD5_ATTENDU=be3bc4c81570bbaf437cbc4334a63d97
SRC=/home/E60/ssh
ARRET_USB=/home/E60/SSH_OFF
GARDE=/root/ssh_e60
T=/tmp/e60_ssh
VERROU=/tmp/e60_ssh.verrou
OUT=/tmp/ssh_info.txt
MOI=/tmp/ssh.sh

log() { echo "$(date) $*" >> "$OUT"; }
dire() { echo "$*"; log "$*"; }

uptime_s() { read U RESTE < /proc/uptime; echo "${U%%.*}"; }

# Lit des cles publiques sur l'entree, ecrit seulement les lignes ed25519 valides, normalisees.
cles_valides() {
  tr -d '\r' | sed -n 's/^\(ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]\{43\}\)[ 	]*$/\1/p
s/^\(ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI[A-Za-z0-9+/]\{43\}\)[ 	][ 	]*\([A-Za-z0-9.,_+@-]\{1,64\}\).*$/\1 \2/p'
}

# Empreinte SHA256 d'une cle publique, au meme format que « ssh-keygen -lf » : $1 = base64
empreinte_pub() {
  printf 'begin-base64 644 x\n%s\n====\n' "$1" | uudecode -o /tmp/ssh_cle.$$
  H=$(sha256sum < /tmp/ssh_cle.$$ | cut -c1-64)
  rm -f /tmp/ssh_cle.$$
  printf "$(echo "$H" | sed 's/../\\x&/g')" | uuencode -m x | sed -n 2p | tr -d '='
}

lister() {
  N=0
  while read TYPE CLE COMMENTAIRE; do
    N=$((N+1))
    echo "$N  SHA256:$(empreinte_pub "$CLE")  ${COMMENTAIRE:-(sans commentaire)}"
  done < "$1"
}

nombre() { if [ -f "$1" ]; then cles_valides < "$1" | wc -l | tr -d ' '; else echo 0; fi; }

preparer_garde() {
  [ -d $GARDE ] || mkdir $GARDE 2>/dev/null
  chmod 700 $GARDE 2>/dev/null
  if ! (echo x > $GARDE/essai && rm $GARDE/essai) 2>/dev/null; then
    dire "ERREUR : impossible d'ecrire dans $GARDE"
    return 1
  fi
}

# Remplace authorized_keys par $1 : ecrit a cote, relit, puis renomme. Copie active dans /tmp.
enregistrer() {
  cat "$1" > $GARDE/authorized_keys.neuf && sync
  if ! cmp -s "$1" $GARDE/authorized_keys.neuf; then
    dire "ERREUR : ecriture ratee, liste des cles inchangee"
    rm -f $GARDE/authorized_keys.neuf
    return 1
  fi
  mv -f $GARDE/authorized_keys.neuf $GARDE/authorized_keys && sync
  chmod 600 $GARDE/authorized_keys 2>/dev/null
  # dropbear relit ce fichier a chaque connexion : effet immediat, sans redemarrage
  if [ -d $T/auth ]; then
    cat "$1" > $T/auth/neuf && chmod 600 $T/auth/neuf && mv -f $T/auth/neuf $T/auth/authorized_keys
  fi
}

cle_ajouter() {
  if [ ! -f "$1" ]; then echo "Usage : sh ssh.sh cle-ajouter FICHIER.pub"; return 1; fi
  if grep -q "PRIVATE KEY" "$1"; then
    echo "REFUSE : ce fichier est une cle PRIVEE. Elle ne doit jamais quitter l'ordinateur."
    echo "Efface-le de la liseuse et copie le fichier qui finit par .pub."
    return 1
  fi
  preparer_garde || return 1
  cles_valides < "$1" > /tmp/ssh_ajout.$$
  if [ ! -s /tmp/ssh_ajout.$$ ]; then
    echo "REFUSE : aucune cle publique ssh-ed25519 valide dans $1"
    rm -f /tmp/ssh_ajout.$$
    return 1
  fi
  : > /tmp/ssh_liste.$$
  [ -f $GARDE/authorized_keys ] && cles_valides < $GARDE/authorized_keys > /tmp/ssh_liste.$$
  while read TYPE CLE COMMENTAIRE; do
    if grep -qF "$CLE" /tmp/ssh_liste.$$; then
      echo "deja autorisee : ${COMMENTAIRE:-(sans commentaire)}"
    else
      echo "$TYPE $CLE${COMMENTAIRE:+ $COMMENTAIRE}" >> /tmp/ssh_liste.$$
      dire "cle ajoutee : SHA256:$(empreinte_pub "$CLE") $COMMENTAIRE"
    fi
  done < /tmp/ssh_ajout.$$
  enregistrer /tmp/ssh_liste.$$
  R=$?
  echo "Cles autorisees :"
  lister $GARDE/authorized_keys
  rm -f /tmp/ssh_ajout.$$ /tmp/ssh_liste.$$
  return $R
}

cle_retirer() {
  TOTAL=$(nombre $GARDE/authorized_keys)
  case "$1" in
    ''|*[!0-9]*) echo "Usage : sh ssh.sh cle-retirer NUMERO (voir cle-lister)"; return 1 ;;
  esac
  if [ "$1" -lt 1 ] || [ "$1" -gt "$TOTAL" ]; then echo "Pas de cle numero $1"; return 1; fi
  if [ "$TOTAL" -le 1 ]; then
    echo "REFUSE : c'est la derniere cle. Ajoute et teste d'abord la nouvelle."
    return 1
  fi
  cles_valides < $GARDE/authorized_keys > /tmp/ssh_avant.$$
  sed "$1d" /tmp/ssh_avant.$$ > /tmp/ssh_liste.$$
  enregistrer /tmp/ssh_liste.$$
  R=$?
  [ $R -eq 0 ] && dire "cle numero $1 retiree"
  echo "Cles autorisees :"
  lister $GARDE/authorized_keys
  rm -f /tmp/ssh_avant.$$ /tmp/ssh_liste.$$
  return $R
}

service_actif() {
  [ -f $VERROU/pid ] && grep -q "ssh.sh" "/proc/$(cat $VERROU/pid)/cmdline" 2>/dev/null
}

installer_binaire() {
  mkdir -p $T/bin $T/auth && chmod 700 $T $T/bin $T/auth || return 1
  if [ -f $SRC/dropbear ]; then
    cp $SRC/dropbear $T/bin/dropbear.neuf && chmod 700 $T/bin/dropbear.neuf \
      && mv -f $T/bin/dropbear.neuf $T/bin/dropbear
  fi
  # Si /home est absent (USB branche), la copie deja presente dans /tmp suffit.
  if [ "$(md5sum $T/bin/dropbear 2>/dev/null | cut -c1-32)" != "$MD5_ATTENDU" ]; then
    log "ERREUR : $SRC/dropbear absent ou abime (md5 inattendu)"
    rm -f $T/bin/dropbear
    return 1
  fi
  ln -sf dropbear $T/bin/dropbearkey
  ln -sf dropbear $T/bin/scp
}

# Ce noyau n'a pas de generateur materiel et /dev/urandom n'attend jamais : la graine du
# demarrage precedent est remelangee, puis remplacee tout de suite.
melanger_graine() {
  [ -f $GARDE/graine ] && cat $GARDE/graine > /dev/urandom
  (dmesg; cat /proc/interrupts /proc/uptime /sys/block/mmcblk*/device/cid) > /dev/urandom 2>/dev/null
  dd if=/dev/urandom of=$GARDE/graine bs=64 count=1 2>/dev/null
  chmod 600 $GARDE/graine 2>/dev/null
}

creer_cle_hote() {
  # /dev/random, lui, attend : 32 octets = 256 bits estimes par le noyau, avant de creer la cle.
  log "premiere utilisation : attente du hasard du noyau (10 min au plus ; appuyer sur les boutons aide)"
  rm -f $T/hasard
  dd if=/dev/random of=$T/hasard bs=1 count=32 2>/dev/null &
  DD=$!
  i=0
  while kill -0 $DD 2>/dev/null && [ $i -lt 300 ]; do sleep 2; i=$((i+1)); done
  kill $DD 2>/dev/null
  if [ "$(wc -c < $T/hasard | tr -d ' ')" != 32 ]; then
    log "ERREUR : pas assez de hasard, cle d'hote non creee ; relancer plus tard"
    rm -f $T/hasard
    return 1
  fi
  cat $T/hasard > /dev/urandom
  rm -f $T/hasard $T/cle_hote
  $T/bin/dropbearkey -t ed25519 -f $T/cle_hote > /dev/null 2>&1 || { log "ERREUR : creation de la cle d'hote"; return 1; }
  cat $T/cle_hote > $GARDE/cle_hote.neuf && sync
  if ! cmp -s $T/cle_hote $GARDE/cle_hote.neuf; then
    log "ERREUR : cle d'hote non enregistree dans $GARDE"
    return 1
  fi
  mv -f $GARDE/cle_hote.neuf $GARDE/cle_hote && sync
  chmod 600 $GARDE/cle_hote 2>/dev/null
  log "cle d'hote creee"
}

empreinte_hote() {
  for F in $T/cle_hote $GARDE/cle_hote; do
    if [ -f $F ] && [ -x $T/bin/dropbearkey ]; then
      $T/bin/dropbearkey -y -f $F 2>/dev/null | sed -n 's/^Fingerprint: *//p'
      return 0
    fi
  done
  echo "(pas encore de cle d'hote : lancer d'abord le serveur)"
  return 1
}

lire_duree() {
  D=$1
  [ -z "$D" ] && [ -f $SRC/DUREE ] && D=$(head -n 1 $SRC/DUREE | tr -d ' \r')
  case "$D" in
    ''|*[!0-9]*|?????*) D=60 ;;
  esac
  echo $((1$D - 1$(echo "$D" | sed 's/./0/g')))   # « 010 » vaut dix, pas huit
}

service() {
  umask 077
  if ! mkdir $VERROU 2>/dev/null; then
    sleep 1
    if service_actif; then log "deja lance (pid $(cat $VERROU/pid)), rien a faire"; exit 0; fi
    rm -rf $VERROU
    mkdir $VERROU 2>/dev/null || exit 0
  fi
  echo $$ > $VERROU/pid
  DUREE=$(lire_duree "$1")
  echo "=== ssh.sh v1" > "$OUT"
  log "demarrage, duree $DUREE min (0 = jusqu'a l'extinction)"
  if preparer_service; then surveiller; fi
  rm -rf $VERROU
}

preparer_service() {
  if [ -e $ARRET_USB ]; then log "SSH_OFF present : SSH non lance"; return 1; fi
  if [ "$(nombre $GARDE/authorized_keys)" -eq 0 ]; then
    log "REFUS : aucune cle autorisee valide dans $GARDE (voir cle-ajouter)"
    return 1
  fi
  installer_binaire || return 1
  preparer_garde || return 1
  melanger_graine
  cles_valides < $GARDE/authorized_keys > $T/auth/authorized_keys
  chmod 600 $T/auth/authorized_keys
  if [ -f $GARDE/cle_hote ]; then
    cat $GARDE/cle_hote > $T/cle_hote
    # Jamais recreee en silence : l'ordinateur doit pouvoir se fier a son empreinte.
    if ! $T/bin/dropbearkey -y -f $T/cle_hote > /dev/null 2>&1; then
      log "ERREUR : $GARDE/cle_hote illisible ; l'effacer puis relancer pour en creer une autre"
      return 1
    fi
  else
    creer_cle_hote || return 1
  fi
  log "empreinte de la cle d'hote : $(empreinte_hote)"
  log "$(nombre $T/auth/authorized_keys) cle(s) autorisee(s)"
  if netstat -ltn 2>/dev/null | grep -q ":$PORT "; then
    log "ERREUR : le port $PORT est deja pris par un autre programme (voir : netstat -ltnp)"
    return 1
  fi
}

lancer_dropbear() {
  # -F -E : premier plan, journal sur stderr ; -e : meme environnement que telnet ;
  # -K 30 : une session dont l'ordinateur a disparu est fermee en 2 min environ.
  $T/bin/dropbear -F -e -K 30 -p $PORT -r $T/cle_hote -D $T/auth -P $T/dropbear.pid >> "$OUT" 2>&1 &
  PID=$!
}

surveiller() {
  umask 022
  rm -f $T/arret
  FIN=0
  if [ "$DUREE" -gt 0 ]; then FIN=$(( $(uptime_s) + DUREE * 60 )); fi
  echo $FIN > $T/fin
  lancer_dropbear
  log "dropbear lance, pid $PID, port $PORT"
  ECHECS=0
  while :; do
    sleep 5
    if [ -f $T/arret ]; then log "arret demande"; break; fi
    if [ $FIN -gt 0 ] && [ $(uptime_s) -ge $FIN ]; then
      log "duree de $DUREE min ecoulee"
      break
    fi
    if kill -0 $PID 2>/dev/null; then
      ECHECS=0
    else
      ECHECS=$((ECHECS+1))
      if [ $ECHECS -gt 5 ]; then log "ERREUR : dropbear s'arrete sans cesse, abandon"; break; fi
      lancer_dropbear
      log "dropbear relance, pid $PID"
    fi
    if [ $(wc -c < "$OUT") -gt 200000 ]; then echo "=== journal tronque" > "$OUT"; fi
  done
  kill $PID 2>/dev/null
  rm -f $T/arret $T/fin
  log "port $PORT ferme ; les sessions deja ouvertes continuent"
}

arret() {
  if ! service_actif; then echo "SSH n'est pas lance."; return 0; fi
  touch $T/arret
  i=0
  while [ -d $VERROU ] && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
  if [ -d $VERROU ]; then echo "ERREUR : SSH ne s'arrete pas, voir $OUT"; return 1; fi
  echo "Port $PORT ferme. Les sessions deja ouvertes continuent."
}

etat() {
  if ! service_actif; then echo "SSH : pas lance"; tail -n 3 "$OUT" 2>/dev/null; return 1; fi
  if [ ! -f $T/fin ]; then echo "SSH : en preparation"; tail -n 3 "$OUT"; return 1; fi
  F=$(cat $T/fin)
  if [ "$F" -gt 0 ]; then
    echo "SSH : port $PORT ouvert, encore $(( (F - $(uptime_s) + 59) / 60 )) min"
  else
    echo "SSH : port $PORT ouvert jusqu'a l'extinction"
  fi
}

# Tout se passe dans une copie : renommee, pour ne jamais reecrire le script d'un service actif.
if [ "$0" != $MOI ]; then
  cp "$0" $MOI.$$ && mv -f $MOI.$$ $MOI || exit 1
fi
case "${1:-demarrer}" in
  demarrer)
    if service_actif; then echo "SSH est deja lance."; etat; exit 0; fi
    setsid nohup /bin/sh $MOI service "$2" < /dev/null > /dev/null 2>&1 &
    echo "SSH demarre en arriere-plan ; journal : $OUT ; etat : sh $MOI etat"
    ;;
  service) service "$2" ;;
  arret) arret ;;
  etat) etat ;;
  empreinte) empreinte_hote ;;
  cle-ajouter) cle_ajouter "$2" ;;
  cle-lister) if [ "$(nombre $GARDE/authorized_keys)" -gt 0 ]; then lister $GARDE/authorized_keys; else echo "Aucune cle autorisee."; fi ;;
  cle-retirer) cle_retirer "$2" ;;
  *) sed -n '4,10p' $MOI; exit 1 ;;
esac
