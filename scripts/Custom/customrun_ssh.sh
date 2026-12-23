#!/bin/sh
# E60 - lanceur UNIQUE, phase de test SSH : telnet (inchange) ET ssh, detaches.
# rcS l'execute une seule fois puis le renomme : le demarrage suivant est normal.
date > /home/Custom/0_customrun_lance.txt 2>&1
if [ -f /home/Custom/telnet.sh ]; then
  setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
fi
if [ -f /home/E60/ssh.sh ]; then
  setsid nohup /bin/sh /home/E60/ssh.sh < /dev/null > /dev/null 2>&1 &
fi
exit 0
