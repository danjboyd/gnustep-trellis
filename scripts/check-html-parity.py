#!/usr/bin/env python3
"""Check Tests/Reference/html: where Trellis lays out a fixture differently
from a browser (docs/design-html-gaps.md).

    python3 -I scripts/check-html-parity.py [--render build/trellis-render]

Renders each fixture window-free and evaluates its checks (expect.json):
'at' is an element id, 'key' a dump field ("height", "intrinsic.height")
or one of: lines (height over one line's height), bottom (y + height).
A check passes with 'want' +/- 'tol', or at most 'max'. 'minus' subtracts
another element's value first; 'per': "lines" divides by the line count.

A check marked 'known' for this platform must still differ, and a fixture
marked 'rejected' must still fail to load: when one starts to work, this
fails and says to remove the mark, so a fix can't land unnoticed.
Prints HTMLPARITY OK, with the known differences listed, or the failures.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

PLATFORM = "macos" if sys.platform == "darwin" else "linux"


def find(n, ident):
    if n.get("id") == ident:
        return n
    for c in n.get("children") or []:
        r = find(c, ident)
        if r is not None:
            return r
    return None


def value(root, at, key):
    n = find(root, at)
    if n is None:
        raise KeyError(f"no element #{at}")
    if key == "bottom":
        return n["y"] + n["height"]
    if key == "lines":
        one = (n.get("intrinsic") or {}).get("height")
        if not one:
            raise KeyError(f"#{at} has no one-line height")
        return round(n["height"] / one)
    v = n
    for part in key.split("."):
        v = v[part]
    return v


def evaluate(root, c):
    v = value(root, c["at"], c["key"])
    if "minus" in c:
        v -= value(root, c["minus"]["at"], c["minus"]["key"])
    if "max" in c:
        return v, v <= c["max"], f"<= {c['max']}"
    return v, abs(v - c["want"]) <= c.get("tol", 0), f"{c['want']} +/- {c.get('tol', 0)}"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--render", default=os.environ.get("RENDER", "build/trellis-render"))
    ap.add_argument("--dir", default="Tests/Reference/html")
    a = ap.parse_args()
    exp = json.load(open(os.path.join(a.dir, "expect.json")))
    fails, known = [], []
    with tempfile.TemporaryDirectory() as tmp:
        for fx in exp["fixtures"]:
            spec = os.path.join(a.dir, fx["spec"])
            name = os.path.splitext(fx["spec"])[0]
            out = os.path.join(tmp, name + ".json")
            p = subprocess.run([a.render, spec, "--width", str(exp["width"]),
                                "--height", str(exp["height"]), "--json", out],
                               capture_output=True, text=True)
            loaded = p.returncode == 0 and os.path.exists(out)
            rejected = (fx.get("rejected") or {}).get(PLATFORM)
            if rejected:
                if loaded:
                    fails.append(f"{name}: loads now; remove its 'rejected' mark ({rejected}) on {PLATFORM}")
                else:
                    err = (p.stderr.strip().splitlines() or ["?"])[-1]
                    known.append(f"{name}: rejected ({rejected}): {err}")
                continue
            if not loaded:
                fails.append(f"{name}: failed to render: {p.stderr.strip()}")
                continue
            root = json.load(open(out))["root"]
            for c in fx["checks"]:
                label = f"{name} #{c['at']} {c['key']}"
                try:
                    v, ok, want = evaluate(root, c)
                except (KeyError, TypeError) as e:
                    fails.append(f"{label}: {e}")
                    continue
                mark = (c.get("known") or {}).get(PLATFORM)
                got = f"{v:.2f}" if isinstance(v, float) else str(v)
                if mark and ok:
                    fails.append(f"{label}: now matches ({got}); remove its 'known' mark ({mark}) on {PLATFORM}")
                elif mark:
                    known.append(f"{label}: {got}, browser {want} ({mark}: {c['why']})")
                elif not ok:
                    fails.append(f"{label}: {got}, want {want} ({c['why']})")
                else:
                    print(f"ok   {label}: {got}")
    for k in known:
        print(f"known {k}")
    for f in fails:
        print(f"FAIL {f}")
    print("HTMLPARITY FAIL" if fails else "HTMLPARITY OK")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
