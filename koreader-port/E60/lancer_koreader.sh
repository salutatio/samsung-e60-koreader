#!/bin/sh
# lancer_koreader.sh : lance KOReader sur Samsung E60 (BusyBox 1.14 ash), depuis telnet.
# Version avec stylet (tsp2ev --fifo). Version precedente (boutons seuls) :
# /home/user/E60_koreader_port/E60/lancer_koreader.sh (cote PC) pour revenir en arriere.
#
# Lancement conseille (survit a la coupure de la session telnet, qui VA etre coupee :
# le Wi-Fi est arrete pour liberer le stylet) :
#   setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &
# (si setsid est absent :  nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 & )
#
# Etapes :
#   1. arret de MainApp (UI Samsung), environnement sauve pour la relance
#   2. stylet : arret de udhcpc / wpa_supplicant (ils ont herite des descripteurs du
#      stylet de MainApp ; ktouchparserd tourne encore, donc leur fermeture l'arrete
#      proprement), tsp2ev --verifier = 0 (etat B), puis tsp2ev --fifo en arriere-plan.
#      En cas d'echec : KOReader avec les boutons seuls (avertissement dans le journal).
#   3. KOReader (boucle tant que code 85 = redemarrage ; tsp2ev reste actif)
#   4. arret de tsp2ev (SIGTERM, attente bornee, JAMAIS kill -9), tsp2ev --verifier
#   5. relance TOUJOURS MainApp, avec l'environnement qu'il avait au depart.
#      Le Wi-Fi reste coupe : le reactiver dans l'interface Samsung.
# Lance aussi par menu_demarrage.sh (menu de demarrage) : MainApp est alors DEJA arrete et
# son environnement deja sauve dans mainapp.env ; le lanceur le constate ("MainApp ne tourne
# pas"), garde mainapp.env tel quel et continue normalement.
# Variables optionnelles : KO_E60_NIBBLE_SWAP=1, KO_E60_DEBUG=1 (reader.lua -d),
#   KO_E60_STYLET=0 (ne pas toucher au Wi-Fi ni au stylet : boutons seuls).
# Les variables LK_* ne servent qu'aux tests sur PC (chemins) ; ne pas les definir.
#
# Pourquoi jamais kill -9 sur tsp2ev : SIGKILL ne peut pas etre bloque. Si tsp2ev est
# tue alors que s5p_tsp est ouvert sans ktouchparserd (fenetre open -> ioctl 5, ou
# situation "bloquee" qu'il signale), la fin du processus ferme s5p_tsp, et le pilote
# attend un thread inexistant (wait_for_completion) : processus en etat D, impossible
# a tuer, stylet perdu jusqu'au redemarrage. Avec SIGTERM, tsp2ev verifie que son
# thread tourne avant de fermer (fermeture propre, etat B retabli).

trap '' HUP

E60_DIR=${LK_E60_DIR:-/home/E60}
LOG="$E60_DIR/koreader.log"
TSP_LOG="$E60_DIR/tsp2ev.log"
TSP2EV="$E60_DIR/tsp2ev"
KO_DIR=${LK_KO_DIR:-/home/koreader}
BOOKS=${LK_BOOKS:-/home/Books}
MAINAPP_DIR=${LK_MAINAPP_DIR:-/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin}
MAINAPP_ENV="$E60_DIR/mainapp.env"
LOCK=${LK_LOCK:-/tmp/lancer_koreader.pid}
TEST_LOCK=${LK_TEST_LOCK:-/tmp/test_stylet.pid}
FIFO=${LK_FIFO:-/tmp/e60_tsp.fifo}  # meme chemin que dans koreader/frontend/device/samsunge60/device.lua
TSP_STOP_WAIT=15

# Journal : on garde au plus ~200 Ko de l'ancien log
if [ -f "$LOG" ]; then
    tail -c 200000 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
fi
exec >>"$LOG" 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

# Pas deux instances en meme temps, ni pendant test_stylet.sh
if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK" 2>/dev/null)" 2>/dev/null; then
    log "deja en cours (pid $(cat "$LOCK")), abandon"
    exit 1
fi
if [ -f "$TEST_LOCK" ] && kill -0 "$(cat "$TEST_LOCK" 2>/dev/null)" 2>/dev/null; then
    log "test_stylet.sh est en cours, abandon"
    exit 1
fi
echo $$ >"$LOCK"

mainapp_pids() {
    p="$(pidof MainApp 2>/dev/null)"
    if [ -z "$p" ]; then
        p="$(ps | grep '[M]ainApp' | sed 's/^ *//' | cut -d' ' -f1)"
    fi
    # ignore les processus termines (zombies, etat Z) : un MainApp tue mais pas encore
    # recupere par init ne doit ni bloquer la relance ni faire croire qu'il tourne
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
    log "relance de MainApp"
    (
        # Restaure l'environnement d'origine de MainApp (QWS_*, LD_LIBRARY_PATH, ...) s'il a ete sauve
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

# arret "doux" d'une liste de pid : TERM, 5 s, puis KILL (repris de test_stylet.sh ;
# jamais utilise pour tsp2ev)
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

# tsp2ev --verifier (lecture seule de /proc) ; sortie dans le journal, code dans VRC
verifier() {
    "$TSP2EV" --verifier
    VRC=$?
    log "tsp2ev --verifier : code $VRC (0 = libre, 1 = occupe, 3 = anormal)"
}

TSP_PID=""

# Demarre le stylet. Ne bloque jamais ; en cas d'echec TSP_PID reste vide.
start_stylus() {
    if [ "$KO_E60_STYLET" = "0" ]; then
        log "KO_E60_STYLET=0 : stylet desactive, Wi-Fi laisse tel quel"
        return 1
    fi
    if [ ! -x "$TSP2EV" ]; then
        chmod +x "$TSP2EV" 2>/dev/null
        [ -x "$TSP2EV" ] || { log "ATTENTION : $TSP2EV absent ou non executable : boutons seuls"; return 1; }
    fi
    # ce script ne doit tenir aucun descripteur du stylet (tsp2ev en heriterait)
    if ls -l /proc/$$/fd 2>/dev/null | grep -E 'ttySAC2|s5p_tsp' >/dev/null; then
        log "ATTENTION : ce script a herite d'un descripteur du stylet : boutons seuls"
        return 1
    fi
    verifier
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
        log "ATTENTION : le stylet n'est pas libre (etat B requis, code $VRC) : boutons seuls."
        log "            (code 3 = anormal : on ne tue rien d'autre ; voir les detenteurs ci-dessus)"
        return 1
    fi
    # FIFO restee d'un ancien lancement : la supprimer, sinon l'attente ci-dessous
    # la verrait tout de suite (tsp2ev la recree de toute facon)
    if [ -p "$FIFO" ]; then
        log "ancienne FIFO $FIFO supprimee"
        rm -f "$FIFO"
    fi
    log "demarrage : $TSP2EV --fifo $FIFO (journal $TSP_LOG)"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] lancer_koreader.sh : tsp2ev --fifo $FIFO" >>"$TSP_LOG"
    "$TSP2EV" --fifo "$FIFO" </dev/null >>"$TSP_LOG" 2>&1 &
    TSP_PID=$!
    # attente de la FIFO (5 s au plus)
    t=0
    while [ ! -p "$FIFO" ] && [ $t -lt 5 ] && kill -0 "$TSP_PID" 2>/dev/null; do
        sleep 1    # BusyBox 1.14 : secondes entieres seulement
        t=$((t + 1))
    done
    if [ -p "$FIFO" ] && kill -0 "$TSP_PID" 2>/dev/null; then
        log "tsp2ev actif (pid $TSP_PID), FIFO $FIFO prete"
        return 0
    fi
    if kill -0 "$TSP_PID" 2>/dev/null; then
        log "ATTENTION : FIFO absente apres 5 s, tsp2ev (pid $TSP_PID) tourne encore : boutons seuls"
        log "            (tsp2ev sera arrete par SIGTERM a la fin, avant la relance de MainApp)"
        return 1
    fi
    wait "$TSP_PID"
    log "ATTENTION : tsp2ev s'est arrete au demarrage (code $?, 2 = refus) : boutons seuls. Voir $TSP_LOG"
    TSP_PID=""
    return 1
}

# Arrete tsp2ev : SIGTERM puis attente bornee. JAMAIS kill -9 (voir en-tete).
stop_stylus() {
    [ -z "$TSP_PID" ] && return 0
    if ! kill -0 "$TSP_PID" 2>/dev/null; then
        wait "$TSP_PID"
        log "tsp2ev (pid $TSP_PID) deja termine (code $?)"
        TSP_PID=""
        return 0
    fi
    log "arret de tsp2ev (pid $TSP_PID) : SIGTERM, attente $TSP_STOP_WAIT s au plus"
    kill -TERM "$TSP_PID" 2>/dev/null
    t=0
    while kill -0 "$TSP_PID" 2>/dev/null && [ $t -lt $TSP_STOP_WAIT ]; do
        sleep 1
        t=$((t + 1))
    done
    if kill -0 "$TSP_PID" 2>/dev/null; then
        log "ATTENTION : tsp2ev (pid $TSP_PID) ne s'arrete pas ; etat : $(cut -d' ' -f3 /proc/$TSP_PID/stat 2>/dev/null)"
        log "            on ne le tue PAS (risque de blocage en etat D). Redemarrer la liseuse apres lecture de $TSP_LOG"
        TSP_PID=""
        return 1
    fi
    wait "$TSP_PID"
    log "tsp2ev termine (code $?)"
    TSP_PID=""
    return 0
}

# --- 1. Arret de MainApp -----------------------------------------------------
PIDS="$(mainapp_pids)"
if [ -n "$PIDS" ]; then
    # Sauve son environnement pour la relance
    set -- $PIDS
    if [ -r "/proc/$1/environ" ]; then
        tr '\0' '\n' <"/proc/$1/environ" >"$MAINAPP_ENV" 2>/dev/null
        log "environnement de MainApp sauve dans $MAINAPP_ENV"
    fi
    log "arret de MainApp (pid $PIDS)"
    kill $PIDS 2>/dev/null
    i=0
    while [ $i -lt 5 ] && [ -n "$(mainapp_pids)" ]; do
        sleep 1
        i=$((i + 1))
    done
    PIDS="$(mainapp_pids)"
    if [ -n "$PIDS" ]; then
        log "MainApp encore present apres 5 s -> kill -9 $PIDS"
        kill -9 $PIDS 2>/dev/null
        sleep 1
    fi
    if [ -n "$(mainapp_pids)" ]; then
        log "ERREUR : impossible d'arreter MainApp, abandon (dessiner avec MainApp actif fige l'appareil)"
        rm -f "$LOCK"
        exit 1
    fi
    log "MainApp arrete"
else
    if [ -s "$MAINAPP_ENV" ]; then
        log "MainApp ne tourne pas (deja arrete, par exemple par menu_demarrage.sh) : $MAINAPP_ENV conserve"
    else
        log "MainApp ne tourne pas et $MAINAPP_ENV absent : la relance utilisera l'environnement herite"
    fi
fi

# --- 2. Stylet (facultatif) ----------------------------------------------------
if ! cd "$KO_DIR"; then
    log "ERREUR : $KO_DIR introuvable"
    relaunch_mainapp
    rm -f "$LOCK"
    exit 1
fi
start_stylus || log "KOReader sans stylet (boutons seuls)"

# --- 3. KOReader ---------------------------------------------------------------
export KO_E60=1
export KOREADER_DIR="$KO_DIR"
export LC_ALL="en_US.UTF-8"
export STARDICT_DATA_DIR="data/dict"
# Fichier de log de KOReader lui-meme : crash.log (comme le koreader.sh Kindle)
if [ -e crash.log ]; then
    tail -c 500000 crash.log >crash.log.new && mv -f crash.log.new crash.log
fi

set --
[ "$KO_E60_DEBUG" = "1" ] && set -- -d
[ -d "$BOOKS" ] && set -- "$@" "$BOOKS"

RET=85
while [ "$RET" -eq 85 ]; do
    if [ -n "$TSP_PID" ] && ! kill -0 "$TSP_PID" 2>/dev/null; then
        log "ATTENTION : tsp2ev (pid $TSP_PID) s'est arrete : stylet indisponible. Voir $TSP_LOG"
    fi
    log "demarrage KOReader : ./luajit ./reader.lua $*"
    ./luajit ./reader.lua "$@" >>crash.log 2>&1
    RET=$?
    log "KOReader termine, code $RET"
done

# --- 4. Arret du stylet, AVANT la relance de MainApp ------------------------------
if [ -n "$TSP_PID" ]; then
    if stop_stylus; then
        sleep 1
        verifier
        [ "$VRC" = "0" ] || log "ATTENTION : etat inattendu apres l'arret de tsp2ev (attendu 0)"
    fi
fi
[ -p "$FIFO" ] && log "note : $FIFO existe encore (tsp2ev ne l'a pas supprimee)"

# --- 5. Retour a l'interface Samsung -------------------------------------------
relaunch_mainapp
log "Wi-Fi : le reactiver dans l'interface Samsung pour retrouver telnet"
rm -f "$LOCK"
log "fin du lanceur"
exit 0
