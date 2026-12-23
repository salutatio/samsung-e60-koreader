#!/bin/sh
# lancer_affiche.sh : affichage direct de pages envoyees par SSH (Samsung E60, BusyBox 1.14 ash).
# Protocole : PROTOCOLE.md. Memes regles de securite que lancer_notes.sh (docs/securite.md).
#
#   sh /home/E60/lancer_affiche.sh demarrer | montrer ID | place | etat | arret
#
# Fonctionnement :
#   - Les commandes sont courtes. "demarrer" (ou "montrer") lance un SERVICE detache (setsid, nohup),
#     copie avec ses programmes dans /tmp/affiche_e60 : rien de /home ne reste ouvert.
#   - Le service prend le verrou de lancer_koreader.sh / lancer_notes.sh, arrete MainApp SEULEMENT en
#     etat A stable, lance affiche_e60, attend sa fin, puis relance MainApp, quoi qu'il arrive.
#     Seule exception : affiche_e60 bloque dans le pilote de l'ecran (relancer MainApp ferait
#     dessiner deux programmes) ; le service attend alors qu'il se debloque.
#   - Un lot est d'abord retire a l'ordinateur (renommage), valide, puis montre d'un coup.
#   - Pendant l'affichage, Wi-Fi, dropbear et stylet ne sont pas touches. Juste avant la relance de
#     MainApp, udhcpc et wpa_supplicant sont arretes pour liberer le stylet : voir LISEZMOI.md.
# Petits etats : des liens symboliques dont la CIBLE est la valeur (atomiques, sans bloc de /tmp :
# tout marche encore quand /tmp est plein).
# Suppressions : toujours un chemin litteral ou ${VAR:?}, jamais une variable qui peut etre vide.
# Journal : /tmp/affiche_e60/journal, copie dans /home/E60/affiche.log avant la relance de MainApp.

trap '' HUP
PATH=/sbin:/usr/sbin:/bin:/usr/bin; export PATH
umask 022
cd / || exit 1

E60=/home/E60
BASE=/tmp/affiche                       # depot de l'ordinateur
T=/tmp/affiche_e60                      # prive
JOURNAL=/tmp/affiche_e60/journal
MOI=/tmp/affiche_e60/lancer_affiche.sh
KO_LOCK=/tmp/lancer_koreader.pid        # commun a lancer_koreader.sh et lancer_notes.sh
TEST_LOCK=/tmp/test_stylet.pid
MENU_LOCK=/tmp/menu_demarrage.lock
MAINAPP_DIR=/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin
MAINAPP_ENV=$E60/mainapp.env
MAX_PAGES=60
TAILLE=240000

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >>$JOURNAL; } 2>/dev/null
mettre() { rm -f "/tmp/affiche_e60/${1:?}.$$"; ln -s "$2" "$T/$1.$$" && mv -f "$T/$1.$$" "$T/$1"; } 2>/dev/null
lire() { readlink "$T/$1" 2>/dev/null; }
retirer() { for r in "$@"; do rm -f "/tmp/affiche_e60/${r:?}"; done; }
retirer_lot() { rm -rf "/tmp/affiche_e60/lot.${1:?}"; }
retirer_lots() { rm -rf /tmp/affiche_e60/lot.*; }
retirer_verif() { rm -rf "/tmp/affiche_e60/verif.${1:?}"; }
refus() { log "REFUS : $*"; echo "AFFICHE REFUS : $*"; exit 1; }

# le processus $1 existe et n'est pas termine (les zombies ne comptent pas)
vivant() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    read -r va vb vc vd <"/proc/$1/stat" || return 1
    case "$vc" in Z|X) return 1 ;; esac
    return 0
} 2>/dev/null

# pid des processus nommes $1 (nom sans espace), lus dans /proc, zombies exclus
pids() {
    pr=""
    for pf in /proc/[0-9]*/stat; do
        read -r pa pb pc pd <"$pf" || continue
        [ "$pb" = "($1)" ] || continue
        case "$pc" in Z|X) ;; *) pr="$pr $pa" ;; esac
    done
    echo $pr
} 2>/dev/null

# pid du service s'il tourne (le nom du script est verifie : un pid peut avoir ete reutilise)
service_pid() {
    sp=$(lire service)
    vivant "$sp" || return 1
    tr '\0' ' ' <"/proc/$sp/cmdline" 2>/dev/null | grep -q lancer_affiche || return 1
    echo "$sp"
}

# ============================ service ===================================================

RELANCER=0; FIN_FAITE=0; AFF=""

liberer_verrou() { [ "$(cat $KO_LOCK 2>/dev/null)" = "$$" ] && rm -f /tmp/lancer_koreader.pid; }

# refus avant toute modification
abandon() {
    log "refus : $*"
    mettre reponse "REFUS : $*"
    exit 1
}

prendre_verrou() {
    n=0
    while ! ( set -C; echo $$ >$KO_LOCK ) 2>/dev/null; do
        q=$(cat $KO_LOCK 2>/dev/null)
        vivant "$q" && abandon "KOReader, Notes ou un autre affichage est en cours (pid $q)"
        n=$((n + 1))
        [ $n -gt 3 ] && abandon "verrou $KO_LOCK impossible a prendre (/tmp plein ?)"
        rm -f /tmp/lancer_koreader.pid
    done
    [ "$(cat $KO_LOCK 2>/dev/null)" = "$$" ] && return 0
    rm -f /tmp/lancer_koreader.pid
    abandon "verrou impossible a ecrire (/tmp plein ?)"
}

autres_programmes() {
    q=$(cat $TEST_LOCK 2>/dev/null)
    vivant "$q" && abandon "test_stylet.sh est en cours (pid $q)"
    q=$(cat $MENU_LOCK/pid 2>/dev/null)
    vivant "$q" && abandon "le menu de demarrage est en cours (pid $q)"
    for q in menu_e60 notes_e60 luajit affiche_e60 epdtest; do
        [ -n "$(pids $q)" ] && abandon "$q tourne deja"
    done
}

verifier() {
    $T/tsp2ev --verifier >>$JOURNAL 2>&1
    VRC=$?
    log "tsp2ev --verifier : code $VRC (0 = libre, 1 = occupe, 3 = anormal)"
}

# Apres une relance de MainApp avec Wi-Fi garde, un ktouchparserd peut n'etre plus qu'un fantome :
# --verifier repond 1 mais la DERNIERE fermeture du stylet bloquerait en etat D (LISEZMOI.md).
# Arreter MainApp n'est alors sans danger que si un autre processus tient aussi le stylet.
autre_detenteur() {
    for q in $(pids wpa_supplicant) $(pids udhcpc); do
        ls -l "/proc/$q/fd" 2>/dev/null | grep s5p_tsp >/dev/null && return 0
    done
    return 1
}

sauver_env() {
    if tr '\0' '\n' <"/proc/$1/environ" >$T/mainapp.env.neuf 2>/dev/null && [ -s $T/mainapp.env.neuf ]; then
        mv -f $T/mainapp.env.neuf $T/mainapp.env
        cp $T/mainapp.env "$MAINAPP_ENV.tmp" 2>/dev/null && mv -f "$MAINAPP_ENV.tmp" "$MAINAPP_ENV" 2>/dev/null
        log "environnement de MainApp sauve"
        return 0
    fi
    retirer mainapp.env.neuf
    return 1
}

arreter_mainapp() {
    P=$(pids MainApp)
    if [ -z "$P" ]; then
        read -r up reste </proc/uptime
        [ "${up%%.*}" -lt 60 ] && abandon "liseuse en cours de demarrage, reessayer dans une minute"
        sleep 3
        [ -n "$(pids MainApp)" ] && abandon "MainApp vient de demarrer, reessayer"
        # copie locale : /home peut etre demonte plus tard
        [ -s "$MAINAPP_ENV" ] && cp "$MAINAPP_ENV" $T/mainapp.env 2>/dev/null
        log "MainApp ne tourne pas : il sera lance a la fin"
        RELANCER=1; mettre a_relancer 1
        return
    fi
    t=0
    while verifier; [ $VRC != 1 ] && [ $t -lt 20 ]; do sleep 2; t=$((t + 2)); P=$(pids MainApp); done
    [ $VRC = 1 ] && { sleep 3; verifier; }
    { [ $VRC != 1 ] || [ -z "$P" ] || [ "$(pids MainApp)" != "$P" ]; } \
        && abandon "MainApp n'est pas en etat A stable (code $VRC), rien n'est modifie"
    set -- $(pids ktouchparserd)
    if { [ -n "$(lire stylet_douteux)" ] || [ $# -ne 1 ]; } && ! autre_detenteur; then
        abandon "stylet dans un etat douteux, redemarrer la liseuse d'abord"
    fi
    set -- $P
    sauver_env "$1" || log "ATTENTION : environnement de MainApp illisible"
    if [ ! -s $T/mainapp.env ]; then
        [ -s "$MAINAPP_ENV" ] && cp "$MAINAPP_ENV" $T/mainapp.env 2>/dev/null
        [ -s $T/mainapp.env ] || abandon "environnement de MainApp impossible a sauver (/tmp plein ?)"
    fi
    log "arret de MainApp (pid $P)"
    RELANCER=1; mettre a_relancer 1
    kill $P 2>/dev/null
    t=0
    while [ -n "$(pids MainApp)" ] && [ $t -lt 5 ]; do sleep 1; t=$((t + 1)); done
    if [ -n "$(pids MainApp)" ]; then
        log "MainApp encore present apres 5 s -> kill -9"
        kill -9 $(pids MainApp) 2>/dev/null
        sleep 1
        # toujours la : fin() ne le relancera pas, et rien ne sera dessine
        [ -n "$(pids MainApp)" ] && abandon "impossible d'arreter MainApp"
    fi
}

lancer_mainapp() {
    (
        set --
        F=$T/mainapp.env; [ -s $F ] || F=$MAINAPP_ENV
        if [ -s "$F" ]; then
            while IFS= read -r ligne; do
                case "$ligne" in [A-Za-z_]*=*) set -- "$@" "$ligne" ;; esac
            done <"$F"
        fi
        # sans environnement sauve : valeurs de /etc/init.d/rcS
        [ $# -eq 0 ] && set -- QWS_MOUSE_PROTO=s5pc100_mouseplugin QWS_KEYBOARD=s5pc100_keypad_plugin \
            QT_IMG_DIR=/usr/local/Trolltech/QtEmbedded-4.5.1-arm HOME=/root \
            LD_LIBRARY_PATH=/lib:/usr/local/Trolltech/QtEmbedded-4.5.1-arm/lib:/usr/local/lib:/usr/lib \
            LANG=ko_KR.UTF-8 LC_ALL=ko_KR.UTF-8 PHONON_GST_AUDIOSINK=esdsink \
            GST_PLUGIN_PATH=/usr/local/lib/gstreamer-0.10 PATH=$PATH
        # env -i : rien de la session SSH ne passe a MainApp
        cd $MAINAPP_DIR && exec env -i "$@" ./MainApp -qws
    ) </dev/null >/dev/null 2>&1 &
}

relancer_mainapp() {
    essai=1
    while [ $essai -le 3 ]; do
        if [ -n "$(pids MainApp)" ]; then log "MainApp tourne"; return 0; fi
        log "relance de MainApp (essai $essai)"
        lancer_mainapp
        sleep 2
        essai=$((essai + 1))
    done
    [ -n "$(pids MainApp)" ] && { log "MainApp tourne"; return 0; }
    log "ERREUR : MainApp ne demarre pas ; redemarrer la liseuse"
    return 1
}

# udhcpc et wpa_supplicant ont herite du stylet de MainApp. S'ils le tiennent encore quand MainApp est
# relance, le stylet meurt ensuite avec eux (LISEZMOI.md) : les arreter avant, comme KOReader et Notes.
liberer_stylet() {
    W="$(pids udhcpc) $(pids wpa_supplicant)"
    if [ -n "$(pids MainApp)" ]; then       # revenu sans nous : ne plus rien toucher
        [ "$W" != " " ] && mettre stylet_douteux 1
        return
    fi
    if [ "$W" != " " ]; then
        log "arret de udhcpc / wpa_supplicant (pid $W) : Wi-Fi coupe, SSH aussi"
        kill $W 2>/dev/null
        t=0
        while [ -n "$(pids udhcpc)$(pids wpa_supplicant)" ] && [ $t -lt 5 ]; do sleep 1; t=$((t + 1)); done
        sleep 1
    fi
    verifier
    if [ $VRC = 0 ]; then retirer stylet_douteux
    else mettre stylet_douteux 1; log "ATTENTION : stylet non libere, redemarrer la liseuse avant KOReader ou Notes"; fi
}

copier_journal() { [ -d $E60 ] && tail -c 100000 $JOURNAL >$E60/affiche.log; } 2>/dev/null

fin() {
    [ $FIN_FAITE = 1 ] && return 0
    FIN_FAITE=1
    trap ':' INT TERM           # un second signal ne doit pas interrompre la relance
    mettre phase FIN
    if vivant "$AFF"; then
        log "arret de affiche_e60 (pid $AFF) : SIGTERM"
        kill -TERM "$AFF" 2>/dev/null
        t=0
        while vivant "$AFF" && [ $t -lt 20 ]; do sleep 1; t=$((t + 1)); done
        if vivant "$AFF"; then
            log "affiche_e60 ne s'arrete pas -> kill -9"
            kill -9 "$AFF" 2>/dev/null
            sleep 3
        fi
        if vivant "$AFF"; then
            log "ERREUR : affiche_e60 bloque dans le pilote de l'ecran : MainApp n'est PAS relance."
            log "         S'il ne se debloque pas : retirer la batterie puis redemarrer."
            mettre phase BLOQUE
            copier_journal
            while vivant "$AFF"; do sleep 5; done
            log "affiche_e60 s'est finalement arrete"
        fi
    fi
    if [ $RELANCER = 1 ]; then
        copier_journal
        mettre phase RELANCE
        # MainApp coupe le Wi-Fi en demarrant : laisser "arret" repondre d'abord
        [ -n "$(lire arret_demande)" ] && sleep 2
        liberer_stylet
        relancer_mainapp && retirer a_relancer
    fi
    retirer_lots
    retirer courant etat arret_demande phase
    liberer_verrou
    log "fin du service"
    retirer service
}

service() {
    trap 'fin' EXIT
    trap 'log "signal recu"; fin; exit 1' INT TERM
    mettre service $$
    mettre phase DEMARRAGE
    log "=== service (pid $$)"
    ls -l /proc/$$/fd 2>/dev/null | grep -E 'ttySAC2|s5p_tsp' >/dev/null \
        && abandon "descripteur du stylet herite"
    prendre_verrou
    autres_programmes
    # un service precedent a ete tue sans relancer MainApp : c'est a nous de le faire, meme en cas de refus
    [ -n "$(lire a_relancer)" ] && [ -z "$(pids MainApp)" ] && RELANCER=1
    arreter_mainapp
    [ -n "$(pids MainApp)" ] && abandon "MainApp est revenu"
    $T/affiche_e60 $T </dev/null >>$JOURNAL 2>&1 &
    AFF=$!
    t=0
    while [ -z "$(lire etat)" ] && vivant $AFF && [ $t -lt 15 ]; do sleep 1; t=$((t + 1)); done
    if [ -n "$(lire etat)" ] && vivant $AFF; then
        mettre phase PRET
        mettre reponse PRET
        log "afficheur pret (pid $AFF)"
    elif vivant $AFF; then
        mettre reponse "REFUS : l'afficheur ne repond pas (ecran bloque ?)"
        exit 1
    fi
    wait $AFF               # un signal recu ici est traite par le trap
    RC=$?
    log "affiche_e60 termine, code $RC (0 = normal, 2 = ecran, 3 = boutons, 5 = MainApp, 128+n = signal n)"
    [ "$(lire phase)" = PRET ] || mettre reponse "REFUS : l'afficheur s'est arrete aussitot (code $RC)"
    exit 0
}

# Remplace un service disparu (kill -9) : relance MainApp. Appele par affiche_e60 orphelin ou "arret".
secours() {
    trap '' INT TERM
    log "=== secours (pid $$) : le service a disparu"
    mettre service $$
    q=$(cat $KO_LOCK 2>/dev/null)
    vivant "$q" && [ "$q" != "$$" ] && { log "verrou tenu par $q : rien a faire"; retirer service; exit 1; }
    echo $$ >$KO_LOCK
    [ -n "$(lire a_relancer)" ] && RELANCER=1
    fin
}

# ============================ commandes ==================================================

# une commande a la fois ; le verrou est un lien dont la cible est le pid
prendre_commande() {
    [ -L $T ] && refus "$T est un lien"
    [ -d $T ] || mkdir $T 2>/dev/null || refus "$T impossible a creer"
    chmod 700 $T
    n=0
    while ! ln -s $$ $T/commande 2>/dev/null; do
        q=$(lire commande)
        if [ -n "$q" ] && ! vivant "$q"; then
            [ "$(lire commande)" = "$q" ] && retirer commande
            continue
        fi
        n=$((n + 1))
        [ $n -gt 60 ] && refus "une autre commande est en cours"
        sleep 1
    done
    trap 'retirer commande' EXIT
    # restes de commandes interrompues (session coupee)
    for f in $T/verif.*; do
        [ -d "$f" ] && ! vivant "${f##*.}" && retirer_verif "${f##*.}"
    done
}

creer_base() { mkdir -p $BASE 2>/dev/null; }

purger_envois() {   # transferts abandonnes depuis plus de 10 min
    [ -d $BASE ] && [ ! -L $BASE ] || return 0
    find $BASE -maxdepth 1 -name 'envoi.*' -mmin +10 2>/dev/null | while IFS= read -r f; do
        rm -rf "/tmp/affiche/envoi.${f#$BASE/envoi.}"
    done
}

# assure que l'afficheur tourne ; message d'erreur dans ERR
assurer_afficheur() {
    ERR=""
    t=0
    while S=$(service_pid); do
        case "$(lire phase)" in
            PRET) return 0 ;;
            BLOQUE) ERR="afficheur bloque dans le pilote de l'ecran ; retirer la batterie s'il ne se debloque pas"; return 1 ;;
        esac
        [ $t -ge 60 ] && { ERR="le service precedent ne se termine pas"; return 1; }
        sleep 1; t=$((t + 1))
    done
    # afficheur orphelin (service tue) : il se remplace lui-meme par "secours"
    while [ -n "$(pids affiche_e60)" ] || service_pid >/dev/null; do
        [ $t -ge 60 ] && { ERR="un afficheur precedent ne se termine pas"; return 1; }
        sleep 1; t=$((t + 1))
    done
    for f in lancer_affiche.sh affiche_e60 tsp2ev; do
        [ -s $E60/$f ] || { ERR="$E60/$f absent"; return 1; }
        cp $E60/$f $T/$f.neuf 2>/dev/null && cmp -s $E60/$f $T/$f.neuf \
            || { retirer $f.neuf; ERR="copie de $f impossible (/tmp plein ?)"; return 1; }
        chmod 700 $T/$f.neuf; mv -f $T/$f.neuf $T/$f
    done
    [ -f $JOURNAL ] && tail -c 100000 $JOURNAL >$JOURNAL.neuf 2>/dev/null && mv -f $JOURNAL.neuf $JOURNAL
    retirer reponse etat arret_demande phase service
    setsid nohup sh $MOI service </dev/null >/dev/null 2>&1 &
    t=0
    while [ $t -lt 70 ]; do
        R=$(lire reponse)
        case "$R" in
            PRET) return 0 ;;
            REFUS*)
                ERR=${R#REFUS : }
                # attendre que MainApp soit relance, si le service l'avait arrete
                while service_pid >/dev/null && [ "$(lire phase)" != BLOQUE ] && [ $t -lt 100 ]; do sleep 1; t=$((t + 1)); done
                return 1 ;;
        esac
        [ $t -gt 3 ] && ! service_pid >/dev/null && { ERR="le service s'est arrete, voir $JOURNAL"; return 1; }
        sleep 1; t=$((t + 1))
    done
    S=$(service_pid) && kill -TERM $S 2>/dev/null
    ERR="pas de reponse du service"
    return 1
}

demarrer() {
    prendre_commande
    creer_base
    if ! service_pid >/dev/null; then retirer_lots; retirer courant; fi
    assurer_afficheur || refus "$ERR"
    echo "AFFICHE PRET"
}

place() {
    creer_base
    purger_envois
    # derniere ligne de df : ... total utilise libre % montage
    set -- $(df -k /tmp 2>/dev/null | tail -n 1 | awk '{print $(NF-3), $(NF-2)}')
    utilise=${1:-0}; libre=${2:-0}
    # memoire vive reellement libre : "Cached" compte aussi le contenu de /tmp
    ram=$(awk -v u="$utilise" '/^(MemFree|Buffers|Cached):/ {s += $2} END {printf "%d", s - u}' /proc/meminfo)
    # le lot affiche est deja compte dans "utilise" : ancien et nouveau lot coexistent
    n=$(( (libre - 8192) / 240 ))               # une page occupe 236 Ko ; 8 Mo de marge dans /tmp
    m=$(( (ram - 16384) / 240 ))                # et 16 Mo de memoire vive laisses au systeme
    [ $m -lt $n ] && n=$m
    [ $n -gt $MAX_PAGES ] && n=$MAX_PAGES
    [ $n -lt 0 ] && n=0
    echo $n
}

# valide le dossier $1 (deja hors de portee de l'ordinateur) ; nombre de pages dans N, sinon ERR
valider() {
    N=0; L=0
    for f in "$1"/* "$1"/.[!.]* "$1"/..?*; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        b=${f##*/}
        [ -L "$f" ] && { ERR="lien symbolique dans le lot"; return 1; }
        [ -f "$f" ] || { ERR="element qui n'est pas un fichier dans le lot"; return 1; }
        case "$b" in
            lot.md5) L=1 ;;
            p[0-9][0-9][0-9][0-9].raw) N=$((N + 1)) ;;
            *) ERR="nom de fichier inattendu dans le lot"; return 1 ;;
        esac
    done
    [ $L = 1 ] || { ERR="lot.md5 absent"; return 1; }
    [ $N -ge 1 ] || { ERR="aucune page"; return 1; }
    [ $N -le $MAX_PAGES ] || { ERR="$N pages, maximum $MAX_PAGES"; return 1; }
    i=1; LISTE=""
    while [ $i -le $N ]; do
        b=p000$i.raw; [ $i -gt 9 ] && b=p00$i.raw
        [ -f "$1/$b" ] || { ERR="$b manque (numerotation continue a partir de p0001)"; return 1; }
        t=$(stat -c %s "$1/$b" 2>/dev/null)
        [ "$t" = $TAILLE ] || { ERR="$b : ${t:-?} octets au lieu de $TAILLE"; return 1; }
        LISTE="$LISTE $b"
        i=$((i + 1))
    done
    t=$(stat -c %s "$1/lot.md5" 2>/dev/null)
    { [ "${t:-0}" -ge 1 ] && [ "$t" -le 4096 ]; } || { ERR="lot.md5 : taille inattendue"; return 1; }
    [ "$(grep -c '' "$1/lot.md5")" = $N ] && [ "$(grep -c -E '^[0-9a-f]{32}  p[0-9]{4}\.raw$' "$1/lot.md5")" = $N ] \
        || { ERR="lot.md5 mal forme (attendu $N lignes \"md5  pNNNN.raw\")"; return 1; }
    CALCUL=$(cd "$1" && md5sum $LISTE 2>/dev/null)
    DONNE=$(sort -k 2 "$1/lot.md5")
    [ -n "$CALCUL" ] && [ "$CALCUL" = "$DONNE" ] || { ERR="md5 different : transfert incomplet ou abime"; return 1; }
    return 0
}

montrer() {
    ID=$1
    case "$ID" in ''|*[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-]*) refus "ID invalide" ;; esac
    [ ${#ID} -le 32 ] || refus "ID invalide (32 caracteres au plus)"
    prendre_commande
    creer_base
    { [ -d $BASE ] && [ ! -L $BASE ]; } || refus "$BASE n'est pas un dossier"
    E=$BASE/envoi.$ID
    [ -L "$E" ] && { rm -f "/tmp/affiche/envoi.${ID:?}"; refus "envoi.$ID est un lien"; }
    [ -d "$E" ] || refus "envoi.$ID absent"
    # retire a l'ordinateur avant la validation : plus rien ne peut y etre change par son chemin
    V=$T/verif.$$
    retirer_verif $$
    mv "$E" $V 2>/dev/null || refus "envoi.$ID impossible a prendre"
    purger_envois
    if ! valider $V; then retirer_verif $$; refus "$ERR"; fi
    AVANT=$(lire courant)
    NUM=$(lire compteur); NUM=$(( ${NUM:-0} + 1 ))
    if service_pid >/dev/null; then     # service en train de finir : attendre avant de poser le lot
        assurer_afficheur || { retirer_verif $$; refus "$ERR"; }
    else
        retirer_lots
    fi
    if mettre compteur $NUM && mv $V $T/lot.$NUM && mettre courant "$NUM $N"; then :; else
        retirer_verif $$; retirer_lot $NUM; refus "ecriture impossible dans $T"
    fi
    if ! assurer_afficheur; then
        [ "$(lire phase)" = BLOQUE ] || retirer courant
        retirer_lot $NUM; refus "$ERR"
    fi
    t=0
    while :; do
        set -- $(lire etat)
        [ "$1" = $NUM ] && break
        if [ "$4" = $NUM ]; then
            [ -n "$AVANT" ] && mettre courant "$AVANT"
            retirer_lot $NUM; refus "lot illisible par l'afficheur"
        fi
        { [ $t -lt 20 ] && [ "$(lire phase)" = PRET ] && service_pid >/dev/null; } \
            || { retirer_lot $NUM; refus "l'afficheur s'est arrete avant d'afficher le lot"; }
        sleep 1; t=$((t + 1))
    done
    for f in $T/lot.*; do [ "$f" = $T/lot.$NUM ] || retirer_lot "${f##*/lot.}"; done
    log "lot $ID affiche ($N pages)"
    echo "AFFICHE OK $N"
}

etat() {
    set -- $(lire etat)
    if service_pid >/dev/null && [ $# -eq 4 ]; then echo "AFFICHE page $2/$3"; else echo "AFFICHE ARRETE"; fi
}

arret() {
    prendre_commande
    t=0
    if S=$(service_pid); then
        mettre arret_demande 1
        kill -TERM $S 2>/dev/null
        while service_pid >/dev/null && [ $t -lt 60 ]; do
            case "$(lire phase)" in
                RELANCE) break ;;
                BLOQUE) refus "afficheur bloque dans le pilote de l'ecran ; retirer la batterie s'il ne se debloque pas" ;;
            esac
            sleep 1; t=$((t + 1))
        done
        [ $t -ge 60 ] && refus "le service ne s'arrete pas, voir $JOURNAL"
    elif [ -n "$(lire a_relancer)" ] && [ -z "$(pids MainApp)" ] && [ -z "$(pids affiche_e60)" ]; then
        # service et afficheur tues tous les deux : MainApp n'a pas ete relance
        mettre arret_demande 1
        setsid nohup sh $MOI secours </dev/null >/dev/null 2>&1 &
        sleep 1
    fi
    echo "AFFICHE ARRETE"
}

case "$1" in
    demarrer|place|etat|arret) "$1" ;;
    montrer) montrer "$2" ;;
    service|secours) [ "$0" = $MOI ] || exit 1; "$1" ;;
    *) echo "usage : sh lancer_affiche.sh demarrer | montrer ID | place | etat | arret" >&2; exit 1 ;;
esac
exit 0
