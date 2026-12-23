# Date et heure : correction de l'horloge RTC

*English version: [en/date.md](en/date.md)*

## Symptôme

La date système (`date`) était en **2015** après chaque redémarrage, alors que
l'interface Samsung affichait une date correcte (réglée à la main). Gênant pour les
journaux, les fichiers et l'horloge de KOReader.

## Cause

- L'horloge matérielle (RTC) contenait une date de 2015.
- Le réglage manuel de la date dans l'interface Samsung **ne modifie pas la RTC** :
  MainApp garde **son propre décalage** par rapport à l'heure système.

## Correctif (une fois, depuis telnet)

```sh
date -s "AAAA-MM-JJ HH:MM:SS"   # heure UTC actuelle
hwclock -w -u                   # écrit l'heure système dans la RTC (en UTC)
```

Vérification :

```sh
date; hwclock -r -u; head -n 2 /proc/driver/rtc
```

Les trois doivent donner la même date et heure.

## Effet de bord

Juste après le correctif, l'interface Samsung affichait le **1er janvier 2000** :
son décalage enregistré (calculé par rapport à l'ancienne heure de 2015, soit environ
11 ans) n'était plus valable (mécanisme exact non vérifié). **Après un redémarrage**,
l'interface Samsung affiche la bonne date.

## Résultat (22/12/2026)

- `hwclock -w -u` : code 0, RTC relue = bonne date.
- Après redémarrage : `date`, `hwclock` et `/proc/driver/rtc` concordent (UTC) → la date
  tient ; l'interface Samsung affiche la bonne date. **Validé.**

`tsp2ev` horodate ses événements en `CLOCK_MONOTONIC` : un changement de date pendant
KOReader ne perturbe pas les gestes.
