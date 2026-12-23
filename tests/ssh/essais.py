"""Essais reels : noyau 2.6.29.4 (Cortex-A8, qemu-system-arm), busybox 1.14.3 et glibc 2.6.1
de la liseuse, client OpenSSH de cette machine.
Usage : python3 essais.py noyau initrd dossier_de_travail (voir docs/ssh.md)
Les empreintes sont masquees dans la sortie."""
import hashlib, os, re, shutil, socket, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vm import VM

noyau, initrd, W = sys.argv[1:4]
D = os.path.join(W, "essais"); shutil.rmtree(D, ignore_errors=True); os.makedirs(D, mode=0o700)
RES = []

def montre(t):
    """Affiche sans couleurs ni empreintes."""
    print(re.sub(r"SHA256:[A-Za-z0-9+/]+", "SHA256:...", re.sub(r"\x1b\[[0-9;]*m", "", t)), flush=True)

def dit(nom, ok, detail=""):
    RES.append(ok); montre(("OK    " if ok else "ECHEC ") + nom + (f"  [{detail}]" if detail else ""))

def cle(nom, *opt):
    f = f"{D}/{nom}"
    subprocess.run(["ssh-keygen", "-q", "-N", "", "-C", nom, "-f", f, *(opt or ("-t", "ed25519"))], check=True)
    return f

def options(k): return ["-F", "none", "-i", k, "-o", "IdentitiesOnly=yes", "-o", f"UserKnownHostsFile={D}/kh",
    "-o", "StrictHostKeyChecking=accept-new", "-o", "HostKeyAlias=e60", "-o", "ConnectTimeout=20"]

def ssh(k, *cmd, opt=(), user="root", **kw):
    return subprocess.run(["ssh", *options(k), "-o", "BatchMode=yes", *opt, "-p", "2222", f"{user}@127.0.0.1", *cmd],
                          capture_output=True, text=True, timeout=120, stdin=kw.pop("stdin", subprocess.DEVNULL), **kw)

def port(p):
    """Le port est-il servi DANS la machine virtuelle ? (qemu accepte toujours la connexion)"""
    try:
        s = socket.create_connection(("127.0.0.1", p), 5); s.settimeout(8)
        d = s.recv(20); s.close(); return bool(d)
    except OSError: return False

def md5(f): return hashlib.md5(open(f, "rb").read()).hexdigest()

k1, k2, inconnue = cle("mac1"), cle("mac2"), cle("inconnue")
rsa = cle("rsa", "-t", "rsa", "-b", "2048")
v = VM(noyau, initrd, W)
S = "sh /home/E60/ssh.sh"
JOURNAL = "/tmp/ssh_info.txt"

def attendre_service(delai=60):
    fin = time.time() + delai
    while time.time() < fin:
        if "ouvert" in v.sh("sh /tmp/ssh.sh etat")[0]: time.sleep(1); return True
        time.sleep(1)
    return False

def poser(f, nom): v.sh(f"cat > /home/E60/ssh/{nom} <<'FIN'\n{open(f).read()}FIN")

try:
    print("noyau :", v.sh("uname -r")[0], "|", v.sh("cat /proc/cpuinfo | grep Processor")[0])
    # --- refus de demarrer ---
    v.sh(S); time.sleep(4)
    dit("cle absente : refus de demarrer", "REFUS : aucune cle" in v.sh(f"cat {JOURNAL}")[0] and not port(2222))
    poser(k1, "privee"); o, c = v.sh(S + " cle-ajouter /home/E60/ssh/privee")
    dit("cle privee deposee par erreur : refusee", c == 1 and "PRIVEE" in o); v.sh("rm /home/E60/ssh/privee")
    poser(rsa + ".pub", "rsa.pub"); o, c = v.sh(S + " cle-ajouter /home/E60/ssh/rsa.pub")
    dit("cle non ed25519 : refusee", c == 1 and "aucune cle publique" in o)
    v.sh("mkdir /root/ssh_e60; echo 'ssh-ed25519 AAAAabime x' > /root/ssh_e60/authorized_keys"); v.sh(S); time.sleep(4)
    dit("authorized_keys invalide : refus de demarrer", "REFUS : aucune cle" in v.sh(f"cat {JOURNAL}")[0])
    v.sh("rm /root/ssh_e60/authorized_keys")
    # --- ajout d'une cle, premier demarrage ---
    open(k1 + ".crlf", "w").write(open(k1 + ".pub").read().replace("\n", "\r\n"))
    poser(k1 + ".crlf", "mac1.pub"); o, c = v.sh(S + " cle-ajouter /home/E60/ssh/mac1.pub")
    fp = subprocess.run(["ssh-keygen", "-lf", k1 + ".pub"], capture_output=True, text=True).stdout.split()[1]
    dit("cle-ajouter (fichier CRLF) : meme empreinte que ssh-keygen", c == 0 and fp in o, fp)
    v.sh("touch /home/E60/SSH_OFF"); v.sh(S); time.sleep(4)
    dit("SSH_OFF : non lance", "SSH_OFF present" in v.sh(f"cat {JOURNAL}")[0] and not port(2222)); v.sh("rm /home/E60/SSH_OFF")
    v.sh("cp /home/E60/ssh/dropbear /tmp/bon; echo x >> /home/E60/ssh/dropbear"); v.sh(S); time.sleep(4)
    dit("binaire abime : non lance", "absent ou abime" in v.sh(f"cat {JOURNAL}")[0] and not port(2222))
    v.sh("cp /tmp/bon /home/E60/ssh/dropbear; rm /tmp/bon")
    t = time.time(); v.sh(S); d = time.time() - t; time.sleep(6)
    dit("le lanceur rend la main tout de suite", d < 3, f"{d:.1f} s")
    o = v.sh(f"cat {JOURNAL}")[0]
    dit("hasard insuffisant : la creation de la cle d'hote ATTEND", "attente du hasard" in o and "cle d'hote creee" not in o and not port(2222))
    v.sh("ajout_hasard; ajout_hasard"); dit("cle d'hote creee ensuite, serveur ouvert", attendre_service())
    montre(v.sh(f"cat {JOURNAL}; ls -la /root/ssh_e60 /tmp/e60_ssh/auth")[0])
    # --- connexions ---
    r = ssh(k1, "echo bonjour; id -u; pwd; echo $PATH; exit 7")
    dit("connexion par cle + commande distante + code de sortie", r.returncode == 7 and r.stdout.startswith("bonjour\n0\n/root\n"), r.stdout.replace("\n", " ") + r.stderr.strip())
    e = v.sh("sh /tmp/ssh.sh empreinte")[0].strip()
    h = subprocess.run(["ssh-keygen", "-lf", f"{D}/kh"], capture_output=True, text=True).stdout.split()[1]
    dit("empreinte d'hote affichee par la liseuse = vue par le client", e == h, e)
    dit("cle inconnue refusee", "Permission denied (publickey)" in ssh(inconnue, "id").stderr)
    dit("cle RSA refusee", "Permission denied (publickey)" in ssh(rsa, "id").stderr)
    dit("autre utilisateur refuse", "Permission denied (publickey)" in ssh(k1, "id", user="admin").stderr)
    r = subprocess.run(["ssh", "-v", "-F", "none", "-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive,none",
        "-o", f"UserKnownHostsFile={D}/kh", "-o", "HostKeyAlias=e60", "-p", "2222", "root@127.0.0.1", "id"], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60)
    dit("mot de passe refuse (methode non proposee)", r.returncode == 255 and "Authentications that can continue: publickey\n" in r.stderr and "password:" not in r.stderr)
    r = ssh(k1, "true", opt=("-v",)); alg = re.findall(r"kex: (algorithm: \S+|host key algorithm: \S+|server->client cipher: \S+)", r.stderr)
    dit("algorithmes negocies", r.returncode == 0, "; ".join(alg))
    for kex in ("mlkem768x25519-sha256", "sntrup761x25519-sha512", "sntrup761x25519-sha512@openssh.com", "curve25519-sha256"):
        if kex in subprocess.run(["ssh", "-Q", "kex"], capture_output=True, text=True).stdout.split():
            dit("echange de cles " + kex, ssh(k1, "true", opt=("-o", "KexAlgorithms=" + kex)).returncode == 0)
        else: print("NON ESSAYE : le client d'ici ne connait pas", kex)
    for ci in ("chacha20-poly1305@openssh.com", "aes128-ctr", "aes256-ctr"):
        dit("chiffrement " + ci, ssh(k1, "true", opt=("-c", ci)).returncode == 0)
    def interactif():
        return subprocess.run(["expect", "-c", f"set timeout 30; spawn ssh {' '.join(options(k1))} -p 2222 root@127.0.0.1; "
            "expect -re {# $}; send \"tty; stty size; echo $\\TERM; echo A\\$((6*7))\\r\"; expect -re {A42}; send \"exit\\r\"; expect eof"], capture_output=True, text=True, timeout=60).stdout
    dit("/etc/passwd sans ligne root", v.sh("grep -c '^root:' /etc/passwd")[0] == "0")
    o = interactif(); dit("/etc/passwd vide : session interactive avec pty", "/dev/pts/" in o and "A42" in o, " ".join(re.findall(r"/dev/pts/\d+|\d+ \d+", o)))
    dit("/etc/passwd vide, pty : cle inconnue refusee", "Permission denied (publickey)" in ssh(inconnue, "id", opt=("-tt",)).stderr)
    dit("/etc/passwd vide, pty : autre utilisateur refuse", "Permission denied (publickey)" in ssh(k1, "id", user="admin", opt=("-tt",)).stderr)
    r = subprocess.run(["ssh", *options(k1), "-T", "-p", "2222", "root@127.0.0.1"], input="echo A$((6*7))\nexit\n", capture_output=True, text=True, timeout=60)
    dit("/etc/passwd vide : shell sans pty (ssh -T)", "A42" in r.stdout)
    v.sh("echo 'root:!!:0:0:root:/root:/bin/sh' > /etc/passwd")
    p = subprocess.run(["expect", "-c", f"set timeout 30; spawn ssh -tt {' '.join(options(k1))} -p 2222 root@127.0.0.1; "
        "expect -re {# $}; send \"tty; stty size; echo $\\TERM; echo A\\$((6*7))\\r\"; expect -re {A42}; send \"exit\\r\"; expect eof"], capture_output=True, text=True, timeout=60)
    dit("/etc/passwd avec root : session interactive avec pty", "/dev/pts/" in p.stdout and "A42" in p.stdout, " ".join(re.findall(r"/dev/pts/\d+|\d+ \d+", p.stdout)))
    # --- fichiers ---
    f = f"{D}/5Mo"; open(f, "wb").write(os.urandom(5 * 1024 * 1024)); m = md5(f)
    scp = ["scp", "-O", *options(k1), "-P", "2222"]
    t = time.time(); r = subprocess.run([*scp, f, "root@127.0.0.1:/tmp/5Mo"], capture_output=True, text=True, timeout=300); d1 = time.time() - t
    dit("scp -O vers la liseuse, 5 Mo, md5", r.returncode == 0 and m in v.sh("md5sum /tmp/5Mo")[0], f"{d1:.1f} s " + r.stderr.strip())
    t = time.time(); r = subprocess.run([*scp, "root@127.0.0.1:/tmp/5Mo", f + ".retour"], capture_output=True, text=True, timeout=300); d2 = time.time() - t
    dit("scp -O depuis la liseuse, 5 Mo, md5", r.returncode == 0 and md5(f + ".retour") == m, f"{d2:.1f} s"); v.sh("rm /tmp/5Mo")
    r = subprocess.run(["scp", *options(k1), "-P", "2222", f, "root@127.0.0.1:/tmp/x"], capture_output=True, text=True, timeout=60)
    dit("scp SANS -O (SFTP) : echoue, comme prevu", r.returncode != 0, r.stderr.strip().splitlines()[-1] if r.stderr else "")
    # --- redirections ---
    q = subprocess.Popen(["ssh", *options(k1), "-N", "-L", "7000:127.0.0.1:23", "-p", "2222", "root@127.0.0.1"], stderr=subprocess.PIPE, text=True)
    time.sleep(3)
    try: s = socket.create_connection(("127.0.0.1", 7000), 5); s.settimeout(10); recu = s.recv(10)
    except OSError: recu = b""
    q.kill(); e = q.stderr.read(); dit("redirection locale -L refusee", recu == b"" and "open failed" in e, e.strip().splitlines()[-1] if e else "")
    r = ssh(k1, "true", opt=("-R", "7001:127.0.0.1:22", "-o", "ExitOnForwardFailure=yes")); dit("redirection distante -R refusee", r.returncode == 255 and "forwarding failed" in r.stderr)
    # --- plusieurs cles ---
    poser(k2 + ".pub", "mac2.pub"); o, c = v.sh(S + " cle-ajouter /home/E60/ssh/mac2.pub")
    dit("ajout d'une 2e cle : effet immediat, les deux marchent", c == 0 and ssh(k2, "true").returncode == 0 and ssh(k1, "true").returncode == 0)
    v.sh(S + " cle-ajouter /home/E60/ssh/mac2.pub"); dit("ajout en double : sans effet", v.sh(S + " cle-lister")[0].count("SHA256:") == 2)
    q = subprocess.Popen(["ssh", *options(k1), "-p", "2222", "root@127.0.0.1", "cat"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    q.stdin.write("un\n"); q.stdin.flush(); q.stdout.readline()
    r = ssh(k2, "sh /tmp/ssh.sh cle-retirer 1")
    dit("retrait de la 1re cle depuis une session de la 2e", r.returncode == 0 and ssh(k1, "true").returncode == 255 and ssh(k2, "true").returncode == 0)
    q.stdin.write("deux\n"); q.stdin.flush(); dit("... la session deja ouverte avec la cle retiree continue", q.stdout.readline() == "deux\n"); q.stdin.close(); q.wait()
    r = ssh(k2, "sh /tmp/ssh.sh cle-retirer 1"); dit("retrait de la derniere cle : refuse", r.returncode == 1 and "derniere" in r.stdout and ssh(k2, "true").returncode == 0)
    v.sh(S + " cle-ajouter /home/E60/ssh/mac1.pub")
    # --- double lancement, /home libre ---
    o1 = v.sh("cat /tmp/e60_ssh.verrou/pid")[0]; o = v.sh(S)[0]; time.sleep(3)
    dit("script lance deux fois : un seul service", "deja lance" in o and v.sh("cat /tmp/e60_ssh.verrou/pid")[0] == o1 and v.sh("netstat -ltn 2>/dev/null | grep -c ':22 '")[0] == "1")
    v.sh("(sh /tmp/ssh.sh service &) ; (sh /tmp/ssh.sh service &) ; sleep 4"); dit("deux « service » concurrents : un seul reste", v.sh("cat /tmp/e60_ssh.verrou/pid")[0] == o1)
    q = subprocess.Popen(["ssh", *options(k1), "-tt", "-p", "2222", "root@127.0.0.1"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(3)
    o = v.sh("for p in /proc/[0-9]*; do for l in $p/cwd $p/exe $p/fd/*; do case \"$(readlink $l 2>/dev/null)\" in /home*) echo $l;; esac; done; done; cat /proc/[0-9]*/maps 2>/dev/null | grep /home; netstat -ltn 2>/dev/null | grep ':22 '")[0]
    dit("aucun descripteur, repertoire courant, executable ni projection dans /home", "/home" not in o and ":22" in o, o.strip())
    dit("umount /home possible avec SSH et une session ouverte", v.sh("umount /home")[1] == 0)
    dit("... et SSH marche toujours sans /home", ssh(k1, "sh /tmp/ssh.sh etat").stdout.startswith("SSH : port 22 ouvert"))
    # --- SIGHUP : un programme de session ne survit pas a la deconnexion ---
    q.stdin.write(b"sleep 987\n"); q.stdin.flush(); time.sleep(2); a = v.sh("ps | grep -c '[s]leep 987'")[0]; q.kill(); time.sleep(4)
    dit("deconnexion brutale : le programme de la session s'arrete", a == "1" and v.sh("ps | grep -c '[s]leep 987'")[0] == "0")
    # --- arret, reprise (toujours sans /home) ---
    q = subprocess.Popen(["ssh", *options(k1), "-p", "2222", "root@127.0.0.1", "cat"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    q.stdin.write("un\n"); q.stdin.flush(); q.stdout.readline()
    o, c = v.sh("sh /tmp/ssh.sh arret"); q.stdin.write("deux\n"); q.stdin.flush()
    dit("arret : port ferme, session ouverte intacte", c == 0 and not port(2222) and q.stdout.readline() == "deux\n"); q.stdin.close(); q.wait()
    kh = open(f"{D}/kh").read(); v.sh("sh /tmp/ssh.sh demarrer 1"); dit("relance sans /home (copie de /tmp), meme cle d'hote", attendre_service() and ssh(k1, "true").returncode == 0 and open(f"{D}/kh").read() == kh)
    # --- duree : 1 minute ---
    o = v.sh("sh /tmp/ssh.sh etat")[0]
    q = subprocess.Popen(["ssh", *options(k1), "-p", "2222", "root@127.0.0.1", "cat"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    q.stdin.write("un\n"); q.stdin.flush(); q.stdout.readline(); time.sleep(70)
    q.stdin.write("deux\n"); q.stdin.flush(); s = q.stdout.readline()
    dit("duree 1 min : nouvelles connexions refusees ensuite", not port(2222) and "duree de 1 min ecoulee" in v.sh(f"cat {JOURNAL}")[0], o)
    dit("duree 1 min : la session deja ouverte continue", s == "deux\n"); q.stdin.close(); q.wait()
    v.sh("mount -t vfat /dev/ram0 /home")
    for contenu, attendu in (("90", "90"), ("abc", "60"), ("010", "10"), ("0", "0"), ("99999", "60")):
        v.sh(f"echo {contenu} > /home/E60/ssh/DUREE; {S}"); attendre_service()
        dit(f"fichier DUREE « {contenu} » -> {attendu}", f"duree {attendu} min" in v.sh(f"cat {JOURNAL}")[0]); v.sh("sh /tmp/ssh.sh arret")
    v.sh(f"rm /home/E60/ssh/DUREE; {S}"); attendre_service(); dit("sans DUREE : 60 min", "encore 60 min" in v.sh("sh /tmp/ssh.sh etat")[0])
    # --- relance si dropbear tombe ---
    v.sh("kill -9 $(cat /tmp/e60_ssh/dropbear.pid)"); time.sleep(9); dit("dropbear tue : relance automatiquement", ssh(k1, "true").returncode == 0)
    v.sh("sh /tmp/ssh.sh arret"); v.sh("telnetd -l /bin/sh -p 22"); v.sh(S); time.sleep(5)
    dit("port 22 deja pris : dit clairement", "deja pris" in v.sh(f"cat {JOURNAL}")[0]); v.sh("killall telnetd")
    # --- lanceur de demarrage, telnet garde, puis etape « apres validation » ---
    v.sh("sh /home/Custom/customrun.sh"); attendre_service(); time.sleep(2)
    dit("customrun.sh : telnet ET ssh", port(2323) and ssh(k1, "true").returncode == 0)
    v.sh("mkdir -p /home/AV; cp -r /livraison/AV/* /home/AV"); av = "sh /home/AV/E60/arreter_telnet.sh"
    dit("arreter_telnet hors SSH : refuse", v.sh(av)[1] == 1 and port(2323))
    r = ssh(k1, av); dit("arreter_telnet sans voie de retour installee : refuse", r.returncode == 1 and "TELNET_ON" in r.stdout and port(2323))
    v.sh("cp /home/AV/Custom/permarun.sh /home/Custom/permarun.sh"); r = ssh(k1, av); time.sleep(12)
    dit("arreter_telnet : port 23 ferme et reste ferme, ssh marche", r.returncode == 0 and not port(2323) and ssh(k1, "true").returncode == 0, r.stdout.strip())
    v.sh("sh /tmp/ssh.sh arret; sh /home/Custom/permarun.sh"); attendre_service()
    dit("permarun.sh : ssh sans telnet", ssh(k1, "true").returncode == 0 and not port(2323))
    v.sh("touch /home/E60/TELNET_ON; sh /home/Custom/permarun.sh; sleep 3"); dit("TELNET_ON : telnet revient, fichier efface", port(2323) and v.sh("ls /home/E60/TELNET_ON")[1] != 0)
    v.sh("sleep 1; umount /home"); dit("umount /home possible avec telnet + ssh", v.sh("mount | grep -c ' /home '")[0] == "0")
    print("--- journal final ---"); montre(v.sh(f"cat {JOURNAL}; dmesg | grep -iE 'segfault|unhandled|undefined|oops' ")[0])
finally: v.stop()
# --- pire cas des droits : /root en 777 (vfat umask 0) ---
v = VM(noyau, initrd, W, fatopt="umask=0")
try:
    poser(k1 + ".pub", "mac1.pub"); v.sh(S + " cle-ajouter /home/E60/ssh/mac1.pub"); v.sh("ajout_hasard; ajout_hasard"); v.sh(S); v.sh("sleep 2; ajout_hasard; ajout_hasard"); attendre_service(); os.unlink(f"{D}/kh")
    dit("/root en droits 777 : connexion par cle OK quand meme", ssh(k1, "true").returncode == 0, v.sh("ls -ld /root/ssh_e60/authorized_keys")[0][:10])
finally: v.stop()
print(f"{sum(RES)} reussis, {len(RES) - sum(RES)} en echec"); sys.exit(not all(RES))
