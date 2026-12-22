# Journal des tests (chronologique)

Étapes du projet, du 21 au 22 décembre 2026 (V0 puis V1). Les sections « Résultats détaillés » sont
reprises du journal de test tenu pendant les essais.

## Vue d'ensemble

| Étape | Contenu | Résultat |
|---|---|---|
| Exploration | identification (USB, mode de secours), noyau 2.6.29.4, glibc 2.6.1, Cortex-A8 | ✅ |
| A | collecte d'informations en lecture seule via `customrun.sh` (mod bohwaz) | ✅ |
| B | console telnet au démarrage (`telnet.sh` v3) | ✅ |
| Boutons | table des codes (`hexdump /dev/input/event0`) | ✅ |
| C1/C2 | décodage des ioctls d'écran (strace MainApp + sources GPL du pilote) | ✅ |
| `epdtest info` / `mire` | framebuffer et rafraîchissement eFULL | ✅ (incident : MainApp actif → blocage) |
| D0/D1 | copie de KOReader `kindle-legacy`, LuaJIT et bibliothèques chargés depuis `/home` | ✅ |
| D2 | `test_e60.lua` : ordre des quartets | ✅ |
| D3 | premier lancement de KOReader, touches, sortie → MainApp | ✅ |
| C3 | stylet : `tsp2ev --afficher` | ✅ |
| C3-3 | KOReader avec stylet (`tsp2ev --fifo`) | ✅ |
| Date | correction de la RTC | ✅ |
| V1 simulation | menu de démarrage simulé sur PC (`tests/menu/simulation.sh`, 14 cas) | ✅ |
| V1 phase 1 | menu de démarrage sur la liseuse (lanceur unique), Next → KOReader, délai → Samsung | ✅ |

## Résultats détaillés


### epdtest info (lecture seule) – OK
s3c_epd, 600x800, 4 bpp, line_length 300, smem_len 240000, visual 0, grayscale 0.

### epdtest mire – RÉUSSI
- mmap /dev/fb0 OK, ioctl FBIO_EPD_LD_UPD_ONE_GO (0x4004405a) retour 0.
- struct epd_control_data de 24 octets confirmée (x=0,y=0,dfmt=2,w=600,h=800,erase=1,async=0,type=eFULL).
- 16 bandes visibles : **sombre en haut (octet 0x00), clair en bas (0xFF)**.
- => **0 = noir, 15 = blanc** (pas d'inversion à faire pour un framebuffer « 0 = noir »).
- Pas de redémarrage, pas d'erreur.

### Incident après la mire
- La mire est restée affichée ; l'interface Samsung (MainApp) ne l'a pas redessinée, puis la liseuse s'est figée (touches et marche/arrêt sans effet, telnet perdu).
- Retour à la normale : retrait de la batterie, puis redémarrage normal sur l'accueil.
- **Règle pour la suite : arrêter MainApp avant tout affichage par nos programmes** (cause probable : état du contrôleur EPD modifié sans que MainApp le sache – déduction).

### Test D2 (test_e60.lua 0, MainApp arrêté) – RÉUSSI
- Diagonale 1 px nette => ordre des quartets = ordre natif KOReader BB4 (x pair = quartet haut). NIBBLE_SWAP = false (défaut) est correct.
- Aucun blocage avec MainApp arrêté au préalable.
- Relance de MainApp (commande c, environnement restauré) : OK, l'interface revient. Effet de bord : le Wi-Fi est coupé au redémarrage de MainApp (à réactiver dans l'interface ; telnetd reste actif).

### D3 – Premier lancement de KOReader v2026.07.1 – RÉUSSI
- Lancement : `setsid nohup sh /home/E60/lancer_koreader.sh </dev/null >/dev/null 2>&1 &` depuis telnet.
- Le lanceur sauve l'environnement de MainApp, l'arrête, démarre `./luajit ./reader.lua /home/Books` (KO_E60=1).
- KOReader s'affiche et fonctionne sur l'E60.
- Restent à valider : touches dans KOReader, ouverture d'un livre, sortie + retour de MainApp, batterie, lancement sans telnet.
- Touches dans KOReader : fonctionnent. Stylet : non pris en charge (s5p_tsp, protocole propriétaire) – étape C3 à faire.
- Charge 0,02, 130 Mo libres pendant KOReader. Ne pas utiliser `tail -f` en telnet (bloque la session).
- Sortie de KOReader (Retour > Exit) : code 0, MainApp relancé (pid 2428), « fin du lanceur ». Cycle complet validé.

### C3 – Test du stylet (tsp2ev --afficher 40) – RÉUSSI
- Séquence : MainApp arrêté, puis udhcpc/wpa_supplicant (état A -> B sans blocage), tsp2ev ouvre ttySAC2 + s5p_tsp, ioctl 3 + 5.
- 1065 enregistrements en 40 s, 0 lecture non multiple de 16. Contact : x 0..600, y 0..800, pression max 1023.
- Fermeture propre (ktouchparserd arrêté comme attendu), MainApp relancé et reprend le stylet (état A, thread actif).
- Date : revenue en 2015 après redémarrage (hwclock -w n'a pas tenu, ou MainApp la réécrit) – à traiter.
- Orientation vérifiée (premiers points de chaque appui) : haut-gauche (0,2), haut-droite (598,1), bas-gauche (0,794), bas-droite (592,800), puis (572,376) et appui long (278,550). => repère écran direct (x vers la droite, y vers le bas), aucune transformation nécessaire.

### C3-3 – KOReader avec stylet (lancer_koreader.sh v stylet) – CHAÎNE TECHNIQUE OK
- 07:36:08-13 : MainApp arrêté, Wi-Fi arrêté, état B, tsp2ev --fifo actif (pid 1428), FIFO prête.
- crash.log : "SamsungE60: stylus enabled via /tmp/e60_tsp.fifo".
- 07:40:34 : KOReader code 0, SIGTERM -> tsp2ev arrêté en 1 s (code 0), ktouchparserd arrêté, FIFO supprimée, 0 événement jeté, état B, MainApp relancé (pid 1639).
- Reconnaissance des gestes : confirmée par l'utilisateur ("tout semble fonctionner") – ouverture, pages, menu, appui long, glissement. VALIDÉ.

### Date système – CORRIGÉE
- Cause : l'horloge interne (RTC) contenait 2015 ; le réglage manuel Samsung ne la modifie pas (MainApp garde un décalage à part).
- Correctif : date -s "2026-12-22 09:29:00" ; hwclock -w -u (code 0). RTC relue = 2026-12-22.
- Après redémarrage : date/hwclock/rtc = 2026-12-22 09:50 UTC => la date tient.
- Effet de bord : MainApp affichait 1er janvier 2000 (décalage +11 ans). Après redémarrage, l'interface Samsung affiche la bonne date. VALIDÉ.

### V1 – Menu de démarrage KOReader / Samsung – ESSAI UNIQUE RÉUSSI
- Paquet de test (`menu_e60` md5 301ea0e7574f68233efe89b8cf06f251, `menu_demarrage.sh`, `lancer_koreader.sh`, `permarun.sh`, `customrun.sh`) : 5 fichiers vérifiés OK (md5) sur la liseuse.
- Phase 1 (`customrun.sh` unique : telnet + menu) : menu affiché après l'accueil Samsung, Next -> KOReader sans telnet : « ça fonctionne » (utilisateur).
- `menu.log` : état A en 8 s, MainApp arrêté proprement, menu affiché (eFULL, environ 12 s après le lancement du script), touche 11 -> KOReader (10:40:58), tsp2ev OK, sortie code 0, tsp2ev arrêté en 1 s, état B, MainApp relancé (pid 1184). Aucune anomalie.
- Délai de 10 s testé sur la liseuse (10:54:26, code 30 -> MainApp relancé, pid 1117) : OK.
- Photos : menu net et lisible (voir [menu.md](menu.md) et [photos/](photos/)).
- Prev non testé sur la liseuse (même chemin que le délai, validé en simulation). Phase 2 (permanent) : pas encore installée.
