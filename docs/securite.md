# Règles de sécurité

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
   démarrage. Utiliser `customrun.sh` (une seule exécution).
8. Brancher l'USB pendant qu'un script écrit dans `/home` (deux écrivains sur le même
   système de fichiers).
9. Utiliser `tail -f` dans telnet (bloque la session).
10. Lancer un saut d'`e60boot` avec la **v0.3** : elle a figé la liseuse. Avec la v0.5, le saut
    reste **expérimental** (un seul démarrage de noyau réussi) : ne le tenter qu'en acceptant de
    devoir retirer la batterie, et en suivant la procédure de [noyau.md](noyau.md).

## Toujours

- Lancer les scripts de démarrage **en arrière-plan** (`setsid nohup … &`, `trap '' HUP`)
  pour ne jamais bloquer `rcS`.
- Vérifier les **empreintes md5** des fichiers copiés avant d'éjecter.
- Relancer MainApp à la fin de tout essai (le lanceur le fait toujours, même en cas
  d'erreur).
- Garder une voie de retour : `KO_E60_STYLET=0`, et le redémarrage, qui remet tout en
  place (rien n'est modifié en dehors de `/home`).
- Utiliser la console telnet sans mot de passe uniquement sur un réseau de confiance.

## En cas de blocage

- Liseuse figée (boutons et marche/arrêt sans effet) : **retirer la batterie**, puis
  redémarrer normalement. C'est arrivé deux fois (mire avec MainApp actif, saut
  d'`e60boot` v0.3), sans dégât constaté.
- Après un saut d'`e60boot` v0.5 : attendre d'abord 90 s, car le watchdog peut redémarrer la
  liseuse tout seul. Il ne couvre probablement pas tout le démarrage du second noyau : sans
  redémarrage après ce délai, retirer la batterie.
- Après tout redémarrage, `customrun.sh` doit être reposé pour retrouver telnet.
