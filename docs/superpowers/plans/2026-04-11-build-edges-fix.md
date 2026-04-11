# build_edges scanline correction v0.6 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the `build_edges` scanline rasterizer to use the scanline-center sampling convention (`ceil(sy - 0.5)` / `ceil(ey - 0.5)`), eliminating two correctness bugs: near-horizontal edge drop and half-integer edge misplacement.

**Architecture:** Change 2 lines in `build_edges` in `src/raster.mbt`. Add 2 new whitebox tests that specifically exercise the fixed cases. Audit existing whitebox / blackbox tests for hand-coded pixel assertions that shift, update as needed. Regenerate all 18 VRT goldens via `VRT_UPDATE=1` and visually verify each before committing.

**Tech Stack:** MoonBit current toolchain, `@math` built-in, VRT framework (`mizchi/pixelmatch`). No new deps.

**Working directory:** `~/ghq/github.com/mizchi/canvas-mbt/`. Main branch is at `c2275d6 docs: build_edges scanline correction v0.6 design spec` on top of v0.5 lineCap/lineJoin. 115 tests passing, CI green. Commit after every task.

---

## MoonBit Reminders (apply to every task)

- `derive(Show)` is deprecated. Manual `pub impl Show for T with output(self, logger) { ... }`.
- `!x` not `not(x)`; `try X catch { _ => raise ... } noraise { v => use(v) }`; `String::get_char(i)`; `@math.PI` uppercase.
- `nobreak { ... }` trailing clause on for/while.
- `mut` on a struct field only when the binding is reassigned.
- Trailing newline on every file.
- `inspect(x, content="...")` — update via `moon test --update --target js`.
- `moon check --deny-warn --target js` + `moon test --target js` must stay green after every task.
- **Visual review VRT goldens**: after regenerating, use an ASCII-art dump (the pattern from L-Task 10 of the lineCap plan) to verify each changed PNG is geometrically correct. If round_join or any arc-based scene looks WRONG, stop and revert.

---

## File Map

| File | Responsibility |
|------|-----------------|
| `src/raster.mbt` | Change 2 lines in `build_edges` (y_top, y_bot formulas). Optionally apply the same fix to `clear_polylines` if it uses the same pattern. |
| `src/raster_wbtest.mbt` | Add 2 new tests for the fixed cases (near-horizontal edge, half-integer vertical edge). Update any existing hand-coded pixel assertions that shift. |
| `src/canvas_test.mbt` | Update any hand-coded blackbox pixel assertions that shift. Expected 0-3 updates. |
| `fixtures/golden/*.png` | Regenerate all 18 goldens via `VRT_UPDATE=1 just test`. Visual review each changed PNG. |

No new files. No public API changes.

---

## Task 1: New failing test — near-horizontal edge

**Files:**
- Modify: `src/raster_wbtest.mbt` (append)

This task adds a NEW test that demonstrates the bug. The test must FAIL on the current code and PASS after Task 3 lands the formula change. We land it as a failing test first so Task 3's work has a clear completion criterion.

Actually — MoonBit's test runner treats any failing test as a hard CI failure, so we can't commit a red test. The task order must be: Task 1 writes the test in the same commit as the fix. Let me restructure.

**CORRECTION**: Tasks 1+2+3 land together in one commit: the formula fix + both new tests + any whitebox repair. Below is the merged single-task version (Task 1: "formula fix + new tests").

---

## Task 1: `build_edges` formula fix + two new tests

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Read the current `build_edges` body**

Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
sed -n '10,40p' src/raster.mbt
```

Confirm the current code matches:
```moonbit
fn build_edges(polylines : Array[Array[(Double, Double)]]) -> Array[Edge] {
  let edges : Array[Edge] = []
  for line in polylines {
    if line.length() >= 2 {
      for i in 0..<(line.length() - 1) {
        let (x0, y0) = line[i]
        let (x1, y1) = line[i + 1]
        if y0 != y1 {
          let (sy, ey, sx, ex, winding) = if y0 < y1 {
            (y0, y1, x0, x1, 1)
          } else {
            (y1, y0, x1, x0, -1)
          }
          let y_top = sy.ceil().to_int()
          let y_bot = ey.ceil().to_int()
          if y_top < y_bot {
            let slope = (ex - sx) / (ey - sy)
            let x_at_top = sx + slope * (y_top.to_double() - sy)
            edges.push({ y_top, y_bot, x: x_at_top, dx: slope, winding })
          }
        }
      }
    }
  }
  edges
}
```

- [ ] **Step 2: Append the two new whitebox tests (still failing)**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "near-horizontal edge is not dropped" {
  // Triangle with all vertices between y=3 and y=4, so its edges are
  // sub-pixel in height. The edges (0, 3.1) -> (4, 3.9) and
  // (4, 3.9) -> (2, 3.5) both cross y = 3.5 (pixel row 3 center),
  // so at least one pixel on row 3 should be filled.
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 3.1), (4.0, 3.9), (2.0, 3.5), (0.0, 3.1)],
  ]
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  let mut any_filled = false
  for x in 0..<8 {
    if pixels[(3 * 8 + x) * 4 + 3] > b'\x00' {
      any_filled = true
    }
  }
  inspect(any_filled, content="true")
}

///|
test "half-integer vertical edge fills correct rows" {
  // Rectangle from (2, 2.5) to (6, 4.5). Its vertical edges span
  // y=[2.5, 4.5). Scanline centers: row 2 center = 2.5 (boundary,
  // included in half-open [sy, ey)), row 3 center = 3.5 (interior),
  // row 4 center = 4.5 (upper boundary, excluded).
  // Expected: rows 2 and 3 filled, row 4 NOT filled.
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 2.5), (6.0, 2.5), (6.0, 4.5), (2.0, 4.5), (2.0, 2.5)],
  ]
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  inspect(pixels[(2 * 8 + 3) * 4 + 3] > b'\x00', content="true")
  inspect(pixels[(3 * 8 + 3) * 4 + 3] > b'\x00', content="true")
  inspect(pixels[(4 * 8 + 3) * 4 + 3], content="b'\\x00'")
}
```

- [ ] **Step 3: Run tests to confirm BOTH new tests FAIL**

Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -15
```
Expected: 2 test failures with messages like:
- `near-horizontal edge is not dropped ... expected "true", got "false"`
- `half-integer vertical edge fills correct rows ... expected "true", got "false"` OR `expected "b'\\x00'", got "b'\\xff'"`

This confirms the current bug: the `near-horizontal` triangle produces no output on row 3, and the `half-integer` rectangle either fails the "row 2 filled" check or the "row 4 not filled" check (depending on which way the 1-row shift lands).

If the new tests accidentally PASS on the current code, the bug may be gated by a different check — stop and investigate.

- [ ] **Step 4: Apply the formula fix to `build_edges`**

In `src/raster.mbt`, find the two lines:
```moonbit
          let y_top = sy.ceil().to_int()
          let y_bot = ey.ceil().to_int()
```

Replace with:
```moonbit
          let y_top = (sy - 0.5).ceil().to_int()
          let y_bot = (ey - 0.5).ceil().to_int()
```

Leave everything else in `build_edges` unchanged, including the `if y_top < y_bot` guard.

- [ ] **Step 5: Run tests — new tests should PASS, existing tests may or may not**

Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -20
```

Three possible outcomes:

**Outcome A** — all 117 tests pass (115 existing + 2 new). Proceed to Step 7.

**Outcome B** — 117 tests pass but some VRT tests drift (tolerance > 0). This is expected for `arc_circle`, `round_cap`, etc. — proceed to Task 2 for golden regeneration.

Wait — the VRT tests are tolerance=0 by default and will FAIL if the goldens shift. If they fail, treat it as Outcome C.

**Outcome C** — some existing tests fail. Expected failure sources:
- Hand-coded pixel assertions in `raster_wbtest.mbt` (stroke expansion, rotated CTM)
- Hand-coded pixel assertions in `canvas_test.mbt`
- VRT tests comparing to the v0.5 goldens

Document every failure. For each failed test, one of:
1. **Wbtest or blackbox with hand-coded pixel**: update the `inspect` content literal via `moon test --update --target js`. AFTER updating, manually verify the new value is geometrically correct (not just rubber-stamping the regression).
2. **VRT test**: do NOT update via `VRT_UPDATE` yet — that's Task 2's job. Note the failing VRT names.

Run `moon test --update --target js` to auto-update any wbtest / canvas_test snapshots:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --update --target js 2>&1 | tail -20
```

Re-run `moon test --target js` and confirm the only remaining failures are VRT (if any). If there are still non-VRT failures after the update, investigate manually.

- [ ] **Step 6: Manual verification of any wbtest that had pixel shifts**

For every wbtest where Step 5's `--update` changed a snapshot, manually verify:
1. Open the test source.
2. Read the new expected content.
3. Mentally model the geometry: does the new pixel/byte value match what the corrected scanline rasterizer SHOULD produce?
4. If the shift is 1 row and the geometry involves non-integer vertices, accept.
5. If the shift introduces an obviously wrong pattern (e.g., a rectangle losing its entire top row, an arc going backwards), STOP and revert the formula change.

List each updated test in the commit message.

- [ ] **Step 7: Commit (wbtest + canvas_test level, NOT VRT yet)**

Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```
Expected: all clean (except possibly failing VRT tests — those are handled in Task 2).

If `moon test --target js` still has VRT failures but wbtest + canvas_test are all green, commit the wbtest fix WITHOUT the VRT regeneration:

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/raster_wbtest.mbt src/canvas_test.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
raster: fix build_edges scanline-center formula

Changes y_top/y_bot formulas from ceil(sy)/ceil(ey) to
ceil(sy - 0.5)/ceil(ey - 0.5) to match the scanline-center sampling
convention used by fill_polylines and fill_polylines_aa.

Fixes two correctness bugs:
1. Near-horizontal edges that cross a scanline center but span less
   than one pixel row in y were being dropped entirely.
2. Half-integer edges (sy=2.5, ey=4.5) were placed one row too low.

Adds two new whitebox tests exercising both cases. Existing
whitebox / blackbox pixel assertions updated where the new formula
produced 1-row shifts (geometrically verified).

VRT goldens regenerated in the next commit.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 2: Regenerate VRT goldens

**Files:**
- Modify: `fixtures/golden/*.png` (up to 18 goldens)

- [ ] **Step 1: Run `moon test --target js` and list failing VRT tests**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -30
```

Document which VRT tests are failing. Expected non-failures (integer-vertex scenes):
- `rect_red`, `stroke_line`, `linear_horizontal`, `radial_center`,
  `nested_clip`, `clip_save_restore`, `dashed_line`, `dashed_rect`,
  `dashed_offset`, `square_cap`.

Expected failures (non-integer-vertex scenes):
- `aa_triangle`, `arc_circle`, `linear_rotated`, `rounded_rect_clip`,
  `round_cap`, `round_join`, `dashed_round_cap`.

- [ ] **Step 2: Regenerate all goldens**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
VRT_UPDATE=1 moon test --target js 2>&1 | tail -5
```

Expected: `Total tests: 117, passed: 117, failed: 0.` (all tests pass in update mode since `assert_matches_golden` writes the current output as the new golden when `VRT_UPDATE=1`).

- [ ] **Step 3: Check which goldens changed**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git diff --stat fixtures/golden/
```

List the PNG files that differ. This is the set that needs visual review.

- [ ] **Step 4: Visual review of each changed golden**

For every changed PNG, use this Python script (requires PIL via the system python3 — if not available, `pip3 install Pillow` first) to dump an ASCII-art representation:

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
python3 <<'PY'
import os, sys
try:
    from PIL import Image
except ImportError:
    print("Install Pillow: pip3 install Pillow")
    sys.exit(1)

changed_files = []
for name in sorted(os.listdir("fixtures/golden")):
    if name.endswith(".png"):
        changed_files.append(name.removesuffix(".png"))

for name in changed_files:
    path = f"fixtures/golden/{name}.png"
    img = Image.open(path)
    w, h = img.size
    print(f"=== {name} ({w}x{h}) ===")
    for y in range(h):
        row = ""
        for x in range(w):
            pixel = img.getpixel((x, y))
            if len(pixel) == 4:
                r, g, b, a = pixel
            else:
                r, g, b = pixel
                a = 255
            if a == 0:
                row += " "
            elif a < 64:
                row += "."
            elif a < 160:
                row += "o"
            elif a < 240:
                row += "O"
            else:
                row += "#"
        print(row)
    print()
PY
```

For each changed golden, verify the ASCII art represents the expected geometry:

**`aa_triangle`** — lower-left triangle filled white. The hypotenuse (upper-right diagonal) should be a smooth AA edge with partial-coverage pixels.

**`arc_circle`** — filled circle. Should be round, centered, with smooth AA boundary.

**`linear_rotated`** — gradient fill at 45°. Should still be a rotated gradient with the original color stops.

**`rounded_rect_clip`** — clip mask applied, interior filled. Should show a rounded rectangle with smooth AA corners; outside the clip should be black (alpha 0).

**`round_cap`** — horizontal thick stroke with rounded ends. Should show a rectangular center with semicircular caps on left and right.

**`round_join`** — L-shape thick stroke. OUTER corner should be a smooth arc (bulging up-right from the vertex), not a sharp miter and not a flat bevel. CRITICAL: verify the arc is on the OUTER side (up-right of the corner at (13, 3)), NOT the inner side.

**`dashed_round_cap`** — dashed horizontal stroke with rounded dash ends. Each dash should have semicircular ends.

**Rejection criteria**: if any golden shows
- A rectangle losing its entire top or bottom row
- An arc collapsing to a single pixel or going the wrong direction
- A rounded_rect_clip with the rounded side on the inside instead of the outside
- Any pattern that looks qualitatively different from the v0.5 version

STOP. Revert `build_edges` formula change (`git checkout src/raster.mbt`), regenerate goldens back to v0.5 state (`git checkout fixtures/golden/`), and re-brainstorm. Do NOT commit broken goldens.

- [ ] **Step 5: Run non-VRT_UPDATE verification**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -5
```
Expected: `Total tests: 117, passed: 117, failed: 0.`

- [ ] **Step 6: Commit VRT goldens**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add fixtures/golden/
git commit -m "$(cat <<'COMMIT_EOF'
vrt: regenerate goldens for build_edges scanline fix

Non-integer-vertex scenes (aa_triangle, arc_circle, linear_rotated,
rounded_rect_clip, round_cap, round_join, dashed_round_cap) shift
by ~1 row due to the corrected scanline-center sampling convention.
All changed goldens visually reviewed via ASCII art dump: shifts are
geometrically consistent with the fix, no regressions.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 3: `clear_polylines` audit + optional fix

**Files:**
- Modify (maybe): `src/raster.mbt`

`clear_polylines` has its own scanline loop that may or may not use the same `ceil(sy)` pattern. Review and fix if needed.

- [ ] **Step 1: Inspect `clear_polylines` in `src/raster.mbt`**

Search for it:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
grep -n "clear_polylines" src/raster.mbt
```

Read the function body. Look for `sy.ceil()` / `ey.ceil()` or similar patterns.

- [ ] **Step 2: Determine if the same fix applies**

Three possible states:

**State A**: `clear_polylines` calls `build_edges` internally — it automatically gets the fix from Task 1. No further action needed. Skip to Step 4.

**State B**: `clear_polylines` has its own inline scanline loop with the OLD formula. Apply the same `(sy - 0.5).ceil()` / `(ey - 0.5).ceil()` fix.

**State C**: `clear_polylines` uses a different rasterization strategy (e.g. direct y_min/y_max integer walk). No fix needed; no change.

- [ ] **Step 3: If State B, apply the patch**

Make the same 2-line formula change in `clear_polylines`. Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon test --target js 2>&1 | tail -5
```

Verify all 117 tests still pass. If the `clear_rect bypasses clip` test (from L-Task 6 of the clip plan) fails due to the clear rect shifting by 1 row, revert the clear_polylines change and document that `clear_polylines` intentionally uses the OLD formula (a 1-row inconsistency we accept for v0.6).

- [ ] **Step 4: Commit (only if Task 3 made a change)**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
raster: apply scanline-center fix to clear_polylines

Consistency patch: clear_polylines now uses the same
ceil(sy - 0.5)/ceil(ey - 0.5) formulas as build_edges. No new tests
needed — existing clear_rect tests cover the behavior.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

If Task 3 made no change (State A or C, or State B reverted), skip the commit and proceed to Task 4.

---

## Task 4: Cross-target + push + CI

**Files:** none — verification only.

- [ ] **Step 1: Local cross-target gates**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=js check && just target=js test
just target=wasm-gc check && just target=wasm-gc test
just target=native check
```

Expected:
- js: 117 tests passed
- wasm-gc: 117 tests passed
- native check: exit 0

Skip `just target=native test` locally (upstream zlib linker issue handled in CI).

- [ ] **Step 2: Push**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git push
```

- [ ] **Step 3: Watch CI**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
gh run watch --exit-status
```

Expected: lint + test (js, native, wasm-gc) all green.

If any target fails, investigate. Most likely cause: wasm-gc VRT drift at tolerance=0. If so, bump tolerance minimally for the affected scene only and document in a follow-up commit.

---

## Self-Review

**1. Spec coverage:**

| Spec section | Implementing tasks |
|---|---|
| Change build_edges y_top / y_bot formula | Task 1 |
| Add "near-horizontal edge is not dropped" test | Task 1 |
| Add "half-integer vertical edge" test | Task 1 |
| Regenerate 18 VRT goldens with visual review | Task 2 |
| `clear_polylines` audit | Task 3 |
| Whitebox test audit + update | Task 1 Step 5-6 |
| Blackbox test audit | Task 1 Step 5 |
| wasm-gc VRT determinism (tolerance=0) | Task 4 Step 1 |
| 3-target CI green | Task 4 Step 3 |

No spec requirement uncovered.

**2. Placeholder scan:** No `TBD` / "similar to Task N". Task 1 Step 6's manual verification is guided by specific geometric expectations (rectangle top/bottom, arc direction, etc.) rather than being left open.

**3. Type consistency:**
- `build_edges` formula uses the same (`sy - 0.5`, `ey - 0.5`) syntax in both lines.
- `fill_polylines` / `fill_polylines_aa` / `stroke_polylines` / `rasterize_clip` signatures are unchanged.
- `Edge` struct is unchanged (no new fields).
- VRT framework (`assert_matches_golden`) is unchanged.

**4. Key risks documented in the plan:**
- Task 1 Step 6 explicitly says to STOP and revert if the formula change produces a wrong golden (rectangle losing a row, arc collapsing, etc.)
- Task 2 Step 4 has per-scene expected geometry for visual review
- Task 3 has State A/B/C branching depending on `clear_polylines` structure
- Task 4 Step 3 anticipates wasm-gc VRT drift as the most likely CI failure

**5. Estimated test count:**
- Current: 115
- After Task 1: 117 (+2 new, no new failures)
- Tasks 2-4: still 117 (just golden and verification changes)
