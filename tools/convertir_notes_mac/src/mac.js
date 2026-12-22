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
