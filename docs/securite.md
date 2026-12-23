# Règles de sécurité

*English version: [en/securite.md](en/securite.md)*

Règles suivies pendant tout le projet. Elles viennent soit de la lecture des pilotes,
soit d'incidents réels (signalés).

## Ne jamais

1. **Flasher** quoi que ce soit, ni toucher au chargeur u-boot, à la partition de secours
   ou aux partitions système. Tout le projet vit dans `/home`. En particulier,
   `/dev/mmcblk0p7` est le **noyau de secours** ; `/dev/mmcblk0p6` (noyau normal) n'est que lu.
2. Déposer un fichier de firmware (`*.bin` E60/E60K/SNE-60…) sur la carte microSD ou dans
   `/home/Firmware_Update` : la liseuse le flasherait.
3. Toucher au fichier caché `$RFS_LOG.LO$` de la mémoire interne.
4. **Dessiner à l'écran pendant que MainApp tourne** (incident réel : liseuse figée,
   retrait de la batterie nécessaire). Toujours arrêter MainApp d'abord.
5. **`kill -9` sur `tsp2ev`** : risque de processus bloqué en état D et de stylet perdu
   jusqu'au redémarrage (voir [stylet.md](stylet.md)). Toujours SIGTERM.
6. Ouvrir `/dev/input/s5p_tsp` (ou `/proc/PID/fd/...` qui y mène) tant que MainApp ou ses
   enfants le tiennent (état A).
7. Utiliser `permarun.sh` pendant les essais : un script fautif s'exécuterait à chaque
   démarrage. Utiliser `customrun.sh` (une seule exécution). `permarun.sh` ne s'installe qu'une fois
   l'essai validé.
8. Brancher l'USB pendant qu'un script écrit dans `/home` (deux écrivains sur le même
   système de fichiers).
9. Utiliser `tail -f` dans telnet (bloque la session).
10. Lancer un saut d'`e60boot` avec la **v0.3** : elle a figé la liseuse. Avec la v0.5, le saut
    reste **expérimental** (deux démarrages de noyau réussis) : ne le tenter qu'en acceptant de
    devoir retirer la batterie, et en suivant la procédure de [noyau.md](noyau.md).
11. Copier une clé SSH **privée** sur la liseuse, ou accepter une empreinte d'hôte sans l'avoir
    comparée ([ssh.md](ssh.md)).
12. Exposer la liseuse à Internet (redirection de port dans la box) : le noyau date de 2009.
13. Appeler les ioctls `FBIO_EPD_SPI_WRITE_*` du pilote d'écran : ils **écrivent dans la mémoire flash** du contrôleur
    et pourraient rendre l'écran définitivement inutilisable ([ecran.md](ecran.md#gris--16-niveaux-acceptés-8-montrés)).
14. Relancer MainApp en laissant tourner `wpa_supplicant` ou `udhcpc`, qui tiennent encore le stylet : stylet perdu,
    puis risque d'état D ([affichage.md](affichage.md#pourquoi-quitter-coupe-le-wi-fi-et-ssh)).

## Toujours

- Lancer les scripts de démarrage **en arrière-plan** (`setsid nohup … &`, `trap '' HUP`)
  pour ne jamais bloquer `rcS`.
- Vérifier les **empreintes md5** des fichiers copiés avant d'éjecter.
- Relancer MainApp à la fin de tout essai (le lanceur le fait toujours, même en cas
  d'erreur).
- Garder une voie de retour : `KO_E60_STYLET=0`, et le redémarrage, qui remet tout en
  place (rien n'est modifié en dehors de `/home`).
- Préférer SSH à telnet. Utiliser la console telnet, sans mot de passe, uniquement sur un réseau de
  confiance, et redémarrer ensuite pour la refermer.
- Garder un secours avant de retirer telnet : `Custom/telnet.sh` en place, pour `E60/TELNET_ON`.

## Accès à distance

| | Telnet | SSH (V1.4) |
|---|---|---|
| Authentification | aucune | clé ed25519 ; pas de mot de passe |
| Chiffrement | aucun | oui |
| Droits | root | root |
| Ouvert | jusqu'au redémarrage | 60 min par défaut, sessions ouvertes exceptées |
| Au démarrage | seulement avec `customrun.sh` ou `TELNET_ON` | à chaque démarrage avec `scripts/ssh/permarun.sh`, sauf `E60/SSH_OFF` |

- La fermeture automatique de SSH est vérifiée sur la liseuse avec une durée réduite à 5 min. Une
  mise en veille pourrait suspendre le compte (déduit du code, [ssh.md](ssh.md#réglages-samsung-qui-peuvent-couper-laccès-avant)).
- L'interface Samsung a un réglage d'arrêt automatique du Wi-Fi (« Wi-Fi auto minut Off »), vu à 30 minutes
  sur la liseuse. Le garder est une protection de plus : Wi-Fi coupé, SSH et telnet sont injoignables. Non
  établi : s'il compte l'inactivité ou une durée fixe, et son effet exact sur une session ouverte.
- L'accès USB n'est pas protégé : qui branche la liseuse peut y rétablir telnet.
- En cas de perte ou de doute sur une clé, la retirer (`cle-retirer`) après avoir autorisé la nouvelle.

## En cas de blocage

- Affichage direct : si `arret` répond « afficheur bloque », MainApp n'est volontairement pas relancé. Attendre un peu,
  puis retirer la batterie. Si `demarrer` répond « stylet dans un etat douteux », redémarrer la liseuse avant
  d'ouvrir KOReader ou Notes. Ces deux cas n'ont été vus qu'en machine virtuelle.
- Liseuse figée (boutons et marche/arrêt sans effet) : **retirer la batterie**, puis
  redémarrer normalement. C'est arrivé deux fois (mire avec MainApp actif, saut
  d'`e60boot` v0.3), sans dégât constaté.
- Après un saut d'`e60boot` v0.5 : attendre d'abord 90 s, car le watchdog peut redémarrer la
  liseuse tout seul. Il ne couvre probablement pas tout le démarrage du second noyau : sans
  redémarrage après ce délai, retirer la batterie.
- Après tout redémarrage, telnet est absent : reposer `customrun.sh`, ou créer `E60/TELNET_ON`
  si `scripts/ssh/permarun.sh` est installé. Dans ce dernier cas, SSH est relancé à chaque démarrage.
