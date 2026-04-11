# AA sub-pixel over-coverage fix v0.7 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the v0.6 "AA sub-pixel over-coverage" non-goal by storing real edge endpoints (`sy`, `ey`) on the `Edge` struct and using them for the precise sub-row active-edge check in `fill_polylines_aa` and `rasterize_clip` AA branch.

**Architecture:** Add 2 `Double` fields to the private `Edge` struct in `src/raster.mbt`. Populate them in `build_edges` from the existing normalized `sy` / `ey` locals. Change 2 sub-row check lines (one in `fill_polylines_aa`, one in `rasterize_clip`) from integer-bound comparisons to `e.sy <= sample_y && sample_y < e.ey`. Add 2 regression wbtest. Conditionally regenerate any VRT goldens that shift due to the fix.

**Tech Stack:** MoonBit current toolchain, no new deps.

**Working directory:** `~/ghq/github.com/mizchi/canvas-mbt/`. Main branch is at `a64b6cc docs: AA sub-pixel over-coverage fix v0.7 design spec` on top of v0.6 build_edges fix (117 tests passing). Git is initialized, CI is green. Commit after every task.

---

## MoonBit Reminders (apply to every task)

- `derive(Show)` is deprecated. Use manual `pub impl Show`.
- No `mut` on struct fields unless the binding is reassigned.
- Trailing newline on every file.
- `inspect(x, content="...")` — update via `moon test --update --target js`.
- `moon check --deny-warn --target js` + `moon test --target js` must stay green after every task.
- `priv struct` fields can be added freely — no `.mbti` surface change.
- Integer-bound to precise sub-row check is a 1-line change each, so each file edit is small.

---

## File Map

| File | Responsibility |
|------|-----------------|
| `src/raster.mbt` | Add 2 fields to `Edge` struct. Populate in `build_edges` record literal. Update 2 sub-row check lines (one in `fill_polylines_aa` ~line 191, one in `rasterize_clip` AA branch ~line 693). |
| `src/raster_wbtest.mbt` | Append 2 regression tests. |
| `fixtures/golden/*.png` | Conditionally regenerate any PNGs that shift. Visual review each changed file. |

No new files. No public API changes. No test file format changes.

---

## Task 1: Atomic fix (Edge fields + populate + 2 sub-row checks + 2 new tests)

The entire correctness fix is small enough to land in one atomic commit: 2 new `Edge` fields + 2 sub-row check lines + 2 new wbtest. Any existing test failures from coverage reduction are handled via `moon test --update` with manual verification.

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Read current Edge struct, build_edges, and the two sub-row checks**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
sed -n '1,37p' src/raster.mbt
sed -n '185,200p' src/raster.mbt
sed -n '685,705p' src/raster.mbt
```

Confirm:
- `Edge` has 5 fields (y_top, y_bot, x, dx, winding).
- `build_edges` populates the record literal on line ~30 with those 5 fields.
- `fill_polylines_aa` has a sub-row check `e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double()` around line 191.
- `rasterize_clip` has the same check around line 693.

If any line numbers or structure differs from this, investigate before proceeding.

- [ ] **Step 2: Write failing tests**

Append to `src/raster_wbtest.mbt`:

```moonbit
///|
test "fill_polylines_aa skips sub-rows outside true edge range" {
  // Rectangle 0.4 pixels tall: (2, 3.3) -> (6, 3.7). Its vertical edges
  // span sy=3.3, ey=3.7. Under the OLD integer-bound sub-row check,
  // sub-rows 3.125 and 3.875 would be marked active (they fall in
  // [y_top=3, y_bot=4) but OUTSIDE the true edge range [3.3, 3.7)).
  // That produces over-coverage.
  //
  // Under the fix (e.sy <= sample_y < e.ey), only sub-rows 3.375 and
  // 3.625 are active, so coverage is ~50% instead of ~100%.
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 3.3), (6.0, 3.3), (6.0, 3.7), (2.0, 3.7), (2.0, 3.3)],
  ]
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    true,
  )
  let center_alpha = pixels[(3 * 8 + 4) * 4 + 3].to_int()
  // Under OLD implementation: center_alpha ~= 255 (fully covered by
  // phantom sub-rows). Under fix: ~128 (2 of 4 sub-rows active).
  // Assert partial (between 0 and 200) — fails under OLD.
  inspect(center_alpha > 0, content="true")
  inspect(center_alpha < 200, content="true")
}

///|
test "rasterize_clip AA skips sub-rows outside true edge range" {
  let mask = ClipMask::new(8, 8)
  for i in 0..<mask.data.length() {
    mask.data[i] = b'\x00'
  }
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 3.3), (6.0, 3.3), (6.0, 3.7), (2.0, 3.7), (2.0, 3.3)],
  ]
  rasterize_clip(mask, polylines, true)
  let center = mask.data[3 * 8 + 4].to_int()
  inspect(center > 0, content="true")
  inspect(center < 200, content="true")
  // Row 4 must be empty — the rectangle is entirely above y=3.7.
  for x in 0..<8 {
    inspect(mask.data[4 * 8 + x], content="b'\\x00'")
  }
}
```

- [ ] **Step 3: Run tests, confirm BOTH new tests FAIL**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -20
```

Expected: 2 test failures:
- `fill_polylines_aa skips sub-rows outside true edge range` — `center_alpha < 200` fails because OLD emits full coverage (~255).
- `rasterize_clip AA skips sub-rows outside true edge range` — `center < 200` fails for the same reason.

If either test unexpectedly passes, the OLD implementation isn't producing phantom sub-row contributions for this specific test geometry — try expanding the rectangle to `(2, 3.2)-(6, 3.8)` or similar variations until both tests fail on the current code. Document any adjustment.

- [ ] **Step 4: Add `sy` and `ey` fields to `Edge`**

In `src/raster.mbt`, find the `priv struct Edge` definition (lines 3-9) and add two new `Double` fields:

```moonbit
priv struct Edge {
  y_top : Int
  y_bot : Int
  sy : Double
  ey : Double
  x : Double
  dx : Double
  winding : Int
}
```

- [ ] **Step 5: Populate `sy` and `ey` in `build_edges`**

Find the record literal at line ~30 that pushes an Edge:

```moonbit
edges.push({ y_top, y_bot, x: x_at_top, dx: slope, winding })
```

Change to:

```moonbit
edges.push({ y_top, y_bot, sy, ey, x: x_at_top, dx: slope, winding })
```

The locals `sy` and `ey` already exist in the enclosing scope (from the
`if y0 < y1 { (y0, y1, ...) } else { (y1, y0, ...) }` destructuring 4 lines
earlier). No other changes to `build_edges`.

- [ ] **Step 6: Update `fill_polylines_aa` sub-row check**

In `src/raster.mbt`, find `fill_polylines_aa` around line 146. Inside the
inner loop around line 190, find:

```moonbit
for e in edges {
  if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
    let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
    active.push((x_at, e.winding))
  }
}
```

Replace the condition with:

```moonbit
for e in edges {
  if e.sy <= sample_y && sample_y < e.ey {
    let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
    active.push((x_at, e.winding))
  }
}
```

The `x_at` calculation is unchanged. `e.x` is still computed at `y = y_top`
in `build_edges`, and the offset `sample_y - e.y_top.to_double()` steps to
the sub-row correctly even when `y_top < sy` (extrapolation is fine).

- [ ] **Step 7: Update `rasterize_clip` AA sub-row check**

In `src/raster.mbt`, find `rasterize_clip` (public function, further down
in the file). It has an AA branch with a similar check around line 693:

```moonbit
if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
  let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
  active.push((x_at, e.winding))
}
```

Change to:

```moonbit
if e.sy <= sample_y && sample_y < e.ey {
  let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
  active.push((x_at, e.winding))
}
```

Identical pattern to the `fill_polylines_aa` change.

- [ ] **Step 8: Run tests**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -30
```

Three possible outcomes:

**Outcome A — all 119 tests pass**: ideal. Proceed to Step 10.

**Outcome B — some existing wbtest/canvas_test failures from coverage reduction**: AA tests with hand-coded "fully covered" pixel assertions may now see partial coverage on sub-pixel-height edges. Run `moon test --update --target js` to auto-update snapshots, then manually verify each update in Step 9.

**Outcome C — VRT tests fail**: expected if round_cap / round_join / dashed_round_cap have sub-pixel arc samples. These need regeneration in Task 2 — proceed to Step 10 without updating VRT goldens here.

- [ ] **Step 9: Manual verification of any wbtest snapshot updates**

For every wbtest whose `inspect content=` literal was auto-updated by Step 8, read the new value and confirm it represents a coverage *reduction* on sub-pixel-height edges (the expected direction of the fix). Reject any update that:
- Drops a pixel from "fully covered" to "empty" (geometric regression).
- Shifts coverage to a completely different row.
- Inverts alpha pattern (e.g., inside of a shape becomes empty).

Document each accepted snapshot update in the commit message (list the test names).

If any update looks wrong, revert the change (`git checkout src/raster.mbt`) and investigate why the fix affects that test differently than expected.

- [ ] **Step 10: Gates**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

Expected: all green (except possibly failing VRT tests — those are Task 2's scope).

If `moon test --target js` has remaining FAILURES, check whether they're ALL VRT tests. If YES, commit anyway — Task 2 handles VRT. If NO (non-VRT tests failing), STOP and report BLOCKED with the specific failures.

- [ ] **Step 11: Commit**

Stage `src/raster.mbt`, `src/raster_wbtest.mbt`, and any `src/canvas_test.mbt` snapshot updates. DO NOT stage `fixtures/golden/` in this commit.

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
# Optionally also: git add src/canvas_test.mbt (only if snapshots updated)
git commit -m "$(cat <<'COMMIT_EOF'
raster: fix AA sub-pixel over-coverage via Edge.sy/ey fields

Adds sy and ey Double fields to the private Edge struct (real edge
endpoints after winding normalization). fill_polylines_aa and
rasterize_clip AA branch use them for precise sub-row active-edge
checks instead of the loose integer-bound `y_top <= sample_y < y_bot`
pattern.

Closes the "AA sub-pixel over-coverage" non-goal from v0.6: edges
spanning less than one pixel row in y (e.g., sy=3.3, ey=3.7) no
longer emit phantom crossings at sub-rows outside the true edge
range.

Adds 2 regression wbtest (fill_polylines and rasterize_clip variants).
Existing wbtest/canvas_test snapshots updated where sub-pixel
coverage reduction shifts hand-coded pixel values — each verified
to represent a geometric improvement, not a regression.

VRT goldens regenerated in the next commit if affected.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

## Self-Review after Task 1

- 2 new tests present and passing?
- `Edge` struct has 7 fields total (5 original + sy + ey)?
- `build_edges` record literal populates sy, ey?
- `fill_polylines_aa` sub-row check uses `e.sy / e.ey`?
- `rasterize_clip` AA sub-row check uses `e.sy / e.ey`?
- AA-off paths (`fill_polylines`, `clear_polylines`, `rasterize_clip` AA-off branch) unchanged?
- Any existing tests with snapshot updates manually verified?
- Commit does NOT include `fixtures/golden/` changes?

---

## Task 2: Conditional VRT golden regeneration

**Files:**
- Modify (conditional): up to 18 PNG files in `fixtures/golden/`

This task regenerates only VRT goldens that shifted under the AA sub-pixel fix, visually reviews each, and commits only if shifts are geometrically correct.

- [ ] **Step 1: Identify failing VRT tests**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | grep -E "failed|VRT" | tail -20
```

Expected cases:
- **No VRT failures**: skip the entire Task 2. Proceed to Task 3.
- **VRT failures**: document which tests fail. Likely candidates: `round_cap`, `round_join`, `dashed_round_cap`, possibly `arc_circle` or `rounded_rect_clip`.

- [ ] **Step 2: Regenerate all goldens**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
VRT_UPDATE=1 moon test --target js 2>&1 | tail -5
```

Expected: all 119 tests pass (goldens written to disk under VRT_UPDATE=1).

- [ ] **Step 3: Check which goldens changed**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git diff --stat fixtures/golden/
```

List the changed PNGs. This is the set that needs visual review.

- [ ] **Step 4: Visual review**

Use this Python script to ASCII-dump each changed golden:

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
python3 <<'PY'
import os, sys, subprocess
try:
    from PIL import Image
except ImportError:
    sys.exit("Install Pillow: pip3 install Pillow")

# Get the list of changed goldens from git diff.
result = subprocess.run(
    ["git", "diff", "--name-only", "fixtures/golden/"],
    capture_output=True, text=True, check=True,
)
changed = [line.strip() for line in result.stdout.splitlines() if line.strip()]
if not changed:
    print("No changed goldens.")
    sys.exit(0)

for path in changed:
    if not os.path.exists(path):
        continue
    img = Image.open(path)
    w, h = img.size
    name = os.path.basename(path).removesuffix(".png")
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

For each changed golden, verify:

**`round_cap`** — semicircular cap shapes still visible on left and right. Small coverage reduction acceptable (sub-pixel arc samples near the cap boundary).

**`round_join`** — outer arc at vertex (13, 3) still bulges up-right. Arc may be slightly thinner but geometry preserved.

**`dashed_round_cap`** — rounded dash ends still visible. Dash lengths unchanged.

**`arc_circle`** — full circle still round, AA boundary may have slightly different partial-alpha values.

**`rounded_rect_clip`** — corners still rounded. Clip mask shapes preserved.

**Rejection criteria**: if any golden shows a clearly wrong shape (e.g., `round_cap` losing one side of a cap, `round_join` arc flipping to the inner side, `arc_circle` becoming visibly square), STOP and investigate. Revert the goldens (`git checkout fixtures/golden/`), report BLOCKED.

- [ ] **Step 5: Verify tests without VRT_UPDATE**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -5
```
Expected: `Total tests: 119, passed: 119, failed: 0.`

- [ ] **Step 6: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon fmt --check
git add fixtures/golden/
git commit -m "$(cat <<'COMMIT_EOF'
vrt: regenerate goldens for AA sub-pixel over-coverage fix

Sub-pixel-height edge coverage reduction shifts arc-based scenes
slightly. All changed goldens visually reviewed via ASCII art dump:
coverage reductions are geometrically consistent with the fix,
outer-side arcs preserved, no shape regressions.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

If Step 1 showed no VRT failures (goldens byte-identical), skip this task entirely — no commit needed.

---

## Task 3: Cross-target + push + CI

**Files:** none — verification only.

- [ ] **Step 1: Local cross-target gates**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=js check && just target=js test
just target=wasm-gc check && just target=wasm-gc test
just target=native check
```

Expected: js and wasm-gc report 119 tests passed. Native `check` exits 0. Skip `just target=native test` locally (upstream zlib linker issue handled in CI).

If wasm-gc VRT tests fail with `tolerance=0` but pass at `tolerance > 0`, note it but don't bump yet — wait to see if CI (Linux) behaves the same. The fix uses pure Double comparisons which have been deterministic across targets in v0.1-v0.6.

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

If any target fails, investigate. Most likely cause: wasm-gc VRT drift at tolerance=0. If the failure is a single pixel diff in one scene, bump that test's tolerance minimally and commit a follow-up fix. Do NOT widen tolerance on the initial commit.

---

## Self-Review

**1. Spec coverage:**

| Spec section | Implementing tasks |
|---|---|
| Add `sy`, `ey` Double fields to Edge | Task 1 Step 4 |
| Populate `sy`, `ey` in build_edges | Task 1 Step 5 |
| Update `fill_polylines_aa` sub-row check | Task 1 Step 6 |
| Update `rasterize_clip` AA sub-row check | Task 1 Step 7 |
| Add 2 regression wbtest (fill_polylines + rasterize_clip) | Task 1 Step 2 |
| Conditional VRT regeneration + visual review | Task 2 |
| wasm-gc tolerance=0 parity | Task 3 Step 1 |
| 3-target CI green | Task 3 Step 3 |
| AA-off paths unchanged (no code path modified) | Implicit — Task 1 touches only AA-on code |
| Outer y_min/y_max loop bounds unchanged | Implicit — Task 1 doesn't touch them |

No spec requirement uncovered.

**2. Placeholder scan:** No `TBD` / "similar to Task N". Task 1 Step 3 has an explicit fallback ("if test unexpectedly passes, expand rectangle") which is concrete guidance, not a placeholder.

**3. Type consistency:**

- `Edge` struct: 7 fields across all tasks.
- `fill_polylines_aa` signature unchanged.
- `rasterize_clip` signature unchanged.
- `fill_polylines` signature unchanged.
- `ClipMask` type unchanged.

**4. Risks documented in the plan:**

- Task 1 Step 3: if new tests pass on OLD code, adjust geometry
- Task 1 Step 9: manual verification of snapshot updates with rejection criteria
- Task 2 Step 4: rejection criteria for VRT shape regressions
- Task 3 Step 1: note wasm-gc VRT drift if it happens, but don't bump tolerance proactively

**5. Estimated test count:**
- Current: 117
- After Task 1: 119 (+2 new)
- Tasks 2-3: 119 (verification only)
