# koreader-port/ — fichiers à copier dans `/home` de la liseuse

Les chemins sont ceux de la liseuse, relatifs à `/home` :

```
E60/lancer_koreader.sh                              -> /home/E60/lancer_koreader.sh
E60/menu_demarrage.sh                               -> /home/E60/menu_demarrage.sh (V1, menu de démarrage)
E60/lancer_notes.sh                                 -> /home/E60/lancer_notes.sh (V1.3, Notes)
E60/ssh.sh                                          -> /home/E60/ssh.sh (V1.4, SSH, facultatif)
E60/lancer_affiche.sh                               -> /home/E60/lancer_affiche.sh (V1.5, affichage direct, facultatif)
E60/test_e60.lua, E60/test_stylet.sh                -> /home/E60/
koreader/ffi/framebuffer_s3cepd.lua                 -> /home/koreader/ffi/
koreader/frontend/device.lua                        -> /home/koreader/frontend/ (remplace l'original)
koreader/frontend/device/samsunge60/*.lua           -> /home/koreader/frontend/device/samsunge60/
```

`E60/tsp2ev`, `E60/menu_e60`, `E60/notes_e60`, `E60/tsp2ev_notes`, `E60/affiche_e60` et `E60/ssh/dropbear` (dossier
`../src/ssh/`) ne sont pas fournis : les compiler avec le `build.sh` de leur dossier dans `../src/`. Les scripts de démarrage
(`Custom/customrun.sh`, `Custom/permarun.sh`) sont dans `../scripts/` (voir `../docs/menu.md` et `../docs/ssh.md`).

`patches/frontend_device.lua.diff` montre la seule modification apportée à
`frontend/device.lua` de KOReader v2026.07.1 (sélection du device `samsunge60` quand
`KO_E60` est défini). Pour une autre version de KOReader, appliquer ce diff plutôt que de
copier le fichier.

## Licence (en-tête)

Les fichiers sous `koreader/` sont dérivés de KOReader ou écrits pour s'y intégrer :

- `koreader/frontend/device.lua` (fichier KOReader modifié),
- `koreader/frontend/device/samsunge60/device.lua` et `event_map.lua`,
- `koreader/ffi/framebuffer_s3cepd.lua` (étend `ffi/framebuffer_linux` de koreader-base),
- `patches/frontend_device.lua.diff`.

Ils sont distribués sous **GNU AGPL-3.0**, comme KOReader
(SPDX-License-Identifier: AGPL-3.0-or-later ; Copyright des fichiers d'origine : les
contributeurs de KOReader). Le texte complet est dans `../LICENSE`.

Les fichiers sont conservés **à l'octet près** tels qu'installés sur la liseuse, pour
que les empreintes de `../MD5SUMS` restent vérifiables ; c'est pourquoi cette note de
licence est placée ici plutôt que dans chaque fichier.

Note : un commentaire de `E60/lancer_koreader.sh` cite un chemin du PC de développement
(dossier `E60_koreader_port`) pour l'ancienne version « boutons seuls » ; il est
sans effet sur le fonctionnement (l'équivalent est `KO_E60_STYLET=0`).
