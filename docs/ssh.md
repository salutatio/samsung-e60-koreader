# Accès SSH par clé (V1.4)

*English version: [en/ssh.md](en/ssh.md)*

Remplace la console telnet, qui n'a pas de mot de passe. Le serveur est
[Dropbear](https://matt.ucc.asn.au/dropbear/dropbear.html) 2026.95, compilé en statique avec
[musl](https://musl.libc.org/) 1.2.4. Rien n'est flashé : tout est dans `/home`, plus un petit
dossier `/root/ssh_e60` pour les clés.

- Connexion **par clé ed25519 seulement** ; aucun mot de passe n'est accepté.
- Sans clé autorisée valide, le serveur **ne démarre pas**.
- Le port 22 se ferme **60 min** après le démarrage ; une session ouverte continue.
- Le serveur tourne depuis `/tmp`, donc sans occuper `/home` (disque USB).

Dans ce document, `ADRESSE_LISEUSE` est l'adresse de la liseuse, visible dans la box, et « le Mac »
l'ordinateur. Sous Linux, les chemins du disque USB, `md5 -q`, `diskutil` et `UseKeychain` changent.

## Fichiers

| Fichier (dépôt) | Sur la liseuse | Rôle |
|---|---|---|
| `koreader-port/E60/ssh.sh` | `/home/E60/ssh.sh` | service et gestion des clés |
| `src/ssh/` → `dropbear` | `/home/E60/ssh/dropbear` | serveur, générateur de clé et `scp` en un seul binaire, **à compiler** |
| `scripts/Custom/customrun_ssh.sh` | `/home/Custom/customrun.sh` | premier essai et **secours** : telnet et SSH, une seule fois |
| `scripts/Custom/telnet.sh` | `/home/Custom/telnet.sh` | console telnet, inchangée ([telnet.md](telnet.md)) |
| `scripts/ssh/permarun.sh` | `/home/Custom/permarun.sh` | à chaque démarrage : menu et SSH, sans telnet |
| `scripts/ssh/arreter_telnet.sh` | `/home/E60/arreter_telnet.sh` | arrête telnet, depuis une session SSH seulement |
| `scripts/ssh/installer.sh` | — | installe les deux précédents depuis le Mac, par SSH |

Les fichiers créés sur la liseuse :

- `/root/ssh_e60/` : clés autorisées, clé d'hôte, graine de hasard. Jamais dans `/home`, visible par USB.
- `/tmp/ssh_info.txt` : journal. `/tmp/ssh.sh` : copie active du script.

## Construire dropbear

Les deux archives de sources ne sont pas dans le dépôt. Les placer dans `src/ssh/` :

| Fichier attendu | Site officiel | sha256 |
|---|---|---|
| `musl-1.2.4.tar.gz` | <https://musl.libc.org/releases/musl-1.2.4.tar.gz> | `7a35eae33d5372a7c0da1188de798726f68825513b7ae3ebe97aaaa52114f039` |
| `dropbear-2026.95.tar.gz` | <https://matt.ucc.asn.au/dropbear/dropbear.html> | `6a12cac77d442e024445d2d3fb0537d37b9130aced3f92c4c5172be00deabdb8` |

**Dropbear : l'archive attendue n'est pas un fichier à télécharger tel quel.** Elle a été tirée du
dépôt GitHub officiel, à l'étiquette de la version. D'après le script de publication de Dropbear,
le site distribue un `.tar.bz2`, dont l'empreinte est forcément différente ; l'archive que GitHub
génère pour l'étiquette a le même contenu, mais pas la même empreinte. Pour obtenir le fichier exact :

```sh
git clone --depth 1 -b DROPBEAR_2026.95 https://github.com/mkj/dropbear /tmp/dropbear
git -C /tmp/dropbear archive --format=tar --prefix=dropbear-2026.95/ DROPBEAR_2026.95 \
  | gzip -9n > src/ssh/dropbear-2026.95.tar.gz
```

Cette recette a redonné l'empreinte ci-dessus (étiquette au commit
`c83774d6d8271172def0d430af521b4605133e0d`). Avec une autre version de `git` ou de `gzip`, l'empreinte
pourrait différer pour un contenu identique.

**Vérifications non faites** : les deux sites officiels étaient injoignables depuis la machine de
préparation. L'archive musl vient du dépôt d'Ubuntu (`musl_1.2.4.orig.tar.gz`) ; elle n'a pas été
comparée à celle de musl.libc.org.

Puis, avec `arm-linux-gnueabi-gcc` 13.3.0 (Ubuntu 24.04), `make` et `patch` :

```sh
sh src/ssh/build.sh
# attendu : be3bc4c81570bbaf437cbc4334a63d97  E60/ssh/dropbear
```

Le binaire est écrit dans `koreader-port/E60/ssh/dropbear` et son empreinte est reportée dans
`ssh.sh` (`MD5_ATTENDU`), qui refuse tout autre binaire. Avec le même compilateur, `ssh.sh` reste
inchangé (`76533a00fcf1f37a1b0a30a926626b1c`). Avec un autre, l'empreinte peut changer : `build.sh`
le signale, et il faut alors installer ensemble le nouveau binaire et le nouveau `ssh.sh`.

`e60.patch` modifie Dropbear sur trois points :

- un seul compte, `root`, défini dans le programme : `/etc/passwd` n'a pas de ligne root sur la
  liseuse, et le Dropbear d'origine refuse alors la console interactive (d'après son code) ;
- `/tmp` (droits 1777) est admis comme dossier parent des clés ;
- les programmes d'une session s'arrêtent quand elle est coupée.

`localoptions.h` retire les mots de passe, les redirections de ports, X11, l'agent et SFTP.

## Installation

Prérequis : la console telnet fonctionne ([telnet.md](telnet.md)). Elle sert à autoriser la première
clé et à lire l'empreinte ; elle est retirée à la fin.

### 1. Créer la clé sur le Mac

```sh
ssh-keygen -t ed25519 -C e60 -f ~/.ssh/e60_ed25519
```

Choisir une phrase secrète. La clé privée (`e60_ed25519`) ne quitte **jamais** le Mac ; seul
`e60_ed25519.pub` est copié.

### 2. Copier par USB

Liseuse branchée ([usb.md](usb.md)), depuis la racine du dépôt :

```sh
V="/Volumes/NO NAME"
mkdir -p "$V/E60/ssh" "$V/Custom"
cp koreader-port/E60/ssh.sh "$V/E60/"
cp koreader-port/E60/ssh/dropbear "$V/E60/ssh/"
cp ~/.ssh/e60_ed25519.pub "$V/E60/ssh/mac.pub"
cp scripts/Custom/telnet.sh "$V/Custom/"
cp scripts/Custom/customrun_ssh.sh "$V/Custom/customrun.sh"
find "$V/E60" "$V/Custom" -name '._*' -delete
md5 -q "$V/E60/ssh.sh" "$V/E60/ssh/dropbear" "$V/Custom/customrun.sh" "$V/Custom/telnet.sh"
sync; diskutil eject "$V"
```

Empreintes attendues, dans l'ordre :

```
76533a00fcf1f37a1b0a30a926626b1c
be3bc4c81570bbaf437cbc4334a63d97
973e50431e842e027d03f8b5eef18ce1
6c118cc5fed164dc7d5a36bc4fb193cf
```

Redémarrer la liseuse (appui long), puis activer le Wi-Fi.

### 3. Autoriser la clé, depuis telnet

```sh
sh /home/E60/ssh.sh cle-ajouter /home/E60/ssh/mac.pub
sh /home/E60/ssh.sh
cat /tmp/ssh_info.txt
```

L'empreinte affichée par `cle-ajouter` doit être celle de `ssh-keygen -lf ~/.ssh/e60_ed25519.pub`
sur le Mac. Un fichier de clé privée déposé par erreur est refusé.

### 4. Attendre le hasard (premier démarrage seulement)

La clé d'hôte n'est créée qu'une fois que le noyau a réuni assez de hasard. **Appuyer sur les boutons**
de la liseuse aide. Environ **5 min** ont été constatées ; le script abandonne au bout de
10 min, et il suffit alors de le relancer. Le journal doit indiquer « dropbear lance ».

### 5. Noter l'empreinte de la liseuse

```sh
sh /tmp/ssh.sh empreinte
```

Noter la ligne `SHA256:…`, à comparer à l'étape 7.

### 6. Nom court dans `~/.ssh/config`

```
Host e60
  HostName ADRESSE_LISEUSE
  User root
  IdentityFile ~/.ssh/e60_ed25519
  IdentitiesOnly yes
  IgnoreUnknown UseKeychain
  UseKeychain yes
  AddKeysToAgent yes
  HostKeyAlias e60
  HostKeyAlgorithms ssh-ed25519
  StrictHostKeyChecking ask
  PasswordAuthentication no
  KbdInteractiveAuthentication no
  ServerAliveInterval 30
```

`UseKeychain` garde la phrase secrète dans le trousseau de macOS. `IgnoreUnknown`, placé avant, évite
une erreur avec un client ssh qui ne connaît pas cette option. Puis `chmod 600 ~/.ssh/config`.

Charger la clé avant la première connexion (la liseuse ne laisse que 60 s pour s'authentifier, saisie
de la phrase secrète comprise) :

```sh
ssh-add --apple-use-keychain ~/.ssh/e60_ed25519    # ailleurs que sur macOS : ssh-add ~/.ssh/e60_ed25519
```

### 7. Première connexion

```sh
ssh e60 'uname -a; id -u'
```

Répondre `yes` **seulement** si l'empreinte affichée est celle notée à l'étape 5.

### 8. Rendre SSH permanent et retirer telnet

À faire une fois SSH éprouvé. Conditions : le menu permanent est installé
([menu.md](menu.md#phase-2--menu-permanent-après-validation-de-la-phase-1)), le câble est débranché et
le Wi-Fi allumé.

```sh
zsh scripts/ssh/installer.sh
```

Le script vérifie les empreintes, sauvegarde l'ancien `permarun.sh` dans
`~/Documents/E60_permarun_avant`, installe `permarun.sh` (`da896485dd8f4e28f2e022b320857262`) et
`arreter_telnet.sh` (`2ea90eb680f9854d709fd876b744691f`), les relit, puis arrête telnet. Il s'arrête
sans rien changer si le lanceur en place n'est ni celui de la phase 2 du menu
(`092e8397b546e42a89d72afec0cb427d`), ni déjà le nouveau.

Garder `Custom/telnet.sh` sur la liseuse : c'est le secours. Un message de `arreter_telnet.sh` cite
`APRES_VALIDATION/Custom/permarun.sh`, ancien nom de `scripts/ssh/permarun.sh`.

## Utilisation

```sh
ssh e60                              # console interactive ; « exit » pour sortir
ssh e60 'sh /tmp/ssh.sh etat'        # port ouvert, et pour combien de temps
scp -O fichier e60:/tmp/             # vers la liseuse
scp -O e60:/tmp/ssh_info.txt .       # depuis la liseuse
```

**`-O` est obligatoire** : sans lui, le `scp` actuel passe par SFTP, absent ici. Ne pas copier dans
`/home` pendant que le câble USB est branché.

### Durée de 60 min

- Passé ce délai, plus aucune connexion nouvelle ; les sessions ouvertes continuent.
- Autre durée : écrire un nombre de minutes dans `E60/ssh/DUREE` (`0` = jusqu'à l'extinction).
- Repartir pour 60 min depuis une session ouverte : `sh /tmp/ssh.sh arret ; sh /tmp/ssh.sh`.
- Sans session ouverte : redémarrer la liseuse.
- Pour voir la fermeture sans attendre une heure :
  `ssh e60 'sh /tmp/ssh.sh arret; sh /tmp/ssh.sh demarrer 5'`, puis réessayer après 6 min.

### Réglages Samsung qui peuvent couper l'accès avant

Dans les Paramètres de l'interface Samsung :

| Réglage | Effet | Désactivable |
|---|---|---|
| « Wi-Fi auto minut Off » | arrêt automatique du Wi-Fi, vu à **30 minutes** | oui |
| « Mise hors tens. auto » | extinction automatique | oui |
| « Program. veille » | mise en veille, vue à **30 minutes** | non, d'après ce qui a été constaté dans le menu |

Wi-Fi coupé ou liseuse en veille, SSH peut être injoignable même si ses 60 min ne sont pas écoulées ; le
symptôme attendu est « timed out ». Pour une longue séance, ou pour observer la fermeture à 60 min :

- désactiver ou allonger les deux premiers réglages, ou rallumer le Wi-Fi juste avant ;
- contre la veille, appuyer de temps en temps sur un bouton (effet sur sa minuterie **non mesuré**).

Sinon, garder l'arrêt automatique du Wi-Fi est une protection de plus. **Non établi** : si ce réglage
compte l'inactivité ou une durée fixe, et l'effet exact d'une coupure ou d'une veille sur une session
ouverte.

**Veille et compte des 60 min** (déduit du code, **non observé sur la liseuse**) : `ssh.sh` compare
`/proc/uptime` à une heure de fin calculée au démarrage. D'après les sources du noyau 2.6.29.4, cette
valeur n'avance pas pendant une vraie suspension sur cette liseuse. La veille suspendrait donc le
compte : au réveil, le port resterait ouvert pour le temps restant, soit plus de 60 min après le démarrage
à l'horloge. Si la veille Samsung ne suspend pas vraiment le noyau, le compte continue normalement.

### Clés

```sh
scp -O autre.pub e60:/tmp/ && ssh e60 'sh /tmp/ssh.sh cle-ajouter /tmp/autre.pub'
ssh e60 'sh /tmp/ssh.sh cle-lister'
ssh e60 'sh /tmp/ssh.sh cle-retirer NUMERO'
```

Chaque ordinateur a sa propre clé. Avant d'en retirer une, vérifier que la nouvelle marche, et garder
une session ouverte pendant l'opération. La dernière clé ne peut pas être retirée ainsi.

### Désactiver SSH

Créer le fichier vide `E60/SSH_OFF` sur le disque USB, éjecter, redémarrer. Le supprimer pour réactiver.

## Si SSH ne répond plus : deux secours par USB

1. **`TELNET_ON`** : créer le fichier vide `E60/TELNET_ON`, éjecter, redémarrer **une seule fois**.
   Telnet revient pour ce démarrage-là et le fichier est effacé. Il faut `scripts/ssh/permarun.sh` en place.
2. **`customrun.sh`** : copier `scripts/Custom/customrun_ssh.sh` sous le nom `Custom/customrun.sh`,
   éjecter, redémarrer. Telnet et SSH sont lancés une fois, sans dépendre de `permarun.sh`.

Telnet reste alors ouvert, sans mot de passe, jusqu'au redémarrage suivant.

## Dépannage

| Message ou symptôme | Cause habituelle | Que faire |
|---|---|---|
| `Connection refused` | serveur arrêté, ou 60 min passées | redémarrer la liseuse ; au premier démarrage, attendre le hasard |
| `Operation timed out` | câble USB branché, ou Wi-Fi coupé (y compris par « Wi-Fi auto minut Off » ou la veille) | débrancher, réveiller la liseuse, rallumer le Wi-Fi ; vérifier l'adresse dans la box |
| `Timeout before auth` (journal de la liseuse), connexion fermée | plus de 60 s pour saisir la phrase secrète | charger la clé avec `ssh-add`, puis recommencer |
| `Permission denied (publickey)` | clé absente de l'agent, ou non autorisée | `ssh-add -l`, puis `ssh-add` ; sinon `cle-lister` depuis telnet |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | clé d'hôte différente de celle connue | **ne pas continuer** ; relire l'empreinte par telnet ; si la clé a vraiment été recréée : `ssh-keygen -R e60` |
| `scp: Connection closed` | `-O` oublié | `scp -O` |
| « absent ou abime » dans le journal | `dropbear` manquant ou différent de celui attendu | recopier `dropbear` et `ssh.sh` ensemble |

## Limites

- Dès que la clé est acceptée, l'accès est **root**, sans restriction.
- Les clés sont en clair dans `/root/ssh_e60`. Qui a l'appareil en main peut le modifier, et l'accès USB
  suffit à relancer telnet.
- Noyau de 2009 : à réserver à un réseau domestique, **jamais** exposé à Internet.
- Pas de SFTP, ni de redirection de ports.
- KOReader et Notes coupent le Wi-Fi, donc SSH ; le réactiver ensuite dans l'interface Samsung. L'affichage direct
  le garde, mais le coupe quand on le quitte ([affichage.md](affichage.md#pourquoi-quitter-coupe-le-wi-fi-et-ssh)).

## État des essais

### Sur la liseuse (22 et 23 décembre 2026)

| Essai | Résultat |
|---|---|
| Sans clé autorisée : le serveur refuse de démarrer | ✅ |
| Création de la clé d'hôte | ✅ en 5 min environ |
| Connexion par clé, commande à distance, `scp -O` | ✅ |
| Client sans clé : refusé | ✅ `Permission denied (publickey)` |
| Console interactive, sans ligne root dans `/etc/passwd` | ✅ |
| Clés conservées au redémarrage | ✅ |
| `permarun.sh` sans telnet, après redémarrage : port 22 ouvert, port 23 fermé | ✅ |
| Menu à trois choix affiché avec ce même `permarun.sh` | ✅ |
| `TELNET_ON` : telnet revient une fois, fichier effacé | ✅ au second essai ; le premier n'était pas concluant (nombre de redémarrages incertain) |
| Fermeture automatique du port, durée réduite à 5 min (`demarrer 5`) | ✅ liseuse joignable, ports 22 et 23 fermés |
| Même fermeture après les 60 min habituelles | non attendue ; seule la durée change |
| Effet de la veille et de l'arrêt automatique du Wi-Fi | pas mesuré |

### En émulation

`tests/ssh/` démarre un noyau 2.6.29.4 vanilla dans `qemu-system-arm`, avec le BusyBox et la glibc de la
liseuse, et s'y connecte avec un vrai client OpenSSH. **64 essais réussis sur 64**
([resultats_essais.txt](../tests/ssh/resultats_essais.txt)), dont la fermeture du port avec une durée
réduite à 1 min. Installateur : **9 sur 9**, avec un redémarrage simulé, donc sans le vrai `rcS`
([resultats_installateur.txt](../tests/ssh/resultats_installateur.txt)).

Non essayés : deux échanges de clés que le client de la machine d'essai ne connaît pas
(`mlkem768x25519-sha256` et `sntrup761x25519-sha512`).

Non reproduits : le Wi-Fi, la veille, la partition RFS (remplacée par vfat), l'USB et le hasard des boutons
(ajouté par un petit programme, `ajout_hasard`).

Pour les rejouer, il faut `qemu-system-arm`, `busybox`, `expect`, `zsh`, Python 3, un client OpenSSH et la
racine du firmware de **sa** liseuse (non fournie) :

```sh
# noyau : linux-2.6.29.4 vanilla, avec les deux correctifs et la configuration du dépôt
#   src/noyau/e60boot/tests/gcc13_vanilla_2.6.29.4.patch
#   tests/ssh/noyau_essai_reseau.patch
#   tests/ssh/noyau_essai.config  (à copier sous le nom .config)
sh src/ssh/build.sh
arm-linux-gnueabi-gcc -static -Os -o tests/ssh/ajout_hasard tests/ssh/ajout_hasard.c
sh tests/ssh/construire_initrd.sh RACINE tests/ssh/ajout_hasard /tmp/initrd.gz
mkdir -p /tmp/essais
python3 tests/ssh/essais.py zImage /tmp/initrd.gz /tmp/essais
python3 tests/ssh/essai_installateur.py zImage /tmp/initrd.gz /tmp/essais
```

Les essais utilisent les ports locaux 2222 et 2323 : une seule machine virtuelle à la fois.
`tests/ssh/appels_systeme.py` compare les appels système du binaire à la table du noyau 2.6.29.4.

## Licences

Dropbear est sous licence de type MIT, avec des parties sous d'autres licences permissives : texte dans
[src/ssh/LICENSE.dropbear](../src/ssh/LICENSE.dropbear). musl est sous licence MIT :
[src/ssh/LICENSE.musl](../src/ssh/LICENSE.musl). Qui distribue le binaire doit y joindre ces textes.
`e60.patch` suit la licence de Dropbear. `tests/ssh/noyau_essai_reseau.patch` modifie le noyau Linux : GPL-2.0.
