#!/bin/sh
# simulation_lanceur.sh : simulation sur PC de lancer_notes.sh (busybox ash simulation_lanceur.sh [cas...])
# Bouchons : faux MainApp, faux wpa_supplicant, faux tsp2ev. Le vrai notes_e60 (ARM) tourne sous qemu-arm.
# Construire d'abord notes_e60 : sh src/notes_e60/build.sh
ICI=$(cd "$(dirname "$0")" && pwd)
DEPOT=$(cd "$ICI/../.." && pwd)
BASE=${SIM_DIR:-/tmp/e60_lanceur_sim}
QEMU=$(command -v ${QEMU:-qemu-arm})
OK=0; KO=0; RESUME=""
rm -rf "$BASE"; mkdir -p "$BASE/bin"
for a in $(busybox --list); do ln -s "$(command -v busybox)" "$BASE/bin/$a"; done
PATH="$BASE/bin:$PATH"; export PATH

prepare() {
    T="$BASE/$1"; ECHEC_CAS=0; echo "== cas $1 : $2"
    mkdir -p "$T/E60" "$T/qt" "$T/tmp"
    cp "$DEPOT/koreader-port/E60/lancer_notes.sh" "$T/E60/"
    cat >"$T/E60/notes_e60" <<X
#!/bin/sh
v=""; for q in \$(pidof MainApp); do [ "\$(cut -d' ' -f3 /proc/\$q/stat 2>/dev/null)" = Z ] || v="\$v \$q"; done
echo "notes MainApp='\$v' args=\$*" >>"$T/appels.txt"
exec $QEMU "$DEPOT/src/notes_e60/notes_e60" "\$@"
X
    cat >"$T/E60/tsp2ev" <<X
#!/bin/sh
case "\$1" in
--verifier)
    [ -f "$T/force_etat" ] && exit \$(cat "$T/force_etat")
    if [ -f "$T/etatA" ]; then
        for q in \$(cat "$T/etatA"); do
            case "\$(cut -d' ' -f3 /proc/\$q/stat 2>/dev/null)" in ""|Z) ;; *) exit 1 ;; esac
        done
    fi
    exit 0 ;;
--fifo)
    echo "\$0 \$*" >>"$T/appels.txt"
    [ -f "$T/tsp_refuse" ] && exit 2
    mkfifo "\$2"; exec 3<>"\$2"
    trap 'rm -f "\$2"; echo "tsp2ev arrete MainApp=\$(pidof MainApp)" >>"$T/appels.txt"; exit 0' TERM
    while :; do [ -f "$T/trait" ] && cat "$T/trait" >&3 && rm "$T/trait"; sleep 1; done ;;
esac
exit 3
X
    cp "$T/E60/tsp2ev" "$T/E60/tsp2ev_notes"
    printf '#!/bin/sh\nwhile :; do sleep 1; done\n' >"$T/qt/wpa_supplicant"
    cat >"$T/qt/MainApp" <<X
#!/bin/sh
echo "lancement \$* QWS=\$QWS_MOUSE_PROTO" >>"$T/lancements.txt"
[ -f "$T/ignore_term" ] && trap '' TERM
"$T/qt/wpa_supplicant" & echo "\$\$ \$!" >"$T/etatA"
while :; do sleep 1; done
X
    chmod +x "$T"/E60/* "$T"/qt/*
    mkfifo "$T/touches"; head -c 240000 /dev/zero >"$T/fb"; : >"$T/ioctls"
    # un trait : X=100 Y=300 P=400, X=200, P=0
    e() { printf "\\000\\000\\000\\000\\000\\000\\000\\000\\$(printf %03o $1)\\000\\$(printf %03o $2)\\000\\$(printf %03o $(($3 % 256)))\\$(printf %03o $(($3 / 256)))\\000\\000"; }
    { e 3 0 100; e 3 1 300; e 3 24 400; e 0 0 0; e 3 0 200; e 0 0 0; e 3 24 0; e 0 0 0; } >"$T/trait"
    export LN_E60_DIR="$T/E60" LN_DOSSIER="$T/Notes_E60" LN_MAINAPP_DIR="$T/qt" LN_KO_LOCK="$T/tmp/ko.pid" LN_TEST_LOCK="$T/tmp/test.pid"
    export LN_FIFO="$T/tmp/fifo" LN_STABLE=1 NOTES_E60_FB="$T/fb" NOTES_E60_EVENT="$T/touches" NOTES_E60_IOCTLS="$T/ioctls"
}
mainapp() { ( export QWS_MOUSE_PROTO=s5pc100_mouseplugin; exec "$T/qt/MainApp" -qws ) >/dev/null 2>&1 & sleep 2; }
lancer() { setsid nohup sh "$T/E60/lancer_notes.sh" </dev/null >/dev/null 2>&1 & LP=$!; }
attendre() { n=0; while [ $n -lt "${2:-30}" ]; do grep -q "$1" "$T/E60/notes.log" 2>/dev/null && return 0; sleep 1; n=$((n + 1)); done; return 1; }
touche() { printf "\\000\\000\\000\\000\\000\\000\\000\\000\\001\\000\\$(printf %03o $1)\\000\\001\\000\\000\\000" 1<>"$T/touches"; }
verifie() { d="$1"; shift; if "$@" >/dev/null 2>&1; then echo "   ok   : $d"; else echo "   ECHEC: $d"; ECHEC_CAS=1; fi; }
journal() { grep -q "$1" "$T/E60/notes.log"; }
pas_journal() { ! grep -q "$1" "$T/E60/notes.log"; }
vivant() { for q in $(pidof "$1"); do [ "$(cut -d' ' -f3 /proc/$q/stat 2>/dev/null)" = Z ] || return 0; done; return 1; }
lancements() { [ "$(wc -l <"$T/lancements.txt")" -eq "$1" ]; }
revenu() { sleep 2; verifie "MainApp relance une fois, avec son environnement" sh -c "[ \$(wc -l <$T/lancements.txt) -eq 2 ] && tail -1 $T/lancements.txt | grep -q 'lancement -qws QWS=s5pc100_mouseplugin'"; verifie "MainApp tourne" vivant MainApp; verifie "verrou et FIFO supprimes" sh -c "[ ! -e $T/tmp/ko.pid ] && [ ! -e $T/tmp/fifo ]"; }
intact() { verifie "MainApp jamais arrete" lancements 1; verifie "MainApp tourne" vivant MainApp; verifie "aucun dessin" test ! -s "$T/ioctls"; }
fin_cas() {
    if [ $ECHEC_CAS = 1 ]; then KO=$((KO + 1)); RESUME="$RESUME\n  ECHEC $1"; cat "$T/E60/notes.log"; else OK=$((OK + 1)); RESUME="$RESUME\n  ok    $1"; fi
    # nos bouchons seulement : par chemin, ou par dossier courant (MainApp relance = ./MainApp)
    pkill -9 -f "$T/" 2>/dev/null
    for q in $(pidof MainApp); do case "$(readlink /proc/$q/cwd)" in "$T"/*) kill -9 $q ;; esac; done
    sleep 1
    { vivant MainApp || vivant notes_e60; } && echo "   (note : un MainApp ou notes_e60 etranger au test tourne)"
}

cas_normal() {
    prepare normal "MainApp en etat A, un trait, bouton Retour"; mainapp; lancer
    attendre "strategie rapide"; sleep 3; touche 3; attendre "fin du lanceur"
    verifie "etat A verifie puis Wi-Fi arrete" journal "arret de udhcpc / wpa_supplicant"
    verifie "notes_e60 lance sans MainApp" grep -q "notes MainApp='' " "$T/appels.txt"
    verifie "tsp2ev_notes avec gomme" grep -q "tsp2ev_notes --fifo .* --gomme --periode 5" "$T/appels.txt"
    verifie "code 0" journal "notes_e60 termine, code 0"
    verifie "page enregistree (1 trait)" sh -c "grep -q '^FIN 1' $T/Notes_E60/page-0001.traits && [ -s $T/Notes_E60/page-0001.png ]"
    verifie "tsp2ev arrete (code 0) AVANT la relance de MainApp" sh -c "journal=$T/E60/notes.log; [ \$(grep -n 'tsp2ev termine (code 0)' \$journal | cut -d: -f1) -lt \$(grep -n 'MainApp relance' \$journal | cut -d: -f1) ]"
    revenu; fin_cas normal
}
cas_options() {
    prepare options "NOTES_OPTIONS et tsp2ev d'origine"; mainapp
    export NOTES_OPTIONS="--strategie doux" NOTES_GOMME=0; lancer; unset NOTES_OPTIONS NOTES_GOMME
    verifie "strategie doux" attendre "strategie doux"; sleep 2; touche 3; attendre "fin du lanceur"
    verifie "tsp2ev d'origine sans option" grep -q "E60/tsp2ev --fifo $T/tmp/fifo\$" "$T/appels.txt"
    revenu; fin_cas options
}
cas_echec() {
    prepare echec "notes_e60 echoue tout de suite"; printf '#!/bin/sh\nexit 2\n' >"$T/E60/notes_e60"; mainapp; lancer; attendre "fin du lanceur"
    verifie "code 2 journalise" journal "termine, code 2"; revenu; fin_cas echec
}
cas_plantage() {
    prepare plantage "notes_e60 tue brutalement (SIGSEGV)"; mainapp; lancer; attendre "strategie rapide"; sleep 1
    pkill -SEGV -f "/notes_e60 --fifo $T/"; attendre "fin du lanceur"
    verifie "plantage journalise" journal "notes_e60 termine, code 1[0-9][0-9]"; revenu; fin_cas plantage
}
cas_signal() {
    prepare signal "SIGTERM au lanceur pendant Notes"; mainapp; lancer; attendre "strategie rapide"; sleep 1
    kill -TERM "$(cat "$T/tmp/ko.pid")"; attendre "fin du lanceur"
    verifie "notes_e60 arrete proprement" journal "notes_e60: fin, code 0"
    verifie "page enregistree" grep -q '^FIN 1' "$T/Notes_E60/page-0001.traits"; revenu; fin_cas signal
}
cas_pas_etat_a() {
    prepare pas_etat_a "MainApp pas encore en etat A"; mainapp; echo 0 >"$T/force_etat"; lancer; sleep 4
    verifie "abandon" journal "pas en etat A stable"; intact; fin_cas pas_etat_a
}
cas_stylet_occupe() {
    prepare stylet_occupe "stylet jamais libre apres l'arret de MainApp"; mainapp; echo 1 >"$T/force_etat"; lancer; attendre "fin du lanceur"
    verifie "Notes pas lance" journal "le stylet n'est pas libre"; verifie "aucun dessin" test ! -s "$T/ioctls"; revenu; fin_cas stylet_occupe
}
cas_tsp_refuse() {
    prepare tsp_refuse "tsp2ev refuse de demarrer"; touch "$T/tsp_refuse"; mainapp; lancer; attendre "fin du lanceur"
    verifie "Notes pas lance" journal "tsp2ev n'a pas demarre"; verifie "aucun dessin" test ! -s "$T/ioctls"; revenu; fin_cas tsp_refuse
}
cas_absent() {
    prepare absent "notes_e60 absent"; rm "$T/E60/notes_e60"; mainapp; lancer; sleep 3
    verifie "erreur" journal "absent ou non executable"; intact; fin_cas absent
}
cas_verrou() {
    prepare verrou "lancer_koreader.sh deja en cours"; mainapp; sleep 100 & echo $! >"$T/tmp/ko.pid"; S=$!; lancer; sleep 3
    verifie "refus" journal "deja en cours"; intact; verifie "verrou d'autrui conserve" test -f "$T/tmp/ko.pid"; kill $S; fin_cas verrou
}
cas_sans_mainapp() {
    prepare sans_mainapp "MainApp deja arrete (futur menu)"; echo "QWS_MOUSE_PROTO=s5pc100_mouseplugin" >"$T/E60/mainapp.env"; : >"$T/lancements.txt"
    lancer; attendre "strategie rapide"; sleep 2; touche 3; attendre "fin du lanceur"; sleep 2
    verifie "mainapp.env conserve" journal "MainApp ne tourne pas"
    verifie "MainApp relance avec cet environnement" grep -q "QWS=s5pc100_mouseplugin" "$T/lancements.txt"; verifie "MainApp tourne" vivant MainApp; fin_cas sans_mainapp
}
cas_kill9() {
    prepare kill9 "MainApp ignore SIGTERM"; touch "$T/ignore_term"; mainapp; lancer; attendre "strategie rapide" 40; sleep 1; touche 3; attendre "fin du lanceur"
    verifie "kill -9 apres 5 s" journal "encore presents apres 5 s"; revenu; fin_cas kill9
}
CAS=${*:-"normal options echec plantage signal pas_etat_a stylet_occupe tsp_refuse absent verrou sans_mainapp kill9"}
for c in $CAS; do "cas_$c"; done
printf "\n=== RESUME : %d cas reussis, %d en echec$RESUME\n" $OK $KO
rm -rf "$BASE"
[ $KO -eq 0 ]
