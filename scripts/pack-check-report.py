#!/usr/bin/env python3
"""pack-check's report: summary.json and the contact sheet (index.html).

    pack-check-report.py OUT_DIR THEME

Reads OUT_DIR/runs.tsv (view, appearance, width, exit code, file) and the
frames JSON trellis-render wrote for each run.
"""
import hashlib
import html
import json
import os
import sys


def main():
    out, theme = sys.argv[1], sys.argv[2]
    runs = []
    with open(os.path.join(out, "runs.tsv"), encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 5:
                continue
            name, appearance, width, rc, src = parts
            tag = f"{name}-{appearance}-{width}"
            entry = {"view": name, "appearance": appearance, "width": int(width),
                     "exit": int(rc), "source": src, "png": f"png/{tag}.png",
                     "errors": [], "warnings": 0, "fellThrough": [], "inherited": [], "packs": {}}
            jpath = os.path.join(out, "json", tag + ".json")
            try:
                with open(jpath, encoding="utf-8") as j:
                    doc = json.load(j)
            except (OSError, ValueError):
                doc = None
                entry["missing"] = True
                # No frames: the markup didn't load. Keep trellis-render's reason.
                try:
                    with open(os.path.join(out, "log", tag + ".log"), encoding="utf-8", errors="replace") as lg:
                        why = [l.strip() for l in lg if l.startswith("trellis-render:") or l.startswith("run-headless:")]
                    entry["loadError"] = why[-1] if why else "no frames written"
                except OSError:
                    entry["loadError"] = "no log"
            if doc:
                for finding in doc.get("lint", []):
                    if finding.get("severity") == "error":
                        entry["errors"].append({k: finding.get(k) for k in ("rule", "message", "path")})
                    elif finding.get("severity") == "warning":
                        entry["warnings"] += 1
                packs = doc.get("rolePacks", {})
                entry["packs"] = packs
                # A role the pack leaves to the fallback on purpose (<inherit>)
                # is a choice, not a gap (adwaita).
                inherited = set(doc.get("rolesInherited", []))
                entry["inherited"] = sorted(inherited)
                entry["fellThrough"] = sorted(r for r, p in packs.items() if p == "fallback" and r not in inherited)
                entry["activeTheme"] = doc.get("activeTheme")
                if doc.get("packError"):
                    entry["packError"] = doc["packError"]
            runs.append(entry)

    # An appearance the theme doesn't support renders the same pixels as
    # the first one: say so, rather than count it as covered (fun-themes).
    def digest(e):
        try:
            with open(os.path.join(out, e["png"]), "rb") as f:
                return hashlib.sha256(f.read()).hexdigest()
        except OSError:
            return None
    appearances = []
    for e in runs:
        if e["appearance"] not in appearances:
            appearances.append(e["appearance"])
    first = {(e["view"], e["width"]): digest(e) for e in runs if appearances and e["appearance"] == appearances[0]}
    unsupported = []
    for a in appearances[1:]:
        same = [e for e in runs if e["appearance"] == a]
        if same and all(digest(e) is not None and digest(e) == first.get((e["view"], e["width"])) for e in same):
            unsupported.append(a)
            for e in same:
                e["sameAs"] = appearances[0]

    used = sorted({r for e in runs for r in e["packs"]})
    fell = sorted({r for e in runs for r in e["fellThrough"]})
    inherited_all = sorted({r for e in runs for r in e["inherited"]})
    summary = {
        "theme": theme,
        "runs": runs,
        "rolesUsed": used,
        "rolesFellThrough": fell,
        "rolesInherited": inherited_all,
        "appearancesRequested": appearances,
        "appearancesNotSupported": unsupported,
        "lintErrors": sum(len(e["errors"]) for e in runs),
        "loadErrors": sorted({e["loadError"] for e in runs if e.get("loadError")}),
        "packErrors": sorted({e["packError"] for e in runs if e.get("packError")}),
        "failedRenders": [f'{e["view"]}-{e["appearance"]}-{e["width"]}' for e in runs if e["exit"] not in (0, 1, 3)],
    }
    with open(os.path.join(out, "summary.json"), "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)

    # The contact sheet: one row per view, one tile per appearance x width,
    # in the manifest's order, so two themes' sheets line up tile for tile.
    views = []
    for e in runs:
        if e["view"] not in views:
            views.append(e["view"])
    esc = html.escape
    rows = []
    for v in views:
        tiles = []
        for e in (r for r in runs if r["view"] == v):
            bad = len(e["errors"])
            state = "fail" if bad or e.get("loadError") or e["exit"] not in (0, 1) else "ok"
            notes = []
            if bad:
                notes.append(f"{bad} lint error(s): " + "; ".join(
                    esc(f'[{x["rule"]}] {x["message"]}') for x in e["errors"][:4]))
            if e.get("loadError"):
                notes.append("didn't load: " + esc(e["loadError"]))
            if e.get("packError"):
                notes.append("pack: " + esc(e["packError"]))
            if e["exit"] not in (0, 1, 3):
                notes.append(f"render exited {e['exit']}")
            note = "<br>".join(notes) or "clean"
            tiles.append(
                f'<figure class="{state}"><a href="{esc(e["png"])}"><img loading="lazy" src="{esc(e["png"])}" '
                f'alt="{esc(v)} {esc(e["appearance"])} {e["width"]}"></a>'
                f'<figcaption><b>{esc(e["appearance"])} · {e["width"]}</b> {note}</figcaption></figure>')
        rows.append(f'<section><h2>{esc(v)}</h2><div class="tiles">{"".join(tiles)}</div></section>')

    fell_html = ", ".join(esc(r) for r in fell) or "none"
    inherited_html = ", ".join(esc(r) for r in summary["rolesInherited"]) or "none"
    page = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pack check: {esc(theme)}</title>
<style>
:root {{ --bg:#f6f6f4; --fg:#1d1d1b; --dim:#6b6b66; --ok:#2e7d32; --bad:#c62828; --card:#fff; --line:#ddd; }}
@media (prefers-color-scheme: dark) {{ :root:not([data-theme="light"]) {{ --bg:#1b1b1a; --fg:#eee; --dim:#a5a5a0; --card:#262624; --line:#3a3a38; }} }}
body {{ background:var(--bg); color:var(--fg); font:14px/1.45 system-ui, sans-serif; margin:0; padding:16px; }}
h1 {{ font-size:20px; margin:0 0 4px; }} h2 {{ font-size:15px; margin:24px 0 8px; }}
.meta {{ color:var(--dim); margin:0 0 8px; }}
.tiles {{ display:flex; gap:12px; overflow-x:auto; align-items:flex-start; }}
figure {{ margin:0; background:var(--card); border:1px solid var(--line); border-radius:6px; padding:6px; flex:none; }}
figure.fail {{ border-color:var(--bad); }}
figure img {{ display:block; height:360px; width:auto; }}
figcaption {{ font-size:12px; color:var(--dim); max-width:420px; padding-top:4px; }}
figure.fail figcaption {{ color:var(--bad); }}
</style></head><body>
<h1>Pack check: {esc(theme)}</h1>
<p class="meta">{len(runs)} renders · {summary["lintErrors"]} lint error(s) ·
{len(summary["failedRenders"])} crashed{(" (" + esc(", ".join(summary["failedRenders"])) + ")") if summary["failedRenders"] else ""} ·
pack errors: {esc("; ".join(summary["packErrors"]) or "none")} ·
appearances: {esc(", ".join(appearances))}{(" (" + esc(", ".join(unsupported)) + ": identical to " + esc(appearances[0]) + ", so not supported)") if unsupported else ""} ·
roles that fell through to the fallback: {fell_html} ·
left to the fallback on purpose (&lt;inherit&gt;): {inherited_html}</p>
{"".join(rows)}
</body></html>"""
    with open(os.path.join(out, "index.html"), "w", encoding="utf-8") as f:
        f.write(page)
    crashed = summary["failedRenders"]
    print(f"pack-check: {len(runs)} renders, {summary['lintErrors']} lint error(s), "
          f"{len(summary['loadErrors'])} load error(s), {len(crashed)} crashed"
          + (f" ({', '.join(crashed)})" if crashed else "")
          + f", fell through: {fell_html}")


if __name__ == "__main__":
    main()
