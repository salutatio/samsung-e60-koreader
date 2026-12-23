"""Pilote la machine virtuelle : console serie (shell root) par prise UNIX."""
import os, socket, subprocess, time

class VM:
    def __init__(self, noyau, initrd, dossier, fatopt="umask=022", ssh=2222, telnet=2323):
        self.prise = os.path.join(dossier, "serie.sock")
        if os.path.exists(self.prise): os.unlink(self.prise)
        self.p = subprocess.Popen(["qemu-system-arm", "-M", "realview-pb-a8", "-m", "256",
            "-audio", "none", "-display", "none", "-monitor", "none", "-no-reboot",
            "-kernel", noyau, "-initrd", initrd,
            "-append", "console=ttyAMA0 mem=256M rdinit=/init quiet fatopt=" + fatopt,
            "-nic", f"user,hostfwd=tcp:127.0.0.1:{ssh}-:22,hostfwd=tcp:127.0.0.1:{telnet}-:23",
            "-chardev", f"socket,id=s,path={self.prise},server=on,wait=off", "-serial", "chardev:s"],
            stderr=subprocess.DEVNULL)
        for _ in range(50):
            time.sleep(0.1)
            if os.path.exists(self.prise): break
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(self.prise)
        self.tampon = b""; self.n = 0
        self.attendre(b"VM-PRETE", 120); time.sleep(1)
        self.sh("stty -echo; PS1=; PS2=")

    def attendre(self, motif, delai):
        fin = time.time() + delai
        while motif not in self.tampon:
            self.s.settimeout(max(0.1, fin - time.time()))
            try: d = self.s.recv(65536)
            except socket.timeout: raise TimeoutError(self.tampon[-3000:])
            if not d: raise EOFError(self.tampon[-3000:])
            self.tampon += d
        avant, _, self.tampon = self.tampon.partition(motif)
        return avant

    def sh(self, cmd, delai=60):
        """Execute cmd, rend (sortie, code)."""
        self.n += 1
        m = f"=FIN{self.n}="
        self.s.sendall(f"{cmd}\necho \"={'FIN'}\"\"{self.n}=$?=\"\n".encode())
        avant = self.attendre(m.encode(), delai)
        code = self.attendre(b"=", 10)
        return avant.decode("utf-8", "replace").replace("\r", "").strip("\n"), int(code)

    def stop(self):
        self.p.kill(); self.p.wait()
