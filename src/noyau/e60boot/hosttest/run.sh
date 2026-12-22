#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Simulation sur l'hote : v0.5 (doit passer), puis v0.4 pour comparaison
# (les ecarts de la v0.4 sont attendus et n'influent pas sur le resultat).
cd "$(dirname "$0")" || exit 1
B=$(mktemp -d) || exit 1
trap 'rm -rf "$B"' EXIT
{ echo '#define seq_printf(m, ...) printf(__VA_ARGS__)'
  echo '#define CRUMB_MAGIC 0xE60B0000'
  echo 'struct seq_file;'
  grep '^#define ST_' ../src/e60boot.c
  sed -n '/^static const char \*stage_name/,/^static int crumb_show/p' ../src/e60boot.c | sed '$d'
} > "$B/crumb.inc"
gcc -std=gnu99 -Wall -Wextra -Wno-unused-parameter -I"$B" -o "$B/sim5" sim.c || exit 1
gcc -std=gnu99 -Wall -Wno-unused -DV04 -o "$B/sim4" sim.c || exit 1
echo "=== v0.5 ==="; "$B/sim5"; r=$?
echo "=== v0.4 (comparaison) ==="; "$B/sim4"
exit $r
