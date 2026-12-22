#!/bin/sh
# menu_demarrage.sh : menu de demarrage "KOReader ou Samsung" (Samsung E60, BusyBox 1.14 ash).
#
# Lance au demarrage, DETACHE (ne bloque jamais rcS) :
#   setsid nohup /bin/sh /home/E60/menu_demarrage.sh </dev/null >/dev/null 2>&1 &
# (par /home/Custom/customrun.sh en phase de test, par /home/Custom/permarun.sh ensuite).
#
# Deroulement :
#   0. /home/E60/MENU_OFF existe -> sortie immediate (menu desactive). Verrou anti double lancement.
#   1. attente que MainApp soit lance ET tienne le stylet avec ktouchparserd actif
#      (tsp2ev --verifier = 1), au plus ATTENTE_MAX s. Sinon : on ne touche a RIEN (Samsung).
#      (tuer MainApp entre l'ouverture de s5p_tsp et le demarrage du parseur bloquerait
#      le processus en etat D.)
#   2. environnement de MainApp sauve (mainapp.env), arret de MainApp (TERM, KILL apres 5 s).
#      MainApp impossible a arreter -> abandon SANS dessiner (dessiner avec MainApp actif fige
#      la liseuse).
#   3. menu (menu_e60) : Page suivante = KOReader, Page precedente = Samsung,
#      aucune touche pendant DELAI s = Samsung.
#   4. KOReader : lancer_koreader.sh (qui relance MainApp a la sortie de KOReader).
#      Samsung, ou toute erreur : MainApp relance avec son environnement d'origine.
#   Quoi qu'il arrive apres l'arret de MainApp (erreur, signal), MainApp est relance (trap).
# Journal : /home/E60/menu.log
# Les variables MD_* ne servent qu'aux tests sur PC (chemins, delais) ; ne pas les definir.

trap '' HUP

E60_DIR=${MD_E60_DIR:-/home/E60}
LOG="$E60_DIR/menu.log"
MENU_OFF="$E60_DIR/MENU_OFF"
MENU_BIN="$E60_DIR/menu_e60"
TSP2EV="$E60_DIR/tsp2ev"
LANCEUR="$E60_DIR/lancer_koreader.sh"
MAINAPP_ENV="$E60_DIR/mainapp.env"
MAINAPP_DIR=${MD_MAINAPP_DIR:-/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin}
LOCKDIR=${MD_LOCKDIR:-/tmp/menu_demarrage.lock}
KO_LOCK=${LK_LOCK:-/tmp/lancer_koreader.pid}
DELAI=${MD_DELAI:-10}               # secondes avant le choix automatique (Samsung)
ATTENTE_MAX=${MD_ATTENTE_MAX:-90}   # attente maximale de l'etat A (secondes)
PAS=${MD_PAS:-2}                    # intervalle de verification de l'etat A
STABLE=${MD_STABLE:-3}              # delai de confirmation de l'etat A avant l'arret de MainApp

# 0. Menu desactive : sortie immediate, sans rien ecrire
[ -e "$MENU_OFF" ] && exit 0

# Journal : on garde au plus ~100 Ko
mkdir -p "$E60_DIR" 2>/dev/null
if [ -f "$LOG" ]; then
    tail -c 100000 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
fi
exec >>"$LOG" 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

log "=== menu_demarrage.sh (pid $$)"

# Verrou (mkdir est atomique ; /tmp est vide a chaque demarrage)
if ! mkdir "$LOCKDIR" 2>/dev/null; then
    log "deja en cours (verrou $LOCKDIR, pid $(cat "$LOCKDIR/pid" 2>/dev/null)), abandon"
    exit 0
fi
echo $$ >"$LOCKDIR/pid"

MAINAPP_ARRETE=0   # 1 = nous avons arrete MainApp : il faudra le relancer
KO_EN_COURS=0      # 1 = lancer_koreader.sh tourne (c'est lui qui relance MainApp)
FIN_FAITE=0
mp=""              # pid de menu_e60 en cours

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
        return 0
    fi
    if [ -s "$MAINAPP_ENV" ]; then
        log "relance de MainApp (environnement $MAINAPP_ENV)"
    else
        log "relance de MainApp (environnement sauve absent : environnement herite de rcS)"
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
    return 0
}

# Fin : relance MainApp si nous l'avons arrete et que KOReader ne s'en charge pas
fin() {
    [ "$FIN_FAITE" = 1 ] && return 0
    FIN_FAITE=1
    # jamais menu_e60 et MainApp en meme temps : arreter un menu_e60 encore present
    if [ -n "$mp" ] && kill -0 "$mp" 2>/dev/null; then
        log "arret de menu_e60 encore present (pid $mp)"
        kill "$mp" 2>/dev/null
        sleep 2
        kill -9 "$mp" 2>/dev/null
    fi
    if [ "$MAINAPP_ARRETE" = 1 ] && [ "$KO_EN_COURS" != 1 ]; then
        relaunch_mainapp
    fi
    rm -rf "$LOCKDIR"
    log "fin de menu_demarrage.sh"
}
trap 'fin' EXIT
trap 'log "signal recu : arret"; fin; exit 1' INT TERM

# --- Pre-requis : sans eux on ne touche pas a MainApp ----------------------------------
for f in "$MENU_BIN" "$TSP2EV"; do
    if [ ! -x "$f" ]; then
        chmod +x "$f" 2>/dev/null
        if [ ! -x "$f" ]; then
            log "ERREUR : $f absent ou non executable : on laisse l'interface Samsung"
            fin; exit 1
        fi
    fi
done
if [ ! -f "$LANCEUR" ]; then
    log "ERREUR : $LANCEUR absent : on laisse l'interface Samsung"
    fin; exit 1
fi

# --- 1. Attente de l'etat A (MainApp tient le stylet, ktouchparserd actif) -------------
log "attente de MainApp en etat A (tsp2ev --verifier = 1), $ATTENTE_MAX s au plus"
t=0
VRC=""
PIDS=""
while [ $t -lt "$ATTENTE_MAX" ]; do
    PIDS="$(mainapp_pids)"
    if [ -n "$PIDS" ]; then
        "$TSP2EV" --verifier >/dev/null 2>&1
        VRC=$?
        [ "$VRC" = "1" ] && break
    fi
    sleep "$PAS"
    t=$((t + PAS))
done
if [ "$VRC" != "1" ]; then
    log "etat A non atteint apres $t s (MainApp : '${PIDS:-absent}', dernier code verifier : '${VRC:-aucun}')"
    log "on ne touche a rien : interface Samsung"
    fin; exit 0
fi
log "etat A atteint apres $t s (MainApp pid $PIDS) ; confirmation dans $STABLE s"
sleep "$STABLE"
PIDS2="$(mainapp_pids)"
"$TSP2EV" --verifier
VRC=$?
log "tsp2ev --verifier : code $VRC (0 = libre, 1 = occupe, 3 = anormal)"
if [ "$VRC" != "1" ] || [ "$PIDS2" != "$PIDS" ]; then
    log "etat instable (MainApp '$PIDS' -> '$PIDS2', code $VRC) : on ne touche a rien"
    fin; exit 0
fi
if [ -f "$KO_LOCK" ] && kill -0 "$(cat "$KO_LOCK" 2>/dev/null)" 2>/dev/null; then
    log "lancer_koreader.sh deja en cours : on ne touche a rien"
    fin; exit 0
fi

# --- 2. Sauvegarde de l'environnement puis arret de MainApp ----------------------------
set -- $PIDS
if [ -r "/proc/$1/environ" ] && tr '\0' '\n' <"/proc/$1/environ" >"$MAINAPP_ENV.tmp" 2>/dev/null \
   && [ -s "$MAINAPP_ENV.tmp" ]; then
    mv -f "$MAINAPP_ENV.tmp" "$MAINAPP_ENV"
    log "environnement de MainApp sauve dans $MAINAPP_ENV ($(wc -l <"$MAINAPP_ENV") variables)"
else
    rm -f "$MAINAPP_ENV.tmp"
    if [ -s "$MAINAPP_ENV" ]; then
        log "ATTENTION : /proc/$1/environ illisible : on garde l'ancien $MAINAPP_ENV"
    else
        log "ATTENTION : /proc/$1/environ illisible et pas d'ancien $MAINAPP_ENV : environnement de rcS"
    fi
fi

log "arret de MainApp (pid $PIDS)"
MAINAPP_ARRETE=1     # a partir d'ici, fin() relance MainApp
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
    log "ERREUR : impossible d'arreter MainApp : pas de menu (dessiner avec MainApp actif fige la liseuse)"
    MAINAPP_ARRETE=0     # il tourne toujours : rien a relancer
    fin; exit 1
fi
log "MainApp arrete"

# --- 3. Menu ---------------------------------------------------------------------------
# Chaque appel de menu_e60 est surveille : s'il ne rend pas la main a temps, on le tue
# (RC=99) et on revient a Samsung.
menu_borne() {   # menu_borne LIMITE_S args... ; code dans RC
    lim=$1; shift
    "$MENU_BIN" "$@" </dev/null &
    mp=$!
    tt=0
    while kill -0 "$mp" 2>/dev/null && [ $tt -lt "$lim" ]; do
        sleep 1
        tt=$((tt + 1))
    done
    if kill -0 "$mp" 2>/dev/null; then
        log "ERREUR : menu_e60 $1 (pid $mp) ne rend pas la main apres $lim s : arret"
        kill "$mp" 2>/dev/null
        sleep 2
        kill -9 "$mp" 2>/dev/null
        RC=99
    else
        wait "$mp"
        RC=$?
    fi
    mp=""
}

log "affichage du menu ($MENU_BIN menu $DELAI)"
menu_borne $((DELAI + 30)) menu "$DELAI"
log "menu_e60 : code $RC (10 = KOReader, 20 = Samsung, 30 = delai ecoule, 2 = ecran, 3 = touches)"
CHOIX=$RC

case "$CHOIX" in
    10)
        log "choix : KOReader"
        menu_borne 20 message "Lancement de KOReader" "Veuillez patienter..."
        [ "$RC" = 0 ] || log "ATTENTION : message non affiche (code $RC)"
        KO_EN_COURS=1
        MAINAPP_ARRETE=0    # c'est lancer_koreader.sh qui relance MainApp en sortant
        # lancer_koreader.sh tient son propre journal (koreader.log). MainApp est deja arrete :
        # il le constate et garde mainapp.env tel que sauve ci-dessus.
        sh "$LANCEUR" </dev/null >/dev/null 2>&1
        KRC=$?
        KO_EN_COURS=0
        log "lancer_koreader.sh termine (code $KRC)"
        # filet de securite : si le lanceur a echoue sans relancer MainApp
        if [ -z "$(mainapp_pids)" ]; then
            log "MainApp absent apres lancer_koreader.sh : relance"
            MAINAPP_ARRETE=1
        fi
        ;;
    20|30)
        if [ "$CHOIX" = 20 ]; then log "choix : Samsung"; else log "aucune touche : Samsung"; fi
        menu_borne 20 message "Interface Samsung" "Chargement..."
        [ "$RC" = 0 ] || log "ATTENTION : message non affiche (code $RC)"
        ;;
    2)
        log "ecran inutilisable : retour direct a Samsung"
        ;;
    *)
        log "erreur du menu (code $CHOIX) : effacement de l'ecran puis Samsung"
        if [ "$CHOIX" != 99 ]; then
            menu_borne 20 effacer
            [ "$RC" = 0 ] || log "ATTENTION : effacement impossible (code $RC)"
        fi
        ;;
esac

fin
exit 0
