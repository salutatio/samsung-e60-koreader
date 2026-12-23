"""Essai de scripts/ssh/installer.sh sur la machine virtuelle, avec de faux « md5 » et « ssh e60 ».
Le redemarrage est simule : arret des services, /tmp vide de leurs fichiers, puis permarun.sh.
Usage : python3 essai_installateur.py noyau initrd dossier_de_travail (zsh necessaire)"""
import os, shutil, socket, subprocess, sys, time
ICI = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, ICI)
from vm import VM

DEPOT = os.path.dirname(os.path.dirname(ICI))
noyau, initrd = sys.argv[1:3]
W = os.path.join(os.path.abspath(sys.argv[3]), "installateur")
shutil.rmtree(W, ignore_errors=True); os.makedirs(W + "/bin"); os.makedirs(W + "/home")
k = W + "/cle"; subprocess.run(["ssh-keygen", "-q", "-N", "", "-t", "ed25519", "-C", "essai", "-f", k], check=True)
open(W + "/bin/md5", "w").write('#!/bin/sh\nmd5sum "$2" | cut -d" " -f1\n')
open(W + "/bin/ssh", "w").write(f'''#!/bin/bash
a=("$@"); n=${{#a[@]}}
exec {shutil.which("ssh")} -F none -i "{k}" -o BatchMode=yes -o StrictHostKeyChecking=no \\
  -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p 2222 -o ConnectTimeout=10 root@127.0.0.1 "${{a[$n-1]}}"
''')
for f in ("md5", "ssh"): os.chmod(f"{W}/bin/{f}", 0o755)
RES = []

def dit(nom, ok): RES.append(ok); print(("OK    " if ok else "ECHEC ") + nom, flush=True)

def installer():
    r = subprocess.run(["zsh", DEPOT + "/scripts/ssh/installer.sh"], capture_output=True, text=True, timeout=120,
                       env={**os.environ, "HOME": W + "/home", "PATH": W + "/bin:" + os.environ["PATH"]})
    print("      " + (r.stdout + r.stderr).strip().replace("\n", "\n      ")); return r

def port(p):
    try:
        s = socket.create_connection(("127.0.0.1", p), 5); s.settimeout(6)
        d = s.recv(20); s.close(); return bool(d)
    except OSError: return False

v = VM(noyau, initrd, W)

def attendre():
    for _ in range(40):
        if "ouvert" in v.sh("sh /tmp/ssh.sh etat")[0]: time.sleep(1); return
        time.sleep(1)

def copier(src, dst): v.sh(f"cat > {dst} <<'FINX'\n{open(src).read()}FINX")

def redemarrer():
    v.sh("sh /tmp/ssh.sh arret; killall telnetd; rm -rf /tmp/ssh* /tmp/telnet* /tmp/e60_ssh* /tmp/menu_vu")
    t = time.time(); v.sh("sh /home/Custom/permarun.sh"); d = time.time() - t
    attendre(); time.sleep(2); return d

try:
    r = installer(); dit("SSH absent : rien n'est change", r.returncode == 1)
    copier(DEPOT + "/scripts/phase2/permarun.sh", "/home/Custom/permarun.sh")
    v.sh("printf '#!/bin/sh\\necho menu >> /tmp/menu_vu\\n' > /home/E60/menu_demarrage.sh")
    copier(k + ".pub", "/home/E60/ssh/mac.pub")
    v.sh("sh /home/E60/ssh.sh cle-ajouter /home/E60/ssh/mac.pub; ajout_hasard; ajout_hasard; "
         "sh /home/Custom/customrun.sh; rm /home/Custom/customrun.sh; sleep 3; ajout_hasard; ajout_hasard")
    attendre(); dit("depart : telnet et ssh ouverts", port(2323) and port(2222))
    v.sh("cp /home/Custom/permarun.sh /tmp/p; echo x >> /home/Custom/permarun.sh"); r = installer()
    dit("lanceur inattendu : refuse, telnet garde", r.returncode == 1 and "inattendu" in r.stdout and port(2323))
    v.sh("cp /tmp/p /home/Custom/permarun.sh")
    r = installer(); dit("installation", r.returncode == 0 and "TERMINE" in r.stdout)
    dit("telnet ferme, ssh ouvert", not port(2323) and port(2222))
    r = installer(); dit("second passage sans effet", r.returncode == 0 and "deja installe" in r.stdout)
    d = redemarrer()
    dit("demarrage simule : menu lance, ssh oui, telnet non, main rendue tout de suite",
        d < 3 and v.sh("cat /tmp/menu_vu")[0] == "menu" and port(2222) and not port(2323))
    v.sh("touch /home/E60/TELNET_ON"); redemarrer()
    dit("TELNET_ON : telnet revient, menu et ssh aussi",
        port(2323) and port(2222) and v.sh("cat /tmp/menu_vu")[0] == "menu")
    v.sh("for p in $(ps | grep '[/]tmp/telnet.sh' | sed 's/^ *//' | cut -d' ' -f1); do kill $p; done"); redemarrer()
    dit("demarrage simule suivant : telnet absent de nouveau", not port(2323) and port(2222))
finally: v.stop()
print(f"{sum(RES)} reussis, {len(RES) - sum(RES)} en echec"); sys.exit(not all(RES))
