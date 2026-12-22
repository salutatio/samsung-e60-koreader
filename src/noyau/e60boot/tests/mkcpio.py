# SPDX-License-Identifier: GPL-2.0-only
# cpio newc minimal : mkcpio.py sortie fichier:nom:mode ...
import sys
out = open(sys.argv[1], 'wb')
ino = 1
def ent(name, mode, data):
    global ino
    ns = len(name) + 1
    f = [ino, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, ns, 0]
    ino += 1
    h = b'070701' + b''.join(b'%08X' % v for v in f)
    out.write(h + name.encode() + b'\0')
    out.write(b'\0' * ((4 - (110 + ns) % 4) % 4))
    out.write(data)
    out.write(b'\0' * ((4 - len(data) % 4) % 4))
for a in sys.argv[2:]:
    path, name, mode = a.split(':')
    ent(name, int(mode, 8), open(path, 'rb').read())
ent('TRAILER!!!', 0, b'')
