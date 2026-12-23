#!/bin/zsh
# Envoyer_E60.command : affiche un fichier du Mac sur la liseuse Samsung E60, par SSH.
# Rien à installer. FICHIER PRODUIT par construire.sh à partir de src/.
VERSION=3
[ -n "$ZSH_VERSION" ] || { echo "À lancer avec zsh : zsh Envoyer_E60.command"; exit 2; }
emulate zsh
# outils de macOS, pas ceux de conda ou Homebrew
PATH="${E60_TEST_PATH:+$E60_TEST_PATH:}/usr/bin:/bin:/usr/sbin:/sbin"
setopt null_glob no_unset extended_glob
umask 077
zmodload zsh/datetime

aide() {
  cat <<'FIN_AIDE'
Affiche un fichier sur la liseuse E60, par le Wi-Fi (SSH déjà installé).

USAGE   zsh Envoyer_E60.command FICHIER [options]
        Sans fichier (ou par double-clic) : demande de glisser un fichier dans la fenêtre.
FICHIERS
  images            png, jpg, heic, gif (1re image), tiff ; une page, image entière centrée
  pdf               toutes les pages, 60 au plus
  texte             txt, md (affiché tel quel)
OPTIONS
  --pages 3-10      seulement ces pages (ou --pages 5)                          pdf, texte
  --remplir         remplit l'écran en rognant ce qui dépasse                   images, pdf
  --marges          retire les marges blanches, même cadre sur toutes les pages pdf
  --page-entiere    PDF d'imprimeur : montre aussi le fond perdu et les traits   pdf
                    de coupe ; sinon seul le format fini est affiché
  --tourner 90      tourne de 90, 180 ou 270 degrés, sens des aiguilles d'une montre
  --trame oui|non   tramage partout ou nulle part ; sinon automatique : les photos sont tramées,
                    les teintes unies (cartes, tableaux) rendues par un fin quadrillage
                    régulier, le texte et les traits jamais
  --contraste simple|fort   noircit les textes gris pâles et fins ; ne touche ni au blanc,
                    ni aux fonds unis, ni aux photos, ni au texte clair sur fond sombre
  --taille 24       taille du texte en points d'écran, de 12 à 60               texte
  --apercu DOSSIER  écrit ce que l'écran montrerait (p0001.png...), avec ses vrais gris, sans
                    rien envoyer ; le noir y est gris foncé, comme sur l'écran
SANS FICHIER
  --etat            page affichée en ce moment
  --arret           quitte l'affichage et revient à l'interface Samsung ; le Wi-Fi de la
                    liseuse se coupe alors : le rallumer avant l'envoi suivant
  --diagnostic      vérifie sur ce Mac chaque brique de la conversion, sans la liseuse
  --aide            ce texte
L'écran n'a que 8 gris, dont 6 bien distincts : la conversion en tient compte.
Avec un fichier, --mesure donne le détail du temps de conversion.
Sur la liseuse : Page suivante / précédente pour tourner, Entrée pour rafraîchir, Retour pour quitter
(son Wi-Fi se coupe aussi dans ce cas).

L'hôte SSH est « e60 » (~/.ssh/config) ; pour un autre : E60_HOTE=nom zsh Envoyer_E60.command ...
Rien n'est envoyé ailleurs qu'à la liseuse. Les fichiers temporaires sont effacés à la fin.
FIN_AIDE
}
dire() { print -r -- "$*"; }
erreur() { print -r -- "ERREUR : $*" >&2; }
usage() { erreur "$* (voir --aide)"; exit 2; }

HOTE="${E60_HOTE:-e60}"
[[ "$HOTE" == [A-Za-z0-9_]* && "$HOTE" != *[^A-Za-z0-9_.@-]* ]] || usage "E60_HOTE : nom d'hôte invalide"

FICHIER= ACTION=envoyer PAGES= REMPLIR=0 MARGES=0 TOURNER=0 TRAME=auto TAILLE= APERCU= CONTRASTE=0 ENTIERE=0 MESURE=0
SUITE=0   # 1 après « -- » : tout le reste est un nom de fichier
fichier() { [[ -z "$FICHIER" ]] || usage "un seul fichier à la fois (nom avec espaces : le mettre entre guillemets)"; [[ -n "$1" ]] || usage "nom de fichier vide"; FICHIER="$1"; }
action() { [[ "$ACTION" == envoyer ]] || usage "une seule action à la fois"; ACTION="$1"; }
while (( $# )); do
  if (( SUITE )); then fichier "$1"; shift; continue; fi
  case "$1" in
    --pages|--tourner|--trame|--taille|--apercu|--contraste) (( $# > 1 )) || usage "$1 attend une valeur";;
  esac
  case "$1" in
    --) SUITE=1;;
    --pages) PAGES="$2"; shift; [[ "$PAGES" == <1-9999> || "$PAGES" == <1-9999>-<1-9999> ]] || usage "--pages attend par exemple 5 ou 3-10";;
    --tourner) TOURNER="$2"; shift; [[ "$TOURNER" == (90|180|270) ]] || usage "--tourner attend 90, 180 ou 270";;
    --trame) TRAME="$2"; shift; [[ "$TRAME" == (oui|non|auto) ]] || usage "--trame attend oui ou non";;
    --contraste) case "$2" in simple) CONTRASTE=1;; fort) CONTRASTE=2;; *) usage "--contraste attend simple ou fort";; esac; shift;;
    --page-entiere) ENTIERE=1;;
    --mesure) MESURE=1;;
    --taille) TAILLE="$2"; shift; [[ "$TAILLE" == <12-60> ]] || usage "--taille attend un nombre de 12 à 60";;
    --apercu) [[ -n "$2" ]] || usage "--apercu attend un dossier"; APERCU="${2:a}"; shift;;
    --remplir) REMPLIR=1;;
    --marges) MARGES=1;;
    --etat) action etat;;
    --arret) action arret;;
    --diagnostic) action diagnostic;;
    --aide|-h|--help) aide; exit 0;;
    -*) usage "option inconnue : $1";;
    *) fichier "$1";;
  esac
  shift
done
[[ "$ACTION" == envoyer || -z "$FICHIER$APERCU$PAGES" ]] || usage "--$ACTION s'emploie seul"
[[ "$(uname)" == Darwin || -n "${E60_TEST_PATH:-}" ]] || { erreur "ce programme ne fonctionne que sur Mac"; exit 1; }

# ---- fichiers temporaires : hors d'iCloud, effacés dans tous les cas (ici et sur la liseuse) ----
TMP= DISTANT=
base="${TMPDIR:-/tmp}"; [[ "$base" != *"Mobile Documents"* && -d "$base" ]] || base=/tmp
nettoyer() {
  if [[ -n "$DISTANT" ]]; then distant "rm -rf /tmp/affiche/envoi.${DISTANT:?}" >/dev/null 2>&1; DISTANT=; fi
  [[ -n "$TMP" ]] && rm -rf "${TMP:?}"
}
trap nettoyer EXIT
trap 'exit 130' INT TERM HUP
TMP=$(mktemp -d "${base%/}/envoyer_e60.XXXXXX") && [[ -d "$TMP" ]] || { TMP=; erreur "dossier temporaire impossible à créer"; exit 1; }
cat > "$TMP/moteur.js" <<'FIN_MOTEUR_E60' || { erreur "disque plein ?"; exit 1; }
@@MOTEUR@@
FIN_MOTEUR_E60
moteur() { osascript -l JavaScript "$TMP/moteur.js" "$@"; }
message_js() {   # ne garde que le message d'une erreur d'osascript
  local s="${1##*execution error: }"
  while [[ "$s" == Error:\ * ]]; do s="${s#Error: }"; done
  print -r -- "${${s% \(-[0-9]##\)}//$TMP/(tmp)}"
}

# ---- liaison ----
SSHOPT=(-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=3)
distant() { ssh -n $SSHOPT -- "$HOTE" "$1"; }
expliquer() {   # expliquer CODE TEXTE : dit pourquoi une commande ssh ou scp a échoué
  local c="$1" t="$2"
  case "$t" in
    *"HOST IDENTIFICATION HAS CHANGED"*)
      erreur "la liseuse ne présente pas la clé attendue. NE PAS CONTINUER avant d'avoir vérifié son empreinte."
      dire "Si la clé de la liseuse a vraiment été recréée : ssh-keygen -R $HOTE, puis ssh $HOTE" >&2;;
    *"Host key verification failed"*)
      erreur "liseuse encore inconnue de ce Mac. Se connecter une fois à la main (ssh $HOTE) et vérifier l'empreinte.";;
    *"Connection refused"*)
      erreur "SSH est fermé sur la liseuse (il se ferme 60 min après le démarrage)."
      dire "Redémarrer la liseuse, attendre le Wi-Fi, puis recommencer." >&2;;
    *"timed out"*|*"Host is down"*|*"not responding"*)
      erreur "la liseuse ne répond pas."
      dire "Débrancher le câble USB, réveiller la liseuse, rallumer son Wi-Fi (il se coupe à la fin de chaque affichage), puis recommencer." >&2;;
    *"No route to host"*|*"etwork is unreachable"*)
      erreur "liseuse introuvable sur le réseau."
      dire "Débrancher le câble USB, réveiller la liseuse, rallumer son Wi-Fi ; vérifier que le Mac est sur le même réseau," >&2
      dire "et que Terminal est autorisé dans Réglages Système > Confidentialité et sécurité > Réseau local." >&2;;
    *"Permission denied"*)
      erreur "la liseuse refuse la clé : elle n'est sans doute pas chargée. Taper :"
      dire "  ssh-add --apple-use-keychain ~/.ssh/e60_ed25519" >&2;;
    *"Could not resolve hostname"*)
      erreur "l'hôte « $HOTE » n'est pas connu : vérifier ~/.ssh/config (Host $HOTE).";;
    *"No space left"*) erreur "plus de place dans la mémoire de la liseuse : la redémarrer, ou envoyer moins de pages.";;
    *(open|"not found"|"No such file")*lancer_affiche.sh*|*lancer_affiche.sh*(open|"not found"|"No such file")*)
      erreur "l'afficheur n'est pas installé sur la liseuse (/home/E60/lancer_affiche.sh absent, ou câble USB branché).";;
    *)
      if (( c == 255 )) || [[ "$t" == *(closed|reset|"Broken pipe"|"lost connection")* ]]; then
        erreur "liaison coupée : Wi-Fi éteint, liseuse en veille ou câble USB branché ? Recommencer."
      else erreur "la liseuse a répondu une erreur (code $c)."; fi
      [[ -n "$t" ]] && dire "Détail : ${t[-400,-1]}" >&2;;
  esac
}
# appeler COMMANDE : exécute sur la liseuse ; REPONSE = dernière ligne ; 2 = échec déjà expliqué
appeler() {
  local c; REPONSE=
  distant "$1" > "$TMP/sortie" 2> "$TMP/erreurs"; c=$?
  local -a l; l=("${(@f)$(tr -d '\r' < "$TMP/sortie")}"); REPONSE="$l[-1]"
  [[ "$REPONSE" == AFFICHE\ * ]] && return $(( c != 0 ))
  (( c == 0 )) && return 0
  expliquer $c "$(cat "$TMP/erreurs" "$TMP/sortie")"
  return 2
}
LANCER="sh /home/E60/lancer_affiche.sh"

jamais_connecte() { grep -Eq 'refused|timed out|denied|resolve|verification|IDENTIFICATION|route|unreachable|is down' "$TMP/erreurs"; }
inattendu() { erreur "réponse inattendue de la liseuse : ${1:-(vide)}"; exit 1; }
if [[ "$ACTION" == (etat|arret) ]]; then
  appeler "$LANCER $ACTION"
  if (( $? == 2 )); then
    if [[ "$ACTION" == arret ]] && ! jamais_connecte && ! grep -q lancer_affiche "$TMP/erreurs"; then
      dire "L'arrêt a peut-être réussi quand même : la liseuse coupe son Wi-Fi en quittant l'affichage. Regarder son écran." >&2
    fi
    exit 1
  fi
  case "$ACTION:$REPONSE" in
    "etat:AFFICHE page 0/0") dire "L'afficheur est lancé sur la liseuse, mais aucun document n'y est ouvert.";;
    "etat:AFFICHE page "<->/<->) dire "La liseuse affiche la page ${${REPONSE##* }%/*} sur ${REPONSE##*/}.";;
    "etat:AFFICHE ARRETE") dire "Aucun document affiché : la liseuse est sur son interface habituelle.";;
    "arret:AFFICHE ARRETE") dire "Affichage quitté : la liseuse revient à l'interface Samsung."
      dire "Son Wi-Fi se coupe : le rallumer sur la liseuse avant le prochain envoi.";;
    *"AFFICHE REFUS"*) erreur "la liseuse a refusé${REPONSE#AFFICHE REFUS}"; exit 1;;
    *) inattendu "$REPONSE";;
  esac
  exit 0
fi

# ---- conversion : TYPE SOURCE -> $LOT/pNNNN.raw, lot.md5 ----
type_de() {
  case "${(L)1:e}" in
    png|jpg|jpeg|heic|heif|gif|tif|tiff) print image;;
    pdf) print pdf;;
    txt|text|md|markdown) print texte;;
    *) return 1;;
  esac
}
# les pages d'un PDF sont partagées entre plusieurs processus : la moitié des cœurs, 4 au plus
PARTS="${E60_PROCESSUS:-}"
[[ "$PARTS" == <1-8> ]] || { PARTS=$(sysctl -n hw.ncpu 2>/dev/null); [[ "$PARTS" == <1-999> ]] || PARTS=2; (( PARTS = PARTS / 2, PARTS = PARTS < 1 ? 1 : PARTS > 4 ? 4 : PARTS )); }
lancer_parts() {   # lancer_parts ETAPE NOMBRE DOSSIER options... : chaque part finie laisse un fichier fin.N
  local e="$1" k="$2" d="$3" i; local -a pids; shift 3
  # les tâches de fond ignorent Ctrl-C : les arrêter soi-même
  trap 'kill $pids 2>/dev/null; exit 130' INT TERM HUP
  for (( i = 0; i < k; i++ )); do
    osascript -l JavaScript "$TMP/moteur.js" $e "$@" part=$i parts=$k &   # directement, sans sous-shell : le signal doit l'atteindre
    pids+=($!)
  done
  for (( i = 0; i < k; i++ )); do wait $pids[i+1] && : > "$d/fin.$i"; done
}
convertir() {   # convertir FICHIER DOSSIER APERCU(0/1) [PROCESSUS]
  local t l e err= k="${4:-0}" n=0 total=0 debut=$EPOCHREALTIME remarques=1 duree; local -a etapes args f
  t=$(type_de "$1") || return 1
  (( k )) || { k=1; [[ $t == pdf ]] && k=$PARTS; }
  [[ -n "${5:-}" ]] && remarques=0
  # lien au nom simple : espaces, accents et apostrophes n'atteignent jamais les autres outils
  ln -sf "$1" "$TMP/source.${(L)1:e}"
  args=(type=$t "source=$TMP/source.${(L)1:e}" "sortie=$2" pages=$PAGES remplir=$REMPLIR tourner=$TOURNER trame=$TRAME contraste=$CONTRASTE marges=$MARGES entiere=$ENTIERE taille=${TAILLE:-24} apercu=$3)
  (( MARGES )) && etapes=(marges)
  etapes+=(convertir)
  for e in $etapes; do
    f=("$2"/fin.<->); (( ${#f} )) && rm -f $f
    n=0
    lancer_parts $e $k "$2" $args 2>&1 | while IFS= read -r l; do
      case "$l" in
        "@ marges") (( n++ )); [[ -t 1 ]] && print -nr -- $'\r'"  mesure des marges : $n   ";;
        "@ "*) (( n++ )); total="${l#@ }"; [[ -t 1 ]] && print -nr -- $'\r'"  page $n/$total                    ";;
        "! "*) (( remarques )) || continue; [[ -t 1 ]] && print -n '\r'; dire "Remarque : ${l#! }";;
        *) [[ -n "$err" ]] || err="$l";;
      esac
    done
    f=("$2"/fin.<->); (( ${#f} == k )) || break
    err=
  done
  if (( ${#f} == k )); then
    cat "$2"/md5.<-> | LC_ALL=C sort -k 2 > "$2/lot.md5"
    f=("$2"/p[0-9][0-9][0-9][0-9].raw)
    if (( total > 0 && ${#f} == total )) && [[ -s "$f[1]" && "${f[-1]:t}" == p${(l:4::0:)total}.raw ]] && (( $(wc -l < "$2/lot.md5") == total )); then
      (( duree = EPOCHREALTIME - debut ))
      [[ -t 1 ]] && print -n '\r'
      dire "$total page(s) convertie(s) en $(printf '%.1f' $duree) s, soit $(printf '%.2f' $(( duree / total ))) s par page"
      (( MESURE )) && dire "$(detail "$2" $total $k)"
      return 0
    fi
    err="${err:-pages manquantes}"
  fi
  err=$(message_js "$err")
  [[ -t 1 ]] && print
  if [[ "$err" == REFUS* ]]; then erreur "${err#REFUS }"; return 1; fi
  if (( k > 1 )); then   # seconde chance, une page après l'autre
    dire "Remarque : conversion à plusieurs processus en échec (${err:-aucun détail}) ; reprise avec un seul."
    f=("$2"/(p<->.(raw|png)|md5.<->|mesures.<->|marges.<->|fin.<->|lot.md5)); (( ${#f} )) && rm -f $f
    convertir "$1" "$2" "$3" 1 muet; return $?
  fi
  erreur "conversion impossible : ${err:-aucun détail}"; dire "Pour savoir quelle brique échoue : zsh Envoyer_E60.command --diagnostic" >&2
  return 1
}
detail() {   # detail DOSSIER PAGES PROCESSUS : temps par page de chaque étape, additionné sur les processus
  cat "$1"/mesures.<-> | LC_ALL=C awk -v n="$2" -v k="$3" '{ for (i = 1; i < 5; i++) s[i] += $i } END { printf "par page : rendu %d ms, lecture %d ms, calcul %d ms, écriture %d ms (%d processus)\n", s[1]/n, s[2]/n, s[3]/n, s[4]/n, k }'
}

diagnostic() {
  local n=0 ko=0 i s
  essai() {   # essai "titre" commande...
    local t="$1" s c; shift; (( n++ ))
    s=$("$@" 2>&1); c=$?
    s=$(message_js "$s"); s="${s//$HOME/~}"
    if (( c == 0 )); then dire "[ OK  ] $n. $t : $s"
    else (( ko++ )); dire "[ECHEC] $n. $t (code $c) : $s"; fi
    return $c
  }
  outils_ok() {
    local o m=0
    for o in osascript ssh scp ssh-add mktemp md5 sips sysctl awk; do whence -p $o >/dev/null || { print -n "manque $o ; "; m=1; }; done
    (( m )) || print "tous présents"; return $m
  }
  scp_ok() { print abc > "$TMP/a" && scp -O -q -o BatchMode=yes "$TMP/a" "$TMP/b" && cmp "$TMP/a" "$TMP/b" && print "option -O acceptée (copie locale)"; }
  hote_ok() {   # lit la configuration sans se connecter
    local r; r=$(ssh -G $SSHOPT -- "$HOTE" 2>&1) || { print -r -- "$r"; return 1; }
    [[ "$HOTE" == *[.@]* || "$r" != *$'\n'"hostname $HOTE"$'\n'* ]] || { print "« $HOTE » absent de ~/.ssh/config"; return 1; }
    print "« $HOTE » décrit dans ~/.ssh/config"
  }
  heic_ok() { sips -s format heic "$TMP/nuancier.png" --out "$TMP/essai.heic" >/dev/null && moteur essai heic "$TMP"; }
  chaine_ok() {   # le vrai chemin : fichier au nom difficile -> pages brutes, relues par le md5 de macOS
    local d="$TMP/chaine_$n" l f s; mkdir "$d" || return 1
    l=$(convertir "$TMP/$1" "$d" 1 2>&1) || { print -r -- "$l"; return 1; }
    local -a p; p=("$d"/p*.raw)
    (( ${#p} == $2 )) || { print "${#p} page(s) au lieu de $2"; return 1; }
    for f in $p; do
      (( $(wc -c < "$f") == 240000 )) || { print "taille fausse"; return 1; }
      s=$(md5 -q "$f") && grep -qx "$s  ${f:t}" "$d/lot.md5" || { print "md5 différent de celui de macOS"; return 1; }
    done
    print -r -- "${l##*$'\n'} ; tailles et md5 justes"
  }
  vitesse_ok() {   # 12 pages avec photo et texte ; les deux essais doivent donner les mêmes pages
    local d="$TMP/vitesse_$n" l; mkdir "$d" || return 1
    l=$(convertir "$TMP/vitesse.pdf" "$d" 0 $1 2>&1) || { print -r -- "$l"; return 1; }
    [[ "$l" != *Remarque* ]] || { print -r -- "$l"; return 1; }
    if [[ -s "$TMP/vitesse.md5" ]]; then cmp -s "$TMP/vitesse.md5" "$d/lot.md5" || { print "pages différentes selon le nombre de processus"; return 1; }
    else cp "$d/lot.md5" "$TMP/vitesse.md5"; fi
    print -r -- "$l ; $(detail "$d" 12 $1)"
  }
  dire "DIAGNOSTIC Envoyer_E60, version $VERSION (la liseuse n'est pas utilisée, rien n'est envoyé)"
  essai "version de macOS" sw_vers -productVersion
  essai "outils de macOS" outils_ok
  essai "calcul en JavaScript" moteur essai calcul
  essai "fichiers" moteur essai fichiers "$TMP"
  s=0; for i in 0 1 2 3; do essai "dessin, accès $(( i + 1 )) sur 4" moteur essai surface$i || (( s++ )); done
  (( s == 4 )) || (( ko -= s, FACULTATIFS += s ))
  s=0; for i in 0 1 2; do essai "image PNG, accès $(( i + 1 )) sur 3" moteur essai image$i "$TMP" || (( s++ )); done
  (( s == 3 )) || (( ko -= s, FACULTATIFS += s ))
  essai "photo JPEG à redresser" moteur essai photo "$TMP"
  essai "image HEIC" heic_ok
  s=0; for i in 0 1; do essai "PDF, accès $(( i + 1 )) sur 2" moteur essai pdf$i || (( s++ )); done
  (( s == 2 )) || (( ko -= s, FACULTATIFS += s ))
  essai "texte" moteur essai texte
  essai "PDF d'imprimeur, format fini" moteur essai fini
  essai "PDF d'imprimeur, traits de coupe" moteur essai coupe
  essai "tramage automatique" moteur essai auto "$TMP"
  essai "gris réels de l'écran" moteur essai gris "$TMP"
  essai "contraste" moteur essai contraste
  essai "vitesse du calcul" moteur essai vitesse
  essai "vitesse, 12 pages, un processus" vitesse_ok 1
  essai "vitesse, 12 pages, $PARTS processus" vitesse_ok $PARTS
  essai "création des fichiers d'essai" moteur essai documents "$TMP"
  essai "chaîne complète, image" chaine_ok nuancier.png 1
  essai "chaîne complète, PDF" chaine_ok "essai d'été.pdf" 2
  mv "$TMP/essai.txt" "$TMP/essai texte.txt" 2>/dev/null
  essai "chaîne complète, texte" chaine_ok "essai texte.txt" 1
  essai "scp" scp_ok
  essai "adresse de la liseuse" hote_ok
  dire ""
  dire "$(( n - ko - FACULTATIFS )) essai(s) réussi(s) sur $n, $ko échec(s) gênant(s), $FACULTATIFS échec(s) sans conséquence (un autre accès marche)."
  (( ko == 0 ))
}
FACULTATIFS=0
if [[ "$ACTION" == diagnostic ]]; then diagnostic; exit $?; fi

# ---- fichier à envoyer ----
if [[ -z "$FICHIER" ]]; then
  dire "Glisser un fichier (image, PDF ou texte) dans cette fenêtre, puis appuyer sur Entrée :"
  IFS= read -r rep || { erreur "aucun fichier donné"; exit 2; }
  rep="${${rep##[[:space:]]#}%%[[:space:]]#}"
  # Terminal ajoute des barres obliques inverses devant les espaces et les apostrophes
  if [[ -e "$rep" ]]; then FICHIER="$rep"; else FICHIER="${(Q)rep}"; fi
  [[ "$FICHIER" == "~/"* ]] && FICHIER="$HOME/${FICHIER#\~/}"
  [[ -n "$FICHIER" ]] || { erreur "aucun fichier donné"; exit 2; }
fi
FICHIER="${FICHIER:a}"
[[ -e "$FICHIER" ]] || { erreur "fichier introuvable : $FICHIER"; exit 1; }
[[ -f "$FICHIER" ]] || { erreur "ce n'est pas un fichier : $FICHIER"; exit 1; }
[[ -r "$FICHIER" ]] || { erreur "lecture refusée : $FICHIER"; dire "Autoriser Terminal : Réglages Système > Confidentialité et sécurité > Fichiers et dossiers." >&2; exit 1; }
TYPE=$(type_de "$FICHIER") || {
  erreur "type de fichier non pris en charge : ${FICHIER:t}"
  if [[ "${(L)FICHIER:e}" == (html|htm|webarchive|webloc) ]]; then dire "Page web : l'ouvrir dans Safari, Fichier > Exporter au format PDF, puis envoyer le PDF." >&2
  else dire "Acceptés : png, jpg, heic, gif, tiff, pdf, txt, md. Autre document : l'exporter d'abord en PDF." >&2; fi
  exit 1
}
[[ $TYPE != image || -z "$PAGES" ]] || usage "--pages est sans objet pour une image"
[[ $TYPE == pdf || $MARGES == 0 ]] || usage "--marges ne concerne que les PDF"
[[ $TYPE == pdf || $ENTIERE == 0 ]] || usage "--page-entiere ne concerne que les PDF"
[[ $TYPE != texte || $REMPLIR == 0 ]] || usage "--remplir est sans objet pour du texte"
[[ $TYPE == texte || -z "$TAILLE" ]] || usage "--taille ne concerne que le texte"
LOT="$TMP/lot"; mkdir "$LOT" || exit 1

# ---- aperçu seulement ----
if [[ -n "$APERCU" ]]; then
  mkdir -p "$APERCU" 2>/dev/null && [[ -w "$APERCU" ]] || { erreur "impossible d'écrire dans $APERCU"; exit 1; }
  deja=("$APERCU"/p[0-9][0-9][0-9][0-9].png)
  (( ${#deja} == 0 )) || { erreur "ce dossier contient déjà un aperçu (${deja[1]:t}...) : en choisir un autre, ou le vider"; exit 1; }
  convertir "$FICHIER" "$LOT" 1 || exit 1
  cp "$LOT"/p*.png "$APERCU/" || { erreur "copie de l'aperçu impossible"; exit 1; }
  dire "Aperçu écrit dans $APERCU ; rien n'a été envoyé."
  exit 0
fi

# ---- envoi ----
ID="$(date +%Y%m%d_%H%M%S)_$$"
dire "Connexion à la liseuse..."
DISTANT="$ID"
appeler "$LANCER place && mkdir -p /tmp/affiche && mkdir /tmp/affiche/envoi.$ID" || { r=$?
  (( r == 1 )) && erreur "la liseuse a refusé${REPONSE#AFFICHE REFUS}"
  [[ $r == 2 ]] && jamais_connecte && DISTANT=   # jamais connecté : rien à effacer là-bas
  exit 1; }
[[ "$REPONSE" == <-> ]] || inattendu "$REPONSE"
PLACE=$REPONSE
(( PLACE > 0 )) || { erreur "plus de place dans la mémoire de la liseuse : la redémarrer."; exit 1; }
convertir "$FICHIER" "$LOT" 0 || exit 1
p=("$LOT"/p*.raw); N=${#p}
(( N <= PLACE )) || { erreur "$N pages à envoyer, mais la liseuse n'a de place que pour $PLACE : ajouter par exemple --pages 1-$PLACE"; exit 1; }
dire "Envoi de $N page(s)..."
# lot.md5 en dernier, comme le veut le protocole
scp -O -q $SSHOPT -- $p "$LOT/lot.md5" "$HOTE:/tmp/affiche/envoi.$ID/" 2> "$TMP/erreurs" < /dev/null; r=$?
(( r == 0 )) || { expliquer $r "$(<"$TMP/erreurs")"; exit 1; }
appeler "$LANCER montrer $ID"; r=$?
if (( r == 2 )); then
  # la liseuse est peut-être en train d'afficher le lot : ne pas l'effacer sous ses pieds
  DISTANT=; dire "L'envoi était complet ; pour savoir s'il est affiché : --etat" >&2; exit 1
fi
if [[ "$REPONSE" == "AFFICHE OK $N" && $r == 0 ]]; then
  DISTANT=; dire "Affiché sur la liseuse : $N page(s)."; exit 0
fi
if [[ "$REPONSE" == "AFFICHE REFUS"* ]]; then
  erreur "la liseuse a refusé le lot${REPONSE#AFFICHE REFUS}"; dire "Si un document était déjà affiché, il doit l'être encore (--etat pour vérifier)." >&2; exit 1
fi
DISTANT=; inattendu "$REPONSE"
