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
/* logique.js : partie pure du convertisseur Notes E60 (aucun appel macOS ; testee avec node). */
var Logique = (function () {
  'use strict';
  var SEUIL = 0.8;   /* en dessous, une ligne est a relire */

  /* ---- octets ---- */
  function utf8(s) {
    var o = [], i, c;
    for (i = 0; i < s.length; i++) {
      c = s.codePointAt(i);
      if (c > 0xffff) i++;
      if (c >= 0xd800 && c <= 0xdfff) c = 0xfffd;
      if (c < 0x80) o.push(c);
      else if (c < 0x800) o.push(0xc0 | c >> 6, 0x80 | c & 63);
      else if (c < 0x10000) o.push(0xe0 | c >> 12, 0x80 | c >> 6 & 63, 0x80 | c & 63);
      else o.push(0xf0 | c >> 18, 0x80 | c >> 12 & 63, 0x80 | c >> 6 & 63, 0x80 | c & 63);
    }
    return Uint8Array.from(o);
  }
  function deUtf8(b) {
    var o = [], i = 0, c, n;
    while (i < b.length) {
      c = b[i++];
      n = c < 0x80 ? 0 : c < 0xe0 ? 1 : c < 0xf0 ? 2 : 3;
      if (n) c &= 0x3f >> n;
      while (n--) c = c << 6 | b[i++] & 63;
      o.push(String.fromCodePoint(c));
    }
    return o.join('');
  }
  function latin1(b) {
    var o = [], i;
    for (i = 0; i < b.length; i += 8192) o.push(String.fromCharCode.apply(null, b.subarray(i, i + 8192)));
    return o.join('');
  }
  function deLatin1(s) {
    var b = new Uint8Array(s.length), i;
    for (i = 0; i < s.length; i++) b[i] = s.charCodeAt(i);
    return b;
  }
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function base64(b) {
    var o = [], t = new Uint8Array(8192), k = 0, i, v, n = b.length;
    for (i = 0; i < n; i += 3) {
      v = b[i] << 16 | (i + 1 < n ? b[i + 1] : 0) << 8 | (i + 2 < n ? b[i + 2] : 0);
      t[k++] = B64.charCodeAt(v >> 18);
      t[k++] = B64.charCodeAt(v >> 12 & 63);
      t[k++] = i + 1 < n ? B64.charCodeAt(v >> 6 & 63) : 61;
      t[k++] = i + 2 < n ? B64.charCodeAt(v & 63) : 61;
      if (k === 8192) { o.push(String.fromCharCode.apply(null, t)); k = 0; }
    }
    o.push(String.fromCharCode.apply(null, t.subarray(0, k)));
    return o.join('');
  }
  function deBase64(s) {
    var inv = new Uint8Array(128), i, k = 0, v = 0, nb = 0, c, b;
    for (i = 0; i < 64; i++) inv[B64.charCodeAt(i)] = i;
    b = new Uint8Array(Math.floor(s.length * 3 / 4));
    for (i = 0; i < s.length; i++) {
      c = s.charCodeAt(i);
      if (c === 61) break;
      if (c < 43) continue;
      v = (v << 6 | inv[c]) & 0xffffff; nb += 6;
      if (nb >= 8) { nb -= 8; b[k++] = v >> nb & 255; }
    }
    return b.slice(0, k);
  }
  function joindre(l) {
    var n = 0, k = 0, r;
    l = l.map(function (x) { return typeof x === 'string' ? utf8(x) : x; });
    l.forEach(function (x) { n += x.length; });
    r = new Uint8Array(n);
    l.forEach(function (x) { r.set(x, k); k += x.length; });
    return r;
  }
  function be32(v) { return Uint8Array.from([v >>> 24, v >>> 16 & 255, v >>> 8 & 255, v & 255]); }
  function lire32(b, i) { return (b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3]) >>> 0; }
  var TCRC = null;
  function crc32(b) {
    var i, j, c;
    if (!TCRC) {
      TCRC = new Int32Array(256);
      for (i = 0; i < 256; i++) { c = i; for (j = 0; j < 8; j++) c = c & 1 ? 0xedb88320 ^ c >>> 1 : c >>> 1; TCRC[i] = c; }
    }
    c = -1;
    for (i = 0; i < b.length; i++) c = TCRC[(c ^ b[i]) & 255] ^ c >>> 8;
    return (c ^ -1) >>> 0;
  }

  /* ---- fichiers .traits : meme lecture que tools/traits2png.py ---- */
  function entier(s) {
    if (s === undefined || !/^[+-]?\d+$/.test(s)) throw new Error('nombre');
    return parseInt(s, 10);
  }
  function lireTraits(texte) {
    var l = texte.replace(/\r\n?/g, '\n').split('\n'), p = { larg: 600, haut: 744, dpi: 167, traits: [], complet: false };
    var i = 1, j, m, n, q, pts;
    if (l[0].trim() !== 'E60-TRAITS 1') throw new Error("ce n'est pas un fichier E60-TRAITS 1");
    function mots(s) { s = s.trim(); return s ? s.split(/\s+/) : []; }
    try {
      while (i < l.length) {
        m = mots(l[i++]);
        if (!m.length || m[0].charAt(0) === '#') continue;
        if (m[0] === 'PAGE') {
          p.larg = entier(m[1]); p.haut = entier(m[2]); p.dpi = entier(m[4]);
          if (p.larg < 1 || p.larg > 4000 || p.haut < 1 || p.haut > 4000 || p.dpi < 1) throw new RangeError('dimensions de page impossibles');
        } else if (m[0] === 'T') {
          n = entier(m[3]); pts = [];
          if (n < 1 || i + n >= l.length) break;   /* derniere ligne sans fin de ligne : douteuse */
          for (j = 0; j < n; j++) {
            q = mots(l[i + j]);
            if (q.length !== 4) throw new Error('point');
            pts.push(q.map(entier));
          }
          p.traits.push({ gomme: entier(m[1]) !== 0, taille: entier(m[2]), pts: pts });
          i += n;
        } else {
          if (m[0] === 'FIN') p.complet = entier(m[1]) === p.traits.length;
          break;
        }
      }
    } catch (e) { if (e instanceof RangeError) throw e; }
    return p;
  }

  /* ---- rendu : portage de courbe_du_trait() et disque() de traits2png.py ----
   * ep   : diametre fixe des traits en pixels de la liseuse (0 : epaisseur et pression d'origine)
   * marge: bord blanc ajoute de chaque cote, en fraction de la page */
  function rendre(p, e, passes, ep, marge) {
    var mx = Math.round(p.larg * (marge || 0)), my = Math.round(p.haut * (marge || 0));
    var L = (p.larg + 2 * mx) * e, H = (p.haut + 2 * my) * e, img = new Uint8Array(L * H).fill(255);
    p.traits.forEach(function (t) { tracer(img, L, H, t, e, passes, ep || 0, mx, my); });
    return { L: L, H: H, img: img, dpi: p.dpi * e };
  }
  function tracer(img, L, H, t, e, passes, ep, mx, my) {
    var g = t.gomme;
    var f = t.pts.map(function (q) {
      var d = g ? t.taille : ep || Math.max(1, t.taille * (0.6 + 0.8 * q[2] / 1023));
      return [q[0] + 0.5, q[1] + 0.5, d / 2];
    });
    function moy(a, b) { return [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2]; }
    function un(x, y, r) { disque(img, L, H, (x + mx) * e, (y + my) * e, r * e, g); }
    function quad(a, c, b) {
      var lon = Math.hypot(c[0] - a[0], c[1] - a[1]) + Math.hypot(b[0] - c[0], b[1] - c[1]);
      var n = Math.trunc(lon / Math.max(0.15, Math.min(a[2], b[2]) / 4)) + 1, i, u, v;
      for (i = 1; i <= n; i++) {
        u = i / n; v = 1 - u;
        un(v * v * a[0] + 2 * u * v * c[0] + u * u * b[0], v * v * a[1] + 2 * u * v * c[1] + u * u * b[1],
           v * v * a[2] + 2 * u * v * c[2] + u * u * b[2]);
      }
    }
    var k, i, pos, m;
    for (k = 0; k < passes; k++) if (f.length > 2) f = f.map(function (b, i) {
      if (i === 0 || i === f.length - 1) return b;
      var a = f[i - 1], c = f[i + 1];
      return [(a[0] + 2 * b[0] + c[0]) / 4, (a[1] + 2 * b[1] + c[1]) / 4, (a[2] + 2 * b[2] + c[2]) / 4];
    });
    un(f[0][0], f[0][1], f[0][2]);
    if (f.length < 2) return;
    pos = f[0];
    for (i = 0; i + 1 < f.length; i++) { m = moy(f[i], f[i + 1]); quad(pos, f[i], m); pos = m; }
    quad(pos, pos, f[f.length - 1]);
  }
  function disque(img, L, H, cx, cy, r, g) {
    var y = Math.max(0, Math.trunc(cy - r - 0.5)), y1 = Math.min(H, Math.trunc(cy + r + 0.5) + 1);
    var dy, cv, dyc, w, x0, x1, i0, i1, base, x;
    function poser(k, c) {
      var v = Math.trunc(255 * c);
      if (g) { if (v > img[k]) img[k] = v; } else { v = 255 - v; if (v < img[k]) img[k] = v; }
    }
    for (; y < y1; y++) {
      dy = Math.abs(y + 0.5 - cy);
      cv = Math.min(1, r + 0.5 - dy);
      if (cv <= 0) continue;
      dyc = Math.max(0, Math.min(dy, r - 0.5));
      w = Math.sqrt(Math.max(0, r * r - dyc * dyc));
      x0 = Math.max(0, cx - w); x1 = Math.min(L, cx + w);
      if (x1 <= x0) continue;
      i0 = Math.ceil(x0); i1 = Math.trunc(x1); base = y * L;
      if (i1 > i0) {
        if (cv >= 1) img.fill(g ? 255 : 0, base + i0, base + i1);
        else for (x = i0; x < i1; x++) poser(base + x, cv);
      }
      if (i0 > x0) poser(base + i0 - 1, cv * Math.min(i0 - x0, x1 - x0));
      if (x1 > i1 && i1 >= i0 && i1 < L) poser(base + i1, cv * (x1 - i1));
    }
  }

  /* ---- PNG gris 8 bits ; deflate a codes fixes, repetitions a distance 1 ou une ligne ---- */
  function zlib(b, pas) {
    var o = new Uint8Array(65536), k = 0, acc = 0, nb = 0, i, j, n, m, d, lim, a = 1, s = 0;
    function octet(v) {
      if (k === o.length) { var p = new Uint8Array(k * 2); p.set(o); o = p; }
      o[k++] = v;
    }
    function bits(v, l) { acc |= v << nb; nb += l; while (nb >= 8) { octet(acc & 255); acc >>>= 8; nb -= 8; } }
    function inv(v, l) { var r = 0; while (l--) { r = r << 1 | v & 1; v >>= 1; } return r; }
    var CV = [], CL = [], LC = [], LS = [], LB = [], DC, DS, DB;
    for (i = 0; i < 288; i++) {
      if (i < 144) { CL[i] = 8; CV[i] = inv(48 + i, 8); } else if (i < 256) { CL[i] = 9; CV[i] = inv(256 + i, 9); }
      else if (i < 280) { CL[i] = 7; CV[i] = inv(i - 256, 7); } else { CL[i] = 8; CV[i] = inv(i - 88, 8); }
    }
    (function () {
      var base = 3, c, x, q;
      for (c = 0; c < 28; c++) { x = c < 8 ? 0 : (c >> 2) - 1; for (q = 0; q < 1 << x; q++) { LC[base + q] = 257 + c; LS[base + q] = q; LB[base + q] = x; } base += 1 << x; }
      LC[258] = 285; LS[258] = 0; LB[258] = 0;
    })();
    function codeDist(v) {
      var base = 1, c, x;
      for (c = 0; c < 30; c++) { x = c < 4 ? 0 : (c >> 1) - 1; if (v < base + (1 << x)) { DC = inv(c, 5); DS = v - base; DB = x; return; } base += 1 << x; }
    }
    if (pas > 32768) pas = 1;
    octet(0x78); octet(1); bits(1, 1); bits(1, 2);
    i = 0;
    while (i < b.length) {
      n = 0; d = 1; lim = Math.min(258, b.length - i);
      if (i >= pas) { while (n < lim && b[i + n] === b[i + n - pas]) n++; d = pas; }
      if (n < lim && i > 0) { m = 0; while (m < lim && b[i + m] === b[i + m - 1]) m++; if (m >= n) { n = m; d = 1; } }
      if (n >= 3) {
        bits(CV[LC[n]], CL[LC[n]]); if (LB[n]) bits(LS[n], LB[n]);
        codeDist(d); bits(DC, 5); if (DB) bits(DS, DB);
        i += n;
      } else { bits(CV[b[i]], CL[b[i]]); i++; }
    }
    bits(CV[256], CL[256]);
    if (nb) bits(0, 8 - nb);
    for (i = 0; i < b.length;) { j = Math.min(b.length, i + 3800); for (; i < j; i++) { a += b[i]; s += a; } a %= 65521; s %= 65521; }
    return joindre([o.subarray(0, k), be32((s << 16 | a) >>> 0)]);
  }
  function png(r) {
    var brut = new Uint8Array((r.L + 1) * r.H), y, ppm = Math.round(r.dpi / 0.0254);
    for (y = 0; y < r.H; y++) brut.set(r.img.subarray(y * r.L, (y + 1) * r.L), y * (r.L + 1) + 1);
    function bloc(t, d) { var c = joindre([t, d]); return joindre([be32(d.length), c, be32(crc32(c))]); }
    return joindre([Uint8Array.from([137, 80, 78, 71, 13, 10, 26, 10]),
      bloc('IHDR', joindre([be32(r.L), be32(r.H), Uint8Array.from([8, 0, 0, 0, 0])])),
      bloc('pHYs', joindre([be32(ppm), be32(ppm), Uint8Array.from([1])])),
      bloc('IDAT', zlib(brut, r.L + 1)), bloc('IEND', new Uint8Array(0))]);
  }
  /* contenu d'un PNG non entrelace, sans transparence : de quoi l'inclure tel quel dans un PDF */
  function lirePng(b) {
    var i = 8, n, t, r = null, d = [], fin = false;
    if (b.length < 33 || lire32(b, 0) !== 0x89504e47) throw new Error('image PNG illisible');
    while (i + 12 <= b.length && !fin) {
      n = lire32(b, i); t = latin1(b.subarray(i + 4, i + 8));
      if (i + 12 + n > b.length) break;
      if (t === 'IHDR') r = { L: lire32(b, i + 8), H: lire32(b, i + 12), bits: b[i + 16], type: b[i + 17], entrelace: b[i + 20] };
      else if (t === 'IDAT') d.push(b.subarray(i + 8, i + 8 + n));
      else if (t === 'PLTE') r.palette = b.slice(i + 8, i + 8 + n);
      else if (t === 'IEND') fin = true;
      i += 12 + n;
    }
    if (!r || !d.length || !fin) throw new Error('image PNG incomplète');
    r.idat = joindre(d);
    return r;
  }

  /* ---- ordre de lecture ----
   * fragments : {texte, conf, alt:[...], sugg:[...], x, y, l, h}, en fractions de page, origine EN HAUT
   * a gauche. Rend [paragraphe = [ligne = [fragment...]]]. */
  function mediane(t) { t = t.slice().sort(function (a, b) { return a - b; }); return t.length ? t[(t.length - 1) >> 1] : 0; }   /* mediane basse */
  function mil(f) { return f.y + f.h / 2; }
  function milieu(lg) { return lg.reduce(function (s, f) { return s + mil(f); }, 0) / lg.length; }
  function ordonner(frs) {
    var lignes = [], paras = [], i, h, d, med;
    frs = frs.filter(function (f) { return nettoyer(f.texte) !== ''; });
    frs.slice().sort(function (a, b) { return mil(a) - mil(b) || a.x - b.x; }).forEach(function (f) {
      var mieux = null, score = 0.5;
      lignes.forEach(function (lg) {
        /* comparer au voisin horizontal le plus proche : l'ecriture peut monter ou descendre */
        var pr = null, dist = Infinity, conflit = false, v;
        lg.forEach(function (g) {
          var rec = Math.min(f.x + f.l, g.x + g.l) - Math.max(f.x, g.x);
          if (rec > 0.3 * Math.min(f.l, g.l)) conflit = true;
          if (-rec < dist) { dist = -rec; pr = g; }
        });
        if (conflit) return;
        v = (Math.min(f.y + f.h, pr.y + pr.h) - Math.max(f.y, pr.y)) / Math.min(f.h, pr.h);
        if (v > score) { score = v; mieux = lg; }
      });
      if (mieux) mieux.push(f); else lignes.push([f]);
    });
    lignes.forEach(function (lg) { lg.sort(function (a, b) { return a.x - b.x; }); });
    lignes.sort(function (a, b) { return milieu(a) - milieu(b); });
    h = mediane(frs.map(function (f) { return f.h; }));
    d = lignes.slice(1).map(function (lg, k) { return milieu(lg) - milieu(lignes[k]); });
    med = mediane(d);
    for (i = 0; i < lignes.length; i++) {
      if (i === 0 || (d.length > 1 ? d[i - 1] > 1.5 * med && d[i - 1] > 1.5 * h : d[i - 1] > 2.2 * h)) paras.push([]);
      paras[paras.length - 1].push(lignes[i]);
    }
    return paras;
  }
  function nettoyer(s) { return s.normalize('NFC').replace(/[\u0000-\u001f\u007f\u2028\u2029\ufffe\uffff]/g, ' ').replace(/ +/g, ' ').trim(); }
  function texteLigne(lg) { return lg.map(function (f) { return nettoyer(f.texte); }).join(' '); }
  function textePage(paras) {
    return paras.map(function (p) { return p.map(texteLigne).join('\n') + '\n'; }).join('\n');
  }
  function aplatir(paras) { return [].concat.apply([], paras); }

  /* ---- passages a relire ---- */
  function motsDifferents(a, b) {   /* mots de a absents (dans l'ordre) de b */
    var A = a.split(' '), B = b.split(' '), T = [], i, j, o = [];
    for (i = A.length; i >= 0; i--) {
      T[i] = [];
      for (j = B.length; j >= 0; j--) T[i][j] = i === A.length || j === B.length ? 0 : A[i] === B[j] ? 1 + T[i + 1][j + 1] : Math.max(T[i + 1][j], T[i][j + 1]);
    }
    for (i = j = 0; i < A.length;) {
      if (j < B.length && A[i] === B[j]) { i++; j++; }
      else if (j < B.length && T[i][j + 1] >= T[i + 1][j]) j++;
      else o.push(A[i++]);
    }
    return o;
  }
  /* mots a soumettre au correcteur : pas de nombres ; mots courts seulement si la ligne est douteuse */
  function motsAVerifier(f) {
    return nettoyer(f.texte).split(/[^A-Za-z\u00c0-\u024f]+/).filter(function (m, i, t) {
      return m.length >= (f.conf < SEUIL ? 2 : 4) && t.indexOf(m) === i;
    });
  }
  /* Vision ne donne une confiance que par ligne : les mots douteux sont ceux ou ses lectures divergent */
  function doutes(f) {
    var t = nettoyer(f.texte), mots = [];
    var alt = (f.alt || []).map(nettoyer).filter(function (a, i, l) { return a && a !== t && l.indexOf(a) === i; });
    alt.forEach(function (a) { motsDifferents(t, a).forEach(function (m) { if (mots.indexOf(m) < 0) mots.push(m); }); });
    return { texte: t, alt: alt, mots: mots, sugg: (f.sugg || []).map(function (s) { return s.mot + ' -> ' + (s.prop.length ? s.prop.join(' / ') : 'mot inconnu'); }) };
  }
  function resume(nom, paras) {
    var o = [], peu = 0, lignes = aplatir(paras);
    lignes.forEach(function (lg, n) {
      lg.forEach(function (f) {
        var d = doutes(f), titre = '    ligne ' + (n + 1);
        if (f.conf < SEUIL) {
          peu++;
          o.push(titre + ' À RELIRE (confiance ' + f.conf.toFixed(2) + ') : « ' + d.texte + ' »');
          if (d.mots.length) o.push('        mots douteux : ' + d.mots.join(', '));
          d.alt.forEach(function (a) { o.push('        variante : « ' + a + ' »'); });
        } else if (d.sugg.length) o.push(titre + ' : « ' + d.texte + ' »');
        if (d.sugg.length) o.push('        orthographe, suggestions non appliquées : ' + d.sugg.join(' ; '));
      });
    });
    return ['  ' + nom + ' : ' + (lignes.length ? lignes.length + ' ligne(s) reconnue(s), ' + (peu ? peu + ' passage(s) à relire' : 'aucun passage peu sûr') : 'aucun texte reconnu (image seule)')].concat(o).join('\n') + '\n';
  }

  /* ---- reglages de reconnaissance (--comparer et --reglage) ---- */
  var FR = ['fr-FR'], FE = ['fr-FR', 'en-US'];
  function reg(nom, png, langues, corr, ech, ep, marge) { return { nom: nom, png: png, langues: langues, corr: corr, ech: ech || 4, ep: ep || 0, marge: marge || 0 }; }
  var REGLAGES = {
    A: reg('image liseuse agrandie, correction, fr', true, FR, true),
    B: reg('image liseuse agrandie, SANS correction, fr', true, FR, false),
    C: reg('image liseuse agrandie, correction, fr+en', true, FE, true),
    D: reg('rendu HD x4, correction, fr', false, FR, true),
    E: reg('rendu HD x4, SANS correction, fr', false, FR, false),
    F: reg('rendu HD x4, correction, fr+en', false, FE, true),
    G: reg('rendu HD x2, correction, fr', false, FR, true, 2),
    H: reg('rendu HD x3, correction, fr', false, FR, true, 3),
    I: reg('rendu HD x4, traits fixes 2 px, fr', false, FR, true, 4, 2),
    J: reg('rendu HD x4, traits fixes 3 px, fr', false, FR, true, 4, 3),
    K: reg('rendu HD x4, traits fixes 5 px, fr', false, FR, true, 4, 5),
    L: reg('rendu HD x4, marges 15 %, fr', false, FR, true, 4, 0, 0.15),
    M: reg('rendu HD x2, traits fixes 3 px, marges 15 %, fr', false, FR, true, 2, 3, 0.15),
    N: reg('rendu HD x4, traits fixes 3 px, marges 15 %, fr+en', false, FE, true, 4, 3, 0.15)
  };
  /* position dans l'image avec marges -> position dans la page */
  function sansMarge(f, m) {
    var k = 1 + 2 * m;
    f.x = f.x * k - m; f.y = f.y * k - m; f.l *= k; f.h *= k;
    return f;
  }
  function levenshtein(a, b) {
    var p = [], q, i, j;
    for (j = 0; j <= b.length; j++) p[j] = j;
    for (i = 1; i <= a.length; i++) {
      q = [i];
      for (j = 1; j <= b.length; j++) q[j] = Math.min(p[j] + 1, q[j - 1] + 1, p[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
      p = q;
    }
    return p[b.length];
  }
  /* erreurs par caractere, sans tenir compte de la casse, des fins de ligne ni du type d'apostrophe */
  function erreurs(lu, attendu) {
    function plat(s) { return nettoyer(s.replace(/\s+/g, ' ')).replace(/[\u2018\u2019]/g, "'").toLowerCase(); }
    var a = plat(attendu), n = levenshtein(plat(lu), a);
    return { n: n, sur: a.length, taux: a.length ? 100 * n / a.length : 0 };
  }
  /* res : [{code, paras}] ; attendu : vrai texte de la page, ou '' */
  function comparaison(res, attendu) {
    var o = [], groupes = [], nbs = res.map(function (r) { return aplatir(r.paras).length; }), med = mediane(nbs), ref = res[nbs.indexOf(med)];
    function haut(lg) { return mediane(lg.map(function (f) { return f.h; })); }
    function conf(lg) { return Math.min.apply(null, lg.map(function (f) { return f.conf; })); }
    if (ref) groupes = aplatir(ref.paras).map(function (lg) { return { y: milieu(lg), h: haut(lg), l: [] }; });
    res.forEach(function (r) {
      aplatir(r.paras).forEach(function (lg) {
        var y = milieu(lg), pr = null;
        groupes.forEach(function (g) { if (!pr || Math.abs(g.y - y) < Math.abs(pr.y - y)) pr = g; });
        if (!pr || Math.abs(pr.y - y) > 0.7 * pr.h) groupes.push(pr = { y: y, h: haut(lg), l: [] });
        pr.l.push({ code: r.code, texte: texteLigne(lg), conf: conf(lg) });
      });
    });
    groupes.sort(function (a, b) { return a.y - b.y; });
    o.push('LIGNE PAR LIGNE (lettres = réglages donnant cette lecture ; confiance la plus haute)');
    groupes.forEach(function (g, i) {
      var v = [];
      g.l.forEach(function (x) {
        var e = v.filter(function (w) { return w.texte === x.texte; })[0];
        if (!e) v.push(e = { texte: x.texte, codes: '', conf: 0 });
        e.codes += x.code; e.conf = Math.max(e.conf, x.conf);
      });
      v.sort(function (a, b) { return b.codes.length - a.codes.length || b.conf - a.conf; });
      o.push('  ligne ' + (i + 1));
      v.forEach(function (e) { o.push('    ' + e.codes.padEnd(14) + ' ' + e.conf.toFixed(2) + '  ' + e.texte); });
    });
    o.push('', attendu ? 'PAR RÉGLAGE, du meilleur au moins bon (taux d\'erreur par caractère, sans tenir compte de la casse)' : 'PAR RÉGLAGE (la confiance ne prouve pas que le texte est juste ; --attendu "TEXTE" compte les erreurs)');
    res.map(function (r, i) {
      var c = aplatir(r.paras).map(conf);
      return { r: r, n: nbs[i], sures: c.filter(function (x) { return x >= SEUIL; }).length,
        moy: c.length ? c.reduce(function (a, b) { return a + b; }, 0) / c.length : 0, err: erreurs(textePage(r.paras), attendu) };
    }).sort(function (a, b) { return (attendu ? a.err.n - b.err.n : 0) || b.moy - a.moy; }).forEach(function (x) {
      o.push('  ' + x.r.code + '  ' + (attendu ? x.err.taux.toFixed(1).padStart(5) + ' % d\'erreur (' + x.err.n + ' sur ' + x.err.sur + '), ' : '') +
        'confiance moyenne ' + x.moy.toFixed(2) + ', ' + x.sures + ' ligne(s) sûre(s) sur ' + x.n + ' : ' + REGLAGES[x.r.code].nom);
    });
    return o.join('\n');
  }

  /* ---- ZIP sans compression (les images sont deja compressees) ---- */
  function zip(fichiers) {
    var corps = [], dir = [], pos = 0, td = 0;
    function le(v, n) { var o = []; while (n--) { o.push(v & 255); v >>>= 8; } return o; }
    fichiers.forEach(function (f) {
      var nom = utf8(f[0]), d = typeof f[1] === 'string' ? utf8(f[1]) : f[1], c = crc32(d);
      var com = [].concat(le(20, 2), le(0x800, 2), le(0, 2), le(0, 2), le(0x21, 2), le(c, 4), le(d.length, 4), le(d.length, 4), le(nom.length, 2), le(0, 2));
      corps.push(Uint8Array.from(le(0x04034b50, 4).concat(com)), nom, d);
      dir.push(Uint8Array.from(le(0x02014b50, 4).concat(le(20, 2), com, le(0, 2), le(0, 2), le(0, 2), le(0, 4), le(pos, 4))), nom);
      pos += 30 + nom.length + d.length; td += 46 + nom.length;
    });
    return joindre(corps.concat(dir, [Uint8Array.from([].concat(le(0x06054b50, 4), le(0, 4), le(fichiers.length, 2), le(fichiers.length, 2), le(td, 4), le(pos, 4), le(0, 2)))]));
  }

  /* ---- DOCX ---- pages : [{titre, paras, png (octets)}]
   * marquer : passages a relire surlignes, avec les variantes en commentaire */
  function xml(s) { return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'); }
  function docx(pages, marquer) {
    var T = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n', OX = 'http://schemas.openxmlformats.org/';
    var W = 'xmlns:w="' + OX + 'wordprocessingml/2006/main"', REL = OX + 'officeDocument/2006/relationships';
    var MIME = 'application/vnd.openxmlformats-officedocument.wordprocessingml.';
    var corps = '', rels = '', medias = [], coms = '', nc = 0;
    function t(s) { return '<w:t xml:space="preserve">' + xml(s) + '</w:t>'; }
    function fragment(f) {
      var d = doutes(f), id;
      if (!marquer || f.conf >= SEUIL) return '<w:r>' + t(d.texte) + '</w:r>';
      id = nc++;
      coms += '<w:comment w:id="' + id + '" w:author="Notes E60" w:initials="E60">' +
        ['À relire (confiance ' + f.conf.toFixed(2) + ')'].concat(d.alt.map(function (a) { return 'Variante : ' + a; }), d.sugg.map(function (s) { return 'Orthographe : ' + s; }))
          .map(function (s) { return '<w:p><w:r>' + t(s) + '</w:r></w:p>'; }).join('') + '</w:comment>';
      return '<w:commentRangeStart w:id="' + id + '"/><w:r><w:rPr><w:highlight w:val="yellow"/></w:rPr>' + t(d.texte) + '</w:r><w:commentRangeEnd w:id="' + id + '"/><w:r><w:commentReference w:id="' + id + '"/></w:r>';
    }
    pages.forEach(function (p, i) {
      var im = lirePng(p.png), n = i + 1, cx = 4320000, cy = Math.round(cx * im.H / im.L);   /* 12 cm */
      if (cy > 6120000) { cx = Math.round(cx * 6120000 / cy); cy = 6120000; }
      corps += '<w:p><w:pPr><w:pStyle w:val="Heading1"/>' + (i ? '<w:pageBreakBefore/>' : '') + '</w:pPr><w:r>' + t(p.titre) + '</w:r></w:p>';
      p.paras.forEach(function (pa) {
        corps += '<w:p>' + pa.map(function (lg) { return lg.map(fragment).join('<w:r>' + t(' ') + '</w:r>'); }).join('<w:r><w:br/></w:r>') + '</w:p>';
      });
      corps += '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="' + cx + '" cy="' + cy + '"/>' +
        '<wp:docPr id="' + n + '" name="Image ' + n + '" descr="' + xml('Image manuscrite : ' + p.titre) + '"/><wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>' +
        '<a:graphic><a:graphicData uri="' + OX + 'drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="' + n + '" name="page' + n + '.png"/><pic:cNvPicPr/></pic:nvPicPr>' +
        '<pic:blipFill><a:blip r:embed="rIdImg' + n + '"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>' +
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="' + cx + '" cy="' + cy + '"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom>' +
        '<a:ln w="6350"><a:solidFill><a:srgbClr val="BFBFBF"/></a:solidFill></a:ln></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
      rels += '<Relationship Id="rIdImg' + n + '" Type="' + REL + '/image" Target="media/page' + n + '.png"/>';
      medias.push(['word/media/page' + n + '.png', p.png]);
    });
    if (nc) {
      rels += '<Relationship Id="rIdCom" Type="' + REL + '/comments" Target="comments.xml"/>';
      medias.unshift(['word/comments.xml', T + '<w:comments ' + W + '>' + coms + '</w:comments>']);
    }
    return zip([
      ['[Content_Types].xml', T + '<Types xmlns="' + OX + 'package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>' +
        '<Override PartName="/word/document.xml" ContentType="' + MIME + 'document.main+xml"/><Override PartName="/word/styles.xml" ContentType="' + MIME + 'styles+xml"/>' +
        (nc ? '<Override PartName="/word/comments.xml" ContentType="' + MIME + 'comments+xml"/>' : '') + '</Types>'],
      ['_rels/.rels', T + '<Relationships xmlns="' + OX + 'package/2006/relationships"><Relationship Id="rId1" Type="' + REL + '/officeDocument" Target="word/document.xml"/></Relationships>'],
      ['word/document.xml', T + '<w:document ' + W + ' xmlns:r="' + REL + '" xmlns:wp="' + OX + 'drawingml/2006/wordprocessingDrawing" xmlns:a="' + OX + 'drawingml/2006/main" xmlns:pic="' + OX + 'drawingml/2006/picture"><w:body>' + corps +
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="709" w:footer="709" w:gutter="0"/></w:sectPr></w:body></w:document>'],
      ['word/_rels/document.xml.rels', T + '<Relationships xmlns="' + OX + 'package/2006/relationships"><Relationship Id="rId1" Type="' + REL + '/styles" Target="styles.xml"/>' + rels + '</Relationships>'],
      ['word/styles.xml', T + '<w:styles ' + W + '><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="24"/><w:szCs w:val="24"/><w:lang w:val="fr-FR"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>' +
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>' +
        '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr></w:style></w:styles>']
    ].concat(medias));
  }

  /* ---- PDF A4 : image de la page et texte invisible (mode 3) place dessous ---- */
  var LARG = ('278 278 355 556 556 889 667 191 333 333 389 584 278 333 278 278 556 556 556 556 556 556 556 556 556 556 278 278 584 584 584 556 1015 ' +
    '667 667 722 722 667 611 778 722 278 500 667 556 833 722 778 667 778 722 667 611 722 667 944 667 667 611 278 278 278 469 556 333 ' +
    '556 556 500 556 556 278 556 556 222 222 500 222 833 556 556 556 556 333 500 278 556 500 722 500 500 500 334 260 334 584').split(' ').map(Number);
  var CP1252 = { '€': 128, '‚': 130, 'ƒ': 131, '„': 132, '…': 133, '†': 134, '‡': 135, 'Š': 138, '‹': 139, 'Œ': 140, 'Ž': 142, '‘': 145, '’': 146, '“': 147, '”': 148, '•': 149, '–': 150, '—': 151, '™': 153, 'š': 154, '›': 155, 'œ': 156, 'ž': 158, 'Ÿ': 159 };
  function winAnsi(s) {   /* -> {hex, larg en milliemes} */
    var hex = '', w = 0;
    Array.from(s).forEach(function (c) {
      var v = c.charCodeAt(0), b = c.normalize('NFD').charCodeAt(0);
      if (c.length > 1 || !(v >= 32 && v < 127 || v >= 160 && v < 256)) v = CP1252[c] || (b >= 32 && b < 127 ? b : 63);
      hex += (v < 16 ? '0' : '') + v.toString(16);
      w += b >= 32 && b < 127 ? LARG[b - 32] : v === 156 || v === 140 ? 944 : 556;
    });
    return { hex: hex, larg: w };
  }
  function pdf(titre, pages) {   /* pages : [{paras, png}] */
    var m = [], pos = 0, offs = [], LP = 595.28, HP = 841.89, kids = [];
    function ajoute(x) { x = typeof x === 'string' ? deLatin1(x) : x; m.push(x); pos += x.length; }
    function objet(n, dico, flux) {
      offs[n] = pos;
      ajoute(n + ' 0 obj\n' + (flux ? '<<' + dico + '/Length ' + flux.length + '>>\nstream\n' : dico + '\n'));
      if (flux) { ajoute(flux); ajoute('\nendstream\n'); }
      ajoute('endobj\n');
    }
    function f(v) { return v.toFixed(3); }
    ajoute('%PDF-1.4\n%\xe2\xe3\xcf\xd3\n');
    objet(3, '<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>');
    objet(4, '<</Title<feff' + Array.from(titre).map(function (c) { return ('000' + c.charCodeAt(0).toString(16)).slice(-4); }).join('') + '>>>');
    pages.forEach(function (p, i) {
      var n = 5 + 3 * i, im = lirePng(p.png), coul, s, pal = '';
      if (im.entrelace || [0, 2, 3].indexOf(im.type) < 0) throw new Error('type de PNG non pris en charge pour le PDF');
      var e = Math.min((LP - 56) / im.L, (HP - 56) / im.H), l = im.L * e, h = im.H * e, x0 = (LP - l) / 2, y0 = (HP - h) / 2;
      if (im.type === 3) im.palette.forEach(function (v) { pal += ('0' + v.toString(16)).slice(-2); });
      coul = im.type === 0 ? '/DeviceGray' : im.type === 2 ? '/DeviceRGB' : '[/Indexed/DeviceRGB ' + (im.palette.length / 3 - 1) + '<' + pal + '>]';
      s = 'q BT 3 Tr\n';
      aplatir(p.paras).forEach(function (lg) {
        lg.forEach(function (fr) {
          var w = winAnsi(nettoyer(fr.texte)), t = Math.max(1, fr.h * h * 0.8);
          s += '/F1 ' + f(t) + ' Tf ' + f(fr.l * l / (w.larg / 1000 * t) * 100) + ' Tz 1 0 0 1 ' + f(x0 + fr.x * l) + ' ' + f(y0 + h - (fr.y + fr.h * 0.8) * h) + ' Tm <' + w.hex + '> Tj\n';
        });
      });
      s += 'ET Q\nq ' + f(l) + ' 0 0 ' + f(h) + ' ' + f(x0) + ' ' + f(y0) + ' cm /Im Do Q\nq 0.75 G 0.5 w ' + [x0, y0, l, h].map(f).join(' ') + ' re S Q\n';
      objet(n, '<</Type/Page/Parent 2 0 R/MediaBox[0 0 ' + LP + ' ' + HP + ']/Resources<</Font<</F1 3 0 R>>/XObject<</Im ' + (n + 1) + ' 0 R>>>>/Contents ' + (n + 2) + ' 0 R>>');
      objet(n + 1, '/Type/XObject/Subtype/Image/Width ' + im.L + '/Height ' + im.H + '/BitsPerComponent ' + im.bits + '/ColorSpace' + coul +
        '/Filter/FlateDecode/DecodeParms<</Predictor 15/Colors ' + (im.type === 2 ? 3 : 1) + '/BitsPerComponent ' + im.bits + '/Columns ' + im.L + '>>', im.idat);
      objet(n + 2, '', deLatin1(s));
      kids.push(n + ' 0 R');
    });
    objet(1, '<</Type/Catalog/Pages 2 0 R/Lang(fr-FR)>>');
    objet(2, '<</Type/Pages/Count ' + pages.length + '/Kids[' + kids.join(' ') + ']>>');
    var x = pos, i, nb = 5 + 3 * pages.length;
    ajoute('xref\n0 ' + nb + '\n0000000000 65535 f \n');
    for (i = 1; i < nb; i++) ajoute(('000000000' + offs[i]).slice(-10) + ' 00000 n \n');
    ajoute('trailer\n<</Size ' + nb + '/Root 1 0 R/Info 4 0 R>>\nstartxref\n' + x + '\n%%EOF\n');
    return joindre(m);
  }

  function titrePage(nom) { return 'Page ' + parseInt(nom.replace(/^\D+/, ''), 10); }
  function texteGroupe(pages) {
    return pages.map(function (p) { return '----- ' + titrePage(p.nom) + ' -----\n\n' + textePage(p.paras); }).join('\n');
  }

  /* page d'essai du diagnostic : SALUT en lettres baton */
  function traitsEssai() {
    var G = { S: [[1, .1, .5, 0, 0, .15, .1, .45, .9, .55, 1, .85, .5, 1, 0, .9]], A: [[0, 1, .5, 0, 1, 1], [.2, .65, .8, .65]], L: [[0, 0, 0, 1, .8, 1]], U: [[0, 0, 0, .8, .5, 1, 1, .8, 1, 0]], T: [[0, 0, 1, 0], [.5, 0, .5, 1]] };
    var o = '', nt = 0, t = 0;
    'SALUT'.split('').forEach(function (c, k) {
      G[c].forEach(function (g) {
        var p = [], i, j;
        for (i = 0; i + 3 < g.length; i += 2) for (j = 0; j < 8; j++) p.push([g[i] + (g[i + 2] - g[i]) * j / 7, g[i + 1] + (g[i + 3] - g[i + 1]) * j / 7]);
        o += 'T 0 5 ' + p.length + '\n'; nt++;
        p.forEach(function (q) { o += Math.round(100 + k * 80 + q[0] * 50) + ' ' + Math.round(200 + q[1] * 80) + ' 500 ' + (t += 7) + '\n'; });
      });
    });
    return 'E60-TRAITS 1\nPAGE 600 744 DPI 167 CREE 0 MODIFIE 0\n' + o + 'FIN ' + nt + '\n';
  }

  return { SEUIL: SEUIL, utf8: utf8, deUtf8: deUtf8, latin1: latin1, base64: base64, deBase64: deBase64, lireTraits: lireTraits, rendre: rendre, zlib: zlib, png: png, lirePng: lirePng,
    ordonner: ordonner, textePage: textePage, motsDifferents: motsDifferents, motsAVerifier: motsAVerifier, resume: resume, REGLAGES: REGLAGES, sansMarge: sansMarge, erreurs: erreurs,
    comparaison: comparaison, docx: docx, pdf: pdf, titrePage: titrePage, texteGroupe: texteGroupe, traitsEssai: traitsEssai };
})();
if (typeof module !== 'undefined') module.exports = Logique;
/* mac.js : appels macOS (JXA). Tout ce qui n'a pas besoin de macOS est dans logique.js. */
var L = Logique, ECHELLE = 4, LISSAGE = 2;

function lire(chemin) {
  var d = $.NSData.dataWithContentsOfFile(chemin);
  if (d.isNil()) throw new Error('lecture impossible : ' + chemin.replace(/.*\//, ''));
  return L.deBase64(ObjC.unwrap(d.base64EncodedStringWithOptions(0)));
}
function ecrire(chemin, octets) {
  if (typeof octets === 'string') octets = L.utf8(octets);
  var d = $.NSData.alloc.initWithBase64EncodedStringOptions($(L.base64(octets)), 0);
  if (d.isNil() || Number(d.length) !== octets.length) throw new Error('conversion en NSData impossible');
  if (!d.writeToFileAtomically(chemin, true)) throw new Error('écriture impossible : ' + chemin.replace(/.*\//, ''));
}

/* boundingBox : fractions de l'image, origine en bas a gauche. Trois acces possibles. */
function verifier(v) {
  if (v.length !== 4 || v.some(function (n) { return !isFinite(n); }) || !(v[2] > 0 && v[3] > 0)) throw new Error('boundingBox illisible (' + v.join(' ') + ')');
  return { x: v[0], y: 1 - v[1] - v[3], l: v[2], h: v[3] };
}
function boiteStruct(o) {
  var b = o.boundingBox;
  return verifier([b.origin.x, b.origin.y, b.size.width, b.size.height].map(Number));
}
function boiteTexte(o) {
  var s = String(ObjC.unwrap(o.valueForKey('boundingBox').description));
  return verifier((s.replace(/^[^{]*/, '').match(/-?\d+(\.\d+)?(e-?\d+)?/g) || []).map(Number));
}
function boiteCoins(o) {
  var a = o.topLeft, b = o.topRight, c = o.bottomLeft, d = o.bottomRight;
  var x = [a.x, b.x, c.x, d.x].map(Number), y = [a.y, b.y, c.y, d.y].map(Number);
  var x0 = Math.min.apply(null, x), y0 = Math.min.apply(null, y);
  return verifier([x0, y0, Math.max.apply(null, x) - x0, Math.max.apply(null, y) - y0]);
}
function boite(o) {
  var a = [boiteStruct, boiteTexte, boiteCoins], i;
  for (i = 0; i < a.length; i++) try { return a[i](o); } catch (e) { /* acces suivant */ }
  return null;
}

function requete(chemin, langues, corr) {
  ObjC.import('Vision');
  var r = $.VNRecognizeTextRequest.alloc.init;
  r.recognitionLevel = 0;
  r.recognitionLanguages = $(langues);
  r.usesLanguageCorrection = corr;
  var h = $.VNImageRequestHandler.alloc.initWithURLOptions($.NSURL.fileURLWithPath(chemin), $.NSDictionary.dictionary);
  if (!h.performRequestsError($([r]), null)) throw new Error("Vision a refusé l'image");
  return r;
}
function reconnaitre(chemin, reg, marge) {
  var r = requete(chemin, reg.langues, reg.corr), n = Number(r.results.count), i, j, o, cs, c, b, frs = [], sans = false;
  for (i = 0; i < n; i++) {
    o = r.results.objectAtIndex(i);
    cs = o.topCandidates(5);
    if (!Number(cs.count)) continue;
    c = cs.objectAtIndex(0);
    b = boite(o);
    if (b) L.sansMarge(b, marge);
    else { sans = true; b = { x: 0, y: i / n, l: 1, h: 1 / n }; }   /* repli : ordre donne par Vision */
    b.texte = String(ObjC.unwrap(c.string)); b.conf = Number(c.confidence); b.alt = [];
    for (j = 1; j < Number(cs.count); j++) b.alt.push(String(ObjC.unwrap(cs.objectAtIndex(j).string)));
    frs.push(b);
  }
  return { frs: frs, sansPosition: sans };
}

/* correcteur de macOS, sur l'ordinateur : ne rend que des suggestions, le texte n'est jamais change */
function suggestions(mot) {
  ObjC.import('AppKit');
  var c = $.NSSpellChecker.sharedSpellChecker, g, i, o = [];
  var r = c.checkSpellingOfStringStartingAtLanguageWrapInSpellDocumentWithTagWordCount($(mot), 0, $('fr'), false, 0, null);
  if (!(Number(r.length) > 0)) return null;
  g = c.guessesForWordRangeInStringLanguageInSpellDocumentWithTag($.NSMakeRange(0, mot.length), $(mot), $('fr'), 0);
  if (!g.isNil()) for (i = 0; i < Math.min(3, Number(g.count)); i++) o.push(String(ObjC.unwrap(g.objectAtIndex(i))));
  return { mot: mot, prop: o };
}

function rendu(p, reg) { return L.png(L.rendre(p, reg.ech, LISSAGE, reg.ep, reg.marge)); }

/* page NOM TRAITS|- ORIGINAL|- AGRANDIE|- ETAT SORTIE REGLAGE MARQUER(0/1)
 * Sans TRAITS, les documents recoivent l'image d'origine et la lecture se fait sur l'image agrandie. */
function cmdPage(a) {
  var nom = a[0], etat = a[4] + '/' + nom, sortie = a[5] + '/' + nom, reg = L.REGLAGES[a[6]], marquer = a[7] === '1';
  var note = '', image, p, r, paras, marge = 0, lue = a[3];
  if (a[1] !== '-') {
    p = L.lireTraits(L.latin1(lire(a[1])));
    if (!p.complet) note = '    fichier de traits incomplet : ' + p.traits.length + ' traits récupérés\n';
    image = L.png(L.rendre(p, ECHELLE, LISSAGE));
  } else {
    image = lire(a[2]);
    note = "    image d'origine de la liseuse utilisée (pas de rendu haute définition)\n";
  }
  ecrire(etat + '.img.png', image);
  if (!reg.png && p) {
    lue = etat + '.img.png'; marge = reg.marge;
    if (reg.ep || marge || reg.ech !== ECHELLE) { lue = sortie + '.lue.png'; ecrire(lue, rendu(p, reg)); }
  }
  r = reconnaitre(lue, reg, marge);
  if (r.sansPosition) note += '    positions des lignes indisponibles : ordre et paragraphes à vérifier\n';
  try {
    r.frs.forEach(function (f) { f.sugg = L.motsAVerifier(f).map(suggestions).filter(Boolean); });
  } catch (e) { note += '    correcteur orthographique indisponible (' + e.message + ')\n'; }
  paras = L.ordonner(r.frs);
  ecrire(sortie + '.txt', L.textePage(paras));
  ecrire(sortie + '.docx', L.docx([{ titre: L.titrePage(nom), paras: paras, png: image }], marquer));
  ecrire(sortie + '.pdf', L.pdf(L.titrePage(nom), [{ paras: paras, png: image }]));
  ecrire(etat + '.resume', L.resume(nom, paras) + note);
  ecrire(etat + '.json', JSON.stringify({ nom: nom, paras: paras }));
  return nom + ' : convertie';
}
/* groupe ETAT SORTIE NOM_SORTIE MARQUER noms... */
function cmdGroupe(a) {
  var pages = a.slice(4).map(function (n) {
    var j = JSON.parse(L.deUtf8(lire(a[0] + '/' + n + '.json')));
    return { nom: n, titre: L.titrePage(n), paras: j.paras, png: lire(a[0] + '/' + n + '.img.png') };
  }), s = a[1] + '/' + a[2];
  ecrire(s + '.txt', L.texteGroupe(pages));
  ecrire(s + '.docx', L.docx(pages, a[3] === '1'));
  ecrire(s + '.pdf', L.pdf('Notes E60', pages));
  return 'document regroupé : ' + pages.length + ' page(s)';
}
/* comparer LETTRE TRAITS AGRANDIE DOSSIER */
function cmdComparer(a) {
  var reg = L.REGLAGES[a[0]], lue = a[2], r;
  if (!reg.png) { lue = a[3] + '/' + a[0] + '.png'; ecrire(lue, rendu(L.lireTraits(L.latin1(lire(a[1]))), reg)); }
  r = reconnaitre(lue, reg, reg.marge);
  ecrire(a[3] + '/' + a[0] + '.json', JSON.stringify({ code: a[0], paras: L.ordonner(r.frs) }));
  return reg.nom + ' : ' + r.frs.length + ' passage(s)';
}
/* bilan DOSSIER ATTENDU lettres... */
function cmdBilan(a) {
  return L.comparaison(a.slice(2).map(function (c) { return JSON.parse(L.deUtf8(lire(a[0] + '/' + c + '.json'))); }), a[1]);
}

/* diagnostic : un essai par processus, pour savoir exactement lequel echoue */
function premier(d) {
  var r = requete(d + '/essai.png', ['fr-FR'], true);
  if (!Number(r.results.count)) throw new Error("aucun texte reconnu dans la page d'essai");
  return r.results.objectAtIndex(0);
}
function dire(b) { return 'x=' + b.x.toFixed(2) + ' y=' + b.y.toFixed(2) + ' l=' + b.l.toFixed(2) + ' h=' + b.h.toFixed(2) + ' (attendu environ 0.16 0.26 0.62 0.12)'; }
var ESSAIS = {
  js: function () {
    if ('é'.normalize('NFD').length !== 2 || new Uint8Array(3).fill(7)[2] !== 7 || 'a€'.codePointAt(1) !== 0x20ac || 'a'.padEnd(2) !== 'a ') throw new Error('moteur JavaScript incomplet');
    return 'moteur JavaScript complet';
  },
  fichiers: function (d) {
    var s = 'é € œ ' + '0123456789'.repeat(1000);
    ecrire(d + '/essai.txt', s);
    if (L.deUtf8(lire(d + '/essai.txt')) !== s) throw new Error('relecture différente');
    return 'écriture et relecture identiques (NSData)';
  },
  rendu: function (d) {
    var t = Date.now(), b = L.png(L.rendre(L.lireTraits(L.traitsEssai()), ECHELLE, LISSAGE));
    ecrire(d + '/essai.png', b);
    return 'page 2400x2976 en ' + ((Date.now() - t) / 1000).toFixed(1) + ' s, ' + b.length + ' octets';
  },
  vision: function () { ObjC.import('Vision'); if ($.VNRecognizeTextRequest.alloc.init.isNil()) throw new Error('requête nulle'); return 'framework chargé'; },
  lecture: function (d) {
    var c = premier(d).topCandidates(5).objectAtIndex(0);
    return 'lu « ' + ObjC.unwrap(c.string) + ' », confiance ' + Number(c.confidence).toFixed(2) + ' (attendu : SALUT)';
  },
  options: function (d) { requete(d + '/essai.png', ['fr-FR', 'en-US'], false); return 'français + anglais et arrêt de la correction acceptés'; },
  boite1: function (d) { return dire(boiteStruct(premier(d))); },
  boite2: function (d) { return dire(boiteTexte(premier(d))); },
  boite3: function (d) { return dire(boiteCoins(premier(d))); },
  orthographe: function () {
    var a = suggestions('stylett'), b = suggestions('stylet');
    if (!a || b) throw new Error('réponse inattendue du correcteur français');
    return 'stylett -> ' + a.prop.join(' / ');
  },
  documents: function (d) {
    var p = [{ titre: 'Page 1', paras: L.ordonner(reconnaitre(d + '/essai.png', L.REGLAGES.D, 0).frs), png: lire(d + '/essai.png') }];
    ecrire(d + '/essai.docx', L.docx(p, true)); ecrire(d + '/essai.pdf', L.pdf('Essai', p));
    return 'docx et pdf écrits';
  },
  pdf: function (d) {
    ObjC.import('Quartz');
    var p = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(d + '/essai.pdf'));
    if (p.isNil() || Number(p.pageCount) !== 1) throw new Error('PDF refusé par macOS');
    return '1 page, texte cherchable : « ' + String(ObjC.unwrap(p.string)).trim() + ' »';
  }
};

function run(argv) {
  ObjC.import('Foundation');
  var c = argv[0], a = argv.slice(1);
  if (c === 'page') return cmdPage(a);
  if (c === 'groupe') return cmdGroupe(a);
  if (c === 'comparer') return cmdComparer(a);
  if (c === 'bilan') return cmdBilan(a);
  if (c === 'essai' && ESSAIS[a[0]]) return ESSAIS[a[0]](a[1]);
  throw new Error('commande interne inconnue');
}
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
