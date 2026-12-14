# Where Trellis differs from the browser: gap list and pseudo-classes

Status: draft for review (0.12 cycle). Source: AIManager's Helpdesk
"waiting on you" page, built in both HTML and Trellis and measured
against each other (repros R1–R6, AIManager chat #6720). Verified at
341670e (0.11.0 candidate) and 04d6e2c.

## 1. Properties accepted but ignored

TRStyle accepted these 11 names (TRVisualProperties in TRStyle.m), lint
passed them, and no code applied them: `line-height`, `font-family`,
`font-style`, `text-overflow`, `box-shadow`, `visibility`, `z-index`,
`opacity`, `font` (the shorthand), `cursor`, `container-name`. On
draft/responsiveness-c `line-height` and `font-style` are applied, and
trellis-lint warns about the other 9 (`unsupported`,
TRUnsupportedProperties(), kept in step by dead-properties.py).

These are the worst kind of difference: an author writes valid CSS, gets
no warning, and the page still doesn't match. The table of
not-implemented names, its keep-in-step test and the lint warnings that
read it are tracked separately (gnustep-cssbox, 0.12). Each name comes
off the table when it's implemented.

## 2. Bugs: the style says X, Trellis draws Y

| # | What | Platforms | Repro | Owner |
|---|------|-----------|-------|-------|
| B1 | `line-height` not applied: 14 px at 1.35 gave a 17 px line, not 18.9. **Fixed on draft/responsiveness-c** (R1 now matches: 19 and 24) | both | R1 | Trellis (TRApplyTextStyle, the measuring cache key) |
| B2 | No line break after a hyphen (UAX #14 class HY): "● invitor-implementation · idle" at 170 px takes 3 lines, not 2 | GNUstep only; Cocoa breaks correctly | R6 | GNUstep (GSHorizontalTypesetter). **libs-gui patch ready** (6b9e105 on ~/git/gnustep/libs-gui-series-hyphen, branch ai-policy/typesetter-hyphen-break, on master fd4e8f3c1): with it R6 takes 2 lines; the patch's test fails 3 checks without it. To go upstream after #103, and for gnustep-cli to carry; R6 keeps its linux mark until Trellis's toolchain has it |
| B3 | A label is 4 px wider than its text (NSTextField's 2 px inset on each side), so text sits 2 px in from where a browser puts it | Cocoa only | R5 (#line against the button's title) | Trellis: measure and place labels without the cell inset, or document it |

## 3. Gaps: nothing in Trellis expresses it

Ordered by how often a real page needs it and how cheap it is. The
order is a proposal; Dan sets the priorities.

| Id (order) | Gap | Today | Approach | Cost |
|-------|-----|-------|----------|------|
| G1 | `opacity` | done for boxes in 0.14 (Cocoa: alphaValue; GNUstep: a veil in the colour behind, exact on a plain background); was: accepted, ignored | `alphaValue` on the view (layer-backed on Cocoa); paint-only, no layout (already in the paint-only list) | small |
| G2 | `font-family`, `font-style` | done in 0.13 for labels and controls (`font-family`: a comma list, a font name then a family, `monospace`/`system-ui`/`sans-serif` mapped) | NSFontManager lookup with the generic families mapped (`system-ui`, `monospace`, `serif`); part of the text-measure key | small–medium |
| G3 | `letter-spacing` | **done on draft/responsiveness-c** (R2 matches: 8 px wider, browser 7.92); was: lint unknown property | NSKernAttributeName in the label's attributed string; part of the text-measure key | small |
| G4 | Button `background` and `border-radius` | **done on draft/responsiveness-c** (R5 matches on Linux: 27 px tall, padding + one line; 24 px wider than its text); was: lint warning, a bordered push button 37 px tall that ignored both | extend TRFlatButtonCell, which already draws its own title; let the flat button's height follow its padding and line box | medium |
| G5 | Colour on part of a text (`<span>`) | **done on draft/responsiveness-c** (R3 loads and matches on Linux: 2 lines in 184 px, the span drawn in #b9b9b3); was: lint error | runs in TRRichLabel; spans take visual properties only (color, font-weight, font-style), never layout ones | medium |
| G6 | Structural pseudo-classes (`:first-child`, `:first-of-type` …) | **done on draft/responsiveness-c** (R4 loads and matches on Linux: the first tier at y 8, the second 16 px below); resolved at load, `template-structural` lint for `<virtual>` rows; was: lint error | resolve at load, see §4 | medium |
| G7 | `text-overflow: ellipsis` | accepted, ignored | NSLineBreakByTruncatingTail when `white-space: nowrap` | small |
| G8 | `box-shadow` | accepted, ignored | a layer shadow on Cocoa; drawn by hand on GNUstep (no layers) | medium; looks different on each platform |
| G9 | State pseudo-classes (`:hover`, `:focus`, `:disabled`) | `:hover` and `:active` at the end of a selector since 0.14 (a box tracks the pointer); `:focus`, `:disabled` still a lint error (a focused button draws the platform's ring by default since 0.14; `outline: none` turns it off); was: lint error | conditional styles, see §4 | large |
| — | `visibility`, `z-index`, `cursor` | accepted, ignored | `visibility: hidden` maps to hidden-but-laid-out; `z-index` to the order of subviews; `cursor` to cursor rects | small each, rarely needed |

Rule for every new property: it goes into the text-measure key when it
changes the size of text (line-height, letter-spacing, font-family,
font-style), and into the paint-only list when it doesn't (opacity,
box-shadow, span colour), so that layout and drawing never disagree.

## 3a. What's left, ranked for GNUstep app consumers (at ad77511)

Each row was reproduced on draft/responsiveness-c at ad77511 (fixtures
in Tests/Reference/html, or the one-line case given). "Distinguishes a
fix" is the check that fails today and passes once it's fixed.

| Rank | Id | Why it matters to an app | Reproduced | Distinguishes a fix |
|---|---|---|---|---|
| 1 | B2 | Wrong line count, so wrong height, for ordinary content with hyphens (agent and host names): the layout itself differs, on every GNUstep app | R6: 3 lines at 170 px, browser 2 (known, linux) | R6 `#nm lines <= 2`; its linux mark comes off. Upstream fix is the GNUstep typesetter; a Trellis-side zero-width break after `-` in labels would also flip it |
| 2 | G6 | A stylesheet using `:first-child` / `:last-child` (separators, first-row spacing) doesn't load at all | R4: "unsupported selector '.tier:first-of-type'" (rejected, both) | R4 loads and its checks match; a lint/markup test that `:first-child` matches only the first element |
| 3 | G1 | `opacity` for muted or disabled-looking parts is silently ignored | `.o { opacity: 0.3; background-color: #000 }` on white draws solid #000000 | a pixel check: the box reads about #b3b3b3 (30% black over white) |
| 4 | G2 | `font-family: monospace` for ids, code and numbers is ignored | "iiiiiiiiii" measures 30 px with and without `font-family: monospace` | the monospace label is wider than the proportional one and `isFixedPitch` |
| 5 | G9 | `:hover`, `:focus`, `:disabled` styles don't load | `.b:hover { color: red }`: "unsupported selector" | a view test: `tr_setControlsEnabled: NO` applies the `:disabled` rule, and re-enabling removes it |
| 6 | B3 | Label text 2 px in from the browser position, labels 4 px wider (Cocoa only) | R5 `#line width - go.intrinsic.width` = 4 on macOS (known, macos) | that R5 check; its macos mark comes off. Moves every Cocoa label 2 px, so the reference dumps change |
| 7 | G7 | Only `text-overflow: clip` (the CSS default) differs: a `white-space: nowrap` label always ends in "…" | two nowrap labels, with and without `text-overflow: ellipsis`, both draw "A long status line t…" at 140 px | the label without `text-overflow` truncates with NSLineBreakByClipping (no "…"), the one with it keeps the ellipsis |
| 8 | G8 | `box-shadow` on cards is ignored: cosmetic, and would look different on each platform | `.s { box-shadow: 0 2px 6px #000 }` draws no shadow | a pixel check below the box edge |
| 9 | — | `visibility`, `z-index`, `cursor`: rarely needed in app screens | lint `unsupported` | one check each when implemented |

Status at 1da33b4 (draft/responsiveness-c), Linux: rank 2 (G6) is done
in 1da33b4; rank 1 (B2) has a libs-gui patch (6b9e105) and keeps R6's
linux mark until Trellis's toolchain carries it. Two other fixes since
ad77511: 7b23287 (no display mark for a box restyled outside a window;
AIManager's launch redraws 7,346 to 6,613) and ad77511 itself (a styled
button keeps its title colour across -setTitle:). make check 4051/4051
and 204/204 (SELECTORMATCH, DEADPROPERTIES, warning cases 10/10),
check-gui (all), check-reference, check-migration, check-html-parity
(R1 to R5 match, R6 known) and parity (GNUstep theme) pass. macOS at
1da33b4 (trellis-conformance, mac-02 arm64): no build warnings; make
check (SELECTORMATCH, DEADPROPERTIES, warning cases 10/10),
check-html-parity (R1 to R6 match there, R4 too; the only known entry is
B3), check-view 22/22 (BOXPAINT's title colour; REPAINT's off-window
check with 0 pixels differing under layer backing), check-reference,
check-migration, check-importers and check-preview pass. Next by rank: G1 (opacity). G2 (font-family) is done in 0.13.

## 4. Pseudo-classes

Selector matching (TRMarkup.m, parseSelector) handles type, `.class`,
`#id`, compounds, and descendant and `>` combinators. A `:` in a
selector is an error ("unsupported selector"). Rules are matched once,
when the markup loads. The only styles evaluated at run time are
conditional ones (`@container`), through
`-addConditionalStyle:when:forSubview:`.

That splits pseudo-classes into two kinds:

**Structural** (`:first-child`, `:last-child`, `:nth-child(an+b)`,
`:first-of-type`, `:last-of-type`, `:only-child`, `:not(simple)`) depend
only on the markup tree. They can be resolved in TRMarkup at load, like
the selectors that already work: a compound gains a list of structural
tests, the specificity counts each as a class (as CSS does), and the
rule index stays keyed on the compound's id, class or type. Notes:
- Count siblings in the markup, not the visible views. `hidden="yes"`
  and `display: none` don't change which element is `:first-child`,
  which matches CSS.
- `<virtual>` rows are copies of one template, so `:nth-child(odd)` for
  zebra rows has to be resolved per row index when TRVirtualBox
  configures a row. Until that exists, lint rejects structural
  pseudo-classes inside a `<virtual>` template rather than resolving them
  wrongly.
- Changing the tree at run time (insertions through the API) doesn't
  re-match. That's the same as classes today, and it should be
  documented rather than fixed in this step.

This covers R4 and is the recommended first step.

**State** (`:hover`, `:focus`, `:focus-visible`, `:active`, `:disabled`,
`:checked`) change while the window is open. Rather than a second style
system, they should be conditions on the existing conditional-style
path: the loader adds a rule with `when: "state(hover)"`, and the box
re-evaluates it when the state changes, the way it re-evaluates
container conditions after a layout. Each state needs a source:

| State | Source on Cocoa and GNUstep |
|-------|-----------------------------|
| `:hover` | a tracking area per styled view (mouseEntered/Exited) |
| `:focus`, `:focus-visible` | the window's first responder (TRBoxView already follows key-view changes for Tab order) |
| `:active` | mouse down on the control, ended at mouse up |
| `:disabled` | `-isEnabled` on NSControl; `tr_setControlsEnabled:` for boxes |
| `:checked` | NSButton state for checkbox and radio |

Constraints: state styles must be paint-only (colour, background,
border colour, opacity), never layout, so that hovering never reflows
the page. Lint should enforce that, the same way the paint-only list
does for transitions. Under reduced motion, nothing animates.

Recommendation: structural first (0.12, medium); state pseudo-classes
only when an app needs hover feedback that a native control doesn't
already give it, with `:disabled` and `:focus-visible` as the most
useful.

## 5. Conformance coverage

`make check-html-parity` (scripts/check-html-parity.py, both platforms,
window-free) renders the fixtures in Tests/Reference/html (R1–R6 from
the AIManager comparison) and checks them against the browser's layout.
The checks are written to hold in any font: a CSS value that doesn't
depend on the font (a 24 px line box), or a difference against a plain
sibling (letter-spacing adds 7.92 px; a styled button is its padding plus
one line). Replay in check-reference can't see these, because it fixes
every text leaf at its recorded size.

A check that differs today carries a `known` mark with its id here (B1,
G4 …) for each platform where it differs. A fixture that fails to load
carries a `rejected` mark. When a fix lands, its check starts to match
and the run fails until the mark is removed, so a fix shows up in the
diff. B2 stays marked on Linux only: Cocoa already breaks after the
hyphen.

At 04d6e2c on macOS: R6 matches; R1 (B1) and R5 (G4) are known
differences; R2 (G3), R3 (G5) and R4 (G6) are rejected at load.

At 04ab6ac on Linux (draft/responsiveness-c): R1, R2, R3 and R5 match;
R4 (G6) is rejected at load and R6 (B2) is a known difference. The two
latest fixes: 9882e5e (G4: a styled button draws its background and
radius and is its padding around one line; BOXPAINT) and 04ab6ac (G5:
<span> colour, weight and style; font-style on labels with an italic
face; RICHTEXT). Linux at 04ab6ac: make check 4051/4051 and 204/204
with DEADPROPERTIES, check-gui (all), check-reference, check-migration,
check-html-parity and parity (GNUstep theme) pass.

On macOS at 721ba6b with trellis-conformance's test fixes (85f8ea8):
0 build warnings; check, check-html-parity (R1, R2, R3, R5 and R6 match,
R4 rejected), BOXPAINT and RICHTEXT pass, and the italic-label check
runs there (an italic face is installed). The styled button rendered
off-screen draws its rounded fill (radius clamped to half its height),
a darker fill when pressed, and half alpha when disabled. Two test
fixes were Cocoa measuring, not the code: R5's width is now measured
against the button's own title, because a Cocoa label is 4 px wider
than its text (B3, found here, known on macOS only; Linux passes it),
and RICHTEXT converts colours to sRGB on Cocoa. Not checked: a plain
bezel button's title in dark appearance on screen (an off-screen render
with a forced appearance lost it, probably an artifact of that render).
