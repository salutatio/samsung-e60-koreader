# Boutons de la Samsung E60 (SNE-60K)

*English version: [en/boutons.md](en/boutons.md)*

Relevé le 21/12/2026 par `hexdump /dev/input/event0` (console telnet, firmware 1002.0 + mod bohwaz).

- Périphérique : `/dev/input/event0` — `s3c-keypad` (evdev standard)
- Format : `struct input_event` 32 bits (16 octets) : sec, usec, type, code, value
- Type : `EV_KEY` (1). Valeurs : 1 = appui, 2 = maintien (répétition), 0 = relâchement
- Pas d'événement `EV_SYN` émis après les appuis

| Bouton            | Code (déc.) | Code (hex) | Nom Linux         |
|-------------------|-------------|------------|-------------------|
| Volume +          | 1           | 0x01       | KEY_ESC           |
| Haut              | 2           | 0x02       | KEY_1             |
| Retour            | 3           | 0x03       | KEY_2             |
| Volume -          | 9           | 0x09       | KEY_8             |
| Entrée / OK       | 10          | 0x0a       | KEY_9             |
| Page suivante     | 11          | 0x0b       | KEY_0             |
| Gauche            | 18          | 0x12       | KEY_E             |
| Page précédente   | 19          | 0x13       | KEY_R             |
| Menu              | 25          | 0x19       | KEY_P             |
| Droite            | 26          | 0x1a       | KEY_LEFTBRACE     |
| Accueil           | 33          | 0x21       | KEY_F             |
| Bas               | 34          | 0x22       | KEY_G             |
| Marche / arrêt    | 150         | 0x96       | KEY_WWW (confirmé : appui 1, maintien 2, relâchement 0 ; l'appui met en veille) |
| ? (non identifié) | 17          | 0x11       | KEY_W (seul un relâchement relevé) |

Autres informations relevées :
- Écran : `/dev/fb0`, pilote `s3c_epd`, 600x800, 4 bits/pixel, stride 300 octets
- Stylet : `/dev/input/s5p_tsp` (char 215,1), protocole propriétaire, thread noyau `ktouchparserd`
- Wi-Fi : interface `eth0` créée à l'activation (pilote `dhd`, `wpa_supplicant`, `udhcpc`)

## Correspondance dans KOReader (`koreader/frontend/device/samsunge60/event_map.lua`)

| Bouton | Touche KOReader |
|---|---|
| Haut / Bas / Gauche / Droite | Up / Down / Left / Right |
| Entrée / OK | Press |
| Retour | Back |
| Menu | Menu |
| Accueil | Home |
| Page suivante / précédente | RPgFwd / RPgBack |
| Volume - / Volume + | LPgFwd / LPgBack (tourner les pages aussi) |
| Marche / arrêt | Power → gestionnaires vides (pas de mise en veille en V0) |

Le module d'entrée C de KOReader prend `/dev/input/event0` en exclusivité (`EVIOCGRAB`).
Les boutons n'émettent pas d'`EV_SYN` ; cela n'a posé aucun problème dans KOReader (touches validées).
