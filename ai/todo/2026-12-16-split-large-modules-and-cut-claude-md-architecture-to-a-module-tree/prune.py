"""Remove the imports GHC reports redundant. prune.py < cabal-build-output"""
import re, sys, collections
out = sys.stdin.read()
edits = collections.defaultdict(list)
for m in re.finditer(r"^(\S+\.hs):(\d+):\d+: warning: \[GHC-\d+\] \[-Wunused-imports\]\n\s+The (?:qualified )?import of ‘(.*?)’(?:\s+from module ‘(.*?)’)? is redundant", out, re.M | re.S):
    f, line, what, mod = m.group(1), int(m.group(2)), m.group(3), m.group(4)
    edits[f].append((line, None if mod is None else [n.strip() for n in re.sub(r'\s+', ' ', what).split(',')]))
for f, es in edits.items():
    L = open(f).read().split('\n')
    for line, names in sorted(es, reverse=True):
        l = L[line - 1]
        if names is None:
            L[line - 1] = None; continue
        head, items = l.split('(', 1)
        items = items.rsplit(')', 1)[0]
        parts = re.findall(r"[^,()]+(?:\([^)]*\))?", items)
        def base(p): return re.sub(r'\(.*', '', p).strip()
        bases = {re.sub(r'\(.*', '', n).strip() for n in names}
        kept = [p.strip() for p in parts if p.strip() and base(p) not in bases and not (base(p).startswith('(') and base(p) in bases)]
        L[line - 1] = head + '(' + ', '.join(kept) + ')' if kept else None
    open(f, 'w').write('\n'.join(x for x in L if x is not None))
    print(f, len(es))
