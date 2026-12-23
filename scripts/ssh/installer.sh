#!/bin/zsh
# E60 : lanceur permanent menu + SSH, sans telnet. Par SSH, cable debranche.
cd "${0:A:h}" || exit 1
ANCIEN=092e8397b546e42a89d72afec0cb427d
NOUVEAU=da896485dd8f4e28f2e022b320857262
ARRET=2ea90eb680f9854d709fd876b744691f
stop() { print; print -- "ARRET : $1"; exit 1; }
S=(ssh -o ConnectTimeout=10 e60)
[ "$(md5 -q permarun.sh)" = $NOUVEAU ] && [ "$(md5 -q arreter_telnet.sh)" = $ARRET ] || stop "fichiers abimes, rien n'est change."
$S 'exit 0' </dev/null || stop "SSH ne repond pas, rien n'est change. Cable debranche, Wi-Fi allume ?"
$S '[ -f /home/E60/ssh.sh ] && [ -f /home/Custom/telnet.sh ] && [ -f /home/E60/menu_demarrage.sh ]' </dev/null || stop "un fichier attendu manque sur la liseuse, rien n'est change."
M=$($S 'md5sum < /home/Custom/permarun.sh' </dev/null | cut -c1-32)
if [ "$M" = $NOUVEAU ]; then print "Lanceur deja installe."
elif [ "$M" != $ANCIEN ]; then stop "le lanceur actuel est inattendu ($M), rien n'est change."
else
  D=~/Documents/E60_permarun_avant; mkdir -p $D
  $S 'cat /home/Custom/permarun.sh' </dev/null > $D/permarun.sh
  [ "$(md5 -q $D/permarun.sh)" = $ANCIEN ] || stop "sauvegarde incorrecte, rien n'est change."
  print "1. Sauvegarde sur le Mac : OK"
  $S 'cat > /home/Custom/permarun.new' < permarun.sh
  $S "[ \"\$(md5sum < /home/Custom/permarun.new | cut -c1-32)\" = $NOUVEAU ] && mv /home/Custom/permarun.new /home/Custom/permarun.sh && sync" </dev/null || stop "copie incorrecte, l'ancien lanceur est toujours en place."
fi
$S 'cat > /home/E60/arreter_telnet.sh && sync' < arreter_telnet.sh
L=$($S 'md5sum < /home/Custom/permarun.sh; md5sum < /home/E60/arreter_telnet.sh' </dev/null | cut -c1-32 | tr '\n' ' ')
[ "$L" = "$NOUVEAU $ARRET " ] || stop "relecture inattendue ($L). Ne pas redemarrer."
print "2. Lanceur installe et relu : OK"
$S 'sh /home/E60/arreter_telnet.sh' </dev/null || stop "telnet n'est pas arrete, mais le lanceur est bien installe."
$S 'ls /home/Custom | grep -i "^customrun.sh$"' </dev/null && print "ATTENTION : customrun.sh present, telnet reviendrait une fois."
print "3. TERMINE. Tu peux faire un redemarrage long."
