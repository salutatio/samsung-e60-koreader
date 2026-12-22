#!/bin/zsh
# Convertir_Notes_E60.command : pages manuscrites « Notes » de la liseuse E60 -> .txt, .docx, .pdf
# Hors ligne, rien à installer. FICHIER PRODUIT par construire.sh à partir de src/.
VERSION=1
[ -n "$ZSH_VERSION" ] || { echo "À lancer avec zsh : zsh Convertir_Notes_E60.command"; exit 2; }
emulate zsh
# outils de macOS, pas ceux de conda ou Homebrew
PATH="${NOTES_E60_TEST_PATH:+$NOTES_E60_TEST_PATH:}/usr/bin:/bin:/usr/sbin:/sbin"
setopt null_glob no_unset
umask 077

aide() {
  cat <<'FIN_AIDE'
Convertit les pages manuscrites de la liseuse E60 en .txt, .docx et .pdf, sans connexion.

USAGE   zsh Convertir_Notes_E60.command [options]      (ou double-clic)
  --diagnostic      teste un par un les appels macOS utilisés et montre où ça échoue
  --comparer N      essaie 14 réglages (A à N) sur la page N et montre les lectures côte à côte
  --attendu "TEXTE" avec --comparer : vrai texte de la page, pour calculer le taux d'erreur par
                    caractère de chaque réglage, sans tenir compte de la casse
  --reglage LETTRE  convertit avec un des réglages comparés (sinon D)
  --anglais         français et anglais (réglage F)
  --marquer         dans les .docx, surligne les passages à relire (confiance sous 0.80) et met
                    les variantes et suggestions en commentaire
  --source DOSSIER  dossier Notes_E60 de la liseuse (sinon cherché dans /Volumes)
  --dossier DOSSIER dossier de travail (sinon ~/Documents/Notes_E60)
  --refaire         reconvertit toutes les pages, même inchangées
  --sans-ouvrir     n'ouvre pas le dossier des résultats à la fin
  --aide            ce texte

DOSSIER DE TRAVAIL
  Pages_liseuse/       copies des pages (la liseuse n'est que lue)
  Resultats/           page-NNNN.txt/.docx/.pdf et Toutes_les_notes.txt/.docx/.pdf
  Anciennes_versions/  pages remplacées par une version plus récente, et documents que vous
                       aviez modifiés avant une nouvelle conversion
  Une page inchangée n'est pas reconvertie : vos corrections dans Resultats/ restent en place,
  sauf si vous changez de réglage (elles passent alors dans Anciennes_versions/).
  Le document regroupé reprend le texte reconnu, pas vos corrections.
  Ce programme ne corrige ni orthographe ni grammaire : ses suggestions s'affichent dans le
  résumé. La reconnaissance de macOS s'aide d'un modèle de langue ; réglages B et E : sans.

SI LE DOUBLE-CLIC EST REFUSÉ
  macOS bloque les scripts téléchargés et non signés par un développeur connu. Rien n'oblige à
  lever ce blocage : dans Terminal, tapez « zsh » et une espace, glissez le fichier dans la
  fenêtre, puis Entrée. Pour autoriser le double-clic : Réglages Système > Confidentialité et
  sécurité > « Ouvrir quand même » après un premier essai ; s'il dit manquer de droits
  d'exécution : chmod +x, une espace, puis glissez le fichier.

AUTORISATIONS
  macOS peut demander si Terminal peut accéder au dossier Documents et au volume amovible :
  accepter les deux. En cas de refus antérieur : Réglages Système > Confidentialité et sécurité >
  Fichiers et dossiers > Terminal. Autre solution : --dossier ~/Notes_E60.

CONFIDENTIALITÉ
  Ce programme n'envoie rien. Mais si « Bureau et Documents » est synchronisé dans iCloud,
  macOS y enverra lui-même ce dossier : pour l'éviter, utiliser --dossier ~/Notes_E60.
FIN_AIDE
}
dire() { print -r -- "$*"; }
erreur() { print -r -- "ERREUR : $*" >&2; }

SOURCE= BASE="$HOME/Documents/Notes_E60" REGLAGE=D MARQUER=0 REFAIRE=0 OUVRIR=1 DIAG=0 COMPARER= ATTENDU=
while (( $# )); do
  case "$1" in
    --source|--dossier|--reglage|--comparer|--attendu) (( $# > 1 )) || { erreur "$1 attend une valeur"; exit 2; };;
  esac
  case "$1" in
    --diagnostic) DIAG=1;;
    --anglais) REGLAGE=F;;
    --marquer) MARQUER=1;;
    --refaire) REFAIRE=1;;
    --sans-ouvrir) OUVRIR=0;;
    --source) SOURCE="${2:a}"; shift;;
    --dossier) BASE="${2:a}"; shift;;
    --attendu) ATTENDU="$2"; shift;;
    --reglage) REGLAGE="${2:u}"; shift; [[ "$REGLAGE" == [A-N] ]] || { erreur "réglage attendu : une lettre de A à N"; exit 2; };;
    --comparer)
      COMPARER="${${2#page-}%.*}"; shift
      [[ "$COMPARER" == <1-9999> ]] || { erreur "--comparer attend un numéro de page"; exit 2; }
      COMPARER="page-${(l:4::0:)$(( 10#$COMPARER ))}";;
    --aide|-h|--help) aide; exit 0;;
    *) erreur "option inconnue : $1 (voir --aide)"; exit 2;;
  esac
  shift
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/notes_e60.XXXXXX") && [[ -d "$TMP" ]] || { erreur "dossier temporaire impossible"; exit 1; }
trap 'rm -rf "${TMP:?}"' EXIT
trap 'exit 130' INT TERM HUP
cat > "$TMP/moteur.js" <<'FIN_MOTEUR_E60'
@@MOTEUR@@
FIN_MOTEUR_E60
moteur() { osascript -l JavaScript "$TMP/moteur.js" "$@"; }
agrandir() { sips -Z 2400 "$1" --out "$2" >/dev/null 2>&1 && [[ -s "$2" ]]; }

# ---- recherche de la liseuse : met le résultat dans SOURCE ----
chercher_liseuse() {
  local v; local -a l
  for v in "${NOTES_E60_TEST_VOLUMES:-/Volumes}"/*(/); do [[ -d "$v/Notes_E60" ]] && l+=("$v/Notes_E60"); done
  if (( ${#l} > 1 )); then
    erreur "plusieurs dossiers Notes_E60 trouvés ; relancer avec --source et l'un d'eux :"
    print -rl -- "  "${^l} >&2; return 2
  fi
  (( ${#l} )) || return 1
  SOURCE="$l[1]"
}

diagnostic() {
  local n=0 ko=0
  essai() {   # essai "titre" commande...
    local t="$1" s c; shift; (( n++ ))
    s=$("$@" 2>&1); c=$?
    s="${s//$TMP/(tmp)}"; s="${s//$HOME/~}"
    if (( c == 0 )); then dire "[ OK  ] $n. $t : $s"
    else (( ko++ )); dire "[ECHEC] $n. $t (code $c) : $s"; fi
  }
  dossier_ok() { mkdir -p "$BASE" && : > "$BASE/.essai" && rm "${BASE:?}/.essai" && print "écriture permise"; }
  liseuse_ok() {
    [[ -n "$SOURCE" ]] || chercher_liseuse || { print "liseuse non trouvée (USB branché, mode stockage ?)"; return 1; }
    ls "$SOURCE" >/dev/null || return 1
    local -a p; p=("$SOURCE"/page-[0-9][0-9][0-9][0-9].traits); print "${#p} page(s) .traits lisible(s)"
  }
  outils_ok() {
    local o m=0
    for o in osascript sips textutil cksum cmp unzip mktemp open; do whence -p $o >/dev/null || { print -n "manque $o ; "; m=1; }; done
    (( m )) || print "tous présents"; return $m
  }
  taille_ok() { local s; s=$(sips -g pixelWidth -g pixelHeight "$TMP/essai.png") && [[ "$s" == *2400*2976* ]] && print "2400x2976 lu par sips"; }
  agrandir_ok() { agrandir "$TMP/essai.png" "$TMP/essai2.png" && print "sips -Z 2400 fonctionne"; }
  zip_ok() { unzip -tq "$TMP/essai.docx" >/dev/null && print "archive saine"; }
  docx_ok() { textutil -convert txt -output "$TMP/relu.txt" "$TMP/essai.docx" && print -r -- "relu : ${(j: / :)${(f)$(<"$TMP/relu.txt")}}"; }
  dire "DIAGNOSTIC Notes E60, version $VERSION (la liseuse est seulement lue)"
  essai "version de macOS" sw_vers -productVersion
  essai "outils de macOS" outils_ok
  essai "dossier de travail" dossier_ok
  essai "liseuse" liseuse_ok
  essai "JavaScript (osascript)" moteur essai js
  essai "fichiers" moteur essai fichiers "$TMP"
  essai "rendu haute définition" moteur essai rendu "$TMP"
  essai "image acceptée par macOS" taille_ok
  essai "agrandissement de secours" agrandir_ok
  essai "chargement de Vision" moteur essai vision
  essai "lecture du mot d'essai" moteur essai lecture "$TMP"
  essai "anglais et correction" moteur essai options "$TMP"
  essai "position des lignes, accès A" moteur essai boite1 "$TMP"
  essai "position des lignes, accès B" moteur essai boite2 "$TMP"
  essai "position des lignes, accès C" moteur essai boite3 "$TMP"
  essai "suggestions d'orthographe" moteur essai orthographe
  essai "création docx et pdf" moteur essai documents "$TMP"
  essai "archive docx" zip_ok
  essai "docx relu par macOS" docx_ok
  essai "pdf relu par macOS" moteur essai pdf "$TMP"
  dire ""
  dire "$(( n - ko )) essai(s) réussi(s) sur $n. Un seul des accès A, B, C suffit ; l'orthographe est facultative."
  (( ko == 0 ))
}
if (( DIAG )); then diagnostic; exit $?; fi

[[ "$(uname)" == Darwin || -n "${NOTES_E60_TEST_PATH:-}" ]] || { erreur "ce programme ne fonctionne que sur Mac"; exit 1; }
PAGES="$BASE/Pages_liseuse" RES="$BASE/Resultats" VERS="$BASE/Anciennes_versions" ETAT="$BASE/.etat"
{ mkdir -p "$PAGES" "$RES" "$VERS" "$ETAT" && : > "$ETAT/essai" && rm "${ETAT:?}/essai"; } 2>/dev/null || {
  erreur "impossible d'écrire dans le dossier de travail."
  dire "Autoriser Terminal : Réglages Système > Confidentialité et sécurité > Fichiers et dossiers," >&2
  dire "ou relancer avec : --dossier ~/Notes_E60" >&2
  exit 1
}
ECHECS=0

# ---- anciennes versions : déplace un fichier sans jamais en écraser un autre ----
archiver() {   # archiver fichier [mention]
  local d k=1 suf="" r e="${1:e}" b="${1:t:r}"
  d=$(date -r "$1" +%Y-%m-%d_%Hh%Mm%S 2>/dev/null) || d=$(date +%Y-%m-%d_%Hh%Mm%S)
  r="$VERS/$b${2:-}_$d"
  while [[ -e "$r$suf.$e" ]]; do (( k++ )); suf="_$k"; done
  mv -n "$1" "$r$suf.$e" && [[ ! -e "$1" ]]
}

# ---- 1. copie des pages ----
copier_page() {   # copier_page nom
  local e differe=0; local -a copies
  for e in traits png; do
    [[ -f "$SOURCE/$1.$e" ]] || continue
    if [[ -e "$PAGES/$1.$e" ]]; then
      cmp -s "$SOURCE/$1.$e" "$PAGES/$1.$e" && continue
      differe=1
    fi
    cp -p "$SOURCE/$1.$e" "$TMP/$1.$e" && cmp -s "$SOURCE/$1.$e" "$TMP/$1.$e" || { erreur "$1.$e : copie impossible, page laissée telle quelle"; return 1; }
    copies+=($e)
  done
  (( ${#copies} )) || return 0
  if (( differe )); then
    for e in traits png; do
      [[ -e "$PAGES/$1.$e" ]] || continue
      # un fichier resté identique accompagne l'ancienne version et reste aussi dans la nouvelle
      if [[ -f "$SOURCE/$1.$e" && ! -f "$TMP/$1.$e" ]]; then cp -p "$PAGES/$1.$e" "$TMP/$1.$e" || return 1; copies+=($e); fi
      archiver "$PAGES/$1.$e" || { erreur "$1.$e : ancienne version impossible à ranger"; return 1; }
    done
    (( CHANGEES++ ))
  else (( NOUVELLES++ )); fi
  for e in $copies; do chmod 600 "$TMP/$1.$e"; mv "$TMP/$1.$e" "$PAGES/$1.$e" || return 1; done
}

if [[ -z "$SOURCE" ]]; then
  chercher_liseuse; r=$?
  (( r == 2 )) && exit 2
fi
if [[ -n "$SOURCE" ]]; then
  if ! ls "$SOURCE" >/dev/null 2>&1; then
    erreur "le dossier Notes_E60 est illisible : liseuse débranchée, ou accès refusé à Terminal"
    dire "(Réglages Système > Confidentialité et sécurité > Fichiers et dossiers > Terminal > Volumes amovibles)" >&2
    exit 1
  fi
  NOUVELLES=0 CHANGEES=0
  l=("$SOURCE"/page-[0-9][0-9][0-9][0-9].(traits|png)); l=(${(u)l:t:r})
  for nom in $l; do copier_page "$nom" || (( ECHECS++ )); done
  dire "Liseuse : ${#l} page(s), $NOUVELLES nouvelle(s), $CHANGEES modifiée(s)."
else
  dire "Liseuse non trouvée (branchée en USB, en mode stockage ?) : travail sur les pages déjà copiées."
fi

# ---- comparaison de réglages sur une page : ne touche pas aux résultats ----
if [[ -n "$COMPARER" ]]; then
  t="$PAGES/$COMPARER.traits" p="$PAGES/$COMPARER.png" bons=()
  [[ -f "$t" || -f "$p" ]] || { erreur "$COMPARER n'existe pas"; exit 1; }
  mkdir "$TMP/cmp"
  [[ -f "$p" ]] && agrandir "$p" "$TMP/grand.png"
  dire "Comparaison de 14 réglages sur $COMPARER"
  for c in {A..N}; do
    if [[ $c == [ABC] && ! -s "$TMP/grand.png" ]]; then dire "  $c  sans objet : pas d'image agrandie"; continue; fi
    if [[ $c != [ABC] && ! -f "$t" ]]; then dire "  $c  sans objet : pas de fichier .traits"; continue; fi
    if msg=$(moteur comparer $c "$t" "$TMP/grand.png" "$TMP/cmp" 2>&1); then bons+=($c); dire "  $c  $msg"
    else dire "  $c  ÉCHEC : ${msg//$TMP/tmp}"; fi
  done
  (( ${#bons} )) || { erreur "aucun réglage n'a fonctionné ; relancer avec --diagnostic"; exit 1; }
  dire ""
  moteur bilan "$TMP/cmp" "$ATTENDU" $bons || exit 1
  dire ""
  dire "Pour convertir avec un réglage : --reglage LETTRE"
  exit 0
fi

noms=("$PAGES"/page-[0-9][0-9][0-9][0-9].(traits|png)); noms=(${(u)noms:t:r})
if (( ! ${#noms} )); then erreur "aucune page à convertir"; exit 1; fi

# ---- 2 à 4. conversion ----
somme() { cksum < "$1" | tr -s ' \t' '__'; }
# range les documents produits ; un document modifié par l'utilisateur part dans les anciennes versions
publier() {   # publier base
  local e f
  for e in txt docx pdf; do [[ -e "$SORTIE/$1.$e" ]] || return 1; done
  for e in txt docx pdf; do
    f="$RES/$1.$e"
    if [[ -e "$f" ]] && [[ ! -f "$ETAT/$1.$e.somme" || "$(<"$ETAT/$1.$e.somme")" != "$(somme "$f")" ]]; then
      archiver "$f" _modifie || return 1
      dire "  $1.$e avait été modifié : votre version est dans Anciennes_versions/"
    fi
    somme "$SORTIE/$1.$e" > "$ETAT/$1.$e.somme" && mv -f "$SORTIE/$1.$e" "$f" || return 1
  done
}
presents() { [[ -e "$RES/$1.txt" && -e "$RES/$1.docx" && -e "$RES/$1.pdf" ]]; }

SORTIE="$TMP/sortie"; mkdir "$SORTIE"
faites=() bonnes=() cles=()
for nom in $noms; do
  t="$PAGES/$nom.traits" p="$PAGES/$nom.png"
  cle="v$VERSION $REGLAGE $MARQUER"
  for f in "$t" "$p"; do [[ -f "$f" ]] && cle+=" ${f:e}:$(somme "$f")"; done
  if (( ! REFAIRE )) && presents $nom && [[ -f "$ETAT/$nom.cle" && -f "$ETAT/$nom.json" && -f "$ETAT/$nom.img.png" && "$(<"$ETAT/$nom.cle")" == "$cle" ]]; then
    bonnes+=($nom); cles+=("$nom $cle"); continue
  fi
  dire "Conversion de $nom..."
  # état périmé de cette page (recréé juste après ; jamais les résultats ni les copies)
  for e in cle json img.png resume; do rm -f "${ETAT:?}/${nom:?}.${e:?}"; done
  rm -f "${TMP:?}/grand.png"
  ok=0 msg=""
  [[ -f "$p" ]] && agrandir "$p" "$TMP/grand.png"
  if [[ -f "$t" ]] && [[ $REGLAGE != [ABC] || -s "$TMP/grand.png" ]]; then
    msg=$(moteur page $nom "$t" - "$TMP/grand.png" "$ETAT" "$SORTIE" $REGLAGE $MARQUER 2>&1) && ok=1
  fi
  if (( ! ok )) && [[ -s "$TMP/grand.png" ]]; then   # repli : tout à partir de l'image de la liseuse
    [[ -n "$msg" ]] && dire "  rendu des traits en échec (${msg//$TMP/tmp}) ; essai avec l'image de la liseuse"
    msg=$(moteur page $nom - "$p" "$TMP/grand.png" "$ETAT" "$SORTIE" $REGLAGE $MARQUER 2>&1) && ok=1
  fi
  if (( ok )) && publier $nom; then
    print -r -- "$cle" > "$ETAT/$nom.cle"
    faites+=($nom); bonnes+=($nom); cles+=("$nom $cle")
  else
    (( ECHECS++ )); erreur "$nom non convertie : ${${msg//$TMP/tmp}:-image absente ou illisible}"
  fi
done

G=Toutes_les_notes
if (( ${#bonnes} )); then
  cle="${(F)cles}"
  if (( REFAIRE || ${#faites} )) || ! presents $G || [[ ! -f "$ETAT/$G.cle" || "$(<"$ETAT/$G.cle")" != "$cle" ]]; then
    if msg=$(moteur groupe "$ETAT" "$SORTIE" $G $MARQUER $bonnes 2>&1) && publier $G; then print -r -- "$cle" > "$ETAT/$G.cle"
    else (( ECHECS++ )); erreur "document regroupé non produit : ${msg//$TMP/tmp}"; fi
  fi
fi

dire ""
if (( ${#faites} )); then
  dire "RÉSUMÉ (ces remarques ne modifient pas le texte des documents)"
  for nom in $faites; do cat "$ETAT/$nom.resume"; done
else dire "Aucune page à reconvertir."; fi
dire "Pages converties : ${#faites} ; déjà à jour : $(( ${#bonnes} - ${#faites} )) ; échecs : $ECHECS"
dire "Résultats : ${RES/#$HOME/~}"
if (( ECHECS )); then dire "Pour savoir ce qui échoue, relancer avec --diagnostic"; exit 1; fi
[[ $OUVRIR == 1 && -t 1 ]] && open "$RES"
exit 0
