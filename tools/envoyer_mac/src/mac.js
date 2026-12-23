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
