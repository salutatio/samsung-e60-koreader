#!/bin/sh
# simulation.sh : simulation sur PC du demarrage avec menu (a lancer avec : busybox ash simulation.sh)
# Bouchons : faux rcS, faux MainApp, faux tsp2ev, faux luajit, touches via FIFO, ecran = fichier.
# Le vrai menu_e60 (ARM) tourne sous qemu-arm.
# Usage : busybox ash simulation.sh [cas...]   (sans argument : tous les cas)

ICI=$(cd "$(dirname "$0")" && pwd)
DEPOT=$(cd "$ICI/../.." && pwd)
# fichiers testes, aux emplacements du depot
E60_SRC="$DEPOT/koreader-port/E60"
MENU_BIN_SRC=${MENU_BIN_SRC:-$DEPOT/src/menu_e60/menu_e60}   # construit par src/menu_e60/build.sh
CUSTOMRUN_SRC="$DEPOT/scripts/Custom/customrun_menu_test.sh"
PERMARUN_SRC="$DEPOT/scripts/phase2/permarun.sh"
BASE=${SIM_DIR:-/tmp/e60_menu_sim}
QEMU=${QEMU:-qemu-arm}
OK=0; KO=0; RESUME=""

pkill -f "$BASE/" 2>/dev/null; for p in $(pidof MainApp); do kill -9 $p 2>/dev/null; done; sleep 1
rm -rf "$BASE"; mkdir -p "$BASE/bin"
# toutes les commandes = BusyBox (au plus pres de la liseuse), dont sh = ash
for a in $(busybox --list); do ln -s "$(command -v busybox)" "$BASE/bin/$a"; done
PATH="$BASE/bin:$PATH"; export PATH

# evenement clavier 16 octets : sec usec (0) type=1 code value
ev() { # ev code valeur -> printf
    printf "\\000\\000\\000\\000\\000\\000\\000\\000\\001\\000\\$(printf %03o "$1")\\000\\$(printf %03o "$2")\\000\\000\\000"
}

prepare() { # prepare nomcas
    T="$BASE/$1"; mkdir -p "$T/home/E60" "$T/home/Custom" "$T/qt" "$T/ko" "$T/books" "$T/tmp"
    cp "$E60_SRC/menu_demarrage.sh" "$E60_SRC/lancer_koreader.sh" "$T/home/E60/"
    # menu_e60 : le vrai binaire ARM sous qemu ; copie l'image du menu a part
    cat >"$T/home/E60/menu_e60" <<EOF
#!/bin/sh
echo "menu_e60 \$*" >>"$T/menu_e60_appels.txt"
$QEMU "$MENU_BIN_SRC" "\$@"
rc=\$?
[ "\$1" = menu ] && cp "\$MENU_E60_FB_FICHIER" "$T/fb_menu.raw" 2>/dev/null
exit \$rc
EOF
    # faux tsp2ev
    cat >"$T/home/E60/tsp2ev" <<EOF
#!/bin/sh
case "\$1" in
  --verifier)
    if [ -f "$T/force_etat" ]; then echo "faux verifier force \$(cat $T/force_etat)"; exit \$(cat "$T/force_etat"); fi
    if [ -f "$T/qt/etatA" ] && pidof MainApp >/dev/null; then echo "faux verifier : etat A"; exit 1; fi
    echo "faux verifier : etat B"; exit 0 ;;
  --fifo)
    mkfifo "\$2"; trap 'rm -f "\$2"; exit 0' TERM
    while :; do sleep 1; done ;;
esac
exit 3
EOF
    # faux MainApp : etat A (stylet + parseur) 2 s apres le lancement
    cat >"$T/qt/MainApp" <<EOF
#!/bin/sh
echo "lancement pid=\$\$ args=\$* QWS_MOUSE_PROTO=\$QWS_MOUSE_PROTO LANG=\$LANG" >>"$T/qt/lancements.txt"
if [ -f "$T/qt/ignore_term" ]; then trap '' TERM; else trap 'rm -f "$T/qt/etatA"; exit 0' TERM; fi
rm -f "$T/qt/etatA"
sleep 2; touch "$T/qt/etatA"
while :; do sleep 1; done
EOF
    # faux KOReader
    cat >"$T/ko/luajit" <<EOF
#!/bin/sh
vivants=""; for q in \$(pidof MainApp); do [ "\$(cut -d' ' -f3 /proc/\$q/stat 2>/dev/null)" = Z ] || vivants="\$vivants\$q"; done
echo "koreader \$* KO_E60=\$KO_E60 MainApp='\$vivants' fifo=\$([ -p "$T/tmp/fifo" ] && echo oui || echo non)" >>"$T/koreader_appels.txt"
sleep 1
exit 0
EOF
    chmod +x "$T/home/E60/menu_e60" "$T/home/E60/tsp2ev" "$T/qt/MainApp" "$T/ko/luajit"
    # customrun.sh reel, chemins /home et /usr/... redirigés
    sed -e "s#/home/#$T/home/#g" "$CUSTOMRUN_SRC" >"$T/home/Custom/customrun.sh"
    printf '#!/bin/sh\ntrap "" HUP\nexit 0\n' >"$T/home/Custom/telnet.sh"
    mkfifo "$T/ev"
}

env_test() {
    export MD_E60_DIR="$T/home/E60" MD_MAINAPP_DIR="$T/qt" MD_LOCKDIR="$T/tmp/menu.lock"
    export MD_PAS=1 MD_STABLE=1 MD_ATTENTE_MAX=${ATT:-20} MD_DELAI=${DEL:-10}
    export LK_E60_DIR="$T/home/E60" LK_KO_DIR="$T/ko" LK_BOOKS="$T/books" LK_MAINAPP_DIR="$T/qt"
    export LK_LOCK="$T/tmp/lancer_koreader.pid" LK_TEST_LOCK="$T/tmp/test_stylet.pid" LK_FIFO="$T/tmp/fifo"
    export MENU_E60_FB_FICHIER="$T/fb.raw" MENU_E60_EVENT=${EVDEV:-$T/ev}
}

# faux rcS : variables Qt, customrun.sh (renomme puis execute, au premier plan), puis MainApp
faux_rcs() {
    (
        export QWS_MOUSE_PROTO=s5pc100_mouseplugin QWS_KEYBOARD=s5pc100_keypad_plugin
        export LANG=ko_KR.UTF-8 LC_ALL=ko_KR.UTF-8 HOME=/root
        env_test
        D0=$(date +%s)
        if [ -f "$T/home/Custom/customrun.sh" ]; then
            mv "$T/home/Custom/customrun.sh" "$T/home/Custom/customrun-test.sh"
            /bin/sh "$T/home/Custom/customrun-test.sh"
        fi
        echo "customrun rendu en $(( $(date +%s) - D0 )) s" >"$T/rcs.txt"
        ( cd "$T/qt" && exec ./MainApp -qws ) &
        echo $! >"$T/mainapp_boot.pid"
    )
}

attendre_fin() { # attend la fin du menu (verrou supprime), N s au plus
    n=0
    sleep 2
    while [ -d "$T/tmp/menu.lock" ] && [ $n -lt "$1" ]; do sleep 1; n=$((n + 1)); done
    sleep 3   # laisse MainApp relance s'installer
}

verifie() { # verifie "description" commande...
    d="$1"; shift
    if "$@" >/dev/null 2>&1; then echo "   ok   : $d"; else echo "   ECHEC: $d"; ECHEC_CAS=1; fi
}
log_a() { grep -q "$1" "$T/home/E60/menu.log"; }
ko_a()  { grep -q "$1" "$T/home/E60/koreader.log"; }
nb_lancements() { [ "$(wc -l <"$T/qt/lancements.txt")" -eq "$1" ]; }
# MainApp vivant (les zombies, que l'init de ce conteneur recupere lentement, ne comptent pas)
mainapp_tourne() { for q in $(pidof MainApp); do [ "$(cut -d' ' -f3 /proc/$q/stat 2>/dev/null)" = Z ] || return 0; done; return 1; }
env_restaure() { tail -1 "$T/qt/lancements.txt" | grep -q 'QWS_MOUSE_PROTO=s5pc100_mouseplugin LANG=ko_KR.UTF-8'; }

nettoie() {
    : <>"$T/ev"     # debloque un ecrivain de la FIFO reste en attente
    pkill -f "$T/" 2>/dev/null
    for p in $(pidof MainApp); do kill -9 $p 2>/dev/null; done
    sleep 1
}

fin_cas() {
    if [ "$ECHEC_CAS" = 1 ]; then KO=$((KO + 1)); RESUME="$RESUME\n  ECHEC $1"; echo "--- journal menu.log :"; cat "$T/home/E60/menu.log" 2>/dev/null
    else OK=$((OK + 1)); RESUME="$RESUME\n  ok    $1"; fi
    nettoie
}

cas_next() {
    prepare next; ECHEC_CAS=0; echo "== cas next : Page suivante -> KOReader"
    ( exec 3>"$T/ev"; sleep 1; ev 11 1 >&3; sleep 5 ) &
    faux_rcs; attendre_fin 60
    verifie "customrun rend la main immediatement" grep -q "rendu en 0 s" "$T/rcs.txt"
    verifie "customrun renomme (une seule fois)" test ! -f "$T/home/Custom/customrun.sh"
    verifie "etat A attendu avant l'arret" log_a "etat A atteint"
    verifie "environnement sauve" grep -q QWS_MOUSE_PROTO=s5pc100_mouseplugin "$T/home/E60/mainapp.env"
    verifie "choix KOReader" log_a "choix : KOReader"
    verifie "message de lancement affiche" grep -q "menu_e60 message Lancement de KOReader" "$T/menu_e60_appels.txt"
    verifie "lanceur : MainApp deja arrete, env conserve" ko_a "deja arrete, par exemple par menu_demarrage.sh"
    verifie "KOReader lance sans MainApp, stylet (FIFO) pret" grep -q "KO_E60=1 MainApp='' fifo=oui" "$T/koreader_appels.txt"
    verifie "tsp2ev arrete avant relance" ko_a "tsp2ev termine"
    verifie "MainApp relance une fois (par le lanceur)" nb_lancements 2
    verifie "MainApp relance avec son environnement" env_restaure
    verifie "MainApp tourne a la fin" mainapp_tourne
    verifie "verrou supprime" test ! -d "$T/tmp/menu.lock"
    cp "$T/fb_menu.raw" "$BASE/menu_10s.raw" 2>/dev/null
    fin_cas next
}

cas_prev() {
    prepare prev; ECHEC_CAS=0; echo "== cas prev : Page precedente -> Samsung"
    ( exec 3>"$T/ev"; sleep 1; ev 19 1 >&3; sleep 5 ) &
    faux_rcs; attendre_fin 60
    verifie "choix Samsung" log_a "choix : Samsung"
    verifie "message Samsung affiche" grep -q "menu_e60 message Interface Samsung" "$T/menu_e60_appels.txt"
    verifie "KOReader non lance" test ! -f "$T/koreader_appels.txt"
    verifie "MainApp relance une fois" nb_lancements 2
    verifie "MainApp relance avec son environnement" env_restaure
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas prev
}

cas_delai() {
    prepare delai; ECHEC_CAS=0; echo "== cas delai : touches ignorees (relachement, repetition, autre touche) puis 10 s -> Samsung"
    ( exec 3>"$T/ev"; sleep 1; ev 11 0 >&3; ev 11 2 >&3; ev 10 1 >&3; ev 19 2 >&3; sleep 15 ) &
    faux_rcs; attendre_fin 60
    verifie "aucune touche valide -> delai ecoule" log_a "menu_e60 : code 30"
    verifie "Samsung" log_a "aucune touche : Samsung"
    verifie "MainApp relance une fois" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas delai
}

cas_jamais_a() {
    prepare jamais_a; ECHEC_CAS=0; echo "== cas jamais_a : MainApp n'atteint jamais l'etat A -> on ne touche a rien"
    echo 0 >"$T/force_etat"
    ATT=6; faux_rcs; unset ATT; attendre_fin 30
    verifie "abandon journalise" log_a "etat A non atteint"
    verifie "aucun dessin" test ! -f "$T/menu_e60_appels.txt"
    verifie "MainApp d'origine jamais arrete ni relance" nb_lancements 1
    verifie "MainApp d'origine tourne" kill -0 "$(cat "$T/mainapp_boot.pid")"
    fin_cas jamais_a
}

cas_ecran_ko() {
    prepare ecran_ko; ECHEC_CAS=0; echo "== cas ecran_ko : le programme de dessin echoue (code 2) -> Samsung"
    printf '#!/bin/sh\necho "menu_e60 $*" >>%s/menu_e60_appels.txt\nexit 2\n' "$T" >"$T/home/E60/menu_e60"
    faux_rcs; attendre_fin 60
    verifie "echec ecran journalise" log_a "ecran inutilisable"
    verifie "MainApp relance" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas ecran_ko
}

cas_touches_ko() {
    prepare touches_ko; ECHEC_CAS=0; echo "== cas touches_ko : touches illisibles (code 3) -> effacement puis Samsung"
    EVDEV="$T/absent"; faux_rcs; unset EVDEV; attendre_fin 60
    verifie "code 3 journalise" log_a "menu_e60 : code 3"
    verifie "ecran efface" grep -q "menu_e60 effacer" "$T/menu_e60_appels.txt"
    verifie "MainApp relance" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas touches_ko
}

cas_bloque() {
    prepare bloque; ECHEC_CAS=0; echo "== cas bloque : le programme de dessin ne rend pas la main -> tue, Samsung"
    printf '#!/bin/sh\necho "menu_e60 $*" >>%s/menu_e60_appels.txt\nexec sleep 1000\n' "$T" >"$T/home/E60/menu_e60"
    DEL=1; faux_rcs; unset DEL; attendre_fin 60
    verifie "surveillance declenchee" log_a "ne rend pas la main"
    verifie "pas d'effacement apres blocage" log_a "code 99"
    verifie "MainApp relance" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas bloque
}

cas_absent() {
    prepare absent; ECHEC_CAS=0; echo "== cas absent : menu_e60 absent -> on ne touche a rien"
    rm -f "$T/home/E60/menu_e60"
    faux_rcs; attendre_fin 30
    verifie "erreur journalisee" log_a "absent ou non executable"
    verifie "MainApp jamais arrete" nb_lancements 1
    fin_cas absent
}

cas_menu_off() {
    prepare menu_off; ECHEC_CAS=0; echo "== cas menu_off : /home/E60/MENU_OFF -> sortie immediate"
    touch "$T/home/E60/MENU_OFF"
    faux_rcs; sleep 6
    verifie "aucun journal ecrit" test ! -f "$T/home/E60/menu.log"
    verifie "aucun verrou" test ! -d "$T/tmp/menu.lock"
    verifie "MainApp jamais arrete" nb_lancements 1
    verifie "MainApp tourne" mainapp_tourne
    fin_cas menu_off
}

cas_kill9() {
    prepare kill9; ECHEC_CAS=0; echo "== cas kill9 : MainApp ignore SIGTERM -> kill -9 apres 5 s, puis menu (Prev)"
    touch "$T/qt/ignore_term"
    ( exec 3>"$T/ev"; sleep 1; ev 19 1 >&3; sleep 5 ) &
    faux_rcs; sleep 8; rm -f "$T/qt/ignore_term"; attendre_fin 60
    verifie "kill -9 journalise" log_a "kill -9"
    verifie "choix Samsung" log_a "choix : Samsung"
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas kill9
}

cas_double() {
    prepare double; ECHEC_CAS=0; echo "== cas double : deux lancements (customrun + permarun) -> un seul menu"
    sed -e "s#/home/#$T/home/#g" "$PERMARUN_SRC" >"$T/home/Custom/permarun.sh"
    ( exec 3>"$T/ev"; sleep 1; ev 19 1 >&3; sleep 5 ) &
    ( env_test; /bin/sh "$T/home/Custom/permarun.sh" )
    faux_rcs; attendre_fin 60
    verifie "second lancement refuse" log_a "deja en cours"
    verifie "un seul menu affiche" test "$(grep -c 'menu_e60 menu' "$T/menu_e60_appels.txt")" -eq 1
    verifie "MainApp tourne a la fin" mainapp_tourne
    verifie "MainApp relance une fois" nb_lancements 2
    fin_cas double
}

cas_lanceur_refuse() {
    prepare lanceur_refuse; ECHEC_CAS=0; echo "== cas lanceur_refuse : Next mais lancer_koreader.sh refuse (verrou) -> filet de securite"
    sleep 300 & echo $! >"$T/tmp/test_stylet.pid"; SP=$!
    ( exec 3>"$T/ev"; sleep 1; ev 11 1 >&3; sleep 5 ) &
    faux_rcs; attendre_fin 60
    verifie "refus du lanceur" ko_a "test_stylet.sh est en cours"
    verifie "filet de securite" log_a "MainApp absent apres lancer_koreader.sh"
    verifie "MainApp relance" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    kill $SP 2>/dev/null
    fin_cas lanceur_refuse
}

cas_signal() {
    prepare signal; ECHEC_CAS=0; echo "== cas signal : menu_demarrage.sh tue (SIGTERM) pendant le menu -> MainApp relance"
    ( exec 3>"$T/ev"; sleep 30 ) &
    faux_rcs
    n=0; while ! grep -q "affichage du menu" "$T/home/E60/menu.log" 2>/dev/null && [ $n -lt 30 ]; do sleep 1; n=$((n+1)); done
    sleep 2
    kill -TERM "$(cat "$T/tmp/menu.lock/pid")"
    attendre_fin 30
    verifie "signal journalise" log_a "signal recu"
    verifie "MainApp relance" nb_lancements 2
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas signal
}

cas_lanceur_seul() {
    prepare lanceur_seul; ECHEC_CAS=0; echo "== cas lanceur_seul : lancer_koreader.sh seul (depuis telnet, MainApp actif) : non-regression"
    rm -f "$T/home/Custom/customrun.sh"; touch "$T/home/E60/MENU_OFF"
    faux_rcs; sleep 4
    ( env_test; setsid nohup sh "$T/home/E60/lancer_koreader.sh" </dev/null >/dev/null 2>&1 ) &
    sleep 15
    verifie "environnement sauve par le lanceur" ko_a "environnement de MainApp sauve"
    verifie "MainApp arrete par le lanceur" ko_a "MainApp arrete"
    verifie "KOReader lance sans MainApp" grep -q "MainApp='' fifo=oui" "$T/koreader_appels.txt"
    verifie "MainApp relance avec son environnement" env_restaure
    verifie "MainApp tourne a la fin" mainapp_tourne
    fin_cas lanceur_seul
}

CAS=${*:-"next prev delai jamais_a ecran_ko touches_ko bloque absent menu_off kill9 double lanceur_refuse signal lanceur_seul"}
for c in $CAS; do "cas_$c"; done
printf "\n=== RESUME : %d cas reussis, %d en echec$RESUME\n" "$OK" "$KO"
[ "$KO" -eq 0 ]
