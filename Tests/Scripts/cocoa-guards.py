#!/usr/bin/env python3
"""Shared code mustn't lean on GNUstep-only declarations.

The Linux build defines GNUSTEP, so it compiles only one side of every
#ifdef GNUSTEP. From v0.13.4 the AppKit library didn't compile on macOS
(trellis-conformance, macOS 26.4.1): a protocol, two functions, a class
and the runtime.h import were declared inside #ifdef GNUSTEP blocks and
used outside them. This reads the sources as macOS would see them:

  - a Trellis name (TR..., kTR..., gTR..., tr_...) declared only in
    GNUstep-only code (a function, class, protocol, static variable or
    macro) and used in code macOS compiles is reported;
  - a Trellis function declared for both but defined only for GNUstep
    and called where macOS compiles is reported (it compiles, then
    doesn't link);
  - a file that calls the ObjC runtime (associated objects, sel_isEqual,
    class_ and method_ functions) in code macOS compiles must import
    <objc/runtime.h> in code macOS compiles (Foundation doesn't bring it).

Written for GNUstep only on purpose, still to do on macOS:
  - -tr-divider-color and -tr-divider-active-color (TRSplitView.m, 0.23):
    they load and do nothing; AppKit draws the divider. Look at
    -drawDividerInRect: and dividerColor on a Mac.

Conditions it can't classify count as compiled on both sides. Prints
COCOAGUARDS OK, or each finding and COCOAGUARDS FAIL (exit 1).

  cocoa-guards.py [ROOT]        sources under ROOT/Source (default: repo)
"""
import os
import re
import sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", ".."))

KEYWORDS = {"if", "for", "while", "switch", "return", "sizeof", "do", "else", "case", "defined",
            "typeof", "__typeof__", "@selector", "NSLog", "NSAssert"}
RUNTIME_CALL = re.compile(r"\b(objc_(get|set)AssociatedObject|OBJC_ASSOCIATION_\w+|sel_isEqual|"
                          r"class_\w+|method_\w+|object_getClass|objc_getClass|ivar_\w+)\b")
RUNTIME_IMPORT = re.compile(r"#\s*(import|include)\s*<objc/(runtime|message)\.h>")


def strip(text):
    """Comments and string/char literals blanked, line breaks kept."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", text[i:j]))
            i = j
        elif c in "\"'":
            j = i + 1
            while j < n and text[j] != c and text[j] != "\n":
                j += 2 if text[j] == "\\" else 1
            out.append(c + " " * max(0, min(j, n) - i - 1) + (c if j < n else ""))
            i = j + 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def side_of(expr):
    """G: GNUstep only; C: not GNUstep; B: both or unknown."""
    e = expr.replace(" ", "")
    if re.search(r"!defined\(?GNUSTEP\)?|!GNUSTEP\b", e):
        return "C" if "||" not in e else "B"
    if re.search(r"defined\(?GNUSTEP\)?|^GNUSTEP$", e):
        return "G" if "||" not in e else "B"
    return "B"


def lines_with_sides(path):
    """[(lineno, code, cocoa_compiles, gnustep_compiles)]"""
    text = strip(open(path, encoding="utf-8", errors="replace").read())
    stack, res = [], []
    gmacros = {"GNUSTEP"}   # macros defined only where GNUstep compiles (TR_NOTIFICATIONS_DBUS)
    for no, line in enumerate(text.split("\n"), 1):
        t = line.strip()
        d = re.match(r"#\s*define\s+(\w+)", t)
        if d and "G" in stack and "C" not in stack:
            gmacros.add(d.group(1))
        m = re.match(r"#\s*(ifdef|ifndef|if|elif|else|endif)\b(.*)", t)
        if m:
            kw, rest = m.group(1), m.group(2).strip()
            if kw == "ifdef":
                stack.append("G" if rest in gmacros else "B")
            elif kw == "ifndef":
                stack.append("C" if rest in gmacros else "B")
            elif kw == "if":
                stack.append(side_of(rest))
            elif kw in ("else", "elif") and stack:
                prev = stack[-1]
                flipped = {"G": "C", "C": "G"}.get(prev, "B")
                stack[-1] = flipped if kw == "else" else ("B" if prev == "B" else flipped if side_of(rest) == "B" else side_of(rest))
            elif kw == "endif" and stack:
                stack.pop()
            res.append((no, line, False, False))   # directives aren't code
            continue
        res.append((no, line, "G" not in stack, "C" not in stack))
    return res


DECL_PATTERNS = [
    re.compile(r"^\s*@(?:interface|protocol|class)\s+(\w+)"),
    re.compile(r"^\s*@class\s+([\w\s,]+);"),
    re.compile(r"^#\s*define\s+(\w+)"),
    re.compile(r"^(?:static\s+|extern\s+|inline\s+|TR_EXTERN\s+|__attribute__\(\([^)]*\)\)\s+)*"
               r"(?:const\s+|unsigned\s+|signed\s+|struct\s+)*[A-Za-z_]\w*[\s\*]+(\w+)\s*\("),   # functions
    re.compile(r"^(?:static|extern|TR_EXTERN)\s+(?:const\s+|unsigned\s+|struct\s+|volatile\s+)*\w+[\s\*]+"
               r"(?:const\s+)?(\w+)\s*(?:\[[^\]]*\])?\s*(?:=|;|,)"),                           # variables
    re.compile(r"^typedef\b.*?\b(\w+)\s*;"),
    re.compile(r"^}\s*(\w+)\s*;"),                                                           # typedef struct {...} Name;
]
FUNC_DEF = re.compile(r"^(?:static\s+|inline\s+|__attribute__\(\([^)]*\)\)\s+)*(?:const\s+|unsigned\s+|struct\s+)*"
                      r"[A-Za-z_]\w*[\s\*]+(\w+)\s*\((?:[^;{]*\)\s*(?:\{.*)?|[^;{)]*,\s*)$")
MORE_VARS = re.compile(r",\s*\**\s*(\w+)\s*(?=[,;=\[])")


def declarations(line):
    names = set()
    raw = line.rstrip()
    for p in DECL_PATTERNS:
        m = p.match(raw if p.pattern.startswith("^\\s") or p.pattern.startswith("^#") else raw)
        if m:
            for part in m.group(1).split(","):
                part = part.strip()
                if part and part not in KEYWORDS:
                    names.add(part)
            if p is DECL_PATTERNS[4]:
                names.update(MORE_VARS.findall(raw))
    if raw.startswith("@protocol") and raw.rstrip().endswith(";"):
        names.update(n.strip() for n in raw[len("@protocol"):].rstrip(";").split(","))
    return names


def main():
    files = []
    for sub in ("Source/View", "Source/Engine"):
        d = os.path.join(ROOT, sub)
        files += [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith((".m", ".h"))]
    parsed = {f: lines_with_sides(f) for f in files}
    gnustep_only, cocoa_visible = {}, set()
    defined_gs, defined_cocoa = {}, set()   # functions with a body
    for f, lines in parsed.items():
        prev = ""
        for i, (no, code, cocoa, gs) in enumerate(lines):
            names = declarations(code)
            # A declarator list continued on the next line ("static const T a = 1,\n  b = 2;").
            if prev.rstrip().endswith(",") and (DECL_PATTERNS[4].match(prev.rstrip()) or prev[:1].isspace()):
                c = re.match(r"^\s+\**\s*(\w+)\s*(?:\[[^\]]*\])?\s*(?:=[^=]|;|,)", code)
                if c:
                    names.add(c.group(1))
            if code.strip():
                prev = code
            for name in names:
                if cocoa:
                    cocoa_visible.add(name)
                elif gs:
                    gnustep_only.setdefault(name, (f, no))
            m = FUNC_DEF.match(code)
            if m and m.group(1) not in KEYWORDS:
                nxt = lines[i + 1][1] if i + 1 < len(lines) else ""
                if "{" in code[m.end(1):] or (not code.rstrip().endswith(";") and nxt.strip().startswith("{")):
                    if cocoa:
                        defined_cocoa.add(m.group(1))
                    elif gs:
                        defined_gs.setdefault(m.group(1), (f, no))
    # Only Trellis's own names: an SDK name (a category on NSFont, a
    # GNUstep compat macro for an AppKit constant, a libc function) is
    # declared by the SDK on macOS.
    own = re.compile(r"^(TR|tr|kTR|gTR|_TR|_tr|TR_)\w*$")
    hidden = {n: w for n, w in gnustep_only.items() if n not in cocoa_visible and own.match(n)}
    findings = []
    if hidden:
        pat = re.compile(r"\b(" + "|".join(map(re.escape, sorted(hidden, key=len, reverse=True))) + r")\b")
        for f, lines in parsed.items():
            reported = set()
            for no, code, cocoa, gs in lines:
                if not cocoa:
                    continue
                for m in pat.finditer(code):
                    name = m.group(1)
                    if (f, name) in reported:
                        continue
                    # A method or property of the same name isn't the hidden symbol.
                    before = code[:m.start()].rstrip()
                    if before.endswith((".", "->")) or re.search(r"[\[\s]\w+\s*$", before) and code[m.end():].lstrip().startswith((":", "]")):
                        continue
                    reported.add((f, name))
                    df, dn = hidden[name]
                    findings.append(f"{os.path.relpath(f, ROOT)}:{no}: '{name}' is used where macOS compiles, "
                                    f"but declared only for GNUstep ({os.path.relpath(df, ROOT)}:{dn})")
    # Declared for both (a prototype or an extern) but defined only for
    # GNUstep: macOS compiles the call and fails to link.
    unlinked = {n: w for n, w in defined_gs.items() if n not in defined_cocoa and n in cocoa_visible
                and re.match(r"^(TR|tr|kTR|gTR|_TR|_tr|TR_)\w*$", n)}
    if unlinked:
        pat = re.compile(r"\b(" + "|".join(map(re.escape, sorted(unlinked, key=len, reverse=True))) + r")\s*\(")
        for f, lines in parsed.items():
            reported = set()
            for no, code, cocoa, gs in lines:
                if not cocoa or FUNC_DEF.match(code) or re.match(r"^\s*(extern\s+)?[A-Za-z_][\w\s\*]*\b\w+\s*\([^)]*\)\s*;", code):
                    continue
                for m in pat.finditer(code):
                    name = m.group(1)
                    if (f, name) in reported or code[:m.start()].rstrip().endswith((".", "->")):
                        continue
                    reported.add((f, name))
                    df, dn = unlinked[name]
                    findings.append(f"{os.path.relpath(f, ROOT)}:{no}: '{name}' is called where macOS compiles, "
                                    f"but defined only for GNUstep ({os.path.relpath(df, ROOT)}:{dn}): it won't link")
    for f, lines in parsed.items():
        if not f.endswith(".m"):
            continue
        uses = [(no, RUNTIME_CALL.search(code).group(1)) for no, code, cocoa, gs in lines if cocoa and RUNTIME_CALL.search(code)]
        if not uses:
            continue
        src = open(f, encoding="utf-8", errors="replace").read().split("\n")
        imported = any(cocoa and RUNTIME_IMPORT.search(src[no - 1]) for no, code, cocoa, gs in lines)
        if not imported:
            no, call = uses[0]
            findings.append(f"{os.path.relpath(f, ROOT)}:{no}: '{call}' is called where macOS compiles, "
                            f"but <objc/runtime.h> is imported only for GNUstep (or not at all)")
    for line in findings:
        print("FAIL " + line)
    print("COCOAGUARDS OK" if not findings else f"COCOAGUARDS FAIL ({len(findings)})")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
