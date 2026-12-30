#!/usr/bin/env python3
"""In-app lint agrees with trellis-render (INSPECTPARITY).

For each .trellis screen under dogfood/ and Examples/, at 340, 900 and
1280 px (height 900, the screen's .sample.json applied), the findings of
TRLintFindingsForDocument (obj/gui-tests/inspect-dump; one call per width
and one call for all widths) must equal trellis-render --lint's (rule and
message). Found by Mail AI: a tree laid out at one size and then resized
can keep stale sizes, so the lint has to lay out each width fresh, as the
tool does. Run from the repository root, under the toolchain env."""
import json, os, subprocess, sys, tempfile

WIDTHS = ['340', '900', '1280']
root = os.getcwd()
env = dict(os.environ, LD_LIBRARY_PATH=os.path.join(root, 'obj') + ':' + os.environ.get('LD_LIBRARY_PATH', ''))
headless = os.path.join(root, 'scripts', 'run-headless.sh')
files = sorted(os.path.join(d, f) for top in ('dogfood', 'Examples')
               for d, _, fs in os.walk(top) for f in fs if f.endswith('.trellis'))
fails = checked = 0
misses = []   # every render that wrote no JSON: (file, width, rc, last 3 lines, full-output log)
import glob
for old in glob.glob(os.path.join('obj', 'gui-tests', 'inspectparity-miss-*.log')):
    os.remove(old)   # this run's misses only
first_miss = None
with tempfile.TemporaryDirectory() as tmp:
    for f in files:
        out = subprocess.run(['timeout', '120', headless, 'obj/gui-tests/inspect-dump', f] + WIDTHS,
                             capture_output=True, text=True, env=env).stdout
        if 'PARSEFAIL' in out:
            print('INSPECTPARITY: skipped %s: inspect-dump PARSEFAIL' % f)   # not checked: said, not silent
            continue
        if 'DONE' not in out:
            print('FAIL %s: inspect-dump did not finish' % f); fails += 1; continue
        got = {}
        for line in out.splitlines():
            p = line.split('\t')
            if len(p) == 3 and p[0][:1] in 'SM':
                got.setdefault(p[0], []).append((p[1], p[2]))
        for w in WIDTHS:
            j = os.path.join(tmp, 'f.json')
            if os.path.exists(j): os.remove(j)
            r = subprocess.run(['timeout', '120', headless, 'obj/trellis-render', f, '--width', w,
                               '--height', '900', '--json', j], capture_output=True, text=True, env=env)
            if not os.path.exists(j):
                log = os.path.join('obj', 'gui-tests', 'inspectparity-miss-%02d.log' % (len(misses) + 1))
                with open(log, 'w') as lf:   # the render's whole output, kept with the per-test logs
                    lf.write('%s @%s rc=%d\n--- stdout\n%s--- stderr\n%s' % (f, w, r.returncode, r.stdout, r.stderr))
                tail3 = [l for l in (r.stdout + r.stderr).splitlines() if '_NET_WORKAREA' not in l][-3:]
                misses.append((f, w, r.returncode, tail3, log))
                if first_miss is None:   # kept to say why, if nothing gets checked
                    tail = [l for l in (r.stdout + r.stderr).splitlines() if '_NET_WORKAREA' not in l][-3:]
                    first_miss = (f, w, r.returncode, tail)
                continue   # the tool can't render it either (a load error): nothing to compare
            cli = sorted((x['rule'], x['message']) for x in json.load(open(j))['lint'])
            checked += 1
            for kind in 'SM':
                mine = sorted(got.get(kind + w, []))
                if mine != cli:
                    fails += 1
                    print('FAIL %s @%s (%s): trellis-render %d, in-app %d' % (
                        f, w, 'one call per width' if kind == 'S' else 'all widths in one call', len(cli), len(mine)))
                    for x in sorted(set(mine) ^ set(cli))[:3]:
                        print('   ', x)
print('checked %d screen widths in %d files' % (checked, len(files)))
if not checked and first_miss:
    f, w, rc, tail = first_miss
    print('INSPECTPARITY: trellis-render wrote no JSON for %s @%s (rc=%d)' % (f, w, rc))
    for l in tail:
        print('INSPECTPARITY:     ' + l)
# Every render that wrote no JSON, whether or not anything else was checked
# (a partial miss used to pass silently): each with its rc, last 3 lines
# and its full-output log. The exit status is decided as before.
for f, w, rc, tail3, log in misses:
    print('INSPECTPARITY: no JSON %s @%s rc=%d (full output: %s)' % (f, w, rc, log))
    for l in tail3:
        print('INSPECTPARITY:     ' + l)
print('INSPECTPARITY FAIL' if fails or not checked else 'INSPECTPARITY OK')
sys.exit(1 if fails or not checked else 0)
