#!/usr/bin/env python3
"""Keeps TRUnsupportedProperties() in step with the code.

Every property the style parser accepts as a non-layout declaration
(TRVisualProperties in Source/Engine/TRStyle.m) must either be read
somewhere in Source/ (the view layer applies it) or be listed in
TRUnsupportedProperties(), which trellis-lint warns about. A property
that is both read and listed, or neither, fails: list it when it is
accepted but ignored, and take it off the list when it is implemented.

Run from the repository root: python3 -I Tests/Scripts/dead-properties.py
Prints DEADPROPERTIES OK.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]


def function_body(text, name):
    """The text of a C function whose signature line contains `name(`."""
    m = re.search(r'\b%s\s*\([^)]*\)\s*\{' % re.escape(name), text)
    if not m:
        return None, None
    depth, i = 1, m.end()
    while depth and i < len(text):
        depth += {'{': 1, '}': -1}.get(text[i], 0)
        i += 1
    return m.start(), i


def names_in(body):
    return set(re.findall(r'@"([a-z-]+)"', body))


style = (ROOT / 'Source/Engine/TRStyle.m').read_text()
s, e = function_body(style, 'TRVisualProperties')
accepted = names_in(style[s:e])
s2, e2 = function_body(style, 'TRUnsupportedProperties')
if s2 is None:
    print('FAIL TRUnsupportedProperties() not found in TRStyle.m')
    sys.exit(1)
unsupported = names_in(style[s2:e2])

# Every source file, with the two lists themselves (and the functions that
# only classify names: the view layer's paint-only list and the roles
# lint's look properties) cut out.
code = []
for path in sorted((ROOT / 'Source').rglob('*.m')):
    text = path.read_text()
    for fn in ('TRVisualProperties', 'TRUnsupportedProperties', 'TRIsPaintOnlyProperty', 'TRIsLookProperty'):
        a, b = function_body(text, fn)
        if a is not None:
            text = text[:a] + text[b:]
    code.append(text)
code = '\n'.join(code)

fail = 0
for name in sorted(accepted):
    read = ('@"%s"' % name) in code
    m = re.match(r'border-(top|right|bottom|left)-(color|style)$', name)
    if m and ('@"border-%%@-%s"' % m.group(2)) in code:
        read = True
    listed = name in unsupported
    if read and listed:
        print('FAIL %s is read by the code but still listed as unsupported: take it off the list' % name)
        fail += 1
    elif not read and not listed:
        print('FAIL %s is accepted but nothing reads it: implement it or list it in TRUnsupportedProperties()' % name)
        fail += 1
for name in sorted(unsupported - accepted):
    print('FAIL %s is listed as unsupported but the parser does not accept it' % name)
    fail += 1

print('accepted %d, read %d, listed unsupported %d' % (len(accepted), len(accepted) - len(unsupported), len(unsupported)))
print('DEADPROPERTIES FAIL (%d)' % fail if fail else 'DEADPROPERTIES OK')
sys.exit(1 if fail else 0)
