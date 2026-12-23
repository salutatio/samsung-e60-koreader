"""Compare les appels systeme du binaire a la table du noyau 2.6.29.4.
Usage : appels_systeme.py desassemblage.txt musl/include/bits/syscall.h noyau/arch/arm/kernel/calls.S"""
import re, sys
noms = {int(m[2]): m[1] for m in re.finditer(r"#define __NR_(\w+)\s+(\d+)", open(sys.argv[2]).read())}
table = re.findall(r"CALL\(((?:OBSOLETE\(|ABI\()?\s*\w+)", open(sys.argv[3]).read())
nr, indetermines, r7 = set(), 0, None
for l in open(sys.argv[1]):
    if re.search(r">:$", l): r7 = None
    m = re.search(r"\s(mov|movw)\s+r7, #(\d+)", l)
    if m: r7 = int(m[2])
    elif re.search(r"\s(mov|ldr|pop|ldm)\w*\s+(r7,|sp!, \{.*r7)", l): r7 = None
    if re.search(r"\ssvc", l):
        if r7 is None: indetermines += 1
        else: nr.add(r7)
abs_ = [n for n in sorted(nr) if n < 0xf0000 and (n >= len(table) or table[n] == "sys_ni_syscall")]
print(len(nr), "appels distincts ;", indetermines, "instructions svc au numero non determine")
print("absents de 2.6.29.4 :", ", ".join(f"{noms.get(n)}({n})" for n in abs_))
print("presents :", " ".join(noms.get(n, hex(n)) for n in sorted(nr) if n not in abs_))
