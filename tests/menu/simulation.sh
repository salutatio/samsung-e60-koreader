#!/bin/sh
# simulation.sh : simulation sur PC du demarrage avec menu (a lancer avec : busybox ash simulation.sh)
# Bouchons : faux rcS, faux MainApp, faux tsp2ev, faux luajit, touches via FIFO, ecran = fichier.
# Le vrai menu_e60 (ARM) tourne sous qemu-arm.
# Cas notes* : le vrai lancer_notes.sh et le vrai notes_e60 (ARM, sous qemu-arm).
# Usage : busybox ash simulation.sh [cas...]   (sans argument : tous les cas)
# Recommande (processus isoles ; necessaire pour le cas notes_coince) :
#   SIM_ISOLE=1 unshare --pid --fork --mount-proc sh -c 'busybox ash simulation.sh; exit $?'
# (garder ce shell intermediaire : avec la simulation en pid 1, des attentes trop courtes ont ete observees)
# Construire d'abord : sh src/menu_e60/build.sh ; sh src/notes_e60/build.sh
# Les cas compat_* et notes_lanceur_absent comparent avec le menu a deux choix de la V1.2.2, extrait de
# l'historique git (ANCIEN_REV) et construit dans $SIM_DIR : il faut un clone complet et le compilateur croise.

ICI=$(cd "$(dirname "$0")" && pwd)
DEPOT=$(cd "$ICI/../.." && pwd)
# fichiers testes, aux emplacements du depot
E60_SRC="$DEPOT/koreader-port/E60"
MENU_SH_SRC=${MENU_SH_SRC:-$E60_SRC/menu_demarrage.sh}
MENU_BIN_SRC=${MENU_BIN_SRC:-$DEPOT/src/menu_e60/menu_e60}   # construit par src/menu_e60/build.sh
NOTES_BIN_SRC=${NOTES_BIN_SRC:-$DEPOT/src/notes_e60/notes_e60}   # construit par src/notes_e60/build.sh
ANCIEN_REV=${ANCIEN_REV:-0476f98}   # V1.2.2, menu a deux choix
CUSTOMRUN_SRC="$DEPOT/scripts/Custom/customrun_menu_test.sh"
PERMARUN_SRC="$DEPOT/scripts/phase2/permarun.sh"
BASE=${SIM_DIR:-/tmp/e60_menu_sim}
QEMU=${QEMU:-qemu-arm}
OK=0; KO=0; RESUME=""

pkill -f "$BASE/" 2>/dev/null; for p in $(pidof MainApp); do kill -9 $p 2>/dev/null; done; sleep 1
rm -rf "$BASE"; mkdir -p "$BASE/bin"
ANCIEN="$BASE/ancien"; ANCIEN_SH="$ANCIEN/menu_demarrage.sh"; ANCIEN_BIN="$ANCIEN/menu_e60"
ancien() { # extrait et construit le menu de $ANCIEN_REV
    mkdir -p "$ANCIEN"
    for f in build.sh menu_e60.c font_data.h; do git -C "$DEPOT" show "$ANCIEN_REV:src/menu_e60/$f" >"$ANCIEN/$f" || return 1; done
    git -C "$DEPOT" show "$ANCIEN_REV:koreader-port/E60/menu_demarrage.sh" >"$ANCIEN_SH" && sh "$ANCIEN/build.sh"
}
# toutes les commandes = BusyBox (au plus pres de la liseuse), dont sh = ash
for a in $(busybox --list); do ln -s "$(command -v busybox)" "$BASE/bin/$a"; done
PATH="$BASE/bin:$PATH"; export PATH

# evenement clavier 16 octets : sec usec (0) type=1 code value
ev() { # ev code valeur -> printf
    printf "\\000\\000\\000\\000\\000\\000\\000\\000\\001\\000\\$(printf %03o "$1")\\000\\$(printf %03o "$2")\\000\\000\\000"
}

prepare() { # prepare nomcas
    T="$BASE/$1"; mkdir -p "$T/home/E60" "$T/home/Custom" "$T/qt" "$T/ko" "$T/books" "$T/tmp"
    cp "$MENU_SH_SRC" "$T/home/E60/menu_demarrage.sh"; cp "$E60_SRC/lancer_koreader.sh" "$T/home/E60/"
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
    export LN_E60_DIR="$T/home/E60" LN_DOSSIER="$T/home/Notes_E60" LN_MAINAPP_DIR="$T/qt" LN_STABLE=1
    export LN_KO_LOCK="$LK_LOCK" LN_TEST_LOCK="$LK_TEST_LOCK" LN_FIFO="$T/tmp/fifo"
    export NOTES_E60_FB="$T/fb_notes" NOTES_E60_EVENT="$T/touches" NOTES_E60_IOCTLS="$T/ioctls"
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

# --- Notes ---------------------------------------------------------------------------
# installe Notes : vrai lanceur, vrai notes_e60, Wi-Fi (faux wpa_supplicant enfant de MainApp, qui
# garde le stylet occupe apres l'arret de MainApp), tsp2ev_notes qui injecte un trait
prepare_notes() {
    prepare "$1"; ECHEC_CAS=0; echo "== cas $1 : $2"
    cp "$E60_SRC/lancer_notes.sh" "$T/home/E60/"
    cat >"$T/home/E60/notes_e60" <<EOF
#!/bin/sh
v=""; for q in \$(pidof MainApp); do [ "\$(cut -d' ' -f3 /proc/\$q/stat 2>/dev/null)" = Z ] || v="\$v\$q"; done
echo "notes MainApp='\$v' wpa='\$(pidof wpa_supplicant)'" >>"$T/notes_appels.txt"
exec "$T/qt/notes_e60" "$NOTES_BIN_SRC" "\$@"
EOF
    # qemu sous le nom notes_e60 : pidof notes_e60 le trouve, comme sur la liseuse
    cp "$(command -v "$QEMU")" "$T/qt/notes_e60"
    cat >"$T/home/E60/tsp2ev" <<EOF
#!/bin/sh
case "\$1" in
--verifier)
    [ -f "$T/force_etat" ] && exit \$(cat "$T/force_etat")
    [ -f "$T/qt/etatA" ] && for q in \$(cat "$T/qt/etatA"); do
        case "\$(cut -d' ' -f3 /proc/\$q/stat 2>/dev/null)" in ""|Z) ;; *) echo "faux verifier : tenu par \$q"; exit 1 ;; esac
    done
    echo "faux verifier : libre"; exit 0 ;;
--fifo)
    [ -f "$T/tsp_refuse" ] && exit 2
    mkfifo "\$2"; exec 3<>"\$2"
    trap 'rm -f "\$2"; echo "tsp2ev TERM" >>"$T/notes_appels.txt"; exit 0' TERM
    while :; do [ -f "$T/trait" ] && cat "$T/trait" >&3 && rm "$T/trait"; sleep 1; done ;;
esac
exit 3
EOF
    cp "$T/home/E60/tsp2ev" "$T/home/E60/tsp2ev_notes"
    printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"$T/qt/wpa_supplicant"
    cat >"$T/qt/MainApp" <<EOF
#!/bin/sh
echo "lancement pid=\$\$ args=\$* QWS_MOUSE_PROTO=\$QWS_MOUSE_PROTO LANG=\$LANG" >>"$T/qt/lancements.txt"
pidof notes_e60 >/dev/null && echo "notes_e60 present au lancement de MainApp" >>"$T/conflit.txt"
sleep 2
"$T/qt/wpa_supplicant" & echo "\$\$ \$!" >"$T/qt/etatA"
while :; do sleep 1; done
EOF
    chmod +x "$T"/home/E60/* "$T"/qt/*
    mkfifo "$T/touches"; head -c 240000 /dev/zero >"$T/fb_notes"; : >"$T/ioctls"
    # un trait : X=100 Y=300 P=400, X=200, P=0
    e() { printf "\\000\\000\\000\\000\\000\\000\\000\\000\\$(printf %03o $1)\\000\\$(printf %03o $2)\\000\\$(printf %03o $(($3 % 256)))\\$(printf %03o $(($3 / 256)))\\000\\000"; }
    { e 3 0 100; e 3 1 300; e 3 24 400; e 0 0 0; e 3 0 200; e 0 0 0; e 3 24 0; e 0 0 0; } >"$T/trait"
}
appuie() { ( exec 3>"$T/ev"; sleep 1; ev $1 1 >&3; sleep 5 ) & }     # touche au menu
notes_a() { grep -q -- "$1" "$T/home/E60/notes.log"; }
attendre_notes() { n=0; while [ $n -lt 60 ]; do notes_a "$1" 2>/dev/null && return 0; sleep 1; n=$((n + 1)); done; return 1; }
retour() { ev 3 1 1<>"$T/touches"; }                                 # bouton Retour dans Notes
# aucun processus ne doit garder /home occupe (sinon pas de disque USB)
home_libre() {
    occ=""
    for dp in /proc/[0-9]*; do
        ls -l "$dp/cwd" "$dp/exe" "$dp/fd" 2>/dev/null | grep -q -- "-> $T/home" && occ="$occ ${dp#/proc/}($(cat $dp/comm 2>/dev/null))"
        grep -q "$T/home" "$dp/maps" 2>/dev/null && occ="$occ ${dp#/proc/}(maps)"
    done
    echo "$occ" >"$T/home_tenu.txt"
    [ -z "$occ" ]
}
plus_aucun() { for q in $(pidof notes_e60 tsp2ev tsp2ev_notes); do [ "$(cut -d' ' -f3 /proc/$q/stat 2>/dev/null)" = Z ] || return 1; done; return 0; }
retour_samsung() {      # etat attendu apres Notes, quelle que soit la fin
    verifie "MainApp relance exactement une fois" nb_lancements 2
    verifie "MainApp relance avec son environnement" env_restaure
    verifie "MainApp tourne a la fin" mainapp_tourne
    verifie "notes_e60 absent au lancement de MainApp" test ! -f "$T/conflit.txt"
    verifie "notes_e60 et tsp2ev arretes" plus_aucun
    verifie "verrous et FIFO supprimes" test ! -d "$T/tmp/menu.lock" -a ! -e "$T/tmp/fifo"
    verifie "/home libre (aucun fichier ouvert, dossier courant ni programme)" home_libre
}

cas_notes() {
    prepare_notes notes "Entree -> Notes, un trait, bouton Retour"
    appuie 10; faux_rcs
    attendre_notes "strategie rapide"; sleep 3
    verifie "temoin : pendant Notes, /home est bien vu occupe" sh -c "ls -l /proc/[0-9]*/fd 2>/dev/null | grep -q -- '-> $T/home'"
    retour; attendre_fin 60
    verifie "menu a trois choix demande" grep -q "menu_e60 menu 10 notes" "$T/menu_e60_appels.txt"
    verifie "choix Notes" log_a "choix : Notes"
    verifie "message de lancement affiche" grep -q "menu_e60 message Lancement de Notes" "$T/menu_e60_appels.txt"
    verifie "lanceur : MainApp deja arrete, mainapp.env conserve" notes_a "MainApp ne tourne pas"
    verifie "Wi-Fi coupe car il tenait le stylet" notes_a "arret de udhcpc / wpa_supplicant"
    verifie "Notes lance sans MainApp ni wpa_supplicant" grep -q "notes MainApp='' wpa=''" "$T/notes_appels.txt"
    verifie "page enregistree (1 trait)" grep -q '^FIN 1' "$T/home/Notes_E60/page-0001.traits"
    verifie "code 0" log_a "lancer_notes.sh termine (code 0)"
    verifie "tsp2ev arrete avant la relance" sh -c "[ \$(grep -n 'tsp2ev termine' $T/home/E60/notes.log | cut -d: -f1) -lt \$(grep -n 'MainApp relance' $T/home/E60/notes.log | cut -d: -f1) ]"
    verifie "stylet repris par MainApp" sh -c "! $T/home/E60/tsp2ev --verifier"
    verifie "filet de securite inutile" sh -c "! grep -q 'MainApp absent' $T/home/E60/menu.log"
    retour_samsung
    cp "$T/fb_menu.raw" "$BASE/menu_notes.raw" 2>/dev/null
    fin_cas notes
}
cas_notes_autres() {
    for t in 11 19; do
        prepare_notes notes_autres$t "Notes installe, touche $t : choix d'origine inchange"
        appuie $t; faux_rcs; attendre_fin 60
        [ $t = 11 ] && verifie "KOReader" grep -q "KO_E60=1 MainApp='' fifo=oui" "$T/koreader_appels.txt"
        [ $t = 19 ] && verifie "Samsung" log_a "choix : Samsung"
        verifie "Notes non lance" test ! -f "$T/home/E60/notes.log"
        retour_samsung; fin_cas notes_autres$t
    done
}
cas_notes_delai() {
    prepare_notes notes_delai "Notes installe, Entree relachee ou maintenue seulement, puis 10 s -> Samsung"
    ( exec 3>"$T/ev"; sleep 1; ev 10 0 >&3; ev 10 2 >&3; ev 25 1 >&3; sleep 15 ) &
    faux_rcs; attendre_fin 60
    verifie "trois choix, delai de 10 s" grep -q "menu_e60 menu 10 notes" "$T/menu_e60_appels.txt"
    verifie "delai ecoule : Samsung" log_a "aucune touche : Samsung"
    verifie "Notes non lance" test ! -f "$T/home/E60/notes.log"
    retour_samsung; fin_cas notes_delai
}
cas_notes_plantage() {
    prepare_notes notes_plantage "notes_e60 plante (SIGSEGV)"
    appuie 10; faux_rcs; attendre_notes "strategie rapide"; sleep 1
    kill -SEGV $(pidof notes_e60); attendre_fin 60
    verifie "plantage journalise" notes_a "notes_e60 termine, code 139"
    retour_samsung; fin_cas notes_plantage
}
cas_notes_lanceur_absent() {
    for f in lancer_notes.sh notes_e60; do
        prepare_notes notes_sans_$f "$f absent : menu a deux choix, Entree ignoree"
        rm "$T/home/E60/$f"
        appuie 10; faux_rcs; attendre_fin 60
        verifie "deux choix demandes" grep -qx "menu_e60 menu 10" "$T/menu_e60_appels.txt"
        MENU_E60_EVENT=/dev/null MENU_E60_FB_FICHIER="$T/fb_ancien.raw" $QEMU "$ANCIEN_BIN" menu 10 2>/dev/null
        verifie "ecran identique au menu a deux choix de la V1.2.2" cmp "$T/fb_menu.raw" "$T/fb_ancien.raw"
        verifie "touche 10 recue mais ignoree" log_a "menu_e60: touche 10"
        verifie "delai ecoule : Samsung" log_a "aucune touche : Samsung"
        retour_samsung; fin_cas notes_sans_$f
    done
}
cas_notes_lanceur_disparu() {
    prepare_notes notes_lanceur_disparu "lancer_notes.sh disparait pendant le menu"
    ( exec 3>"$T/ev"; rm "$T/home/E60/lancer_notes.sh"; sleep 1; ev 10 1 >&3; sleep 5 ) &
    faux_rcs; attendre_fin 60
    verifie "choix Notes" log_a "choix : Notes"
    verifie "filet de securite" log_a "MainApp absent apres lancer_notes.sh"
    retour_samsung; fin_cas notes_lanceur_disparu
}
cas_notes_refus() {
    prepare_notes notes_refus "lancer_notes.sh refuse (verrou) -> filet de securite"
    sleep 300 & SP=$!; echo $SP >"$T/tmp/test_stylet.pid"
    appuie 10; faux_rcs; attendre_fin 60
    verifie "refus du lanceur" notes_a "deja en cours"
    verifie "filet de securite" log_a "MainApp absent apres lancer_notes.sh"
    kill $SP; retour_samsung; fin_cas notes_refus
}
cas_notes_stylet_refuse() {
    prepare_notes notes_stylet_refuse "tsp2ev refuse de demarrer"
    touch "$T/tsp_refuse"; appuie 10; faux_rcs; attendre_fin 60
    verifie "Notes pas lance" notes_a "tsp2ev n'a pas demarre"
    verifie "aucun dessin de Notes" test ! -s "$T/ioctls"
    retour_samsung; fin_cas notes_stylet_refuse
}
cas_notes_stylet_occupe() {
    prepare_notes notes_stylet_occupe "stylet jamais libre (code 1)"
    echo 1 >"$T/force_etat"; appuie 10; faux_rcs; attendre_fin 60
    verifie "Notes pas lance" notes_a "le stylet n'est pas libre"
    verifie "aucun dessin de Notes" test ! -s "$T/ioctls"
    retour_samsung; fin_cas notes_stylet_occupe
}
cas_notes_signal() {
    prepare_notes notes_signal "SIGTERM a menu_demarrage.sh pendant Notes : Notes continue, puis Retour"
    appuie 10; faux_rcs; attendre_notes "strategie rapide"; sleep 1
    MP=$(cat "$T/tmp/menu.lock/pid"); kill -TERM $MP; sleep 3
    verifie "Notes tourne encore" pidof notes_e60
    verifie "MainApp non relance pendant Notes" nb_lancements 1
    retour; attendre_fin 60
    verifie "signal traite apres le lanceur" log_a "signal recu"
    verifie "page enregistree" grep -q '^FIN 1' "$T/home/Notes_E60/page-0001.traits"
    retour_samsung; fin_cas notes_signal
}
cas_notes_signal_deux() {
    prepare_notes notes_signal_deux "SIGTERM a lancer_notes.sh et a menu_demarrage.sh"
    appuie 10; faux_rcs; attendre_notes "strategie rapide"; sleep 3
    kill -TERM $(cat "$T/tmp/lancer_koreader.pid") $(cat "$T/tmp/menu.lock/pid"); attendre_fin 60
    verifie "Notes arrete proprement" notes_a "notes_e60: fin, code 0"
    verifie "page enregistree" grep -q '^FIN 1' "$T/home/Notes_E60/page-0001.traits"
    retour_samsung; fin_cas notes_signal_deux
}
cas_notes_signal_refus() {
    prepare_notes notes_signal_refus "deux SIGTERM au menu, lanceur qui echoue sans relancer MainApp"
    printf '#!/bin/sh\necho $$ >%s/lanceur.pid\nsleep 4\nexit 1\n' "$T" >"$T/home/E60/lancer_notes.sh"
    appuie 10; faux_rcs
    n=0; while [ ! -f "$T/lanceur.pid" ] && [ $n -lt 40 ]; do sleep 1; n=$((n + 1)); done
    MP=$(cat "$T/tmp/menu.lock/pid"); kill -TERM $MP; sleep 5; kill -TERM $MP; attendre_fin 60
    verifie "signal journalise" log_a "signal recu"
    retour_samsung; fin_cas notes_signal_refus
}
cas_notes_lanceur_tue() {
    prepare_notes notes_lanceur_tue "lancer_notes.sh tue (kill -9) : notes_e60 et tsp2ev orphelins"
    appuie 10; faux_rcs; attendre_notes "strategie rapide"; sleep 3
    kill -9 $(cat "$T/tmp/lancer_koreader.pid"); attendre_fin 60
    verifie "notes_e60 arrete par SIGTERM" log_a "notes_e60 tourne encore : SIGTERM"
    verifie "sans kill -9" sh -c "! grep -q -- 's.arrete pas -> kill -9' $T/home/E60/menu.log"
    verifie "page enregistree" grep -q '^FIN 1' "$T/home/Notes_E60/page-0001.traits"
    verifie "tsp2ev arrete par SIGTERM" grep -q "tsp2ev TERM" "$T/notes_appels.txt"
    retour_samsung; fin_cas notes_lanceur_tue
}
cas_notes_relance_lente() {
    prepare_notes notes_relance_lente "MainApp relance par le lanceur mais lent a apparaitre : pas de second MainApp"
    cat >"$T/home/E60/lancer_notes.sh" <<EOF
( while IFS= read -r l; do case "\$l" in *=*) export "\$l" ;; esac; done <"$T/home/E60/mainapp.env"; sleep 2; cd "$T/qt" && exec ./MainApp -qws ) </dev/null >/dev/null 2>&1 &
exit 0
EOF
    appuie 10; faux_rcs; attendre_fin 60
    retour_samsung; fin_cas notes_relance_lente
}
cas_notes_coince() {
    # processus impossible a tuer, designe par un faux pidof : le pid 1 d'un espace de pid isole
    # (le shell qui enveloppe la simulation, sourd aux signaux venus de cet espace)
    if [ "$SIM_ISOLE" != 1 ]; then echo "== cas notes_coince : saute (voir l'usage : SIM_ISOLE=1 sous unshare)"; return; fi
    prepare_notes notes_coince "notes_e60 bloque dans le pilote : MainApp n'est PAS relance (sinon liseuse figee)"
    printf '#!/bin/sh\nexit 1\n' >"$T/home/E60/lancer_notes.sh"
    rm "$BASE/bin/pidof"
    printf '#!/bin/sh\ncase "$*" in notes_e60) echo 1 ;; *) exec busybox pidof "$@" ;; esac\n' >"$BASE/bin/pidof"; chmod +x "$BASE/bin/pidof"
    appuie 10; faux_rcs; attendre_fin 90
    rm "$BASE/bin/pidof"; ln -s "$(command -v busybox)" "$BASE/bin/pidof"
    verifie "blocage journalise" log_a "MainApp n'est PAS relance"
    verifie "MainApp non relance" nb_lancements 1
    verifie "script termine, verrou supprime" test ! -d "$T/tmp/menu.lock"
    fin_cas notes_coince
}
cas_notes_menu_off() {
    prepare_notes notes_menu_off "MENU_OFF avec Notes installe"
    touch "$T/home/E60/MENU_OFF"; faux_rcs; sleep 6
    verifie "aucun journal, aucun dessin" test ! -f "$T/home/E60/menu.log" -a ! -f "$T/menu_e60_appels.txt"
    verifie "MainApp jamais arrete" nb_lancements 1
    fin_cas notes_menu_off
}
compat() { # compat nom touche
    appuie $2; faux_rcs; attendre_fin 60
    case $2 in
        10) verifie "Entree ignoree, delai : Samsung" log_a "aucune touche : Samsung" ;;
        11) verifie "KOReader" grep -q "KO_E60=1" "$T/koreader_appels.txt" ;;
        19) verifie "Samsung" log_a "choix : Samsung" ;;
    esac
    retour_samsung; fin_cas "$1"
}
cas_compat_ancien_bin() {
    A=$MENU_BIN_SRC; MENU_BIN_SRC=$ANCIEN_BIN
    for t in 10 11 19; do prepare_notes compat_ancien_bin$t "ancien menu_e60 + nouveau script, touche $t"; compat compat_ancien_bin$t $t; done
    MENU_BIN_SRC=$A
}
cas_compat_ancien_sh() {
    A=$MENU_SH_SRC; MENU_SH_SRC=$ANCIEN_SH
    for t in 10 11 19; do prepare_notes compat_ancien_sh$t "nouveau menu_e60 + ancien script, touche $t"; compat compat_ancien_sh$t $t; done
    MENU_SH_SRC=$A
}

CAS=${*:-"next prev delai jamais_a ecran_ko touches_ko bloque absent menu_off kill9 double lanceur_refuse signal lanceur_seul
    notes notes_autres notes_delai notes_plantage notes_lanceur_absent notes_lanceur_disparu notes_refus
    notes_stylet_refuse notes_stylet_occupe notes_signal notes_signal_deux notes_signal_refus notes_lanceur_tue
    notes_relance_lente notes_coince notes_menu_off compat_ancien_bin compat_ancien_sh"}
case "$CAS" in *compat_*|*notes_lanceur_absent*)
    ancien || { echo "ERREUR : menu de $ANCIEN_REV introuvable (clone complet et compilateur croise necessaires)"; exit 1; } ;;
esac
for c in $CAS; do "cas_$c"; done
printf "\n=== RESUME : %d cas reussis, %d en echec$RESUME\n" "$OK" "$KO"
[ "$KO" -eq 0 ]
