# Branchement USB

*English version: [en/usb.md](en/usb.md)*

La mémoire interne (`/home`) apparaît sur l'ordinateur comme un disque, « NO NAME ». Il arrive qu'il
n'apparaisse pas, par exemple quand la liseuse a pris l'ordinateur pour un chargeur.

## Règle pratique

1. **Couper le Wi-Fi** de la liseuse.
2. Brancher le câble **d'un geste franc**.
3. Si le disque n'apparaît pas en 20 s : **débrancher, attendre 10 s, recommencer**. Laisser le câble
   branché ne sert à rien si la liseuse a cru voir un chargeur Samsung.
4. Si cela ne suffit pas : redémarrage complet (appui long).

Ne pas brancher pendant qu'un script écrit dans `/home`. Toujours éjecter avant de débrancher.

## Ce que fait le noyau

Lu dans les sources GPL de Samsung (`drivers/usb/gadget/mod_usb.c`). Au branchement, le pilote active
l'USB et laisse **600 ms** à l'ordinateur pour se manifester, puis choisit un état :

| `usb_state` | Signification | Suite |
|---|---|---|
| 0 | débranché | — |
| 1 | ordinateur | constaté : `/home` est démonté, puis partagé comme disque |
| 2 | chargeur Samsung | **USB coupé jusqu'au débranchement**, sans nouvel essai |
| 3 | autre chargeur | l'USB reste actif ; quelques vérifications suivent, toutes les 3 s |

Si l'ordinateur ne s'est pas manifesté à temps, c'est l'état d'une broche (GPH1(0)) qui départage les
états 2 et 3. L'état se lit depuis une console :

```sh
cat /sys/module/mod_usb/parameters/usb_state
```

Constaté sur la liseuse : un Mac pris pour un chargeur (état 2) l'est resté plus de 2 min, câble
branché ; débranché puis rebranché, il a été reconnu (état 1) et le disque a été partagé.

## Essais avec et sans SSH

Cinq branchements dans chaque cas, résultats annoncés, sans relevé automatique :

| Série | Disque apparu |
|---|---|
| sans SSH ni telnet | 4 sur 5 |
| avec SSH actif | 4 sur 5 |

Pas d'écart visible, mais l'échantillon est petit : il ne prouve pas l'absence de tout effet. En
émulation, `/home` peut être démonté avec SSH actif et une session ouverte ([ssh.md](ssh.md)).

## Ce qui reste incertain

- **Rôle du Wi-Fi** : à l'usage, le premier branchement réussit mieux Wi-Fi coupé. C'est plausible,
  **pas prouvé** : un branchement a aussi réussi Wi-Fi encore actif.
- **Un cas inexpliqué** : la liseuse avait démonté `/home` et partageait son disque (état 1), mais le Mac
  ne le voyait pas. Le disque est revenu après un redémarrage complet.

Autre cause, corrigée en V1.2.1 : `telnet.sh` v3, lancé depuis `/home`, empêchait de le démonter
([telnet.md](telnet.md)).
