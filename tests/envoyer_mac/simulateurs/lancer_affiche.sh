#!/bin/sh
# Fausse liseuse : applique PROTOCOLE.md (contrôle noms, tailles, md5), sans écran.
B=$SIM_LISEUSE/tmp/affiche
refus() { echo "AFFICHE REFUS : $1"; exit 1; }
[ -n "$SIM_REPONSE" ] && case "$1" in etat|arret|montrer) printf '%b\n' "$SIM_REPONSE"; exit ${SIM_RCODE:-0};; esac
case "$1" in
  place) echo "${SIM_PLACE:-60}";;
  etat) [ -d "$B/lot" ] && echo "AFFICHE page 1/$(ls "$B/lot" | grep -c raw)" || echo "AFFICHE ARRETE";;
  arret) rm -rf "$B/lot"; echo "AFFICHE ARRETE";;
  montrer)
    case "$2" in ""|*[!A-Za-z0-9_-]*) refus "identifiant";; esac
    [ ${#2} -le 32 ] || refus "identifiant long"
    cd "$B/envoi.$2" || refus "lot absent"
    n=$(ls | grep -c '^p[0-9][0-9][0-9][0-9]\.raw$'); [ "$(ls | wc -l)" -eq $((n + 1)) ] || refus "fichier en trop"
    [ "$n" -ge 1 ] && [ "$n" -le 60 ] && [ "$(wc -l < lot.md5)" -eq "$n" ] || refus "nombre de pages"
    for f in p*.raw; do [ "$(wc -c < $f)" -eq 240000 ] || refus "taille $f"; done
    [ -e "p$(printf %04d "$n").raw" ] || refus "numérotation"
    md5sum -c lot.md5 >/dev/null 2>&1 || refus "md5"
    cd "$B"; rm -rf lot; mv "envoi.$2" lot; echo "démarrage de l'afficheur"; echo "AFFICHE OK $n";;
esac
