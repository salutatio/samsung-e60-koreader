#!/bin/sh
# E60 - lanceur unique de l'etape B : demarre telnet.sh detache, puis rend la main.
date > /home/Custom/0_customrun_lance.txt 2>&1
setsid nohup /bin/sh /home/Custom/telnet.sh < /dev/null > /dev/null 2>&1 &
exit 0
