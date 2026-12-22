#!/bin/sh
# test_stylet.sh : premier test du stylet (tsp2ev --afficher) sur Samsung E60
# BusyBox 1.14 ash. Journal : /home/E60/tsp_test.log
#
# Lancement depuis telnet (la session telnet VA ETRE COUPEE : le Wi-Fi est arrete) :
#   setsid nohup sh /home/E60/test_stylet.sh 40 </dev/null >/dev/null 2>&1 &
# (si setsid est absent :  nohup sh /home/E60/test_stylet.sh 40 </dev/null >/dev/null 2>&1 & )
#
# Deroulement :
#   1. tsp2ev --verifier (lecture seule). Abandon sans rien toucher si etat anormal.
#   2. arret de MainApp (environnement sauve pour la relance, comme lancer_koreader.sh)
#   3. arret de wpa_supplicant et udhcpc (ils ont herite des descripteurs du stylet
#      de MainApp ; ktouchparserd tourne encore, donc la derniere fermeture
#      l'arrete proprement, sans blocage)
#   4. verification : plus aucun detenteur, plus de ktouchparserd (etat B)
#   5. tsp2ev --afficher DUREE (ouvre, demarre son parseur, affiche, ferme proprement)
#   6. relance TOUJOURS MainApp, puis tsp2ev --verifier (attendu : etat A)
# Pendant l'etape 5 (environ 10 a 15 s apres le lancement, pendant DUREE s) :
# toucher les 4 coins puis le centre avec le stylet, tracer un trait, survoler sans
# toucher, appuyer longtemps sans bouger. Ensuite : reactiver le Wi-Fi dans
# l'interface Samsung, se reconnecter en telnet et lire le journal :
#   cat /home/E60/tsp_test.log

trap '' HUP

E60_DIR=/home/E60
TSP2EV="$E60_DIR/tsp2ev"
LOG="$E60_DIR/tsp_test.log"
MAINAPP_DIR=/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin
MAINAPP_ENV="$E60_DIR/mainapp.env"
LOCK=/tmp/test_stylet.pid
DUREE="${1:-40}"

[ -f "$LOG" ] && mv -f "$LOG" "$LOG.old"
exec >"$LOG" 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

case "$DUREE" in
    ''|*[!0-9]*) log "ERREUR : duree invalide '$DUREE'"; exit 1 ;;
esac
if [ "$DUREE" -lt 5 ] || [ "$DUREE" -gt 300 ]; then
    log "ERREUR : duree hors 5..300 s"; exit 1
fi

if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK" 2>/dev/null)" 2>/dev/null; then
    log "deja en cours (pid $(cat "$LOCK")), abandon"; exit 1
fi
if [ -f /tmp/lancer_koreader.pid ] && kill -0 "$(cat /tmp/lancer_koreader.pid 2>/dev/null)" 2>/dev/null; then
    log "lancer_koreader.sh est en cours, abandon"; exit 1
fi
echo $$ >"$LOCK"

fin() { rm -f "$LOCK"; log "fin du test (code $1)"; exit "$1"; }

mainapp_pids() {
    p="$(pidof MainApp 2>/dev/null)"
    if [ -z "$p" ]; then
        p="$(ps | grep '[M]ainApp' | sed 's/^ *//' | cut -d' ' -f1)"
    fi
    echo $p
}

relaunch_mainapp() {
    if [ -n "$(mainapp_pids)" ]; then
        log "MainApp tourne deja, pas de relance"
        return
    fi
    log "relance de MainApp"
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

# arret "doux" d'une liste de pid : TERM, 5 s, puis KILL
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
    return 0
}

verifier() {
    "$TSP2EV" --verifier
    VRC=$?
    log "tsp2ev --verifier : code $VRC (0 = libre, 1 = occupe, 3 = anormal)"
}

log "test du stylet, duree de lecture $DUREE s"

# --- 0. pre-verifications sans effet -------------------------------------------
if [ ! -x "$TSP2EV" ]; then
    chmod +x "$TSP2EV" 2>/dev/null
    [ -x "$TSP2EV" ] || { log "ERREUR : $TSP2EV absent ou non executable"; fin 1; }
fi
if ls -l /proc/$$/fd 2>/dev/null | grep -E 'ttySAC2|s5p_tsp' >/dev/null; then
    log "ERREUR : ce script a herite d'un descripteur du stylet :"
    ls -l /proc/$$/fd
    log "abandon (lancer le script depuis une session telnet ordinaire)"; fin 1
fi
verifier
case "$VRC" in
    0|1) ;;
    *) log "ERREUR : etat anormal ou tsp2ev inutilisable, on ne touche a rien"; fin 1 ;;
esac

log "debut dans 3 s : le Wi-Fi et telnet vont etre coupes"
sleep 3

# --- 1. arret de MainApp ---------------------------------------------------------
PIDS="$(mainapp_pids)"
if [ -n "$PIDS" ]; then
    set -- $PIDS
    if [ -r "/proc/$1/environ" ]; then
        tr '\0' '\n' <"/proc/$1/environ" >"$MAINAPP_ENV" 2>/dev/null
        log "environnement de MainApp sauve dans $MAINAPP_ENV"
    fi
    log "arret de MainApp (pid $PIDS)"
    stop_pids $PIDS
    if [ -n "$(mainapp_pids)" ]; then
        log "ERREUR : impossible d'arreter MainApp"; fin 1
    fi
    log "MainApp arrete"
else
    log "MainApp ne tourne pas"
fi

# --- 2. arret des heritiers (Wi-Fi) ------------------------------------------------
verifier
if [ "$VRC" = "3" ]; then
    log "ERREUR : etat anormal apres l'arret de MainApp (detenteurs sans thread ?)"
    log "on ne tue rien d'autre ; relance de MainApp"
    relaunch_mainapp; fin 1
fi
if [ "$VRC" = "1" ]; then
    WPIDS="$(pidof udhcpc 2>/dev/null) $(pidof wpa_supplicant 2>/dev/null)"
    WPIDS="$(echo $WPIDS)"
    if [ -n "$WPIDS" ]; then
        log "arret de udhcpc / wpa_supplicant (pid $WPIDS) : Wi-Fi coupe"
        stop_pids $WPIDS
    fi
    sleep 2
    verifier
fi
if [ "$VRC" != "0" ]; then
    log "ERREUR : le stylet n'est pas libre (etat B requis). Voir les detenteurs ci-dessus."
    relaunch_mainapp; fin 1
fi

# --- 3. lecture du stylet ----------------------------------------------------------
log "LECTURE : $TSP2EV --afficher $DUREE  (toucher l'ecran avec le stylet maintenant)"
"$TSP2EV" --afficher "$DUREE" &
TPID=$!
LIMITE=$((DUREE + 20))
t=0
while kill -0 "$TPID" 2>/dev/null && [ $t -lt $LIMITE ]; do
    sleep 1
    t=$((t + 1))
done
if kill -0 "$TPID" 2>/dev/null; then
    log "tsp2ev encore present apres $LIMITE s -> SIGTERM (jamais kill -9)"
    kill -TERM "$TPID" 2>/dev/null
    t=0
    while kill -0 "$TPID" 2>/dev/null && [ $t -lt 10 ]; do sleep 1; t=$((t + 1)); done
fi
if kill -0 "$TPID" 2>/dev/null; then
    log "ATTENTION : tsp2ev (pid $TPID) ne s'arrete pas ; etat : $(cat /proc/$TPID/stat 2>/dev/null | cut -d' ' -f3)"
    log "on ne le tue PAS (risque de blocage en etat D). Redemarrer la liseuse apres lecture du journal."
    TRC=99
else
    wait "$TPID"
    TRC=$?
fi
log "tsp2ev --afficher termine, code $TRC"

sleep 1
verifier
[ "$VRC" = "0" ] || log "ATTENTION : etat inattendu apres le test (attendu 0)"

# --- 4. retour a l'interface Samsung -----------------------------------------------
relaunch_mainapp
sleep 15
verifier
log "(attendu : code 1 = MainApp tient le stylet et ktouchparserd tourne)"
log "reactiver le Wi-Fi dans l'interface Samsung pour retrouver telnet"
fin 0
