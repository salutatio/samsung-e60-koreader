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
/* logique.js : calcul pur (aucun appel macOS ; éprouvé avec node contre Python). */
var Logique = (function () {
  'use strict';
  var LARG = 600, HAUT = 800, OCTETS = 240000, MAX_PAGES = 60;

  /* refus : erreur due au fichier ou à la demande, pas au programme */
  function refus(m) { return new Error('REFUS ' + m); }

  /* ---- octets ---- */
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  var CODES = new Uint8Array(64), INV = new Uint8Array(256);
  (function () { for (var i = 0; i < 64; i++) { CODES[i] = B64.charCodeAt(i); INV[CODES[i]] = i; } })();
  function base64(b) {
    var o = [], t = new Uint8Array(8192), k = 0, i, v, n = b.length, r = n % 3, m = n - r;
    for (i = 0; i < m; i += 3) {
      v = b[i] << 16 | b[i + 1] << 8 | b[i + 2];
      t[k] = CODES[v >> 18]; t[k + 1] = CODES[v >> 12 & 63]; t[k + 2] = CODES[v >> 6 & 63]; t[k + 3] = CODES[v & 63];
      k += 4;
      if (k === 8192) { o.push(String.fromCharCode.apply(null, t)); k = 0; }
    }
    o.push(String.fromCharCode.apply(null, t.subarray(0, k)));
    if (r === 1) o.push(B64[b[m] >> 2] + B64[(b[m] & 3) << 4] + '==');
    if (r === 2) o.push(B64[b[m] >> 2] + B64[(b[m] & 3) << 4 | b[m + 1] >> 4] + B64[(b[m + 1] & 15) << 2] + '=');
    return o.join('');
  }
  function deBase64(s) {   /* base64 d'un seul tenant, comme le produit NSData sans option */
    var n = s.length, f = 0, i, k = 0, v, b;
    while (n && s.charCodeAt(n - 1) === 61) { n--; f++; }
    if ((n + f) % 4 || f > 2) throw new Error('base64 inattendu');
    b = new Uint8Array((n + f) / 4 * 3);
    for (i = 0; i < n; i += 4) {   /* au-delà de la fin, charCodeAt donne NaN, donc INV[NaN] | 0 = 0 */
      v = INV[s.charCodeAt(i)] << 18 | INV[s.charCodeAt(i + 1)] << 12 | INV[s.charCodeAt(i + 2)] << 6 | INV[s.charCodeAt(i + 3)];
      b[k] = v >> 16; b[k + 1] = v >> 8; b[k + 2] = v; k += 3;
    }
    return f ? b.subarray(0, b.length - f) : b;
  }
  function utf8(s) {
    var e = unescape(encodeURIComponent(s)), b = new Uint8Array(e.length), i;
    for (i = 0; i < e.length; i++) b[i] = e.charCodeAt(i);
    return b;
  }
  function chaine(codes, n) {
    var o = [], i;
    for (i = 0; i < n; i += 8192) o.push(String.fromCharCode.apply(null, codes.subarray(i, Math.min(n, i + 8192))));
    return o.join('');
  }
  function joindre(l) {
    var n = 0, k = 0, r;
    l.forEach(function (x) { n += x.length; });
    r = new Uint8Array(n);
    l.forEach(function (x) { r.set(x, k); k += x.length; });
    return r;
  }
  function be32(v) { return [v >>> 24, v >>> 16 & 255, v >>> 8 & 255, v & 255]; }

  /* ---- texte : UTF-8 strict, UTF-16 avec marque, sinon Windows-1252 ---- */
  var CP1252 = [0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021, 0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f,
    0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, 0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178];
  function deUtf8(b, i) {   /* null si ce n'est pas de l'UTF-8 valide */
    var o = new Uint16Array(b.length), k = 0, c, n, min, x;
    while (i < b.length) {
      c = b[i++];
      if (c < 0x80) { o[k++] = c; continue; }
      if (c >= 0xc2 && c < 0xe0) { n = 1; c &= 31; min = 0x80; }
      else if (c >= 0xe0 && c < 0xf0) { n = 2; c &= 15; min = 0x800; }
      else if (c >= 0xf0 && c < 0xf5) { n = 3; c &= 7; min = 0x10000; }
      else return null;
      while (n--) { x = b[i++]; if (x === undefined || (x & 0xc0) !== 0x80) return null; c = c << 6 | x & 63; }
      if (c < min || c > 0x10ffff || c >= 0xd800 && c < 0xe000) return null;
      if (c > 0xffff) { c -= 0x10000; o[k++] = 0xd800 | c >> 10; o[k++] = 0xdc00 | c & 1023; } else o[k++] = c;
    }
    return chaine(o, k);
  }
  function decoderTexte(b) {
    var i, o, s, be;
    if (b[0] === 0xff && b[1] === 0xfe || b[0] === 0xfe && b[1] === 0xff) {
      be = b[0] === 0xfe; o = new Uint16Array((b.length >> 1) - 1);
      for (i = 0; i < o.length; i++) o[i] = be ? b[2 * i + 2] << 8 | b[2 * i + 3] : b[2 * i + 3] << 8 | b[2 * i + 2];
      return chaine(o, o.length);
    }
    if (b.indexOf(0) >= 0) throw refus("ce fichier n'est pas du texte (il contient des octets nuls)");
    s = deUtf8(b, b[0] === 0xef && b[1] === 0xbb && b[2] === 0xbf ? 3 : 0);
    if (s !== null) return s;
    o = new Uint16Array(b.length);
    for (i = 0; i < o.length; i++) o[i] = b[i] >= 0x80 && b[i] < 0xa0 ? CP1252[b[i] - 0x80] : b[i];
    return chaine(o, o.length);
  }
  /* coupe en lignes de largeur maximale ; mesurer(mot) rend une largeur en pixels */
  function mettreEnLignes(texte, largeur, mesurer) {
    var cache = new Map(), lignes = [];
    function mes(m) { var v = cache.get(m); if (v === undefined) { v = mesurer(m); cache.set(m, v); } return v; }
    texte.replace(/\r\n?|[\u2028\u2029\f]/g, '\n').replace(/\t/g, '    ').replace(/[\u0000-\u0009\u000b-\u001f\u007f\ufeff]/g, '')
      .replace(/\n+$/, '').split('\n').forEach(function (para) {
        var l = '', x = 0;
        (para.match(/ +|[^ ]+/g) || []).forEach(function (m) {
          var w = m[0] === ' ' ? m.length * mes(' ') : mes(m);
          if (x + w <= largeur) { l += m; x += w; return; }
          if (m[0] === ' ') { lignes.push(l); l = ''; x = 0; return; }   /* espaces avalées par le retour */
          if (l.trim()) { lignes.push(l.replace(/ +$/, '')); l = ''; x = 0; }
          if (x + w <= largeur) { l += m; x += w; return; }
          Array.from(m).forEach(function (c) {   /* mot plus long que la ligne */
            var wc = mes(c);
            if (x + wc > largeur && l) { lignes.push(l); l = ''; x = 0; }
            l += c; x += wc;
          });
        });
        lignes.push(l.replace(/ +$/, ''));
      });
    return lignes;
  }

  /* ---- images rendues par macOS : TIFF ou BMP non compressés -> gris 8 bits ---- */
  function luma(r, v, b) { return (r * 19595 + v * 38470 + b * 7471 + 0x8000) >> 16; }   /* Rec. 601 */
  function lireTiff(b) {
    var pe = b[0] === 0x49, t = {}, i, k, n, W, H, spp, bandes, rps, g, y, x, p, ph, o, taille = { 1: 1, 3: 2, 4: 4 };
    function u16(p) { return pe ? b[p] | b[p + 1] << 8 : b[p] << 8 | b[p + 1]; }
    function u32(p) { return (pe ? b[p] | b[p + 1] << 8 | b[p + 2] << 16 | b[p + 3] << 24 : b[p] << 24 | b[p + 1] << 16 | b[p + 2] << 8 | b[p + 3]) >>> 0; }
    if (!(pe && b[1] === 0x49 || b[0] === 0x4d && b[1] === 0x4d) || u16(2) !== 42) throw new Error("TIFF attendu");
    k = u32(4); n = u16(k); k += 2;
    for (i = 0; i < n; i++, k += 12) {
      var tag = u16(k), type = u16(k + 2), nb = u32(k + 4), s = taille[type], l = [], q;
      if (!s || nb > 1e6) continue;
      q = nb * s <= 4 ? k + 8 : u32(k + 8);
      if ([256, 257, 258, 259, 262, 273, 277, 278, 284].indexOf(tag) < 0) continue;
      while (nb--) { l.push(s === 1 ? b[q] : s === 2 ? u16(q) : u32(q)); q += s; }
      t[tag] = l;
    }
    function v(tag, d) { return t[tag] ? t[tag][0] : d; }
    W = v(256); H = v(257); spp = v(277, 1); ph = v(262); rps = Math.min(v(278, H), H); bandes = t[273];
    if (!(W > 0 && H > 0) || !bandes || t[258].some(function (x) { return x !== 8; }) || v(259, 1) !== 1 || spp > 1 && v(284, 1) !== 1 ||
      !(ph === 1 && spp <= 2 || ph === 2 && (spp === 3 || spp === 4))) throw new Error('TIFF : variante non prévue (' + [W, H, t[258], v(259), ph, spp].join(' ') + ')');
    g = new Uint8Array(W * H); o = 0;
    for (y = 0; y < H; y++) {
      p = bandes[Math.floor(y / rps)] + y % rps * W * spp;
      if (!(p + W * spp <= b.length)) throw new Error('TIFF tronqué');
      if (spp === 1) { g.set(b.subarray(p, p + W), o); o += W; }
      else if (spp === 2) for (x = 0; x < W; x++, p += 2) g[o++] = b[p];
      else for (x = 0; x < W; x++, p += spp) g[o++] = luma(b[p], b[p + 1], b[p + 2]);
    }
    return { L: W, H: H, g: g };
  }
  function lireBmp(b) {
    function u32(p) { return b[p] | b[p + 1] << 8 | b[p + 2] << 16 | b[p + 3] << 24; }
    var d = u32(10), e = u32(14), W = u32(18), h = u32(22), H = Math.abs(h), bpp = b[28] | b[29] << 8, c = u32(30), pas = (W * bpp + 31 >> 5) * 4, g, x, y, p, o, q;
    if (b[0] !== 0x42 || b[1] !== 0x4d) throw new Error('BMP attendu');
    if (!(W > 0 && H > 0) || [8, 24, 32].indexOf(bpp) < 0 || c !== 0 && !(c === 3 && bpp === 32)) throw new Error('BMP : variante non prévue (' + bpp + ' ' + c + ')');
    if (d + pas * H > b.length) throw new Error('BMP tronqué');
    g = new Uint8Array(W * H);
    for (y = 0, o = 0; y < H; y++) for (x = 0, p = d + pas * (h > 0 ? H - 1 - y : y); x < W; x++, p += bpp >> 3) {
      q = bpp === 8 ? 14 + e + 4 * b[p] : p;
      g[o++] = luma(b[q + 2], b[q + 1], b[q]);
    }
    return { L: W, H: H, g: g };
  }

  /* ---- mise à l'échelle ----
   * place une source sl x sh dans W x H : rect = où l'écrire ; boite = partie de la source utilisée */
  function ajuster(sl, sh, W, H, remplir) {
    var e = remplir ? Math.max(W / sl, H / sh) : Math.min(W / sl, H / sh), l, h, bl, bh;
    if (remplir) {
      bl = Math.min(sl, W / e); bh = Math.min(sh, H / e);
      return { e: e, rect: { x: 0, y: 0, l: W, h: H }, boite: [(sl - bl) / 2, (sh - bh) / 2, (sl + bl) / 2, (sh + bh) / 2] };
    }
    l = Math.min(W, Math.max(1, Math.round(sl * e))); h = Math.min(H, Math.max(1, Math.round(sh * e)));
    return { e: e, rect: { x: W - l >> 1, y: H - h >> 1, l: l, h: h }, boite: [0, 0, sl, sh] };
  }
  /* bicubique (a = -0,5) dont le noyau s'élargit à la réduction : aucune ligne fine perdue, pas de moiré */
  function poids(n, a, z, out) {
    var ech = (z - a) / out, f = Math.max(1, ech), r = 2 * f, l = [], i, j, c, d, w, s, m, p;
    for (i = 0; i < out; i++) {
      c = a + (i + 0.5) * ech; d = Math.max(0, Math.floor(c - r + 0.5)); m = Math.min(n, Math.floor(c + r + 0.5)) - d;
      p = new Float64Array(m); s = 0;
      for (j = 0; j < m; j++) {
        w = Math.abs((d + j + 0.5 - c) / f);
        w = w < 1 ? (1.5 * w - 2.5) * w * w + 1 : w < 2 ? ((-0.5 * w + 2.5) * w - 4) * w + 2 : 0;
        p[j] = w; s += w;
      }
      for (j = 0; j < m; j++) p[j] /= s;
      l.push([d, p]);
    }
    return l;
  }
  function octet(v) { return v <= 0 ? 0 : v >= 255 ? 255 : v + 0.5 | 0; }
  function echelle(im, boite, l, h) {
    var px = poids(im.L, boite[0], boite[2], l), py = poids(im.H, boite[1], boite[3], h);
    var y0 = py[0][0], y1 = py[h - 1][0] + py[h - 1][1].length, t = new Uint8Array(l * (y1 - y0)), g = new Uint8Array(l * h), S = im.g, x, y, j, d, p, n, v, o, li, acc;
    for (x = 0; x < l; x++) {
      d = px[x][0]; p = px[x][1]; n = p.length;
      for (y = y0, o = x; y < y1; y++, o += l) {
        li = y * im.L + d; v = 0;
        for (j = 0; j < n; j++) v += S[li + j] * p[j];
        t[o] = octet(v);
      }
    }
    acc = new Float64Array(l);
    for (y = 0; y < h; y++) {
      p = py[y][1]; acc.fill(0);
      for (j = 0; j < p.length; j++) { v = p[j]; o = (py[y][0] - y0 + j) * l; for (x = 0; x < l; x++) acc[x] += t[o + x] * v; }
      o = y * l;
      for (x = 0; x < l; x++) g[o + x] = octet(acc[x]);
    }
    return { L: l, H: h, g: g };
  }

  /* ---- composition finale ---- */
  function poser(im, W, H, r) {   /* pose im (r.l x r.h) sur une feuille blanche */
    var g = new Uint8Array(W * H).fill(255), y;
    for (y = 0; y < r.h; y++) g.set(im.g.subarray(y * r.l, (y + 1) * r.l), (r.y + y) * W + r.x);
    return { L: W, H: H, g: g };
  }
  function masquer(im, r) {   /* remet en blanc tout ce qui déborde de r */
    var y, o;
    for (y = 0; y < im.H; y++) {
      o = y * im.L;
      if (y < r.y || y >= r.y + r.h) im.g.fill(255, o, o + im.L);
      else { im.g.fill(255, o, o + r.x); im.g.fill(255, o + r.x + r.l, o + im.L); }
    }
    return im;
  }
  /* rotation dans le sens des aiguilles d'une montre, image et rectangle utile */
  function tourner(im, r, a) {
    var L = im.L, H = im.H, S = im.g, g, x, y, o = 0;
    if (!a) return { im: im, rect: r };
    g = new Uint8Array(L * H);
    if (a === 180) {
      for (x = 0, y = L * H - 1; y >= 0; x++, y--) g[x] = S[y];
      return { im: { L: L, H: H, g: g }, rect: { x: L - r.x - r.l, y: H - r.y - r.h, l: r.l, h: r.h } };
    }
    for (y = 0; y < L; y++) for (x = 0; x < H; x++) g[o++] = a === 90 ? S[(H - 1 - x) * L + y] : S[x * L + L - 1 - y];
    return { im: { L: H, H: L, g: g }, rect: a === 90 ? { x: H - r.y - r.h, y: r.x, l: r.h, h: r.l } : { x: r.y, y: L - r.x - r.l, l: r.h, h: r.l } };
  }
  /* 16 niveaux (0 noir, 15 blanc). Tramage : Floyd-Steinberg, de gauche à droite, dans rect seulement
   * pour que l'erreur ne salisse pas les bandes blanches. trame : false, true, ou masque (1 = pixel à tramer) :
   * hors du masque, un pixel est arrondi au niveau le plus proche et ne reçoit ni ne donne d'erreur. */
  /* ---- gris réels de l'écran ----
   * L'écran ne rend que 8 gris : les 16 niveaux du protocole vont par paires (0-1, 2-3 ... 14-15). Mesure approximative, sur une
   * seule photo de la mire : clarté de chaque paire, en % du blanc du fond, en valeur codée sRGB. SEUL endroit à changer. */
  var ECRAN = [35, 44, 55, 71.5, 73, 87, 89.5, 101];
  var DOUBLON = 3;   /* deux gris à moins de 3 points l'un de l'autre se confondent à l'œil : seul le plus sombre sert */
  var TON = ECRAN.map(function (e) { return 255 * (e - ECRAN[0]) / (ECRAN[7] - ECRAN[0]); });   /* noir de l'écran = 0, blanc = 255 */
  var PALETTE = [0, 1, 2, 3, 4, 5, 6, 7].filter(function (k, i) { var j; for (j = 0; j < k; j++) if (ECRAN[k] - ECRAN[j] < DOUBLON) return false; return k === 0 || k === 7 || ECRAN[7] - ECRAN[k] >= DOUBLON; });
  function codeNiveau(k) { return k === 0 ? 0 : k === 7 ? 15 : Math.max(2 * k, Math.min(2 * k + 1, Math.round(TON[k] / 17))); }
  function reflet(ton) {   /* gris 0..255 du document -> lumière à renvoyer, part de celle du blanc de l'écran */
    var c = (ECRAN[0] + ton / 255 * (ECRAN[7] - ECRAN[0])) / ECRAN[7]; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  }
  function tonDe(l) { var c = l <= 0.0031308 ? 12.92 * l : 1.055 * Math.pow(l, 1 / 2.4) - 0.055; return 255 * (c * ECRAN[7] - ECRAN[0]) / (ECRAN[7] - ECRAN[0]); }   /* l'inverse */
  var REFLET = new Float64Array(256), PROCHE = new Uint8Array(256), MELANGE = new Uint8Array(256), FONCE = new Uint8Array(256), NIV = PALETTE.map(codeNiveau), LUM = PALETTE.map(function (k) { return reflet(TON[k]); });
  (function () {
    var v, k, j, d;
    for (v = 0; v < 256; v++) {
      REFLET[v] = reflet(v);
      /* texte et traits : gris réel le plus proche, mais jamais plus clair que l'arrondi simple à 16 niveaux */
      for (k = 0, j = 1; j < PALETTE.length; j++) if (Math.abs(TON[PALETTE[j]] - v) < Math.abs(TON[PALETTE[k]] - v)) k = j;
      while (k && TON[PALETTE[k]] > TON[((v + 8) / 17 | 0) >> 1]) k--;
      PROCHE[v] = v > 249 ? 15 : NIV[k];
      /* aplats : quart le plus proche entre deux gris réels ; 4 k + nombre de points clairs par carré de 2 x 2 */
      for (k = 0; k < PALETTE.length - 2 && REFLET[v] >= LUM[k + 1]; k++);
      d = Math.max(0, Math.min(4, Math.round(4 * (REFLET[v] - LUM[k]) / (LUM[k + 1] - LUM[k]))));
      MELANGE[v] = 4 * k + d;
      /* de combien ce quadrillage est plus sombre que l'arrondi simple : le texte posé dessus est foncé d'autant */
      FONCE[v] = Math.max(0, Math.round(TON[((v + 8) / 17 | 0) >> 1] - tonDe(LUM[k] + d / 4 * (LUM[k + 1] - LUM[k]))));
    }
  })();
  var MAILLE = [0, 2, 3, 1];
  /* trame : false, true (tout) ou masque des photos ; aplats : null ou masque des teintes à mélanger */
  function niveaux(im, r, trame, aplats) {
    var g = im.g, W = im.L, n = new Uint8Array(g.length), i, j, x, y, v, q, e, a, b, t, m = trame === true ? null : trame, K = LUM.length, seuils = new Float64Array(K);
    if (!trame || m) for (i = 0; i < n.length; i++) n[i] = PROCHE[g[i]];
    else n.fill(15);
    if (aplats) for (y = r.y; y < r.y + r.h; y++) for (x = r.x, i = y * W + x; x < r.x + r.l; x++, i++) if (aplats[i] && !(m && m[i])) {
      if (aplats[i] > 1) { n[i] = aplats[i] - 2; continue; }
      v = MELANGE[g[i]]; q = v >> 2; n[i] = NIV[(v & 3) > MAILLE[(y & 1) * 2 + (x & 1)] ? q + 1 : q];
    }
    if (!trame) return n;
    for (j = 0; j < K - 1; j++) seuils[j] = (LUM[j] + LUM[j + 1]) / 2;
    a = new Float64Array(r.l + 2); b = new Float64Array(r.l + 2);   /* erreurs de lumière : ligne courante, suivante */
    for (y = r.y; y < r.y + r.h; y++) {
      i = y * W + r.x;
      for (x = 1; x <= r.l; x++, i++) {
        if (m && !m[i]) continue;
        t = g[i]; if (t === 0 || t === 255) { n[i] = t ? 15 : 0; continue; }   /* blanc et noir purs : aucun point */
        v = REFLET[t] + a[x] / 16;
        for (q = 0; q < K - 1 && v >= seuils[q]; q++);
        n[i] = NIV[q]; e = v - LUM[q];
        a[x + 1] += 7 * e; b[x - 1] += 3 * e; b[x] += 5 * e; b[x + 1] += e;
      }
      t = a; a = b; b = t; b.fill(0);
    }
    return n;
  }
  function quartets(n) {
    var b = new Uint8Array(n.length >> 1), i, j = 0;
    for (i = 0; i < b.length; i++, j += 2) b[i] = n[j] << 4 | n[j + 1];
    return b;
  }
  /* gris 600x800 (ou 800x600 si tourné d'un quart) -> page brute du protocole.
   * trame : false, true, 'auto' (photos seulement) ou 'image' (tout si l'image est surtout une photo, sinon rien ou les seules photos)
   * contraste : 0, 1 (simple) ou 2 (fort). choix, facultatif, reçoit la part de photo trouvée. */
  function finaliser(im, rect, angle, trame, contraste, choix) {
    var t = tourner(im, rect, angle), b, m = null, an = null, k, auto = typeof trame === 'string';
    if (t.im.L !== LARG || t.im.H !== HAUT) throw new Error('dimensions internes fausses');
    if (contraste) an = analyser(t.im, t.rect);
    if (contraste || typeof trame === 'string') {
      m = photos(t.im, t.rect, an);
      if (typeof trame === 'string') {
        k = m ? part(m, t.im.g) : 0; if (choix) choix.photo = k;
        trame = trame === 'image' && k >= 0.5 ? true : m || false;
      }
    }
    if (contraste) t.im = contraster(t.im, t.rect, contraste, m, an);
    if (auto && trame !== true) { t.im = { L: LARG, H: HAUT, g: new Uint8Array(t.im.g) }; k = aplats(t.im, t.rect, trame || null); } else k = null;
    b = quartets(niveaux(t.im, t.rect, trame, k));
    if (b.length !== OCTETS) throw new Error('taille interne fausse');
    return b;
  }
  function part(m, g) {   /* part de la photo dans ce qui n'est ni blanc ni noir */
    var i, k = 0, n = 0;
    for (i = 0; i < g.length; i++) { if (g[i] > 2 && g[i] < 250) n++; if (m[i]) k++; }
    return k / n;
  }
  function pageImage(im, W, H, o) {
    var a = ajuster(im.L, im.H, W, H, o.remplir), r = a.rect;
    return finaliser(poser(echelle(im, a.boite, r.l, r.h), W, H, r), r, o.tourner, o.trame, o.contraste, o);
  }

  /* ---- photos et aplats ----
   * régions : numérote les groupes de pixels voisins (4 côtés).
   * Rend un numéro de racine par pixel (-1 = hors jeu). */
  function regions(g, W, r, jeu) {   /* jeu = null : pixels de valeur égale ; sinon pixels où jeu vaut 1 */
    var n = new Int32Array(g.length).fill(-1), x, y, i, a, b, fin;
    function racine(k) { while (n[k] !== k) { n[k] = n[n[k]]; k = n[k]; } return k; }
    for (y = r.y; y < r.y + r.h; y++) for (i = y * W + r.x, fin = i + r.l, x = i; i < fin; i++) {
      if (jeu && !jeu[i]) continue;
      if (i > x && (jeu ? jeu[i - 1] : g[i] === g[i - 1])) n[i] = n[i - 1]; else n[i] = i;
      if (y > r.y && (jeu ? jeu[i - W] : g[i] === g[i - W])) {
        if (i > x && n[i] === n[i - 1] && n[i - W] === n[i - W - 1] && n[i - 1] === n[i - W - 1]) continue;   /* déjà réunis */
        a = racine(n[i]); b = racine(n[i - W]);
        if (a < b) { n[b] = a; n[i] = a; } else { n[a] = b; n[i] = b; }
      }
    }
    for (y = r.y; y < r.y + r.h; y++) for (i = y * W + r.x, fin = i + r.l; i < fin; i++) if (n[i] >= 0) n[i] = n[n[i]] === n[i] ? n[i] : racine(i);
    return n;
  }
  /* Une photo est une grande plage d'un seul tenant dont les gris varient doucement et sont étalés. Un aplat est une grande
   * plage de valeur constante à bords francs ; un texte ou un trait n'a que des bords francs. Le masque suit donc le bord exact
   * des photos (pas de carrés). En cas de doute : pas de tramage. */
  var DOUX = 8, APLAT = 120, PHOTO = 1500;
  function presence(g, W, r) {   /* tri rapide : au moins 2 x 2 carrés voisins de 16 pixels aux gris doucement variables ? */
    var x, y, i, j, k, d, v, q, c, nx = r.l >> 4, hier = new Uint8Array(nx + 1), auj;
    if (r.l < 32 || r.h < 32) return true;   /* trop petit pour ce tri : laisser l'analyse décider */
    for (y = r.y; y + 16 <= r.y + r.h; y += 16) {
      auj = new Uint8Array(nx + 1);
      for (c = 0, x = r.x; c < nx; c++, x += 16) {
        k = 0;
        for (j = 1; j < 16; j += 2) for (i = (y + j) * W + x, d = 1; d < 16; d += 2) {
          v = g[i + d]; if (v > 249) continue;
          q = v - g[i + d - 1]; if (q && q <= DOUX && q >= -DOUX) { k++; continue; }
          q = v - g[i + d - W]; if (q && q <= DOUX && q >= -DOUX) k++;
        }
        auj[c] = k >= 7 ? 1 : 0;
        if (c && auj[c] && auj[c - 1] && hier[c] && hier[c - 1]) return true;
      }
      hier = auj;
    }
    return false;
  }
  function analyser(im, r) {   /* plages de valeur égale : n numéro, t taille, b côtés extérieurs, s côtés doux */
    var g = im.g, W = im.L, n = regions(g, W, r, null), N = g.length, t = new Int32Array(N), b = new Int32Array(N), s = new Int32Array(N), x, y, i, d, c, k;
    for (y = r.y; y < r.y + r.h; y++) for (x = r.x, i = y * W + x; x < r.x + r.l; x++, i++) {
      k = n[i]; t[k]++;
      if (x > r.x && n[i - 1] !== k) { c = n[i - 1]; b[k]++; b[c]++; d = g[i] - g[i - 1]; if (d <= DOUX && d >= -DOUX) { s[k]++; s[c]++; } }
      if (y > r.y && n[i - W] !== k) { c = n[i - W]; b[k]++; b[c]++; d = g[i] - g[i - W]; if (d <= DOUX && d >= -DOUX) { s[k]++; s[c]++; } }
    }
    return { n: n, t: t, b: b, s: s };
  }
  function photos(im, r, an) {   /* masque des pixels de photo, ou null */
    var g = im.g, W = im.L, N = g.length, jeu, n, aire, dx, h = {}, liste = [], m, x, y, i, k, v, c, sorte;
    if (!an) { if (!presence(g, W, r)) return null; an = analyser(im, r); }
    jeu = new Uint8Array(N); dx = new Int32Array(N); aire = new Int32Array(N);
    for (y = r.y; y < r.y + r.h; y++) for (x = 0, i = y * W + r.x; x < r.l; x++, i++) {
      k = an.n[i]; v = g[i];
      jeu[i] = v < 250 && v > 2 && (an.t[k] < APLAT || 2 * an.s[k] >= an.b[k]) ? 1 : 0;
    }
    n = regions(g, W, r, jeu);
    for (y = r.y; y < r.y + r.h; y++) for (x = 0, i = y * W + r.x; x < r.l; x++, i++) if ((k = n[i]) >= 0) { aire[k]++; if (2 * an.s[an.n[i]] >= an.b[an.n[i]]) dx[k]++; }
    for (y = r.y; y < r.y + r.h; y++) for (x = r.x, i = y * W + x; x < r.x + r.l; x++, i++) {
      k = n[i]; if (k < 0 || aire[k] < PHOTO || 2 * dx[k] < aire[k]) continue;
      c = h[k]; if (!c) c = h[k] = { h: new Int32Array(256), x0: x, x1: x, y0: y, y1: y };
      c.h[g[i]]++; if (x < c.x0) c.x0 = x; if (x > c.x1) c.x1 = x; c.y1 = y;
    }
    Object.keys(h).forEach(function (k) { c = h[k]; c.k = +k; if (finesse(c.h) < 0.5 && etroitesse(c.h, aire[k]) < 0.85) liste.push(c); });
    if (!liste.length) return null;
    m = new Uint8Array(N); sorte = new Uint8Array(N);   /* sorte[racine] : 1 = photo, ou morceau doux au milieu d'une photo ; 2 = autre */
    liste.forEach(function (c) { sorte[c.k] = 1; });
    for (y = r.y; y < r.y + r.h; y++) for (x = r.x, i = y * W + x; x < r.x + r.l; x++, i++) {
      k = n[i]; if (k < 0) continue;
      if (sorte[k] === 0) sorte[k] = 2 * dx[k] >= aire[k] && liste.some(function (c) { return 4 * aire[k] < aire[c.k] && x > c.x0 && x < c.x1 && y > c.y0 && y < c.y1; }) ? 1 : 2;
      if (sorte[k] === 1) m[i] = 1;
    }
    return m;
  }
  /* finesse des pics de l'histogramme : part, dans les 5 tons dominants (à 7 près), de ce qui est à 1 près. Mesuré :
   * photos et dégradés 0,25 à 0,46 ; cartes et schémas, même abîmés par le JPEG, 0,57 à 0,96. */
  function finesse(h) {
    var t = Array.prototype.slice.call(h), a = 0, b = 0, i, j, k, m;
    for (j = 0; j < 5; j++) {
      m = 1;
      for (i = 2; i < 255; i++) if (t[i - 1] + t[i] + t[i + 1] > t[m - 1] + t[m] + t[m + 1]) m = i;
      a += t[m - 1] + t[m] + t[m + 1];
      for (k = Math.max(0, m - 7); k <= Math.min(255, m + 7); k++) { b += t[k]; t[k] = 0; }
    }
    return a / b;
  }
  function etroitesse(h, n) {   /* plus grande part des pixels tenant dans 24 tons : proche de 1 pour du papier numérisé */
    var m = 0, i, s = 0;
    for (i = 0; i < 256; i++) { s += h[i]; if (i >= 24) s -= h[i - 24]; if (s > m) m = s; }
    return m / n;
  }

  /* ---- contraste ---- noircit ce qui est fin et plus sombre que son entourage immédiat (textes, filets). Inchangés : le blanc,
   * les fonds unis, les surfaces larges, les photos, et le texte clair sur fond sombre. */
  function extremeGlissant(g, L, H, R) {   /* maximum sur un carré de côté 2R+1 */
    var n = 2 * R + 1;
    function passe(s, l, h, pas, saut) {   /* van Herk : trois comparaisons par pixel */
      var o = new Uint8Array(s.length), a = new Uint8Array(l + 2 * R), b = new Uint8Array(l + 2 * R), y, x, i, v, m = a.length;
      for (y = 0; y < h; y++) {
        i = y * saut;
        for (x = 0; x < m; x++) { v = x < R || x >= l + R ? 0 : s[i + (x - R) * pas]; a[x] = x % n && a[x - 1] > v ? a[x - 1] : v; }
        for (x = m - 1; x >= 0; x--) { v = x < R || x >= l + R ? 0 : s[i + (x - R) * pas]; b[x] = (x + 1) % n && x + 1 < m && b[x + 1] > v ? b[x + 1] : v; }
        for (x = 0; x < l; x++) { v = b[x]; o[i + x * pas] = a[x + 2 * R] > v ? a[x + 2 * R] : v; }
      }
      return o;
    }
    return passe(passe(g, L, H, 1, L), H, L, L, 1);
  }
  function moyenneGlissante(g, L, H, R) {
    var c = new Float64Array((L + 1) * (H + 1)), o = new Float32Array(L * H), x, y, s, x0, x1, y0, y1;
    for (y = 0; y < H; y++) for (x = 0, s = 0; x < L; x++) { s += g[y * L + x]; c[(y + 1) * (L + 1) + x + 1] = c[y * (L + 1) + x + 1] + s; }
    for (y = 0; y < H; y++) for (x = 0, y0 = Math.max(0, y - R) * (L + 1), y1 = Math.min(H, y + R + 1) * (L + 1); x < L; x++) {
      x0 = Math.max(0, x - R); x1 = Math.min(L, x + R + 1);
      o[y * L + x] = (c[y1 + x1] - c[y1 + x0] - c[y0 + x1] + c[y0 + x0]) / ((x1 - x0) * (y1 - y0) / (L + 1));
    }
    return o;
  }
  var FORCE = [1, 2.2, 4], RAYON = 8, LARGE = 5;
  function surfacesLarges(im, r, an) {   /* plages unies contenant au moins un carré de 5 x 5 : fonds, cases, légendes ; pas les lettres courantes */
    var W = im.L, n = an.n, l = new Uint8Array(n.length), a = new Uint8Array(r.l), x, y, i, d, h, k;
    for (y = r.y; y < r.y + r.h; y++) for (x = 0, d = 0, i = y * W + r.x; x < r.l; x++, i++) {
      k = n[i]; h = a[x];   /* côté du plus grand carré uni finissant ici, d'après ses voisins gauche (a[x-1]), haut (h) et diagonal (d) */
      if (x && y > r.y && n[i - 1] === k && n[i - W] === k && n[i - W - 1] === k) { d = Math.min(d, h, a[x - 1]) + 1; if (d > 100) d = 100; } else d = 1;
      a[x] = d; if (d >= LARGE) l[k] = 1; d = h;
    }
    return l;
  }
  function contraster(im, r, force, photo, an) {
    var g = im.g, L = im.L, H = im.H, f = new Uint8Array(g), F = new Uint8Array(g.length), M, S = null, gam = FORCE[force], x, y, i, v, w, q, t, dx, dy, j;
    var large = surfacesLarges(im, r, an);
    function garde(k) { return large[k] === 1; }
    /* fond : la plus claire des surfaces larges et unies à moins de 8 pixels */
    for (y = r.y; y < r.y + r.h; y++) for (x = 0, i = y * L + r.x; x < r.l; x++, i++) if (garde(an.n[i])) F[i] = g[i];
    M = extremeGlissant(F, L, H, RAYON); F = null;
    for (y = r.y; y < r.y + r.h; y++) for (x = r.x, i = y * L + x; x < r.x + r.l; x++, i++) {
      v = g[i]; if (v < 3 || v > 249 || photo && photo[i] || M[i] && v >= 0.96 * M[i] || garde(an.n[i])) continue;
      t = 0.96 * M[i]; w = 1;
      if (!t) {   /* fond bruité (papier numérisé, JPEG) : le plus clair des environs, si l'ensemble est clair */
        if (!S) { S = moyenneGlissante(g, L, H, RAYON); F = extremeGlissant(g, L, H, RAYON); }
        t = 0.92 * F[i]; w = Math.min(1, (S[i] / F[i] - 0.45) / 0.2);
        if (v >= t || w <= 0) continue;
      }
      q = v + w * (t * Math.pow(v / t, gam) - v);
      for (dy = -1; dy < 2; dy++) for (dx = -1; dx < 2; dx++) {   /* bord d'une surface large : pas plus sombre qu'elle */
        if (x + dx < r.x || x + dx >= r.x + r.l || y + dy < r.y || y + dy >= r.y + r.h) continue;
        j = i + dy * L + dx; if (g[j] <= v && g[j] > q && garde(an.n[j])) q = g[j];
      }
      f[i] = octet(q);
    }
    return { L: L, H: H, g: f };
  }

  /* ---- aplats ----
   * Une teinte unie qui tombe entre deux gris réels est rendue par un quadrillage régulier de 2 x 2 points de ces deux gris.
   * Teinte unie : dans un carré de 5 x 5, 6 tons d'écart au plus (tolère le JPEG). On ne prend que les plages larges de 12 points,
   * ou les petits rectangles (légendes) : pas les lettres. Change im.g : fonce le texte posé sur ces teintes. Rend un masque (1 = teinte à mélanger, 2 + niveau = papier) ou null. */
  var CALME = 6, COEUR = 8, PAPIER = 0.4;
  function aplats(im, r, photo) {
    var g = im.g, W = im.L, H = im.H, N = g.length, inv = new Uint8Array(N).fill(255), pos = new Uint8Array(N), haut, bas, calme = new Uint8Array(N), x, y, i, k, n, c, l = {}, liste, h, sel, papier = null, v, pris, sorte, m, clair = 0;
    for (y = r.y, k = 0; y < r.y + r.h; y++) for (x = 0, i = y * W + r.x; x < r.l; x++, i++) { v = g[i]; pos[i] = v; inv[i] = 255 - v; if (v > 2 && v < 250 && x && v === g[i - 1]) k++; }
    if (k < 100) return null;
    haut = extremeGlissant(pos, W, H, 2); bas = extremeGlissant(inv, W, H, 2);
    h = new Int32Array(256);
    for (y = r.y + 2; y < r.y + r.h - 2; y++) for (x = 2, i = y * W + r.x + 2; x < r.l - 2; x++, i++) {
      v = g[i]; if (v < 3 || v > 249 || photo && photo[i] || haut[i] + bas[i] - 255 > CALME) continue;
      calme[i] = 1; h[v]++;
    }
    /* page au papier clair (numérisée, fond crème) : un seul gris pour le fond, sinon le texte serait posé sur un quadrillage */
    for (k = 225, v = 225; v < 250; v++) if (h[v] > h[k]) k = v;
    for (v = k - 3; v <= k + 3; v++) clair += h[v];   /* une seule teinte dominante, pas plusieurs teintes pâles */
    if (clair > PAPIER * r.l * r.h) papier = k;
    n = regions(g, W, r, calme);
    var cote = new Uint8Array(r.l), d, e;
    for (y = r.y; y < r.y + r.h; y++) for (x = 0, d = 0, i = y * W + r.x; x < r.l; x++, i++) {
      e = cote[x]; k = n[i]; if (k < 0) { cote[x] = 0; d = e; continue; }
      c = l[k]; if (!c) c = l[k] = { k: k, v: g[i], n: 0, x0: x, x1: x, y0: y, y1: y, c: 0 };
      v = Math.min(99, 1 + Math.min(d, e, x ? cote[x - 1] : 0)); cote[x] = v; d = e;   /* plus grand carré finissant ici */
      if (v > c.c) c.c = v; c.n++; if (x < c.x0) c.x0 = x; if (x > c.x1) c.x1 = x; c.y1 = y;
    }
    liste = Object.keys(l).map(function (k) { return l[k]; });
    function rendu(v) { return papier !== null && v >= papier - 8 ? 4 * NIV.indexOf(PROCHE[papier]) : MELANGE[v]; }
    function simple(v) { return 4 * NIV.indexOf(PROCHE[v]); }
    liste.forEach(function (c) { c.s = c.c >= COEUR || c.c >= 2 && c.n >= 0.9 * (c.x1 - c.x0 + 1) * (c.y1 - c.y0 + 1); });
    /* une petite plage laissée au gris le plus proche ne doit ni différer d'une plage de même teinte, ni passer devant une autre */
    do {
      pris = false; sel = liste.filter(function (c) { return c.s; });
      liste.forEach(function (c) {
        if (c.s || c.c < 2 || rendu(c.v) === simple(c.v)) return;
        if (sel.some(function (q) { return Math.abs(q.v - c.v) <= 1 || q.v > c.v && simple(c.v) > rendu(q.v) || q.v < c.v && simple(c.v) < rendu(q.v); })) c.s = pris = true;
      });
    } while (pris);
    if (!sel.length) return null;
    sorte = new Uint8Array(N); sel.forEach(function (c) { sorte[c.k] = 1; });
    m = new Uint8Array(N); for (i = 0; i < N; i++) if (n[i] >= 0 && sorte[n[i]]) m[i] = 1;
    m = extremeGlissant(m, W, H, 2);   /* tout le carré de 5 x 5 est de la même teinte */
    /* même teinte entre les lettres et dans leurs creux : même rendu, sinon le texte aurait un halo */
    pos.fill(0); inv.fill(0); for (i = 0; i < N; i++) if (m[i]) { pos[i] = g[i]; inv[i] = 255 - g[i]; }
    haut = extremeGlissant(pos, W, H, RAYON); bas = extremeGlissant(inv, W, H, RAYON);
    for (i = 0; i < N; i++) {
      v = g[i]; if (!m[i] && haut[i] && !(photo && photo[i]) && (Math.abs(v - haut[i]) <= 1 || Math.abs(v + bas[i] - 255) <= 1)) m[i] = 1;
      if (m[i] && papier !== null && v >= papier - 8) m[i] = 2 + PROCHE[papier];
      else if (!m[i] && v < haut[i] - CALME && !(photo && photo[i])) g[i] = Math.max(0, v - 2 * FONCE[haut[i]] * Math.min(1, (haut[i] - v) / 40));
    }
    return m;
  }

  /* ---- format fini (TrimBox) ----
   * boîtes [x, y, l, h] en points, origine en bas à gauche, avant rotation ; rend le cadre en fractions de la page affichée,
   * depuis le haut à gauche, ou null si la TrimBox est absente, invalide ou n'enlève rien. */
  function cadreFini(page, fini, rot) {
    var x0, y0, x1, y1, m = 0.5, c;
    if (!fini || page.concat(fini).some(function (v) { return !isFinite(v); }) || !(fini[2] >= 36 && fini[3] >= 36)) return null;
    if (fini[0] < page[0] - m || fini[1] < page[1] - m || fini[0] + fini[2] > page[0] + page[2] + m || fini[1] + fini[3] > page[1] + page[3] + m) return null;
    if (page[2] - fini[2] < 1 && page[3] - fini[3] < 1) return null;
    x0 = Math.max(0, (fini[0] - page[0]) / page[2]); x1 = Math.min(1, (fini[0] + fini[2] - page[0]) / page[2]);
    y0 = Math.max(0, 1 - (fini[1] + fini[3] - page[1]) / page[3]); y1 = Math.min(1, 1 - (fini[1] - page[1]) / page[3]);
    c = [x0, y0, x1, y1];
    switch ((rot % 360 + 360) % 360) {
      case 90: return [1 - y1, x0, 1 - y0, x1];
      case 180: return [1 - x1, 1 - y1, 1 - x0, 1 - y0];
      case 270: return [y0, 1 - x1, y1, 1 - x0];
    }
    return c;
  }

  /* ---- marges : fractions [x0, y0, x1, y1] du contenu dans rect ; null si page blanche ---- */
  function contenu(im, r) {
    var x0 = r.l, x1 = -1, y0 = r.h, y1 = -1, x, y, o;
    for (y = 0; y < r.h; y++) {
      o = (r.y + y) * im.L + r.x;
      for (x = 0; x < r.l && im.g[o + x] >= 240; x++);
      if (x === r.l) continue;
      if (x < x0) x0 = x;
      if (y < y0) y0 = y;
      y1 = y;
      for (x = r.l - 1; x > x1 && im.g[o + x] >= 240; x--);
      if (x > x1) x1 = x;
    }
    return x1 < 0 ? null : [x0 / r.l, y0 / r.h, (x1 + 1) / r.l, (y1 + 1) / r.h];
  }
  /* Traits de coupe : deux traits fins et isolés dans CHACUN des quatre coins, alignés d'un coin à l'autre et tous à l'extérieur
   * du cadre qu'ils désignent. Rien de moins n'est cru. Rend { boite, limite } : contenu sans les traits, et cadre à ne pas
   * dépasser (le format fini, sauf si autre chose que du fond perdu se trouve dehors : dans le doute, on garde). */
  function contenuSansTraits(im, r) {
    var W = im.L, H = im.H, encre = new Uint8Array(W * H), hor, ver, X, Y, x, y, i, X0, X1, Y0, Y1, dehors, rogne, b, zx = Math.floor(0.17 * r.l), zy = Math.floor(0.17 * r.h), f = 0.016 * r.h, faux = false;
    var tout = { boite: contenu(im, r), limite: [0, 0, 1, 1] };
    for (y = r.y; y < r.y + r.h; y++) for (i = y * W + r.x, x = 0; x < r.l; x++, i++) if (im.g[i] < 240) encre[i] = 1;
    function boites(jeu) {   /* rectangle de chaque groupe de pixels, dans r */
      var n = regions(im.g, W, r, jeu), c = {}, x, y, i, k, b;
      for (y = 0; y < r.h; y++) for (i = (r.y + y) * W + r.x, x = 0; x < r.l; x++, i++) if ((k = n[i]) >= 0) {
        b = c[k]; if (!b) b = c[k] = { x0: x, x1: x, y0: y, y1: y }; if (x < b.x0) b.x0 = x; if (x > b.x1) b.x1 = x; b.y1 = y;
      }
      return Object.keys(c).map(function (k) { return c[k]; });
    }
    function traits(debout) {   /* traits fins (3 pixels au plus) et courts des quatre coins, même s'ils touchent le fond perdu */
      var jeu = new Uint8Array(W * H), a, z, n = debout ? r.l : r.h, m = debout ? r.h : r.l, pas = debout ? 1 : W, saut = debout ? W : 1, zn = debout ? zx : zy, zm = debout ? zy : zx, o = r.y * W + r.x, u, v, k;
      for (u = 0; u < m; u++) if (u < zm || u >= m - zm) for (v = 0; v < n; v = z + 1) {
        for (z = v; z < n && encre[o + u * saut + z * pas]; z++);
        if (z > v && z - v <= 3 && (z <= zn || v >= n - zn)) for (k = v; k < z; k++) jeu[o + u * saut + k * pas] = 1;
      }
      return boites(jeu).filter(function (b) {
        var bl = b.x1 - b.x0 + 1, bh = b.y1 - b.y0 + 1; a = debout ? bh : bl; z = debout ? bl : bh;
        b.g = b.x1 < zx ? 0 : 1; b.h = b.y1 < zy ? 0 : 1; b.cx = (b.x0 + b.x1 + 1) / 2; b.cy = (b.y0 + b.y1 + 1) / 2;
        return z <= 3 && a >= 5 && a >= 3 * z && a < 0.12 * (debout ? r.h : r.l);
      });
    }
    hor = traits(false); ver = traits(true);
    function paires(l, cote, champ, axe) {   /* positions confirmées par un trait dans les deux coins de ce côté, de l'intérieur vers l'extérieur */
      var a = l.filter(function (b) { return b[champ] === cote; }), o = [];
      a.forEach(function (p) { a.forEach(function (q) { if (p[champ === 'g' ? 'h' : 'g'] === 0 && q[champ === 'g' ? 'h' : 'g'] === 1 && Math.abs(p[axe] - q[axe]) <= 1.6) o.push({ v: (p[axe] + q[axe]) / 2, t: [p, q] }); }); });
      return o.sort(function (p, q) { return cote ? p.v - q.v : q.v - p.v; });
    }
    X0 = paires(ver, 0, 'g', 'cx'); X1 = paires(ver, 1, 'g', 'cx'); Y0 = paires(hor, 0, 'h', 'cy'); Y1 = paires(hor, 1, 'h', 'cy');
    if (!X0.length || !X1.length || !Y0.length || !Y1.length) return tout;
    X = [X0[0].v, X1[0].v]; Y = [Y0[0].v, Y1[0].v];
    if (X[1] - X[0] < r.l / 2 || Y[1] - Y[0] < r.h / 2) return tout;
    [X0, X1, Y0, Y1].forEach(function (p) { p.forEach(function (q) { q.t.forEach(function (b) {
      b.trait = p === X0 || p === X1 ? (b.h ? b.y0 >= Y[1] - 1.5 : b.y1 + 1 <= Y[0] + 1.5) : (b.g ? b.x0 >= X[1] - 1.5 : b.x1 + 1 <= X[0] + 1.5);
      if (q === p[0] && !b.trait) faux = true;   /* un trait du cadre entre dans la page : ce n'est pas un trait de coupe */
    }); }); });
    if (faux) return tout;
    /* le reste : tout ce qui n'est pas blanc pur, pour qu'un ciel très clair reste d'un seul tenant avec sa photo */
    for (y = 0; y < r.h; y++) for (i = (r.y + y) * W + r.x, x = 0; x < r.l; x++, i++) encre[i] = im.g[i] < 254 ? 1 : 0;
    hor.concat(ver).forEach(function (b) {   /* efface les traits et leur bord adouci */
      if (b.trait) for (i = Math.max(0, b.y0 - 1); i <= Math.min(r.h - 1, b.y1 + 1); i++) encre.fill(0, (r.y + i) * W + r.x + Math.max(0, b.x0 - 1), (r.y + i) * W + r.x + Math.min(r.l, b.x1 + 2));
    });
    rogne = true; b = null;
    boites(encre).forEach(function (c) {
      dehors = c.x0 < X[0] - 1.5 || c.x1 + 1 > X[1] + 1.5 || c.y0 < Y[0] - 1.5 || c.y1 + 1 > Y[1] + 1.5;
      /* fond perdu : ce qui traverse le bord, ou ne s'en éloigne pas de plus de 1,6 % (environ 3 mm) */
      if (dehors && !(c.x1 > X[0] + 3 && c.x0 < X[1] - 3 && c.y1 > Y[0] + 3 && c.y0 < Y[1] - 3) && !(c.x0 > X[0] - f && c.x1 < X[1] + f && c.y0 > Y[0] - f && c.y1 < Y[1] + f)) rogne = false;
    });
    for (y = 0; y < r.h; y++) for (i = (r.y + y) * W + r.x, x = 0; x < r.l; x++, i++) if (encre[i] && im.g[i] < 240) {
      if (!b) b = [x, y, x + 1, y + 1]; if (x < b[0]) b[0] = x; if (x >= b[2]) b[2] = x + 1; b[3] = y + 1;
    }
    if (!b) return { boite: null, limite: tout.limite };
    if (rogne) b = [Math.max(b[0], X[0]), Math.max(b[1], Y[0]), Math.min(b[2], X[1]), Math.min(b[3], Y[1])];
    return { boite: [b[0] / r.l, b[1] / r.h, b[2] / r.l, b[3] / r.h], limite: rogne ? [X[0] / r.l, Y[0] / r.h, X[1] / r.l, Y[1] / r.h] : tout.limite };
  }
  /* même cadre pour toutes les pages de même format, avec un filet de 1,5 % : le texte garde une taille constante */
  function cadreCommun(l, limites) {
    var c = [1, 1, 0, 0], d = [1, 1, 0, 0], m = 0.015;
    function union(c, b) { return [Math.min(c[0], b[0]), Math.min(c[1], b[1]), Math.max(c[2], b[2]), Math.max(c[3], b[3])]; }
    l.forEach(function (b, i) { if (b) { c = union(c, b); d = union(d, limites ? limites[i] : [0, 0, 1, 1]); } });
    if (c[2] <= c[0] || c[3] <= c[1]) return [0, 0, 1, 1];
    return [Math.max(d[0], c[0] - m), Math.max(d[1], c[1] - m), Math.min(d[2], c[2] + m), Math.min(d[3], c[3] + m)];
  }
  function dansCadre(c, f) {   /* f, en fractions du cadre c, ramené en fractions de la page */
    var l = c[2] - c[0], h = c[3] - c[1]; return [c[0] + f[0] * l, c[1] + f[1] * h, c[0] + f[2] * l, c[1] + f[3] * h];
  }

  /* pages demandées : '' ou '5' ou '3-10' */
  function choisirPages(d, total) {
    var m, a = 1, z = total, l = [], note = '';
    if (total < 1) throw refus('document sans page');
    if (d) {
      m = /^(\d+)(?:-(\d+))?$/.exec(d); a = m ? +m[1] : 0; z = m ? +(m[2] || m[1]) : 0;
      if (a < 1 || z < a) throw refus('--pages attend par exemple 5 ou 3-10');
      if (a > total) throw refus('la page ' + a + " n'existe pas : le document a " + total + ' page(s)');
      if (z > total) { z = total; note = 'le document a ' + total + ' page(s) : envoi des pages ' + a + ' à ' + z; }
    }
    if (z - a + 1 > MAX_PAGES) throw refus((d ? z - a + 1 + ' pages demandées' : 'le document a ' + total + ' pages') + ', la limite est ' + MAX_PAGES + ' : ajouter par exemple --pages ' + a + '-' + (a + MAX_PAGES - 1));
    for (; a <= z; a++) l.push(a);
    return { l: l, note: note };
  }

  /* ---- md5 ---- */
  var K = [], ROT = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
  (function () { for (var i = 0; i < 64; i++) K.push(Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296) | 0); })();
  function md5(m) {
    var n = m.length, N = (n + 8 >> 6) + 1 << 6, b = new Uint8Array(N), w = new Int32Array(16), h = [0x67452301, 0xefcdab89 | 0, 0x98badcfe | 0, 0x10325476];
    var i, j, p, a, c, d, e, f, g, s;
    b.set(m); b[n] = 128;
    for (i = 0; i < 4; i++) b[N - 8 + i] = n * 8 >>> 8 * i & 255;   /* moins de 512 Mo */
    for (p = 0; p < N; p += 64) {
      for (i = 0, j = p; i < 16; i++, j += 4) w[i] = b[j] | b[j + 1] << 8 | b[j + 2] << 16 | b[j + 3] << 24;
      a = h[0]; c = h[1]; d = h[2]; e = h[3];
      for (i = 0; i < 64; i++) {
        if (i < 16) { f = c & d | ~c & e; g = i; }
        else if (i < 32) { f = e & c | ~e & d; g = 5 * i + 1 & 15; }
        else if (i < 48) { f = c ^ d ^ e; g = 3 * i + 5 & 15; }
        else { f = d ^ (c | ~e); g = 7 * i & 15; }
        f = f + a + K[i] + w[g] | 0; a = e; e = d; d = c; s = ROT[(i >> 4 << 2) + (i & 3)];
        c = c + (f << s | f >>> 32 - s) | 0;
      }
      h[0] = h[0] + a | 0; h[1] = h[1] + c | 0; h[2] = h[2] + d | 0; h[3] = h[3] + e | 0;
    }
    return h.map(function (v) { var s = '', i; for (i = 0; i < 4; i++) s += (256 + (v >>> 8 * i & 255)).toString(16).slice(1); return s; }).join('');
  }

  /* ---- PNG non compressé : prof 4 = page brute telle quelle ; prof 8 = gris ---- */
  var TCRC = [];
  (function () { var i, j, c; for (i = 0; i < 256; i++) { c = i; for (j = 0; j < 8; j++) c = c & 1 ? 0xedb88320 ^ c >>> 1 : c >>> 1; TCRC.push(c | 0); } })();
  function bloc(nom, d) {
    var b = joindre([utf8(nom), d]), c = -1, i;
    for (i = 0; i < b.length; i++) c = TCRC[(c ^ b[i]) & 255] ^ c >>> 8;
    return joindre([be32(d.length), b, be32(~c)]);
  }
  /* aperçu : les 16 niveaux du protocole, chacun avec le gris que l'écran rend vraiment (en part de son blanc, montré blanc) */
  function grisVus() { var p = [], i, v; for (i = 0; i < 16; i++) { v = Math.round(255 * ECRAN[i >> 1] / ECRAN[7]); p.push(v, v, v); } return p; }
  function png(L, H, prof, d, palette) {
    var pas = L * prof >> 3, brut = new Uint8Array((pas + 1) * H), z = [[0x78, 1]], y, i, n, a = 1, b = 0;
    for (y = 0; y < H; y++) brut.set(d.subarray(y * pas, (y + 1) * pas), y * (pas + 1) + 1);
    for (i = 0; i < brut.length; i++) { a += brut[i]; if (a >= 65521) a -= 65521; b += a; if (b >= 65521) b -= 65521; }
    for (i = 0; i < brut.length; i += n) {
      n = Math.min(65535, brut.length - i);
      z.push([i + n === brut.length ? 1 : 0, n & 255, n >> 8, ~n & 255, ~n >> 8 & 255], brut.subarray(i, i + n));
    }
    z.push([b >> 8, b & 255, a >> 8, a & 255]);
    return joindre([[137, 80, 78, 71, 13, 10, 26, 10], bloc('IHDR', joindre([be32(L), be32(H), [prof, palette ? 3 : 0, 0, 0, 0]])), palette ? bloc('PLTE', palette) : [], bloc('IDAT', joindre(z)), bloc('IEND', [])]);
  }

  /* ---- documents d'essai, fabriqués sur place ---- */
  function nuancier() {   /* 480x640 : 16 bandes verticales, gris 0, 17, ... 255 ; carré noir en haut à droite */
    var g = new Uint8Array(480 * 640), x, y;
    for (y = 0; y < 640; y++) for (x = 0; x < 480; x++) g[y * 480 + x] = x >= 420 && y < 60 ? 0 : (x / 30 | 0) * 17;
    return { L: 480, H: 640, g: g };
  }
  function flux(s, d) { return '<< ' + (d || '') + '/Length ' + s.length + ' >>\nstream\n' + s + '\nendstream'; }
  function assembler(pages, objets) {   /* pages : dictionnaires sans /Parent ; objets : numérotés à la suite des pages ; F1 = Helvetica */
    var s = '%PDF-1.4\n', pos = [], x, b, i, n = pages.length, l = ['<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [' + pages.map(function (p, i) { return 4 + i + ' 0 R'; }).join(' ') + '] /Count ' + n + ' >>', '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'
    ].concat(pages.map(function (p) { return '<< /Type /Page /Parent 2 0 R ' + p + ' >>'; }), objets);
    l.forEach(function (o, i) { pos.push(s.length); s += i + 1 + ' 0 obj\n' + o + '\nendobj\n'; });
    x = s.length;
    s += 'xref\n0 ' + (l.length + 1) + '\n0000000000 65535 f \n' + pos.map(function (p) { return ('000000000' + p).slice(-10) + ' 00000 n \n'; }).join('');
    s += 'trailer\n<< /Size ' + (l.length + 1) + ' /Root 1 0 R >>\nstartxref\n' + x + '\n%%EOF\n';
    b = new Uint8Array(s.length); for (i = 0; i < b.length; i++) b[i] = s.charCodeAt(i);
    return b;
  }
  var F1 = '/Resources << /Font << /F1 3 0 R >> >> ';
  /* page 1 : 300x400 ; page 2 : zone utile décalée et /Rotate 90. Une fois affichées, les deux ont un carré noir en
   * haut à gauche, un carré gris 50 % en bas à droite, et le mot BONJOUR. */
  var PAGE1 = '0 g 30 310 60 60 re f 0.5 g 210 30 60 60 re f 0 g BT /F1 20 Tf 100 200 Td (BONJOUR) Tj ET';
  /* en coordonnées affichées (X, Y) avec /Rotate 90 et zone d'origine (50, 20) : x = 50 + 400 - Y, y = 20 + X */
  var PAGE2 = '0 g 80 50 60 60 re f 0.5 g 360 230 60 60 re f 0 g BT /F1 20 Tf 0 1 -1 0 250 120 Tm (BONJOUR) Tj ET 0 g 0 0 500 15 re f';
  function pdfEssai() {
    return assembler([F1 + '/MediaBox [0 0 300 400] /Contents 6 0 R', F1 + '/MediaBox [0 0 500 400] /CropBox [50 20 450 320] /Rotate 90 /Contents 7 0 R'], [flux(PAGE1), flux(PAGE2)]);
  }
  /* les deux mêmes pages chez l'imprimeur : fond perdu noir tout autour, traits de coupe. fini = false : sans TrimBox ni fond perdu */
  function pdfImprimeur(fini) {
    function coupe(x0, y0, x1, y1) {
      var s = '0 G 0.25 w ';
      [x0, x1].forEach(function (x) { s += x + ' ' + (y0 - 28) + ' m ' + x + ' ' + (y0 - 12) + ' l S ' + x + ' ' + (y1 + 12) + ' m ' + x + ' ' + (y1 + 28) + ' l S '; });
      [y0, y1].forEach(function (y) { s += (x0 - 28) + ' ' + y + ' m ' + (x0 - 12) + ' ' + y + ' l S ' + (x1 + 12) + ' ' + y + ' m ' + (x1 + 28) + ' ' + y + ' l S '; });
      return s;
    }
    function fond(x, y, l, h) { return fini ? '0 g ' + (x - 9) + ' ' + (y - 9) + ' ' + (l + 18) + ' ' + (h + 18) + ' re f 1 g ' + [x, y, l, h].join(' ') + ' re f ' : ''; }
    return assembler([F1 + '/MediaBox [0 0 360 460] ' + (fini ? '/TrimBox [30 30 330 430] ' : '') + '/Contents 6 0 R', F1 + '/MediaBox [0 0 480 380] ' + (fini ? '/TrimBox [40 40 440 340] ' : '') + '/Rotate 90 /Contents 7 0 R'],
      [flux(fond(30, 30, 300, 400) + coupe(30, 30, 330, 430) + 'q 1 0 0 1 30 30 cm ' + PAGE1 + ' Q'),
        flux(fond(40, 40, 400, 300) + coupe(40, 40, 440, 340) + 'q 1 0 0 1 -10 20 cm ' + PAGE2.replace(/ 0 g 0 0 500 15 re f$/, '') + ' Q')]);
  }
  /* n pages A5 avec une grande photo de synthèse et du texte, pour mesurer la vitesse */
  function pdfVitesse(n) {
    var L = 1200, H = 800, t = [], l, x, y, p = [], o = [], i, j, s;
    for (y = 0; y < H; y++) { l = new Array(L); for (x = 0; x < L; x++) l[x] = 128 + 70 * Math.sin(x / 90) * Math.cos(y / 70) + 40 * Math.sin((x * 7 + y * 3) / 31) + (x * 31 ^ y * 17) % 9 | 0; t.push(String.fromCharCode.apply(null, l)); }
    o.push(flux(t.join(''), '/Type /XObject /Subtype /Image /Width ' + L + ' /Height ' + H + ' /ColorSpace /DeviceGray /BitsPerComponent 8 '));
    for (i = 0; i < n; i++) {
      p.push('/Resources << /Font << /F1 3 0 R >> /XObject << /I ' + (4 + n) + ' 0 R >> >> /MediaBox [0 0 420 595] /Contents ' + (5 + n + i) + ' 0 R');
      s = 'q 360 0 0 240 30 325 cm /I Do Q 0 g BT /F1 10 Tf 13 TL 30 300 Td ';
      for (j = 0; j < 20; j++) s += '(Page ' + (i + 1) + ', ligne ' + (j + 1) + ' : le vent tourne et la mer se retire au loin sur le sable.) Tj T* ';
      o.push(flux(s + 'ET'));
    }
    return assembler(p, o);
  }
  function pdfConforme(im) {   /* im : 300x400 ; rend '' ou ce qui ne va pas */
    var e = [], k = 0, x, y;
    [[60, 60, 0, 'carré noir'], [240, 340, 128, 'carré gris'], [150, 20, 255, 'blanc du haut'], [60, 340, 255, 'blanc du bas'], [240, 60, 255, 'blanc de droite'], [3, 200, 255, 'bord gauche']].forEach(function (p) {
      var v = im.g[p[1] * 300 + p[0]];
      if (Math.abs(v - p[2]) > 12) e.push(p[3] + ' = ' + v + ' au lieu de ' + p[2]);
    });
    for (y = 180; y < 204; y++) for (x = 95; x < 205; x++) if (im.g[y * 300 + x] < 100) k++;
    if (k < 100) e.push('texte absent (' + k + ' points noirs)');
    return e.join(', ');
  }
  /* ajoute à un JPEG l'orientation EXIF donnée (6 = appareil tenu droit, capteur couché) */
  function jpegOriente(b, o) {
    var e = [69, 120, 105, 102, 0, 0, 77, 77, 0, 42, 0, 0, 0, 8, 0, 1, 1, 18, 0, 3, 0, 0, 0, 1, 0, o, 0, 0, 0, 0, 0, 0], i = 2;
    if (b[0] !== 0xff || b[1] !== 0xd8) throw new Error('JPEG attendu');
    while (b[i] === 0xff && (b[i + 1] === 0xe0 || b[i + 1] === 0xe1)) {   /* retire un éventuel EXIF déjà là */
      var n = 2 + (b[i + 2] << 8 | b[i + 3]);
      if (b[i + 1] === 0xe1) b = joindre([b.subarray(0, i), b.subarray(i + n)]); else i += n;
    }
    return joindre([b.subarray(0, i), [0xff, 0xe1, 0, e.length + 2], e, b.subarray(i)]);
  }

  return { LARG: LARG, HAUT: HAUT, OCTETS: OCTETS, MAX_PAGES: MAX_PAGES, refus: refus, base64: base64, deBase64: deBase64, utf8: utf8, decoderTexte: decoderTexte,
    mettreEnLignes: mettreEnLignes, lireTiff: lireTiff, lireBmp: lireBmp, ajuster: ajuster, echelle: echelle, poser: poser, masquer: masquer, tourner: tourner,
    grisVus: grisVus, reflet: reflet, ECRAN: ECRAN, PALETTE: PALETTE, NIV: NIV, PROCHE: PROCHE, MELANGE: MELANGE, aplats: aplats, niveaux: niveaux, presence: presence, analyser: analyser, photos: photos, quartets: quartets, finaliser: finaliser, pageImage: pageImage, contenu: contenu, contenuSansTraits: contenuSansTraits, cadreCommun: cadreCommun, cadreFini: cadreFini, dansCadre: dansCadre, contraster: contraster, choisirPages: choisirPages,
    md5: md5, png: png, nuancier: nuancier, pdfEssai: pdfEssai, pdfImprimeur: pdfImprimeur, pdfVitesse: pdfVitesse, pdfConforme: pdfConforme, jpegOriente: jpegOriente };
})();
if (typeof module !== 'undefined') module.exports = Logique;
/* mac.js : appels macOS (JXA). Tout ce qui n'a pas besoin de macOS est dans logique.js.
 * Chaque appel incertain a une solution de rechange, choisie en dessinant d'abord un petit motif connu. */
var L = Logique;
/* temps passé, en millisecondes. rendu : macOS dessine ; lecture : pixels ramenés au JavaScript ; calcul ; écriture : pages, md5 */
var MES = { rendu: 0, lecture: 0, calcul: 0, ecriture: 0 };
function chrono(quoi, f) { var t = Date.now(), r = f(); MES[quoi] += Date.now() - t; return r; }

function dire(s) { console.log(s); }
function nul(x) { try { return x === undefined || x === null || typeof x.isNil === 'function' && x.isNil(); } catch (e) { return true; } }
function donnees(octets) {
  var d = $.NSData.alloc.initWithBase64EncodedStringOptions($(L.base64(octets)), 0);
  if (nul(d) || Number(d.length) !== octets.length) throw new Error('conversion en NSData impossible');
  return d;
}
function octets(d) { return L.deBase64(String(ObjC.unwrap(d.base64EncodedStringWithOptions(0)))); }
function lire(chemin) {
  var d = $.NSData.dataWithContentsOfFile(chemin);
  if (nul(d)) throw L.refus('fichier illisible (droits, ou fichier iCloud pas encore téléchargé ?)');
  return octets(d);
}
function ecrire(chemin, o) {
  if (!donnees(typeof o === 'string' ? L.utf8(o) : o).writeToFileAtomically(chemin, true)) throw L.refus('écriture impossible : disque plein, ou dossier protégé ?');
}
function premier(liste, quoi) {   /* première méthode qui passe son contrôle ; rend la méthode */
  var e = [], i, r;
  for (i = 0; i < liste.length; i++) try { r = liste[i].controle(); if (!r) return liste[i]; e.push(liste[i].nom + ' : ' + r); } catch (x) { e.push(liste[i].nom + ' : ' + x.message); }
  throw new Error(quoi + ' impossible (' + e.join(' ; ') + ')');
}

/* ---- surface de dessin en mémoire ---- */
function gris(v) { $.NSColor.colorWithSRGBRedGreenBlueAlpha(v, v, v, 1).setFill; }
function pave(x, y, l, h) { $.NSBezierPath.fillRect($.NSMakeRect(x, y, l, h)); }   /* origine en bas à gauche */
function creerSurface(W, H, n) {
  var r = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
    null, W, H, 8, n, n === 4, false, n === 4 ? 'NSDeviceRGBColorSpace' : 'NSDeviceWhiteColorSpace', 0, 0), e, q;
  if (nul(r)) throw new Error('surface refusée');
  try {   /* couleurs exactes : sRGB ou gris équivalent ; sans cela, tons moyens un peu décalés */
    e = n === 4 ? $.NSColorSpace.sRGBColorSpace : $.NSColorSpace.genericGamma22GrayColorSpace;
    q = r.bitmapImageRepByRetaggingWithColorSpace(e);
    if (!nul(q)) r = q;
  } catch (x) { /* facultatif */ }
  return r;
}
function extraire(rep, bmp) {
  var d = bmp ? rep.representationUsingTypeProperties(1, $.NSDictionary.dictionary) : rep.TIFFRepresentation;
  if (nul(d)) throw new Error('extraction refusée');
  return bmp ? L.lireBmp(octets(d)) : L.lireTiff(octets(d));
}
function Surface(nom, n, bmp) {
  var moi = {
    nom: nom,
    dessiner: function (W, H, dessin) {
      var t = Date.now(), rep = creerSurface(W, H, n), c = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep), im;
      if (nul(c)) throw new Error('contexte refusé');
      $.NSGraphicsContext.setCurrentContext(c);
      c.imageInterpolation = 3;
      gris(1); pave(0, 0, W, H);
      dessin(c);
      c.flushGraphics;
      MES.rendu += Date.now() - t;
      im = chrono('lecture', function () { return extraire(rep, bmp); });
      if (im.L !== W || im.H !== H) throw new Error('surface de ' + im.L + 'x' + im.H);
      return im;
    },
    mesures: function () {   /* noir en haut à gauche, moitié en bas à droite, blanc ailleurs */
      var im = moi.dessiner(64, 48, function () { gris(0); pave(0, 24, 32, 24); gris(128 / 255); pave(32, 0, 32, 24); });
      return [im.g[8 * 64 + 8], im.g[40 * 64 + 56], im.g[8 * 64 + 56], im.g[40 * 64 + 8]];
    },
    controle: function () {
      var m = moi.mesures();
      return m[0] <= 2 && Math.abs(m[1] - 128) <= 8 && m[2] >= 253 && m[3] >= 253 ? '' : 'noir, moitié, blanc, blanc = ' + m.join(' ');
    }
  };
  return moi;
}
var SURFACES = [Surface('gris, TIFF', 1, false), Surface('couleur, TIFF', 4, false), Surface('gris, BMP', 1, true), Surface('couleur, BMP', 4, true)], SURF = null;
function dessiner(W, H, f) { if (!SURF) SURF = premier(SURFACES, 'dessin en mémoire'); return SURF.dessiner(W, H, f); }

/* ---- images ---- */
function url(chemin) { return $.NSURL.fileURLWithPath(chemin); }
function poserImage(image, x, y, l, h) { image.drawInRectFromRectOperationFraction($.NSMakeRect(x, y, l, h), $.NSMakeRect(0, 0, 0, 0), 2, 1); }
var DECODEURS = [
  { nom: 'ImageIO', rep: function (ch, max) {
    var s = $.CGImageSourceCreateWithURL(url(ch), null), o = $.NSMutableDictionary.alloc.init, c;
    o.setObjectForKey($.NSNumber.numberWithBool(true), $('kCGImageSourceCreateThumbnailFromImageAlways'));
    o.setObjectForKey($.NSNumber.numberWithBool(true), $('kCGImageSourceCreateThumbnailWithTransform'));   /* orientation EXIF */
    o.setObjectForKey($.NSNumber.numberWithInt(max), $('kCGImageSourceThumbnailMaxPixelSize'));
    c = $.CGImageSourceCreateThumbnailAtIndex(s, 0, o);
    return $.NSBitmapImageRep.alloc.initWithCGImage(c);
  } },
  { nom: 'CoreImage', rep: function (ch) {
    var o = $.NSMutableDictionary.alloc.init;
    o.setObjectForKey($.NSNumber.numberWithBool(true), $('kCIImageApplyOrientationProperty'));
    return $.NSCIImageRep.imageRepWithCIImage($.CIImage.imageWithContentsOfURLOptions(url(ch), o));
  } },
  { nom: 'AppKit', sansOrientation: true, rep: function (ch) { return $.NSBitmapImageRep.imageRepWithContentsOfFile(ch); } }
];
function decoder(d, ch, max) {
  var r = d.rep(ch, max), l, h, e, i;
  if (nul(r)) throw new Error('refusé');
  l = Number(r.pixelsWide); h = Number(r.pixelsHigh);
  if (!(l > 0 && h > 0)) throw new Error('dimensions illisibles');
  e = Math.min(1, max / Math.max(l, h)); l = Math.max(1, Math.round(l * e)); h = Math.max(1, Math.round(h * e));
  i = $.NSImage.alloc.initWithSize($.NSMakeSize(l, h));
  i.addRepresentation(r);
  return dessiner(l, h, function () { poserImage(i, 0, 0, l, h); });
}
function lireImage(ch, max) {
  var e = [], i, im;
  dessiner(1, 1, function () {});   /* une panne de la surface ne doit pas passer pour une image illisible */
  for (i = 0; i < DECODEURS.length; i++) try {
    im = decoder(DECODEURS[i], ch, max);
    if (DECODEURS[i].sansOrientation) dire("! décodage de secours : l'orientation de la photo n'est pas garantie (voir --tourner)");
    return im;
  } catch (x) { e.push(DECODEURS[i].nom + ' : ' + x.message); }
  throw L.refus('image illisible par macOS : fichier abîmé, ou pas du type annoncé par son nom (' + e.join(' ; ') + ')');
}

/* ---- PDF ---- (cadre : partie de la page en fractions, depuis le haut à gauche) */
function boite(page, n) { var b = page.boundsForBox(n); return [b.origin.x, b.origin.y, b.size.width, b.size.height].map(Number); }
function dimensions(page) {
  var b = boite(page, 1);
  if (!(b[2] > 0 && b[3] > 0)) throw new Error('dimensions de page illisibles');
  return Number(page.rotation) % 180 ? [b[3], b[2]] : [b[2], b[3]];
}
function formatFini(page) {   /* TrimBox = 3 ; PDFKit rend la page entière quand elle manque */
  try { return L.cadreFini(boite(page, 1), boite(page, 3), Number(page.rotation)); } catch (e) { return null; }
}
function rendrePdf(m, page, cadre, W, H, remplir) {
  var d = dimensions(page), cl = (cadre[2] - cadre[0]) * d[0], ch = (cadre[3] - cadre[1]) * d[1], a = L.ajuster(cl, ch, W, H, remplir), e = a.e, r = a.rect, x, y, im;
  /* coin bas gauche de la page entière sur la feuille, origine en bas */
  x = r.x + (remplir ? (W - cl * e) / 2 : 0) - cadre[0] * d[0] * e;
  y = H - (r.y + (remplir ? (H - ch * e) / 2 : 0) - cadre[1] * d[1] * e) - d[1] * e;
  /* pixels entièrement dans le cadre : rien de ce qui est dehors, même une fraction de pixel, n'est gardé */
  r = { x: r.x, y: r.y, l: Math.max(1, Math.min(r.l, Math.floor(cl * e + 1e-6))), h: Math.max(1, Math.min(r.h, Math.floor(ch * e + 1e-6))) };
  im = dessiner(W, H, function (c) { m.tracer(page, c, x, y, e, d[0], d[1]); });
  return { im: L.masquer(im, r), rect: r };
}
function MethodePdf(nom, tracer) {
  var moi = { nom: nom, tracer: tracer, controle: function () {
    var doc = $.PDFDocument.alloc.initWithData(donnees(L.pdfEssai())), e = [], i;
    if (nul(doc) || Number(doc.pageCount) !== 2) return 'document refusé';
    for (i = 0; i < 2; i++) { var r = L.pdfConforme(rendrePdf(moi, doc.pageAtIndex(i), [0, 0, 1, 1], 300, 400, false).im); if (r) e.push(['page simple', 'page tournée'][i] + ' : ' + r); }
    return e.join(' ; ');
  } };
  return moi;
}
var METHODES = [
  MethodePdf('tracé direct', function (page, c, x, y, e) {
    var t = $.NSAffineTransform.transform;
    t.translateXByYBy(x, y); t.scaleBy(e); t.concat;
    page.drawWithBoxToContext(1, c.CGContext);
  }),
  MethodePdf('vignette', function (page, c, x, y, e, l, h) {
    var i = page.thumbnailOfSizeForBox($.NSMakeSize(Math.ceil(2 * l * e), Math.ceil(2 * h * e)), 1);
    if (nul(i)) throw new Error('vignette refusée');
    poserImage(i, x, y, l * e, h * e);
  })
];
/* Le travail peut être partagé entre plusieurs processus : chacun prend une page sur o.parts, à partir de o.part.
 * Seul le premier affiche les remarques, une seule fois. */
function ouvrirPdf(ch, o, muet) {
  var doc = $.PDFDocument.alloc.initWithURL(url(ch)), p, fini = 0;
  if (nul(doc)) throw L.refus('PDF illisible : fichier abîmé, ou pas un PDF');
  if (doc.isLocked) throw L.refus("PDF protégé par un mot de passe : l'ouvrir dans Aperçu et l'exporter sans mot de passe");
  p = L.choisirPages(o.pages, Number(doc.pageCount));
  function page(n) { var g = doc.pageAtIndex(n - 1); if (nul(g)) throw L.refus('page ' + n + ' illisible'); return g; }
  function base(g) { return o.entiere ? null : formatFini(g); }
  if (o.part === 0 && !muet) {
    if (p.note) dire('! ' + p.note);
    p.l.forEach(function (n) { if (base(page(n))) fini++; });
    if (fini) dire("! PDF d'imprimeur : seul le format fini est affiché, sans fond perdu ni traits de coupe" + (fini < p.l.length ? ' (' + fini + ' page(s) sur ' + p.l.length + ')' : '') + ' ; --page-entiere pour tout voir');
  }
  return { total: p.l.length, liste: p.l.map(function (n, i) { return { n: n, i: i + 1 }; }).filter(function (x, i) { return i % o.parts === o.part; }), page: page, base: base };
}
function cle(page, c) { var d = dimensions(page); return Math.round((c[2] - c[0]) * d[0]) + 'x' + Math.round((c[3] - c[1]) * d[1]); }   /* format, pour le cadre commun */
function mesurerMarges(ch, o) {
  var p = ouvrirPdf(ch, o), m, res = [];
  if (p.liste.length) m = premier(METHODES, 'rendu PDF');
  p.liste.forEach(function (x) {
    var g = p.page(x.n), f = p.base(g), c = f || [0, 0, 1, 1], r = rendrePdf(m, g, c, L.LARG, L.HAUT, false);
    var q = chrono('calcul', function () { return f ? { boite: L.contenu(r.im, r.rect), limite: [0, 0, 1, 1] } : L.contenuSansTraits(r.im, r.rect); });
    q.cle = cle(g, c); res.push(q); dire('@ marges');
  });
  return res;
}
function convertirPdf(ch, W, H, o, sortie) {
  var p, m, cadres = {}, i, l = [];
  if (o.marges) {
    for (i = 0; i < o.parts; i++) l = l.concat(JSON.parse(L.decoderTexte(lire(o.sortie + '/marges.' + i))));
    l.forEach(function (x) { (cadres[x.cle] = cadres[x.cle] || []).push(x); });
    Object.keys(cadres).forEach(function (k) { cadres[k] = L.cadreCommun(cadres[k].map(function (x) { return x.boite; }), cadres[k].map(function (x) { return x.limite; })); });
  }
  p = ouvrirPdf(ch, o, o.marges);
  if (p.liste.length) m = premier(METHODES, 'rendu PDF');
  p.liste.forEach(function (x) {
    var g = p.page(x.n), c = p.base(g) || [0, 0, 1, 1], r = rendrePdf(m, g, o.marges ? L.dansCadre(c, cadres[cle(g, c)]) : c, W, H, o.remplir);
    sortie(chrono('calcul', function () { return L.finaliser(r.im, r.rect, o.tourner, o.trame, o.contraste); }), x.i, p.total);
  });
}

/* ---- texte ---- */
function preparerTexte(texte, W, H, taille, ton) {
  var f = $.NSFont.fontWithNameSize('Georgia', taille), a = $.NSMutableDictionary.alloc.init, M = 30, pas = Math.round(taille * 1.4), n = Math.floor((H - 2 * M) / pas), l;
  if (nul(f)) f = $.NSFont.systemFontOfSize(taille);
  a.setObjectForKey(f, $('NSFont'));
  a.setObjectForKey(ton ? $.NSColor.colorWithSRGBRedGreenBlueAlpha(ton, ton, ton, 1) : $.NSColor.blackColor, $('NSColor'));
  l = L.mettreEnLignes(texte, W - 2 * M, function (m) {
    var v = Number($(m).sizeWithAttributes(a).width);
    if (!isFinite(v)) throw new Error('largeur de texte illisible');
    return v;
  });
  return { lignes: l, pages: Math.max(1, Math.ceil(l.length / n)), rendre: function (k) {
    return dessiner(W, H, function () {
      l.slice(k * n, (k + 1) * n).forEach(function (s, i) { if (s.trim()) $(s).drawAtPointWithAttributes($.NSMakePoint(M, H - M - (i + 1) * pas), a); });
    });
  } };
}
function convertirTexte(ch, W, H, o, sortie) {
  var b = lire(ch), t, d, p;
  if (b.length > 2e6) throw L.refus('texte trop long (plus de 2 Mo)');
  t = L.decoderTexte(b);
  if (!t.trim()) throw L.refus('ce fichier texte est vide');
  d = preparerTexte(t, W, H, o.taille);
  p = L.choisirPages(o.pages, d.pages);
  if (p.note) dire('! ' + p.note);
  p.l.forEach(function (n, i) {
    var im = d.rendre(n - 1);
    sortie(chrono('calcul', function () { return L.finaliser(im, { x: 0, y: 0, l: W, h: H }, o.tourner, o.trame, o.contraste); }), i + 1, p.l.length);
  });
}

/* convertir (ou marges) type= source= sortie= pages= remplir= tourner= trame= contraste= marges= entiere= taille= apercu= part= parts=
 * écrit pNNNN.raw, md5.PART et mesures.PART dans sortie ; pNNNN.png en plus si apercu=1.
 * Lignes affichées : « @ » avancement, « ! » remarque. */
function options(a) {
  var o = {};
  a.forEach(function (s) { var i = s.indexOf('='); o[s.slice(0, i)] = s.slice(i + 1); });
  ['remplir', 'marges', 'entiere', 'apercu'].forEach(function (k) { o[k] = o[k] === '1'; });
  ['tourner', 'contraste', 'taille', 'part', 'parts'].forEach(function (k) { o[k] = Number(o[k]); if (!isFinite(o[k])) throw new Error('option interne ' + k); });
  if (o.trame === 'oui') o.trame = true; else if (o.trame === 'non' || o.type === 'texte') o.trame = false; else o.trame = o.type === 'image' ? 'image' : 'auto';
  return o;
}
function convertir(a) {
  var o = options(a), quart = o.tourner % 180 !== 0, W = quart ? L.HAUT : L.LARG, H = quart ? L.LARG : L.HAUT, md5 = '';
  function sortie(brut, i, n) {
    chrono('ecriture', function () {
      var nom = 'p' + ('000' + i).slice(-4);
      ecrire(o.sortie + '/' + nom + '.raw', brut);
      if (o.apercu) ecrire(o.sortie + '/' + nom + '.png', L.png(L.LARG, L.HAUT, 4, brut, L.grisVus()));
      md5 += L.md5(brut) + '  ' + nom + '.raw\n';
    });
    dire('@ ' + n);
  }
  if (o.type === 'pdf') convertirPdf(o.source, W, H, o, sortie);
  else if (o.type === 'texte') convertirTexte(o.source, W, H, o, sortie);
  else {
    var im = lireImage(o.source, o.remplir ? 2400 : 1600), auto = o.trame === 'image', b = chrono('calcul', function () { return L.pageImage(im, W, H, o); });
    if (auto && o.photo < 0.5) dire('! image en aplats : teintes unies en fin quadrillage régulier' + (o.photo ? ', photos tramées' : '') + ' (--trame oui ou --trame non pour forcer)');
    sortie(b, 1, 1);
  }
  if (md5) ecrire(o.sortie + '/md5.' + o.part, md5);
  ecrire(o.sortie + '/mesures.' + o.part, [MES.rendu, MES.lecture, MES.calcul, MES.ecriture].join(' ') + '\n');
}
function marges(a) {
  var o = options(a);
  ecrire(o.sortie + '/marges.' + o.part, JSON.stringify(mesurerMarges(o.source, o)));
}

/* ---- diagnostic : un essai par processus, pour savoir exactement lequel échoue ---- */
function verifier(c, m) { if (!c) throw new Error(m); }
function ecartNuancier(im) {   /* plus grand écart au centre des 16 bandes, et sens de l'image */
  var e = 0, i, v;
  for (i = 0; i < 16; i++) { v = im.g[500 * 480 + i * 30 + 15]; e = Math.max(e, Math.abs(v - i * 17)); }
  verifier(im.L === 480 && im.H === 640, 'dimensions ' + im.L + 'x' + im.H + ' au lieu de 480x640');
  verifier(im.g[20 * 480 + 450] < 40, 'image retournée ou mal orientée');
  verifier(e <= 8, 'écart de gris trop grand : ' + e + ' sur 255');
  return 'écart de gris maximal ' + e + ' sur 255';
}
function nuancierFichier(d) { var n = L.nuancier(); ecrire(d + '/nuancier.png', L.png(n.L, n.H, 8, n.g)); return d + '/nuancier.png'; }
function essaiSurface(i) { return function () { var r = SURFACES[i].controle(); verifier(!r, r); return SURFACES[i].nom + ' : noir, moitié, blanc, blanc = ' + SURFACES[i].mesures().join(' '); }; }
function essaiImage(i) { return function (d) { return DECODEURS[i].nom + ', ' + ecartNuancier(decoder(DECODEURS[i], nuancierFichier(d), 1600)); }; }
function essaiPdf(i) { return function () { var r = METHODES[i].controle(); verifier(!r, r); return METHODES[i].nom + ' : carrés, texte, zone utile et rotation justes'; }; }
var ESSAIS = {
  calcul: function () {
    verifier(L.md5(L.utf8('abc')) === '900150983cd24fb0d6963f7d28e17f72', 'md5 faux');
    verifier(L.deBase64(L.base64(L.utf8('é€'))).join() === L.utf8('é€').join(), 'base64 faux');
    var b = L.pageImage({ L: 6, H: 8, g: new Uint8Array(48).map(function (v, i) { return i % 6 > 2 ? 255 : 0; }) }, 600, 800, { remplir: false, tourner: 0, trame: false });
    verifier(b.length === 240000 && b[0] === 0 && b[299] === 255, 'quartets faux');
    return 'md5, base64 et quartets justes';
  },
  fichiers: function (d) {
    var s = L.utf8('é € œ ' + new Array(5000).join('0123456789'));
    ecrire(d + '/essai.bin', s); verifier(L.md5(lire(d + '/essai.bin')) === L.md5(s), 'relecture différente');
    return 'écriture et relecture identiques';
  },
  surface0: essaiSurface(0), surface1: essaiSurface(1), surface2: essaiSurface(2), surface3: essaiSurface(3),
  image0: essaiImage(0), image1: essaiImage(1), image2: essaiImage(2),
  photo: function (d) {   /* JPEG couché dont l'EXIF demande un quart de tour, comme une photo d'iPhone */
    var n = L.nuancier(), t = L.tourner(n, { x: 0, y: 0, l: 480, h: 640 }, 270).im, r;
    r = $.NSBitmapImageRep.imageRepWithData(donnees(L.png(t.L, t.H, 8, t.g))).representationUsingTypeProperties(3, $.NSDictionary.dictionary);
    ecrire(d + '/photo.jpg', L.jpegOriente(octets(r), 6));
    return 'EXIF respecté, ' + ecartNuancier(lireImage(d + '/photo.jpg', 1600));
  },
  heic: function (d) { return ecartNuancier(lireImage(d + '/essai.heic', 1600)); },
  pdf0: essaiPdf(0), pdf1: essaiPdf(1),
  texte: function () {
    var t = preparerTexte('Été, cœur, 12 € : « ça marche »\n' + new Array(80).join('liseuse '), 600, 800, 24), im = t.rendre(0), c = L.contenu(im, { x: 0, y: 0, l: 600, h: 800 }), l;
    verifier(c, 'page blanche'); l = c.map(function (v, i) { return Math.round(v * (i % 2 ? 800 : 600)); });
    verifier(t.lignes.length > 5 && t.pages === 1, t.lignes.length + ' lignes, ' + t.pages + ' pages');
    verifier(l[0] >= 20 && l[1] >= 20 && l[2] > 480 && l[2] <= 575 && l[3] < 30 + (t.lignes.length + 1) * 34, 'texte mal placé : ' + l.join(' '));
    return t.lignes.length + ' lignes, encre de x=' + l[0] + ' à ' + l[2] + ' et y=' + l[1] + ' à ' + l[3];
  },
  fini: function () {   /* TrimBox lue et respectée : le fond perdu noir ne doit laisser aucune trace */
    var doc = $.PDFDocument.alloc.initWithData(donnees(L.pdfImprimeur(true))), m = premier(METHODES, 'rendu PDF'), i, g, c, r, e, x, bord;
    for (i = 0; i < 2; i++) {
      g = doc.pageAtIndex(i); c = formatFini(g); verifier(c, 'TrimBox non trouvée, page ' + (i + 1));
      r = rendrePdf(m, g, c, 300, 400, false).im; e = L.pdfConforme(r); verifier(!e, 'page ' + (i + 1) + ' : ' + e);
      for (bord = 255, x = 0; x < 300; x++) bord = Math.min(bord, r.g[x], r.g[399 * 300 + x]);
      for (x = 0; x < 400; x++) bord = Math.min(bord, r.g[x * 300], r.g[x * 300 + 299]);
      verifier(bord >= 250, 'le fond perdu déborde (' + bord + '), page ' + (i + 1));
    }
    return 'TrimBox respectée, page droite et page tournée';
  },
  coupe: function () {   /* sans TrimBox : traits de coupe reconnus dans le dessin de macOS */
    var doc = $.PDFDocument.alloc.initWithData(donnees(L.pdfImprimeur(false))), m = premier(METHODES, 'rendu PDF'), i, g, r, q, v = [[30 / 360, 30 / 460, 330 / 360, 430 / 460], [40 / 380, 40 / 480, 340 / 380, 440 / 480]];
    for (i = 0; i < 2; i++) {
      g = doc.pageAtIndex(i); verifier(!formatFini(g), 'TrimBox inventée');
      r = rendrePdf(m, g, [0, 0, 1, 1], 600, 800, false); q = L.contenuSansTraits(r.im, r.rect);
      verifier(q.limite.every(function (x, k) { return Math.abs(x - v[i][k]) < 0.004; }), 'traits non reconnus, page ' + (i + 1) + ' : ' + q.limite.map(function (x) { return x.toFixed(3); }).join(' '));
    }
    return 'traits de coupe reconnus et écartés, page droite et page tournée';
  },
  auto: function (d) {   /* page mixte dessinée par macOS : la photo est tramée, pas le texte */
    ecrire(d + '/vitesse.pdf', L.pdfVitesse(12));   /* pour les essais de vitesse */
    var doc = $.PDFDocument.alloc.initWithData(donnees(L.pdfVitesse(1))), m = premier(METHODES, 'rendu PDF'), r = rendrePdf(m, doc.pageAtIndex(0), [0, 0, 1, 1], 600, 800, false), p = L.photos(r.im, r.rect), y, x, h = 0, b = 0;
    verifier(p, 'photo non reconnue');
    for (y = 0; y < 800; y++) for (x = 0; x < 600; x++) if (p[y * 600 + x]) { if (y < 372) h++; else b++; }
    verifier(h > 0.95 * 484 * 322 && h < 1.02 * 484 * 323 && b === 0, 'zone de photo fausse : ' + h + ' et ' + b);
    return 'photo tramée à ' + Math.min(100, Math.round(100 * h / (484 * 322))) + ' %, texte jamais';
  },
  gris: function (d) {   /* gris réels : l'aperçu est relu par macOS, un dégradé garde sa clarté, des teintes voisines restent distinctes et dans l'ordre */
    var im = { L: 600, H: 800, g: new Uint8Array(480000).fill(255) }, T = [68, 102, 153, 187, 221, 238], r = { x: 0, y: 0, l: 600, h: 800 }, x, y, i, k, b, n = new Uint8Array(480000), v, s, t, vus = L.grisVus(), tons = [], pire = 0;
    for (y = 100; y < 300; y++) for (x = 44; x < 556; x++) im.g[y * 600 + x] = x - 44 >> 1;
    for (k = 0; k < 6; k++) for (y = 400; y < 480; y++) for (x = 40 + 90 * k; x < 110 + 90 * k; x++) im.g[y * 600 + x] = T[k];
    b = L.finaliser(im, r, 0, 'auto', 0); for (i = 0; i < 240000; i++) { n[2 * i] = b[i] >> 4; n[2 * i + 1] = b[i] & 15; }
    function clarte(x0, y0, l, h, f) { var s = 0, x, y; for (y = y0; y < y0 + h; y++) for (x = x0; x < x0 + l; x++) s += f(y * 600 + x); return s / l / h; }
    function rendu(i) { return L.reflet(255 * (L.ECRAN[n[i] >> 1] - L.ECRAN[0]) / (L.ECRAN[7] - L.ECRAN[0])); }
    for (x = 60; x < 540; x += 32) { s = clarte(x, 110, 32, 180, rendu) - clarte(x, 110, 32, 180, function (i) { return L.reflet(im.g[i]); }); pire = Math.max(pire, Math.abs(s)); }
    verifier(pire < 0.01, 'dégradé : écart de clarté ' + pire.toFixed(3));
    for (k = 0; k < 6; k++) tons.push(clarte(50 + 90 * k, 410, 40, 40, rendu));
    for (k = 1; k < 6; k++) verifier(tons[k] - tons[k - 1] > 0.02, 'teintes confondues : ' + tons.map(function (t) { return t.toFixed(3); }).join(' '));
    ecrire(d + '/gris.png', L.png(600, 800, 4, b, vus));
    t = lireImage(d + '/gris.png', 1600);
    for (i = 0, pire = 0; i < 480000; i += 7) { v = Math.abs(t.g[i] - vus[3 * n[i]]); if (v > pire) pire = v; }
    verifier(t.L === 600 && t.H === 800 && pire < 14, 'aperçu relu avec un écart de ' + pire);
    return '8 gris, dont ' + L.PALETTE.length + ' distincts ; dégradé fidèle, 6 teintes distinctes, aperçu relu (écart ' + pire + ')';
  },
  contraste: function () {
    var t = preparerTexte('liseuse', 600, 800, 24, 0.6), im = t.rendre(0), r = { x: 0, y: 0, l: 600, h: 800 }, l = [im].concat([1, 2].map(function (f) { return L.contraster(im, r, f, null, L.analyser(im, r)); }));
    l = l.map(function (i) { var m = 255, k; for (k = 0; k < i.g.length; k++) if (i.g[k] < m) m = i.g[k]; return m; });
    verifier(l[0] > 100 && l[1] < l[0] - 30 && l[2] < l[1] - 15, 'gris du texte : ' + l.join(' '));
    return 'texte gris ' + l[0] + ' ramené à ' + l[1] + ' (simple) et ' + l[2] + ' (fort)';
  },
  documents: function (d) { ecrire(d + "/essai d'été.pdf", L.pdfEssai()); ecrire(d + '/essai.txt', 'Texte é'); nuancierFichier(d); return 'png, pdf et txt écrits'; },
  vitesse: function () {
    var im = { L: 1600, H: 1200, g: new Uint8Array(1600 * 1200) }, i, t = Date.now(), b, u;
    for (i = 0; i < im.g.length; i++) im.g[i] = i * 7 >> 3;
    t = Date.now(); b = L.pageImage(im, 600, 800, { remplir: false, tourner: 0, trame: true }); u = Date.now(); L.md5(b);
    return 'photo réduite et tramée en ' + ((u - t) / 1000).toFixed(2) + ' s, md5 en ' + ((Date.now() - u) / 1000).toFixed(2) + ' s';
  }
};

function run(argv) {
  ['Foundation', 'AppKit', 'Quartz', 'ImageIO', 'CoreImage'].forEach(function (f) { try { ObjC.import(f); } catch (e) { /* signalé par l'appel qui en dépend */ } });
  var c = argv[0], a = argv.slice(1);
  if (c === 'convertir') return convertir(a);
  if (c === 'marges') return marges(a);
  if (c === 'essai' && ESSAIS[a[0]]) return ESSAIS[a[0]](a[1]);
  throw new Error('commande interne inconnue');
}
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
