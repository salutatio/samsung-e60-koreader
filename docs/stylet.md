# Stylet : pilote `s5p_tsp` et pont `tsp2ev`

*English version: [en/stylet.md](en/stylet.md)*

Le numériseur Hanwang de l'E60 n'est pas un périphérique evdev : il passe par un pilote
propriétaire (`s5pc100_tsp.c`, source GPL Samsung). `tsp2ev` (`src/tsp2ev/tsp2ev.c`,
C sans libc) le lit et produit des événements `input_event` standard dans une FIFO que
KOReader lit comme un écran tactile mono-point.

## Résumé

- Lecture : `/dev/ttySAC2` (UART2) **puis** `/dev/input/s5p_tsp`, `ioctl 3` (type 1 =
  Hanwang) puis `ioctl 5` (crée le thread noyau `ktouchparserd`).
- Enregistrements de 16 octets `{x, y, pression, gomme}` ; `read()` ne bloque jamais.
- Mesures : x 0..600, y 0..800, pression max 1023 ; **repère écran direct** (x vers la
  droite, y vers le bas) : aucune rotation ni miroir nécessaire.
- Sortie `--fifo` : `ABS_X` (0..599), `ABS_Y` (0..799), `ABS_PRESSURE` (0..1023),
  `SYN_REPORT` ; protocole mono-point « legacy » (`handleTouchEvLegacy` côté KOReader).
- Modes : `tsp2ev --verifier` (lecture seule de /proc), `--afficher [s]` (test),
  `--fifo [chemin]` (démon, défaut `/tmp/e60_tsp.fifo`).

## États A et B, dangers

- **État A** : MainApp (ou ses enfants `wpa_supplicant`/`udhcpc`, qui ont hérité de la même
  description de fichier) tient `s5p_tsp`, et `ktouchparserd` tourne.
- **État B** : personne ne tient `ttySAC2`/`s5p_tsp`, pas de `ktouchparserd`.
  **tsp2ev n'ouvre le stylet qu'en état B.**

C'est pour atteindre l'état B que le lanceur **coupe le Wi-Fi** (arrêt de
`udhcpc`/`wpa_supplicant` après MainApp).

---

## Notes détaillées (politique de sécurité)


## Faits du pilote (s5pc100_tsp.c, source GPL Samsung) sur lesquels tout repose
- Données seulement si `/dev/ttySAC2` est ouvert (IRQ demandée à l'ouverture du tty)
  ET si le thread noyau `ktouchparserd` tourne (créé par `ioctl(tsp, 5)` après `ioctl(tsp, 3, &type)`, type 1).
- Ordre d'ouverture de MainApp : ttySAC2 puis s5p_tsp (l'open de s5p_tsp règle l'UART à 19200).
- `read()` ne bloque jamais : enregistrements de 16 octets `{x, y, pr, gomme}`, 0 = file vide.
- **Danger 1** : `open(s5p_tsp)` remet à zéro les files ET réinitialise les têtes de files d'attente
  (casse les autres processus endormis dessus).
- **Danger 2** : le *release* (dernière fermeture d'une description ouverte) appelle toujours
  `end_parser_thread` → `wait_for_completion`. Sans thread : le processus qui ferme reste
  bloqué pour toujours (état D, impossible à tuer). Avec thread : le thread est arrêté (global).
- `ioctl 6` (END_PARSER) : jamais appelé.

## Pourquoi on ne peut pas « partager » le stylet avec un autre détenteur (situation A)
Situation A = MainApp (ou ses enfants wpa_supplicant/udhcpc, qui ont **hérité de la même
description ouverte**) tient s5p_tsp, et ktouchparserd tourne.
- Si tsp2ev ouvre s5p_tsp lui‑même : nouvelle description → reset des files et des files
  d'attente (danger 1), puis à sa fermeture le release **arrête le thread global** ; la fermeture
  ultérieure de wpa_supplicant/udhcpc (dernier détenteur de l'autre description) se fait alors
  sans thread → **blocage en état D**. Ne pas fermer n'aide pas : la fin du processus ferme tout.
- Ouvrir `/proc/PID/fd/11` : sous Linux 2.6.29 cela ré‑ouvre l'inode (nouvelle `struct file`,
  appel de `->open`) → exactement le même problème.
- Récupérer le descripteur existant (SCM_RIGHTS, ptrace) : impossible sans la coopération du
  détenteur, ou trop risqué.
- Lancer un second `ioctl 5` alors qu'un thread existe : comportement inconnu.

## Politique retenue : toujours se ramener à la situation B
Situation B = personne ne tient ttySAC2/s5p_tsp et pas de ktouchparserd.
1. **Le lanceur** (jamais tsp2ev) arrête MainApp, puis udhcpc et wpa_supplicant (SIGTERM, puis -9
   après 5 s). Tant qu'au moins un d'eux tient encore la description de MainApp, le thread tourne ;
   la dernière fermeture (quel que soit l'ordre) l'arrête donc proprement. **Sans danger.**
   Prix : le Wi‑Fi (et telnet) est coupé ; il l'est de toute façon à la relance de MainApp
   (constaté en D2).
2. Le lanceur vérifie l'état B avec `tsp2ev --verifier` (code 0), sinon il abandonne et relance MainApp.
3. `tsp2ev --afficher/--fifo` re‑vérifie lui‑même et **refuse (code 2)** si : MainApp tourne,
   un autre processus tient ttySAC2 ou s5p_tsp, ktouchparserd existe, il a lui‑même hérité d'un
   de ces descripteurs, ou `/root/touch_type.conf` ne vaut pas 1.
4. tsp2ev ouvre ttySAC2 puis s5p_tsp, `ioctl 3` puis `ioctl 5`, et **vérifie dans /proc** que
   ktouchparserd est apparu (1 s, un second essai). Il ne ferme s5p_tsp **que si le thread
   tourne** (re‑vérifié juste avant ; s'il a disparu : nouvel `ioctl 3 + 5`). Sa fermeture arrête
   donc son propre thread proprement, et l'état B est rétabli.
5. Le lanceur arrête tsp2ev (SIGTERM, **jamais kill -9**) **avant** de relancer MainApp, puis
   relance MainApp, qui recrée son propre état (thread compris). Les wpa_supplicant/udhcpc lancés
   plus tard depuis MainApp sont de nouveaux processus : aucun problème.
6. Si `ioctl 5` ne crée jamais de thread (cas imprévu) : tsp2ev reste en attente (état S) en
   ignorant SIGTERM plutôt que de sortir et de se bloquer en état D ; message dans le journal ;
   il faut redémarrer la liseuse.

### Signaux
SIGTERM/SIGINT/SIGQUIT/SIGHUP/SIGPIPE sont **bloqués dès le démarrage** (donc pendant toute la
phase open → ioctl 5) et le restent ; la boucle sonde `rt_sigpending` toutes les ~15 ms.
Pas de gestionnaire de signal (donc pas de trampoline sigreturn, pas d'EINTR) : équivalent à
« le gestionnaire met un drapeau », en plus simple. SIGTERM/INT/QUIT → arrêt propre ; SIGHUP
ignoré ; SIGPIPE → EPIPE. SIGKILL ne peut pas être bloqué : `kill -9` après le démarrage du thread
est en principe sans danger (le release arrête le thread), mais pendant la fraction de seconde
entre l'open de s5p_tsp et l'ioctl 5 il laisserait le processus en état D → ne jamais l'utiliser.

## Traduction (mode --fifo)
- `struct input_event` 16 octets (timeval 32 bits + type + code + value), horodatage
  `gettimeofday`, délais calculés avec `CLOCK_MONOTONIC` (insensible aux changements de date).
- pr > 0 : `ABS_X` (borné 0..599), `ABS_Y` (0..799), `ABS_PRESSURE` (1..1023), seulement les
  valeurs qui changent, puis `SYN_REPORT`. Survol (pr = 0 sans contact) ignoré. Gomme (0/4) ignorée
  (affichée par --afficher).
- pr = 0 après contact → `ABS_PRESSURE 0` + `SYN`.
- Relâchement synthétique si contact et file vide depuis ≥ 100 ms (pen‑up perdu quand le pilote
  EPD vide les files après un rafraîchissement complet), ou si un nouveau point arrive plus de
  100 ms après le précédent.
- FIFO : `mknod S_IFIFO 0600` (une ancienne FIFO est supprimée, un fichier ordinaire est refusé),
  ouverte `O_RDWR|O_NONBLOCK` (jamais de blocage ni de SIGPIPE), écritures par lots ≤ 4096 octets
  (atomiques), lot jeté si EAGAIN. À l'arrêt : fermeture des périphériques, de la FIFO, unlink.

## Proposition initiale pour lancer_koreader.sh (depuis intégrée, voir koreader-port/E60/lancer_koreader.sh)
```sh
# après l'arrêt de MainApp, avant KOReader :
for p in $(pidof udhcpc) $(pidof wpa_supplicant); do kill $p; done   # Wi-Fi coupé
sleep 2
if /home/E60/tsp2ev --verifier >/dev/null; then
    /home/E60/tsp2ev --fifo /tmp/e60_tsp.fifo 2>>"$LOG" &
    TSP_PID=$!
else
    log "stylet non libre : KOReader sans stylet"; TSP_PID=""
fi
# ... KOReader (lit /tmp/e60_tsp.fifo) ...
# après KOReader, AVANT relaunch_mainapp :
if [ -n "$TSP_PID" ]; then
    kill -TERM $TSP_PID; i=0
    while kill -0 $TSP_PID 2>/dev/null && [ $i -lt 10 ]; do sleep 1; i=$((i+1)); done
    kill -0 $TSP_PID 2>/dev/null && log "tsp2ev ne s'arrete pas (pas de kill -9)"
fi
relaunch_mainapp
```

## Points vérifiés depuis sur l'appareil (test C3, 22/12/2026)

Tous les points ci-dessous ont été confirmés : thread créé et arrêté proprement, plages
x/y/pr et orientation relevées, MainApp relancé reprend le stylet (état A), aucun autre
détenteur. Liste d'origine :
- Que BEGIN_PARSER crée bien `ktouchparserd` de façon synchrone avec un tty ouvert par nous seuls,
  et que la fermeture de notre s5p_tsp le fasse disparaître (tsp2ev l'affiche : « arrêté (attendu) »).
- Fréquence d'échantillonnage du numériseur pendant un appui immobile : si elle est < 10 Hz, le
  délai de 100 ms produirait de faux relâchements (la colonne t_ms de --afficher permet de le voir).
- Plages réelles de x/y/pr et orientation (coins touchés pendant le test).
- Comportement de MainApp relancé après notre passage (attendu : identique à après KOReader).
- Absence d'autre détenteur que MainApp/wpa_supplicant/udhcpc (sinon --verifier le montre et le
  script abandonne sans rien tuer d'autre).

## Différences de la version actuelle (V0) par rapport aux notes ci-dessus

- Horodatage des événements : `CLOCK_MONOTONIC` (au lieu de `gettimeofday`), ce que
  KOReader attend pour la reconnaissance des gestes ; insensible aux changements de date.
- Côté KOReader (`samsunge60/device.lua`) : FIFO ouverte en `O_RDWR|O_NONBLOCK`
  (jamais d'EOF si tsp2ev redémarre), événements anciens jetés à l'ouverture ; sans FIFO,
  KOReader démarre avec les boutons seuls (`isTouchDevice` désactivé).

## Variante `tsp2ev_notes` (V1.3)

`src/tsp2ev_notes/tsp2ev_notes.c` dérive de `tsp2ev.c` pour l'application Notes
([notes.md](notes.md)). La politique de sécurité est inchangée. Deux options s'ajoutent, **après** le
chemin de la FIFO ; sans elles, le comportement est celui de `tsp2ev` :

- `--gomme` : signale le bout gomme du stylet (champ `gomme` non nul) par `EV_KEY`
  `BTN_TOOL_RUBBER` (0x141) à 1 ou 0, avant le contact. Un changement de bout pendant le contact
  produit d'abord un relâchement.
- `--periode MS` : attente entre deux lectures à vide, de 1 à 50 ms (défaut 15 ; Notes utilise 5).

```sh
tsp2ev_notes --fifo /tmp/e60_tsp.fifo --gomme --periode 5
```

État : la gomme est vérifiée par le test unitaire et la chaîne simulée `tsp2ev_notes` → `notes_e60`.
Sur l'appareil, l'écriture passe par ce programme et fonctionne ; l'effacement avec le bout
gomme est **confirmé** (23 décembre 2026, annoncé par l'utilisateur). KOReader garde `tsp2ev`, qui ignore la gomme.

Construction : `sh src/tsp2ev_notes/build.sh`, md5 attendu `adffa0c999b34b6fabb00f63e3451ca1`.
