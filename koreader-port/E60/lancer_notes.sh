#!/bin/sh
# lancer_notes.sh : lance Notes (ecriture au stylet) sur Samsung E60 (BusyBox 1.14 ash).
# Calque sur lancer_koreader.sh ; memes regles de securite (docs/securite.md, docs/stylet.md).
#
# Lancement depuis telnet (la session VA etre coupee : le Wi-Fi est arrete) :
#   setsid nohup sh /home/E60/lancer_notes.sh </dev/null >/dev/null 2>&1 &
# Essai d'une autre strategie d'affichage :
#   NOTES_OPTIONS="--strategie doux" setsid nohup sh /home/E60/lancer_notes.sh </dev/null >/dev/null 2>&1 &
#
# Etapes :
#   0. verrous (partages avec lancer_koreader.sh) ; programmes presents
#   1. MainApp arrete SEULEMENT s'il est en etat A stable (il tient le stylet et ktouchparserd
#      tourne) ; sinon on ne touche a rien. MainApp absent : on continue (futur menu).
#   2. Wi-Fi coupe (udhcpc, wpa_supplicant), etat B verifie, tsp2ev --fifo
#   3. notes_e60, jusqu'a Quitter / bouton Retour
#   4. tsp2ev arrete par SIGTERM (JAMAIS kill -9), etat verifie
#   5. MainApp relance avec son environnement, quoi qu'il arrive (trap). Seule exception :
#      notes_e60 impossible a arreter (deux programmes d'affichage figeraient la liseuse).
# Pages dans /home/Notes_E60. Journal : /home/E60/notes.log (100 Ko gardes au plus au lancement).
# Variables : NOTES_OPTIONS (options de notes_e60), NOTES_GOMME=0 (tsp2ev d'origine, sans
# gomme physique). Les variables LN_* ne servent qu'aux tests sur PC ; ne pas les definir.

trap '' HUP

E60_DIR=${LN_E60_DIR:-/home/E60}
LOG="$E60_DIR/notes.log"
NOTES="$E60_DIR/notes_e60"
DOSSIER=${LN_DOSSIER:-/home/Notes_E60}
MAINAPP_DIR=${LN_MAINAPP_DIR:-/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin}
MAINAPP_ENV="$E60_DIR/mainapp.env"
KO_LOCK=${LN_KO_LOCK:-/tmp/lancer_koreader.pid}     # verrou de lancer_koreader.sh : exclusion mutuelle
TEST_LOCK=${LN_TEST_LOCK:-/tmp/test_stylet.pid}
FIFO=${LN_FIFO:-/tmp/e60_tsp.fifo}
STABLE=${LN_STABLE:-3}
TSP_STOP_WAIT=15
NOTES_STOP_WAIT=20

if [ -f "$LOG" ]; then
    tail -c 100000 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
fi
exec >>"$LOG" 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
log "=== lancer_notes.sh (pid $$)"

TSP2EV="$E60_DIR/tsp2ev"
TSP_OPT=""
if [ "$NOTES_GOMME" != "0" ] && [ -f "$E60_DIR/tsp2ev_notes" ]; then
    TSP2EV="$E60_DIR/tsp2ev_notes"
    TSP_OPT="--gomme --periode 5"
fi

# --- 0. Verrous et prerequis : jusqu'ici rien n'est modifie ----------------------
for l in "$KO_LOCK" "$TEST_LOCK"; do
    if [ -f "$l" ] && kill -0 "$(cat "$l" 2>/dev/null)" 2>/dev/null; then
        log "deja en cours : $l (pid $(cat "$l")) ; abandon"
        exit 1
    fi
done
if [ -n "$(pidof menu_e60 notes_e60 luajit 2>/dev/null)" ]; then
    log "un autre programme d'affichage tourne (menu_e60, notes_e60 ou luajit) ; abandon"
    exit 1
fi
for f in "$NOTES" "$TSP2EV"; do
    [ -x "$f" ] || chmod +x "$f" 2>/dev/null
    if [ ! -x "$f" ]; then
        log "ERREUR : $f absent ou non executable ; abandon, rien n'est modifie"
        exit 1
    fi
done
if ls -l /proc/$$/fd 2>/dev/null | grep -E 'ttySAC2|s5p_tsp' >/dev/null; then
    log "ERREUR : ce script a herite d'un descripteur du stylet ; abandon"
    exit 1
fi
echo $$ >"$KO_LOCK"

RELANCER=0      # 1 = MainApp est arrete, a relancer en sortant
FIN_FAITE=0
TSP_PID=""
NOTES_PID=""

mainapp_pids() {
    p="$(pidof MainApp 2>/dev/null)"
    if [ -z "$p" ]; then
        p="$(ps | grep '[M]ainApp' | sed 's/^ *//' | cut -d' ' -f1)"
    fi
    # les processus termines (zombies, etat Z) ne comptent pas
    r=""
    for q in $p; do
        st="$(cut -d' ' -f3 "/proc/$q/stat" 2>/dev/null)"
        [ -n "$st" ] && [ "$st" != "Z" ] && r="$r $q"
    done
    echo $r
}

relaunch_mainapp() {
    if [ -n "$(mainapp_pids)" ]; then
        log "MainApp tourne deja, pas de relance"
        return
    fi
    (
        if [ -s "$MAINAPP_ENV" ]; then
            while IFS= read -r line; do
                case "$line" in
                    *=*) export "$line" ;;
                esac
            done <"$MAINAPP_ENV"
        fi
        cd "$MAINAPP_DIR" && exec ./MainApp -qws
    ) </dev/null >/dev/null 2>&1 &
    log "MainApp relance (pid $!)"
}

# arret "doux" : TERM, 5 s, puis KILL. Jamais utilise pour tsp2ev ni notes_e60.
stop_pids() {
    [ -z "$*" ] && return 0
    kill $* 2>/dev/null
    i=0
    while [ $i -lt 5 ]; do
        reste=""
        for p in $*; do kill -0 "$p" 2>/dev/null && reste="$reste $p"; done
        [ -z "$reste" ] && return 0
        sleep 1
        i=$((i + 1))
    done
    log "encore presents apres 5 s : $reste -> kill -9"
    kill -9 $reste 2>/dev/null
    sleep 1
}

verifier() {
    "$TSP2EV" --verifier
    VRC=$?
    log "tsp2ev --verifier : code $VRC (0 = libre, 1 = occupe, 3 = anormal)"
}

# attend la fin de $1 au plus $2 s ; 0 = termine
attendre_pid() {
    t=0
    while kill -0 "$1" 2>/dev/null && [ $t -lt "$2" ]; do sleep 1; t=$((t + 1)); done
    ! kill -0 "$1" 2>/dev/null
}

stop_stylus() {
    [ -z "$TSP_PID" ] && return 0
    kill -TERM "$TSP_PID" 2>/dev/null
    if attendre_pid "$TSP_PID" $TSP_STOP_WAIT; then
        wait "$TSP_PID"
        log "tsp2ev termine (code $?)"
        sleep 1
        verifier
    else
        log "ATTENTION : tsp2ev (pid $TSP_PID) ne s'arrete pas, on ne le tue PAS (etat D). Redemarrer la liseuse."
    fi
    TSP_PID=""
}

fin() {
    [ "$FIN_FAITE" = 1 ] && return 0
    FIN_FAITE=1
    if [ -n "$NOTES_PID" ] && kill -0 "$NOTES_PID" 2>/dev/null; then
        log "arret de notes_e60 (pid $NOTES_PID) : SIGTERM, la page est enregistree"
        kill -TERM "$NOTES_PID" 2>/dev/null
        if ! attendre_pid "$NOTES_PID" $NOTES_STOP_WAIT; then
            log "notes_e60 ne s'arrete pas -> kill -9"
            kill -9 "$NOTES_PID" 2>/dev/null
            if ! attendre_pid "$NOTES_PID" 3; then
                log "ERREUR : notes_e60 bloque dans le pilote de l'ecran : MainApp n'est PAS relance."
                log "         Retirer la batterie puis redemarrer."
                RELANCER=0
            fi
        fi
    fi
    stop_stylus
    [ -p "$FIFO" ] && log "note : $FIFO existe encore"
    if [ "$RELANCER" = 1 ]; then
        relaunch_mainapp
        log "Wi-Fi : le reactiver dans l'interface Samsung pour retrouver telnet"
    fi
    [ "$(cat "$KO_LOCK" 2>/dev/null)" = "$$" ] && rm -f "$KO_LOCK"
    log "fin du lanceur"
}
trap 'fin' EXIT
trap 'log "signal recu"; fin; exit 1' INT TERM

# --- 1. MainApp --------------------------------------------------------------------
PIDS="$(mainapp_pids)"
if [ -n "$PIDS" ]; then
    verifier
    if [ "$VRC" = 1 ]; then
        sleep "$STABLE"
        "$TSP2EV" --verifier >/dev/null 2>&1
        VRC=$?
    fi
    if [ "$VRC" != 1 ] || [ "$(mainapp_pids)" != "$PIDS" ]; then
        log "MainApp n'est pas en etat A stable (code $VRC) : on ne touche a rien"
        exit 1
    fi
    set -- $PIDS
    if tr '\0' '\n' <"/proc/$1/environ" >"$MAINAPP_ENV.tmp" 2>/dev/null && [ -s "$MAINAPP_ENV.tmp" ]; then
        mv -f "$MAINAPP_ENV.tmp" "$MAINAPP_ENV"
        log "environnement de MainApp sauve"
    else
        rm -f "$MAINAPP_ENV.tmp"
        log "ATTENTION : environnement de MainApp illisible, ancien $MAINAPP_ENV conserve"
    fi
    log "arret de MainApp (pid $PIDS)"
    RELANCER=1
    stop_pids $PIDS
    if [ -n "$(mainapp_pids)" ]; then
        log "ERREUR : impossible d'arreter MainApp : on ne dessine pas"
        RELANCER=0
        exit 1
    fi
else
    log "MainApp ne tourne pas : $MAINAPP_ENV conserve"
    RELANCER=1
fi

# --- 2. Stylet ----------------------------------------------------------------------
verifier
if [ "$VRC" = 1 ]; then
    WPIDS="$(echo $(pidof udhcpc 2>/dev/null) $(pidof wpa_supplicant 2>/dev/null))"
    if [ -n "$WPIDS" ]; then
        log "arret de udhcpc / wpa_supplicant (pid $WPIDS) : Wi-Fi coupe"
        stop_pids $WPIDS
    fi
    sleep 2
    verifier
fi
if [ "$VRC" != 0 ]; then
    log "ERREUR : le stylet n'est pas libre (code $VRC) : Notes n'est pas lance"
    exit 1
fi
[ -p "$FIFO" ] && rm -f "$FIFO"     # reste d'un ancien lancement
log "demarrage : $TSP2EV --fifo $FIFO $TSP_OPT"
"$TSP2EV" --fifo "$FIFO" $TSP_OPT </dev/null &
TSP_PID=$!
t=0
while [ ! -p "$FIFO" ] && [ $t -lt 5 ] && kill -0 "$TSP_PID" 2>/dev/null; do
    sleep 1
    t=$((t + 1))
done
sleep 1     # la FIFO precede l'ouverture du stylet : laisser tsp2ev refuser s'il le doit
if [ ! -p "$FIFO" ] || ! kill -0 "$TSP_PID" 2>/dev/null; then
    log "ERREUR : tsp2ev n'a pas demarre : Notes n'est pas lance"
    exit 1
fi

# --- 3. Notes -----------------------------------------------------------------------
if [ -n "$(mainapp_pids)" ]; then
    log "ERREUR : MainApp est revenu : on ne dessine pas"
    exit 1
fi
log "demarrage : $NOTES $NOTES_OPTIONS"
"$NOTES" --fifo "$FIFO" --dossier "$DOSSIER" $NOTES_OPTIONS </dev/null &
NOTES_PID=$!
wait "$NOTES_PID"       # un signal recu ici est traite par le trap
RC=$?
NOTES_PID=""
log "notes_e60 termine, code $RC (0 = normal, 2 = ecran, 3 = stylet, 4 = page non enregistree, 5 = MainApp, 128+n = signal n)"
[ -n "$TSP_PID" ] && ! kill -0 "$TSP_PID" 2>/dev/null && log "ATTENTION : tsp2ev s'etait arrete"

# --- 4 et 5 : arret du stylet puis relance de MainApp, dans fin() -----------------------
exit "$RC"
