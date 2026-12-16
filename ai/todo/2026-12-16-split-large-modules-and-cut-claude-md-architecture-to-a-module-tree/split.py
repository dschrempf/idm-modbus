"""Split a Haskell module by line ranges into submodules.

split.py FILE SPEC.json: SPEC = {"keep": [[a,b],...], "parts": {"Mod.Name": {"desc": ..., "body": ..., "ranges": [[a,b],...]}}}
Ranges are 1-indexed inclusive, of top-level declarations. Every new module gets
the pragmas and imports of FILE and imports of the other parts it uses; export
lists hold the names other modules use. Prune imports afterwards by compiler.
"""
import json, re, sys
path, spec = sys.argv[1], json.load(open(sys.argv[2]))
L = open(path).read().split('\n')
pragmas = [l for l in L if l.startswith('{-# LANGUAGE')]
imports = [l for l in L if l.startswith('import ')]
def blocks():
    """Top-level blocks: (name, first line, last line), 1-indexed; comments above a declaration belong to it."""
    body0 = next(i for i, l in enumerate(L) if l.startswith('module ')) 
    starts = []
    for i in range(body0, len(L)):
        l = L[i]
        if not l or l[0] in ' -{' or l.startswith(('import ', 'module ', 'where', '  ')):
            continue
        if l.startswith('instance ') and starts: continue
        if starts and re.match(r"([a-z][A-Za-z0-9_']*) ", l) and re.match(r"([a-z][A-Za-z0-9_']*) ", l).group(1) == starts[-1][0]: continue
        j = i
        while j > 0 and L[j-1].startswith('--'): j -= 1
        m = re.match(r"(?:data |newtype |type )?([A-Za-z][A-Za-z0-9_']*)", l)
        starts.append((m.group(1), j + 1))
    first_decl = starts[0][1]
    out = []
    for k, (n, a) in enumerate(starts):
        b = (starts[k+1][1] - 1) if k + 1 < len(starts) else len(L)
        while b > a and not L[b-1].strip(): b -= 1
        out.append((n, a, b))
    return out
BLOCKS = blocks()
def rangesOf(names):
    rs = [(a, b) for n, a, b in BLOCKS if n in names]
    missing = set(names) - {n for n, a, b in BLOCKS}
    assert not missing, missing
    return rs
def take(rs): return '\n\n'.join('\n'.join(L[a-1:b]) for a, b in rs)
def defined(text):
    return set(re.findall(r"^([a-z][A-Za-z0-9_']*) ::", text, re.M)) | set(re.findall(r"^(?:data|newtype|type) ([A-Z][A-Za-z0-9_']*)", text, re.M))
for p in spec['parts'].values():
    if 'names' in p: p['ranges'] = rangesOf(p['names'])
if 'keepNames' in spec: spec['keep'] = rangesOf(spec['keepNames'])
elif 'keep' not in spec:
    moved = {n for p in spec['parts'].values() for n in p.get('names', [])}
    spec['keep'] = [(a, b) for n, a, b in BLOCKS if n not in moved]
parts = {m: take(p['ranges']) for m, p in spec['parts'].items()}
kept = take(spec['keep'])
texts = dict(parts); texts['__keep__'] = kept
def code(text): return re.sub(r'"(?:[^"\\\n]|\\.)*"', '""', re.sub(r'--.*', '', text))
def used(name, text):
    text = code(text)
    return re.search(r"(?<![A-Za-z0-9_'.])" + re.escape(name) + r"(?![A-Za-z0-9_'])", text) is not None
for m, body in parts.items():
    p = spec['parts'][m]
    names = sorted(defined(body))
    exp = [n + (' (..)' if n[0].isupper() else '') for n in names if any(used(n, t) for k, t in texts.items() if k != m)]
    deps = [o for o in parts if o != m and any(used(n, body) for n in defined(parts[o]))]
    out = '\n'.join(pragmas) + '\n\n' + f"""-- |
-- Module      :  {m}
-- Description :  {p['desc']}
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
""" + (('--\n' + '\n'.join('-- ' + l if l else '--' for l in p['body'].split('\n')) + '\n') if p.get('body') else '') + \
        f"module {m}\n  ( " + ',\n    '.join(exp) + "\n  )\nwhere\n\n" + '\n'.join(imports + [f'import {d}' for d in deps]) + '\n\n' + body.strip('\n') + '\n'
    fn = 'test/' + m.replace('.', '/') + '.hs'
    import os; os.makedirs(os.path.dirname(fn), exist_ok=True)
    open(fn, 'w').write(out); print(fn, len(out.split('\n')), 'deps', deps)
# the original keeps its header up to the end of imports, and the kept ranges
last_import = max(i for i, l in enumerate(L) if l.startswith('import ') or (l.startswith('  ') and i > 0 and any(L[j].startswith('import ') for j in range(max(0, i-3), i))))
head = '\n'.join(L[:last_import+1])
deps = [o for o in parts if any(used(n, kept) for n in defined(parts[o]))]
open(path, 'w').write(head + '\n' + '\n'.join(f'import {d}' for d in deps) + '\n\n' + kept.strip('\n') + '\n')
print(path, 'deps', deps)
