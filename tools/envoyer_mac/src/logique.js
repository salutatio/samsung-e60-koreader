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
