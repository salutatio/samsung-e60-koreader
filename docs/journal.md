# Journal des tests (chronologique)

*English version: [en/journal.md](en/journal.md)* (summary)

Étapes du projet, du 21 au 23 décembre 2026 (V0, V1, V1.1, V1.2, V1.3 puis V1.4). Les sections « Résultats détaillés » sont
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
| V1 phase 2 | menu permanent (`permarun.sh`) ; Next, Prev et délai validés sur la liseuse | ✅ |
| K1 | diagnostic du noyau (lecture seule) | ✅ |
| K2 | sources GPL du noyau (archive *e60-open*) | ✅ |
| K3 | noyau reconstruit, module de test chargé et déchargé sur la liseuse | ✅ |
| K4 | module `e60boot` dans QEMU | ✅ (3 sur 3) |
| K5a | `e60boot` sur la liseuse, `check` sans saut | ✅ |
| K5b | `e60boot` v0.3 sur la liseuse, saut réel | ❌ liseuse figée |
| K6-0, K6a | registres témoins, voyant, chargement de la v0.4 sans saut | ✅ |
| K6b (v0.4) | saut vers une charge de test, reset par watchdog | ✅ saut et reset, ❌ préparation de l'écran |
| K6b (v0.5) | même essai, FIFO de l'UART0 coupée, délais d'écran allongés | ✅ |
| K6c (v0.5) | **second noyau démarré depuis la RAM** | ✅ 2 essais sur 2 |
| N1 | Notes sur la liseuse : écriture, outils, pages, mode doux puis mode rapide | ✅ |
| N2 | menu à trois choix (Entrée → Notes) | ✅ (Prev non confirmé) |
| N3 | conversion des notes sur Mac | ✅ (reconnaissance imparfaite) |
| S1 | SSH en émulation (noyau 2.6.29.4 vanilla, qemu) | ✅ (64 sur 64) |
| S2 | SSH sur la liseuse : clé, commandes, `scp -O`, console interactive | ✅ |
| USB | branchements avec et sans SSH | pas d'écart visible (4 sur 5 dans les deux cas) |
| S3 | menu et SSH au démarrage, sans telnet | ✅ (menu non noté explicitement) |
| S4 | secours `TELNET_ON` | ✅ |
| S5 | fermeture automatique du port SSH | ✅ (durée réduite à 5 min) |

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
- À ce stade : Prev pas encore testé sur la liseuse, phase 2 (permanent) pas encore installée (voir la suite).

### V1 – Phase 2 (menu permanent) – VALIDÉE
- `Custom/permarun.sh` (md5 092e8397b546e42a89d72afec0cb427d) et `customrun.sh` telnet posés le 22/12.
- Le menu n'apparaît qu'après un vrai redémarrage (appui long = extinction complète). Un appui court ne fait qu'une mise en veille : `rcS` ne s'exécute pas, donc pas de menu.
- Démarrage complet de 12:16 : menu affiché, touche 11 (Next) -> KOReader, sortie code 0 à 12:17:12, fin propre.
- 14:49 : touche Prev validée (code 20 -> Samsung, MainApp relancé pid 1104). Les 3 chemins (Next, Prev, délai) sont VALIDÉS.

### Incidents non expliqués (22/12)
- USB : disque absent pendant le démarrage de 12:16 (telnet actif). Revenu après `MENU_OFF` + redémarrage complet. Hypothèse à ce stade : telnet, lancé depuis `/home`, bloque le démontage de `/home` (confirmée ensuite, voir K6).
- Vers 14:45 : un démarrage resté bloqué sur la barre Samsung pleine, `customrun.sh` non exécuté pendant ce démarrage. Appui long puis redémarrage normal. Cause inconnue.

### K1 à K5 – Exploration du noyau (expérimental)
Détails : [noyau.md](noyau.md).
- K1 : 2.6.29.4, kexec absent, modules externes acceptés (vermagic `2.6.29.4 mod_unload ARMv7`).
- K2 : sources GPL Samsung trouvées dans l'archive Google Code du projet *e60-open*.
- K3 : noyau reconstruit (configuration et `Module.symvers` identiques à Samsung) ; `e60_k3.ko` chargé puis déchargé sur la liseuse. VALIDÉ.
- K4 : `e60boot` v0.3 dans QEMU : 3/3, 4 sauts enchaînés chacun. Caches L2, écran, MMC et Wi-Fi non simulés.
- K5a : `e60boot` chargé sur la liseuse, noyau chargé (crc32 308aedef), `check` OK sans saut, `rmmod` OK. VALIDÉ. Défaut trouvé : valeur de retour des écritures `cmdline` et `go` (contournement : `printf` sans retour à la ligne).
- K5b, vers 14:52 : SAUT ÉCHOUÉ. Liseuse figée sur la dernière image de MainApp, second noyau jamais arrivé à `rcS`. Retrait de la batterie, puis démarrage normal (menu à 14:59, Prev OK), horloge intacte. Aucun dégât constaté, cause inconnue à ce stade (trouvée en K6, ci-dessous).

### K6 – Second noyau (expérimental, 22/12)
Détails : [noyau.md](noyau.md).
- K6-0, vers 15:52 : INFORM6 conservé après un reset logiciel ; voyant bleu commandé par GPJ1(0).
- K6a, vers 16:00 : `e60boot` v0.4 chargé, `check-test` OK, sans saut.
- K6b v0.4, vers 16:10 : saut vers la charge de test RÉUSSI, voyant clignotant, redémarrage seul par watchdog. INFORM6 = `E60B038E`, INFORM7 = `04030000`, RST_STAT = 4. Préparation de l'écran EN ÉCHEC (code 3) : délai de 10 ms trop court.
- Cause du blocage de K5b trouvée : le `putc()` du décompresseur boucle sans fin quand la FIFO de l'UART0 est active. UFCON lu sur la liseuse = `0x51` : FIFO active. La v0.5 la coupe avant le saut.
- K6b v0.5 : RÉUSSI, écran compris. INFORM6 = `E60B018E`, INFORM7 = `14033014` (attente de 20 ms), RST_STAT = 4.
- K6c v0.5, vers 16:34 : **SECOND NOYAU DÉMARRÉ** (noyau d'origine, relu dans `mmcblk0p6`), jusqu'au menu et à l'interface Samsung, sans retrait de la batterie. Logo 12 s au plus après les éclairs.
- Preuves : `/proc/cmdline` contient `s3c2410_wdt.tmr_atboot=1`, option donnée seulement au second noyau ; INFORM6 = `E60B0170` ; uptime de 238 s, compatible avec l'heure du saut, donc sans reset depuis.
- Anomalies : disque USB absent dans le second noyau (expliqué ci-dessous) ; Wi-Fi sans point d'accès au début, puis rétabli dans ce même noyau.
- Un seul essai réussi à ce stade. Noyau modifié : pas encore essayé.
- USB, cause trouvée : câble branché, `usb_state` passe à 1 mais `/home` n'est jamais démonté et `g_file_storage` jamais chargé. Seul occupant de `/home` : `telnet.sh` (v3). Script arrêté : le disque apparaît, dans le second noyau.
- `telnet.sh` v4 (tourne depuis `/tmp`) installé : après un redémarrage complet, disque USB présent avec telnet actif. CORRIGÉ.
- K6c, second essai, 17:04 : RÉUSSI. `customrun.sh` atteint à 3,59 s d'uptime, `tmr_atboot=1` noté par le second noyau, INFORM6 = `E60B0170`. Telnet v4 et disque USB actifs ensemble. Logo dessiné par-dessus l'accueil non effacé (sans gravité).

### N1 à N3 – Notes, écriture au stylet (V1.3, 22/12)
Détails : [notes.md](notes.md).
- N1, mode doux : ioctl 276/293/300 ms (min/moy/max, n = 152), dernier point -> fin d'ioctl 276/346/586 ms. Retard ressenti : environ 0,5 s.
- N1, mode rapide (`ePART_FASTEST` asynchrone, retenu par défaut) : 0/1/23 ms (n = 94) et 0/7/45 ms. Retard ressenti « plus court ». eFULL : 948 ms. Temps de noircissement physique non mesuré.
- N1 : écriture, tailles, gomme à l'écran, Annuler, Nouv., enregistrement et retour à Samsung : OK. Trois pages créées avec Prev, Next et Nouv.
- N2 : menu à trois choix, Notes et KOReader : OK. Disque USB « NO NAME » présent après Notes.
- N3, premier essai (macOS 27.2) : diagnostic 20/20 ; txt, docx et pdf produits et contrôlés ; second lancement sans reconversion. Une page de 78 caractères : 7,7 % d'erreurs avec le rendu haute définition (réglage D), 14,1 % avec le PNG agrandi. Une ligne fausse annoncée avec une confiance de 1.00.
- N3, second essai : trois pages converties sans échec. Un mot ajouté en bas d'une page a changé la lecture des cinq premières lignes, pourtant identiques au pixel près, dont une nettement moins bien lue.
- NON confirmé explicitement : bout gomme du stylet, écriture très rapide sans trous, choix Prev du nouveau menu.
- Sur PC, depuis ce dépôt : binaires reconstruits à l'identique ; menu 38 cas, Notes 14 cas, lanceur 12 cas, convertisseur 35 essais (faux outils macOS), aucun échec.

### S1 à S5 – SSH par clé à la place de telnet (V1.4, 22 et 23/12)
Détails : [ssh.md](ssh.md).
- S1 : Dropbear 2026.95 et musl 1.2.4, 64 essais sur 64 en émulation. Installateur : 9 sur 9, redémarrage simulé.
- S2 : refus de démarrer sans clé autorisée OK. Clé d'hôte créée en 5 min environ (attente du hasard).
- S2, première connexion coupée : « Timeout before auth », phrase secrète saisie en plus de 60 s. Clé chargée avec `ssh-add` : connexion, commande à distance et `scp -O` OK.
- S2 : `/etc/passwd` n'a pas de ligne root ; d'après son code, le Dropbear d'origine refuse alors la console interactive. Compte fixé dans Dropbear (`e60.patch`) : console interactive OK sur la liseuse. VALIDÉ.
- S2 : client sans clé refusé (`Permission denied (publickey)`), constaté quand la clé n'était plus dans l'agent du Mac.
- S3 : `permarun.sh` (`da896485dd8f4e28f2e022b320857262`) installé par SSH ; après un redémarrage complet, port 22 ouvert, port 23 fermé, clés conservées. VALIDÉ. Affichage du menu non noté explicitement.
- S4 : premier essai de `TELNET_ON` non concluant (fichier effacé, port 23 fermé, un ou deux redémarrages). Second essai, un seul redémarrage : telnet v4 lancé, port 23 ouvert, fichier effacé. VALIDÉ. Telnet de nouveau absent au redémarrage suivant.
- S5 : SSH rouvert pour 5 min (`demarrer 5`) ; ensuite, liseuse joignable (ping), ports 22 et 23 fermés. VALIDÉ. Les 60 min entières n'ont pas été attendues.
- Réglages Samsung relevés : « Wi-Fi auto minut Off » (30 minutes, désactivé depuis), « Mise hors tens. auto » (désactivée), « Program. veille » (30 minutes, non désactivable). Ils peuvent rendre SSH injoignable avant la fin des 60 min ; effet non mesuré.

### USB – Disque parfois absent (22 et 23/12)
Détails : [usb.md](usb.md).
- Disque absent à plusieurs branchements avec SSH ou telnet actifs ; SSH d'abord soupçonné.
- Relevé pendant un échec : `usb_state` = 2 en continu pendant plus de 2 min, donc Mac pris pour un chargeur Samsung. Débranché, rebranché : `usb_state` = 1, disque partagé 10 s plus tard, telnet actif.
- Source `mod_usb.c` : 600 ms laissées à l'ordinateur ; état 2 = USB coupé jusqu'au débranchement.
- Deux séries de 5 branchements : 4 sur 5 annoncés sans SSH, 4 sur 5 avec. Petit échantillon. SSH non retenu comme cause.
- Wi-Fi coupé avant de brancher : semble aider à l'usage, NON prouvé (un branchement a réussi Wi-Fi encore actif).
- INEXPLIQUÉ : une fois, disque partagé côté liseuse (`usb_state` = 1, `/home` démonté), mais rien côté Mac. Revenu après un redémarrage complet.
