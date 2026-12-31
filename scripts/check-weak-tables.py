#!/usr/bin/env python3
"""make check: no walk of an NSHashTable or NSMapTable with a weak side.

gnustep-base up to 1.31.1 hands back the table's raw slot, which for a weak
entry is the runtime's weak reference record, not the object. Measured with
5 members, and with 2 of them freed (2026-12-31):

  walk                                                    none freed  2 freed
  allObjects on a hash table                              ok          ok
  for-in, any table with a weak side                      ok          crash
  anyObject; objectEnumerator over weak members;
    keyEnumerator over weak keys;
    dictionaryRepresentation with weak keys               crash       crash
  enumerating the strong side of a map                    ok          ok
  lookup, count, add, remove, removeAll                   ok          ok

libs-base has fixed this since 7aefe057dd (2026-07-27; its parent still
crashes), but for one case: for-in over a map with strong keys and weak values
still hands out the keys of freed values, and looking one up inside the loop
crashed on master at 7a3506e7c0 (2026-12-31). So walk with allObjects.

A line that is safe (it walks the strong side) says why:
    /* weak-table ok: the values are strong */

It goes by name: in the file that creates the table, and as x->name in any
other. A table handed on under another name isn't seen.

  scripts/check-weak-tables.py [--self-test] [folder...]
"""
import os, re, sys

MAKE = re.compile(r'(\w+)\s*=\s*\[+NS(?:Hash|Map)Table\s+(?:weak\w*|strongToWeak\w*)')
OTHER = re.compile(r'NSPointerFunctions(?:Zeroing)?WeakMemory|NS(?:Map|Hash)Table(?:Zeroing)?WeakMemory')
OK = re.compile(r'/\* weak-table ok: \S.*\*/')
SELECTORS = 'anyObject|objectEnumerator|keyEnumerator|dictionaryRepresentation'

def walks(line, name, own):
    n = (r'(?:\w+->|self\.)?' if own else r'\w+->') + re.escape(name)
    return (re.search(r'\bin\s+' + n + r'\s*\)', line)
            or re.search(r'\[\s*' + n + r'\s+(?:' + SELECTORS + r')\b', line))

def check(files):
    """files: {path: text}. Returns (tables, [problem])."""
    made, bad = {}, []
    for path, text in files.items():
        for i, line in enumerate(text.splitlines(), 1):
            m = MAKE.search(line)
            if m:
                made.setdefault(m.group(1), set()).add(path)
            elif OTHER.search(line) and not OK.search(line):
                bad.append('%s:%d: weak memory given as an option: use a named kind (weakObjectsHashTable...), which this check can follow' % (path, i))
    for path, text in files.items():
        for i, line in enumerate(text.splitlines(), 1):
            if OK.search(line):
                continue
            for name, where in made.items():
                if walks(line, name, path in where):
                    bad.append('%s:%d: walks %s, which has a weak side: use allObjects' % (path, i, name))
    return len(made), bad

def self_test():
    head = 'a = [NSHashTable weakObjectsHashTable];\nm->b = [NSMapTable weakToStrongObjectsMapTable];\nc = [NSMapTable strongToWeakObjectsMapTable];\n'
    refused = ['for (id x in a) f(x);', 'for (NSView *v in m->b)', 'id o = [a anyObject];', 'for (id x in [m->b keyEnumerator])',
               '[[c objectEnumerator] nextObject]', '[c dictionaryRepresentation]',
               'for (id x in [b objectEnumerator]) f(x);  /* weak-table ok: */',
               'd = [[NSHashTable alloc] initWithOptions: NSPointerFunctionsWeakMemory capacity: 0];']
    allowed = ['for (id x in [a allObjects]) f(x);', '[b objectForKey: k]; [a count]; [a containsObject: x];',
               'for (id x in [b objectEnumerator]) f(x);   /* weak-table ok: the values are strong */', 'for (id x in other) f(x);',
               'd = [NSHashTable hashTableWithOptions: NSPointerFunctionsStrongMemory];']
    wrong = [l for l in refused if len(check({'t.m': head + l})[1]) != 1] + [l for l in allowed if check({'t.m': head + l})[1]]
    if len(check({'t.m': head, 'u.m': 'for (id x in m->b)\nfor (id x in b)'})[1]) != 1:
        wrong.append('another file')
    for l in wrong:
        print('check-weak-tables: self-test FAIL:', l)
    return not wrong

def main(args):
    if not self_test():
        return 1
    if args == ['--self-test']:
        print('WEAKTABLES self-test OK')
        return 0
    files = {}
    for top in args or ['Source', 'Tools']:
        for d, _, names in os.walk(top):
            for n in sorted(names):
                if n.endswith(('.m', '.h', '.mm')):
                    p = os.path.join(d, n)
                    with open(p, encoding='utf-8') as f:
                        files[p] = f.read()
    count, bad = check(files)
    for b in bad:
        print('FAIL', b)
    if bad or count == 0:
        print('WEAKTABLES FAIL' + ('' if bad else ': found no weak table at all'))
        return 1
    print('WEAKTABLES OK (%d names)' % count)
    return 0

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
sys.exit(main(sys.argv[1:]))
