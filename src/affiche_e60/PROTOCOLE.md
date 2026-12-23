# Affichage direct Mac -> Samsung E60 : protocole v1

Transport : SSH/scp -O deja en place (hote `e60`, cle dans l'agent). Aucun nouveau port reseau.

## Page
Fichier brut de 240000 octets exactement : 600 x 800 pixels, 4 bits/pixel, 300 octets par ligne, lignes de
haut en bas ; pixel d'abscisse paire dans le quartet HAUT ; 0 = noir, 15 = blanc. Pas d'en-tete.

## Lot (document d'une ou plusieurs pages)
- Dossier de base `/tmp/affiche` (memoire vive ; jamais /home).
- L'ordinateur cree `/tmp/affiche/envoi.<ID>/`, y copie `p0001.raw` ... `pNNNN.raw`, puis `lot.md5` (une ligne
  `md5  pNNNN.raw` par page, sortie de md5sum), puis appelle :
  `sh /home/E60/lancer_affiche.sh montrer <ID>`
  <ID> : 1 a 32 caracteres [A-Za-z0-9_-], choisi par l'ordinateur.
- Limites : 60 pages par lot (14,4 Mo) ; verifier la place libre de /tmp avant l'envoi : `lancer_affiche.sh place`
  ecrit le nombre de pages acceptables.
- `montrer` verifie noms, tailles et md5, puis remplace d'un coup le lot affiche et supprime l'ancien. Un lot refuse
  laisse l'affichage en cours intact.

## Commandes de lancer_affiche.sh
| Commande | Effet | Sortie (derniere ligne) | Code |
|---|---|---|---|
| `demarrer` | arrete MainApp dans les regles, lance l'afficheur, rend la main | `AFFICHE PRET` ou `AFFICHE REFUS : raison` | 0 / 1 |
| `place` | pages acceptables | nombre | 0 |
| `montrer ID` | valide et affiche, page 1 (demarre l'afficheur s'il le faut) | `AFFICHE OK n` ou `AFFICHE REFUS : raison` | 0 / 1 |
| `arret` | quitte l'afficheur, relance MainApp | `AFFICHE ARRETE` | 0 |
| `etat` | page affichee | `AFFICHE page i/n` ou `AFFICHE ARRETE` | 0 |

## Sur la liseuse
Page suivante / Bas / Droite : page suivante. Page precedente / Haut / Gauche : page precedente. Entree : rafraichissement
complet. Retour ou Accueil : quitter, retour a l'interface Samsung. Wi-Fi garde allume, stylet non utilise.

## Précisions (v1.1)
1. `demarrer` et `montrer` detachent l'afficheur (setsid, entree et sorties fermees) : ssh rend la main, et l'afficheur
   survit a la fin de la session.
2. Sauf celui qu'il traite, `montrer` efface les `envoi.*` ages de plus de 10 min ; un lot refuse est efface.
3. `place` tient compte du lot affiche (les deux coexistent) et garde 8 Mo de marge dans /tmp ; 0 a 60.
4. Lot valide mais afficheur impossible a demarrer : `AFFICHE REFUS : raison`, code 1.
5. `/tmp/affiche` est cree par celui qui en a besoin le premier (mkdir -p).
6. `etat`, afficheur lance sans document : `AFFICHE page 0/0`, code 0.
