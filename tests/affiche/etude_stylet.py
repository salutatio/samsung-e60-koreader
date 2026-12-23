"""Etude du stylet avec le VRAI pilote : que devient-il quand MainApp est relance alors que le Wi-Fi tourne ?
Usage : python3 etude_stylet.py BANC (voir construire_banc.sh). Resultats : resultats_stylet.txt, explication : docs/affichage.md."""
import os,sys,time
sys.dont_write_bytecode=True
sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),"../ssh"))
from vm import VM
W=sys.argv[1]
def essai(nom, cmds, port):
    d=f"{W}/et{port}"; os.makedirs(d,exist_ok=True)
    v=VM(W+"/zImage",W+"/initrd.gz",d,ssh=port,telnet=port+1)
    print("=====",nom)
    v.sh("""V=/home/E60/tsp2ev
ps_() { for p in /proc/[0-9]*; do read a b c r <$p/stat; case "$b" in "(MainApp)"|"(wpa_supplicant)"|"(udhcpc)"|"(ktouchparserd)") echo -n "$a$b$c "; esac; done; $V --verifier >/dev/null; echo "verifier=$?"; }
touche() { rm -f /tmp/stylet; K=$((K+1)); printf "\\241\\001\\1${K}1\\001\\001\\001\\001\\241\\001\\1${K}2\\001\\001\\001\\001" >/dev/ttySAC2; sleep 1; echo "stylet lu par MainApp : $(cat /tmp/stylet 2>/dev/null || echo RIEN)"; }
relance() { ( cd /usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin && exec ./MainApp -qws ) </dev/null >/dev/null 2>&1 & }
""")
    time.sleep(3)
    for c in cmds:
        print("#",c); print("   ",v.sh(c)[0].replace("\n","\n    "))
    v.stop()
base=["ps_; touche","kill -USR1 $(pidof MainApp); sleep 1; ps_","kill $(pidof MainApp); sleep 1; ps_"]
essai("A. Wi-Fi garde, MainApp relance (il coupe le Wi-Fi 2 s apres)",base+["relance; sleep 1; ps_; touche","sleep 3; ps_; touche","kill $(pidof MainApp); sleep 2; ps_","kill -9 $(pidof MainApp); sleep 1; ps_"],2310)
essai("B. comme A, puis Wi-Fi reactive avant d'arreter MainApp de nouveau",base+["relance; sleep 4; ps_; touche","kill -USR1 $(pidof MainApp); sleep 1; ps_","kill $(pidof MainApp); sleep 2; ps_","relance; sleep 1; ps_; touche","sleep 3; ps_; touche"],2312)
essai("C. Wi-Fi arrete juste avant la relance (udhcpc, wpa_supplicant : TERM)",base+["killall udhcpc wpa_supplicant; sleep 1; ps_","relance; sleep 4; ps_; touche","kill $(pidof MainApp); sleep 2; ps_"],2314)
