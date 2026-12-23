# Console telnet (sans flasher)

*English version: [en/telnet.md](en/telnet.md)*

> Depuis la V1.4, telnet est remplacé par **SSH** ([ssh.md](ssh.md)). Il ne sert plus qu'à installer
> SSH et de secours. Ce document décrit aussi le mécanisme de démarrage, commun aux deux.

## Le point d'accroche : modification « bohwaz »

Le firmware de la liseuse (1002.0) comporte déjà la modification communautaire
« bohwaz ». Dans `/etc/init.d/rcS`, elle :

- monte `devpts` (nécessaire à `telnetd`) ;
- exécute `/home/Custom/permarun.sh` **à chaque démarrage** s'il existe ;
- exécute `/home/Custom/customrun.sh` **une seule fois** : il est d'abord renommé
  `customrun-AAAA-MM-JJ-HH-MM-SS.sh`, puis lancé (en root).

Pour telnet, le projet n'utilise **que `customrun.sh`** (`permarun.sh` sert au menu et
à SSH, voir [menu.md](menu.md) ; seule exception : `TELNET_ON`, ci-dessous) : si un script pose problème, il disparaît au
démarrage suivant. Il faut donc **reposer `customrun.sh`** (par USB) avant chaque
redémarrage où l'on veut telnet.

### D'où vient cette modification

Du firmware **FoxFirmware v2.1** (2011) du projet communautaire [e60-open](https://code.google.com/archive/p/e60-open), fichier `E60FR-CP.bin`,
47 559 868 octets, md5 `73d11c665d959aee4b259a74f5e10656`. La liseuse de ce projet l'avait reçu bien avant.
Vérifié : le `/etc/init.d/rcS` extrait de cette image est identique, ligne pour ligne, à celui de la liseuse (80 lignes,
hors lignes vides et espaces).

- Ce firmware **n'est pas fourni ici** : il contient des programmes de Samsung. Le fichier et la notice d'origine sont
  dans l'archive e60-open (pages « Firmwaresdisponibles », « UpgradeProcedure » et « RecoveryMode »).
- Ses auteurs le donnent **aux risques de l'utilisateur**. Un flash raté ou interrompu peut rendre la liseuse inutilisable.
  Ils conseillent d'avoir d'abord le firmware officiel de Samsung prêt pour le mode de secours.
- Il est fait pour la version **européenne** (l'en-tête du fichier est propre à la région).
- **L'installation de ce firmware n'a pas été refaite ni essayée pendant ce projet.**
- Si la liseuse exécute déjà `customrun.sh`, il n'y a **rien à flasher**.

## Les scripts (`scripts/Custom/`)

- `customrun.sh` : lance `telnet.sh` détaché (`setsid nohup … &`) et rend la main tout de
  suite, pour ne jamais bloquer le démarrage.
- `telnet.sh` (v4) : démarre `telnetd -l /bin/sh -p 23` sur toutes les interfaces (le
  Wi-Fi peut se connecter plus tard), le surveille pendant 60 min (relance s'il s'arrête),
  note l'état du réseau dans `/tmp/telnet_info.txt`. Il se recopie dans `/tmp` et tourne de
  là : la v3, lancée depuis `/home`, le gardait occupé pendant 60 min, et la liseuse ne pouvait
  plus le démonter pour partager son disque USB (cause vérifiée sur la liseuse).

Les processus lancés depuis `rcS` reçoivent SIGHUP à la fin de `rcS` : d'où
`setsid nohup` et `trap '' HUP`.

Empreintes : `customrun.sh` `61198f0d2dc0fd6b6f8c502cb8e6bb7a`,
`telnet.sh` `6c118cc5fed164dc7d5a36bc4fb193cf`.

`customrun_ssh.sh` (`973e50431e842e027d03f8b5eef18ce1`), à copier sous le nom `customrun.sh`, lance
telnet **et** SSH.

`telnet.sh` ne ferme pas telnet au bout de 60 min : seule sa surveillance cesse. La console reste
ouverte jusqu'au redémarrage.

## Utilisation

1. Copier les deux fichiers dans `Custom/` sur le disque USB de la liseuse.
2. Éjecter, redémarrer, activer le Wi-Fi dans l'interface Samsung.
3. Depuis l'ordinateur : `telnet <IP_DE_LA_LISEUSE>` (adresse visible dans
   la box).

> **Attention** : console root **sans mot de passe**. À n'utiliser que sur un réseau
> domestique de confiance. Elle disparaît au redémarrage suivant (sauf si `customrun.sh`
> est reposé).

## Retour de telnet après le passage à SSH

Avec `scripts/ssh/permarun.sh`, telnet n'est plus lancé. Pour le retrouver, par USB :

1. créer le fichier vide `E60/TELNET_ON`, éjecter, redémarrer une seule fois : telnet revient pour ce
   démarrage et le fichier est effacé (validé sur la liseuse) ;
2. ou reposer `Custom/customrun.sh`, comme plus haut.

Redémarrer ensuite pour refermer telnet.

## Remarques

- Lancer KOReader coupe le Wi-Fi, donc la session telnet : la commande de lancement
  utilise `setsid nohup … &` pour survivre à cette coupure.
- Après KOReader, réactiver le Wi-Fi dans l'interface Samsung : `telnetd` tourne toujours.
- Relancer MainApp à la main coupe aussi le Wi-Fi (constaté).
- Pas de `tail -f` en telnet (bloque la session).

## Autre accès utilisé au début : le mode de secours

Le mode de secours de la liseuse exécute un script `additionalcmd.sh` présent sur la
carte microSD, en root. Il a servi à collecter des informations en lecture seule au tout
début du projet ; il n'est plus nécessaire pour la V0.
