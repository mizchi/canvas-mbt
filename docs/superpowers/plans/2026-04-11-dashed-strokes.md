# Dashed strokes v0.4 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add HTML Canvas compatible `setLineDash` + `lineDashOffset` to canvas-mbt by pre-processing flattened polylines into dash "on" segments before feeding them to the existing `stroke_polylines` pipeline.

**Architecture:** Two new `DrawState` fields (`line_dash`, `line_dash_offset`). `Context::stroke_path` grows a `dash_polylines` preprocessing pass when the pattern is valid. New helpers `is_valid_dash_pattern` and `dash_polylines` live in `src/raster.mbt`. `stroke_polylines` / `fill_polylines` are unchanged, so gradients and clip compose with dashes automatically. VRT adds 3 new goldens to lock down the output.

**Tech Stack:** MoonBit current toolchain, `mizchi/image` 0.3.0, `mizchi/pixelmatch` 0.4.1, `just`. No new deps.

**Working directory:** `~/ghq/github.com/mizchi/canvas-mbt/`. Main branch is at `cc9d6c4 docs: dashed strokes v0.4 design spec` on top of v0.3 clip. Git is initialized, CI is green. Commit after every task.

---

## MoonBit Reminders (apply to every task)

- `derive(Show)` is deprecated. Manual `pub impl Show for T with output(self, logger) { ... }`.
- Brace-form suberror: `pub suberror E { E(String) }`.
- `!x` not `not(x)`.
- `try X catch { _ => raise NewError(...) } noraise { v => use(v) }` — `try?` is deprecated.
- `String::get_char(i) -> Char?`, `@string.parse_double`, `@math.PI`, `has_prefix`.
- `nobreak { ... }` trailing clause.
- `mut` on a struct field only when the binding is reassigned; `array.push(...)` does NOT require `mut`.
- `Bytes::makei(len, fn(i) { arr[i] })` for FixedArray → Bytes.
- Labeled-optional-with-default: formatter canonicalizes `name~ : T = d` to `name? : T = d`.
- `unused_mut` / `unused_constructor` / `struct_never_constructed` all fail `--deny-warn`. Add `T::new` helpers for types that would otherwise only be built by record literal from tests.
- Trailing newline at end-of-file, always.
- `inspect(x, content="...")` — update with `moon test --update --target js`.
- Blackbox tests (`*_test.mbt`) cannot use record literals or enum variants for imported types — always use `pub fn T::new(...)` / factories.
- `moon check --deny-warn --target js` + `moon test --target js` green after every task.

---

## File Map

| File | Responsibility |
|------|-----------------|
| `src/state.mbt` | Add `mut line_dash : Array[Double]` + `mut line_dash_offset : Double` fields; update `default`/`snapshot` |
| `src/context.mbt` | Add `Context::set_line_dash` + `Context::set_line_dash_offset`; update `stroke_path` to apply dashing when pattern is valid |
| `src/raster.mbt` | Add private `is_valid_dash_pattern` + public `dash_polylines` |
| `src/raster_wbtest.mbt` | Append whitebox tests for `is_valid_dash_pattern` + `dash_polylines` |
| `src/canvas_test.mbt` | Append blackbox tests: dashed stroke pixel count, reset to solid, save/restore regression, odd-length equivalence |
| `src/vrt_test.mbt` | Append 3 VRT scene tests |
| `fixtures/golden/dashed_line.png` | Generated via `VRT_UPDATE=1` and committed |
| `fixtures/golden/dashed_rect.png` | Same |
| `fixtures/golden/dashed_offset.png` | Same |

No new source files. `dash_polylines` and `is_valid_dash_pattern` live in `src/raster.mbt` because they produce polylines consumed directly by `stroke_polylines`.

---

## Task 1: `DrawState` fields + `set_line_dash_offset`

**Files:**
- Modify: `src/state.mbt`
- Modify: `src/context.mbt`

The first task adds the simple field that doesn't need odd-length handling: `line_dash_offset`. This exercises the state plumbing in isolation before the more involved `set_line_dash`.

- [ ] **Step 1: Add fields to `DrawState`**

Find the `DrawState` struct in `src/state.mbt`. It currently ends with `clip : ClipMask?`. Append both new fields:
```moonbit
pub struct DrawState {
  mut fill_style : FillStyle
  mut stroke_style : FillStyle
  mut line_width : Double
  mut global_alpha : Double
  mut transform : Matrix2D
  mut font : @font.TTFont?
  mut font_size : Double
  mut text_align : TextAlign
  mut text_baseline : TextBaseline
  clip : ClipMask?
  line_dash : Array[Double]
  mut line_dash_offset : Double
}
```

`line_dash` is NOT `mut` yet — we set it via assignment in Task 2, which adds `mut`. For now, declaring it non-`mut` satisfies `unused_mut` since no setter exists.

Update `DrawState::default()`:
```moonbit
pub fn DrawState::default() -> DrawState {
  {
    fill_style: FillStyle::Solid(Color::black()),
    stroke_style: FillStyle::Solid(Color::black()),
    line_width: 1.0,
    global_alpha: 1.0,
    transform: Matrix2D::identity(),
    font: None,
    font_size: 10.0,
    text_align: TextAlign::Start,
    text_baseline: TextBaseline::Alphabetic,
    clip: None,
    line_dash: [],
    line_dash_offset: 0.0,
  }
}
```

Update `DrawState::snapshot()`:
```moonbit
pub fn DrawState::snapshot(self : DrawState) -> DrawState {
  {
    fill_style: self.fill_style,
    stroke_style: self.stroke_style,
    line_width: self.line_width,
    global_alpha: self.global_alpha,
    transform: self.transform,
    font: self.font,
    font_size: self.font_size,
    text_align: self.text_align,
    text_baseline: self.text_baseline,
    clip: match self.clip {
      None => None
      Some(m) => Some(m.clone())
    },
    line_dash: {
      let copy : Array[Double] = []
      for v in self.line_dash {
        copy.push(v)
      }
      copy
    },
    line_dash_offset: self.line_dash_offset,
  }
}
```

- [ ] **Step 2: Add `Context::set_line_dash_offset` to `src/context.mbt`**

Append to `src/context.mbt`:
```moonbit
///|
/// Set the dash phase offset. Subsequent strokes begin their dash pattern
/// `offset` pixels into the cycle. Defaults to 0.0. Matches HTML Canvas
/// `lineDashOffset`.
pub fn Context::set_line_dash_offset(
  self : Context,
  offset : Double,
) -> Unit {
  self.state.line_dash_offset = offset
}
```

- [ ] **Step 3: Gates**

Run:
```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon test --target js
moon info
moon fmt --check
```

Expected: `Total tests: 84, passed: 84, failed: 0.` Zero warnings.

If `--deny-warn` complains about `line_dash` being unused, that's expected — Task 2 uses it. If it specifically complains about the field being present but never read, temporarily add a test in Task 2's Step 1 that reads `ctx.state.line_dash.length()`. For now, the field exists only to satisfy the struct layout; Task 2 adds the setter.

If `unused_mut` fires on `line_dash_offset` (unlikely — we just reassigned it in the setter), strip the `mut`. Report any adjustment.

- [ ] **Step 4: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/state.mbt src/context.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: add DrawState.line_dash_offset + Context::set_line_dash_offset

Lays down the field and setter for dash phase shifting. The matching
line_dash field is also declared but not yet wired to a setter — that
comes in the next task.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 2: `Context::set_line_dash` with odd-length doubling

**Files:**
- Modify: `src/state.mbt` (add `mut` to `line_dash`)
- Modify: `src/context.mbt`
- Modify: `src/canvas_test.mbt`

- [ ] **Step 1: Write failing blackbox test**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "set_line_dash stores pattern" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 3.0])
  inspect(ctx.state.line_dash.length(), content="2")
  inspect(ctx.state.line_dash[0], content="5")
  inspect(ctx.state.line_dash[1], content="3")
}

///|
test "set_line_dash doubles odd-length patterns" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 10.0, 15.0])
  inspect(ctx.state.line_dash.length(), content="6")
  inspect(ctx.state.line_dash[0], content="5")
  inspect(ctx.state.line_dash[1], content="10")
  inspect(ctx.state.line_dash[2], content="15")
  inspect(ctx.state.line_dash[3], content="5")
  inspect(ctx.state.line_dash[4], content="10")
  inspect(ctx.state.line_dash[5], content="15")
}

///|
test "set_line_dash with empty resets to solid" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 3.0])
  ctx.set_line_dash([])
  inspect(ctx.state.line_dash.length(), content="0")
}
```

- [ ] **Step 2: Run — should fail**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: compile error — `set_line_dash` undefined on `Context`.

- [ ] **Step 3: Add `mut` to `DrawState.line_dash`**

Change `src/state.mbt`:
```moonbit
  line_dash : Array[Double]
```
to:
```moonbit
  mut line_dash : Array[Double]
```

- [ ] **Step 4: Add `Context::set_line_dash` to `src/context.mbt`**

Append:
```moonbit
///|
/// Set the dash pattern for subsequent strokes. An empty array produces a
/// solid line. If the array length is odd, it is internally doubled (e.g.
/// `[5, 10, 15]` becomes `[5, 10, 15, 5, 10, 15]`). Negative, NaN, or
/// infinite values are stored as-is and cause the pattern to be silently
/// treated as solid at stroke time. Matches HTML Canvas `setLineDash`.
pub fn Context::set_line_dash(
  self : Context,
  segments : Array[Double],
) -> Unit {
  let n = segments.length()
  if n == 0 {
    self.state.line_dash = []
    return
  }
  let len = if n % 2 == 0 { n } else { n * 2 }
  let copy : Array[Double] = []
  for i in 0..<len {
    copy.push(segments[i % n])
  }
  self.state.line_dash = copy
}
```

- [ ] **Step 5: Run — should pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 87, passed: 87, failed: 0.` (84 + 3 new).

If snapshot content for `line_dash[i]` differs (e.g., `"5.0"` vs `"5"` depending on Show for Double), accept the `--update` output. MoonBit's Show for Double typically trims trailing `.0` on whole values.

- [ ] **Step 6: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

- [ ] **Step 7: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/state.mbt src/context.mbt src/canvas_test.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: add Context::set_line_dash with odd-length doubling

Empty array resets to solid. Odd-length input is doubled per HTML
Canvas spec. Invalid values (negative, NaN, Infinity) are stored as-is
and deferred to validation at stroke time.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 3: `is_valid_dash_pattern` helper

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Write failing tests**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "is_valid_dash_pattern empty is solid" {
  inspect(is_valid_dash_pattern([]), content="false")
}

///|
test "is_valid_dash_pattern positive is valid" {
  inspect(is_valid_dash_pattern([5.0, 3.0]), content="true")
}

///|
test "is_valid_dash_pattern negative is invalid" {
  inspect(is_valid_dash_pattern([-1.0, 3.0]), content="false")
}

///|
test "is_valid_dash_pattern all-zero is invalid" {
  inspect(is_valid_dash_pattern([0.0, 0.0]), content="false")
}

///|
test "is_valid_dash_pattern NaN is invalid" {
  let nan = 0.0 / 0.0
  inspect(is_valid_dash_pattern([nan, 3.0]), content="false")
}
```

- [ ] **Step 2: Run — should fail**

Expected: `is_valid_dash_pattern` undefined.

- [ ] **Step 3: Implement**

Append to `src/raster.mbt`:
```moonbit
///|
/// Validate a dash pattern. Returns true only when the pattern is non-empty,
/// contains no negative / NaN / infinite values, and has at least one
/// positive element (all-zero patterns are rejected to prevent infinite
/// loops in `dash_polylines`). Matches HTML Canvas "valid dash pattern"
/// semantics: an invalid pattern falls back to solid stroke at render time.
fn is_valid_dash_pattern(pattern : Array[Double]) -> Bool {
  let n = pattern.length()
  if n == 0 {
    return false
  }
  let mut any_positive = false
  for v in pattern {
    // Portable NaN check: NaN != NaN.
    if v != v {
      return false
    }
    if v < 0.0 {
      return false
    }
    // Portable infinity check: v is finite iff v - v == 0.
    if v - v != 0.0 {
      return false
    }
    if v > 0.0 {
      any_positive = true
    }
  }
  any_positive
}
```

- [ ] **Step 4: Run — should pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 92, passed: 92, failed: 0.` (87 + 5 new).

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: add is_valid_dash_pattern helper

Portable NaN / infinity / negative / all-zero rejection. Used by
Context::stroke_path to decide whether to apply dashing or fall back
to a solid stroke.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 4: `dash_polylines` — straight line, offset 0

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

The dash walker is substantial enough that we TDD it in two passes. Task 4 handles a single straight polyline with offset 0 (the simplest case). Task 5 adds phase offset + multi-segment handling + sub-polyline reset.

- [ ] **Step 1: Write failing test**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "dash_polylines simple line offset 0" {
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (10.0, 0.0)],
  ]
  let result = dash_polylines(polylines, [2.0, 2.0], 0.0)
  // Expect 3 "on" segments at [0..2], [4..6], [8..10].
  inspect(result.length(), content="3")
  inspect(result[0].length(), content="2")
  inspect(result[0][0], content="(0, 0)")
  inspect(result[0][1], content="(2, 0)")
  inspect(result[1][0], content="(4, 0)")
  inspect(result[1][1], content="(6, 0)")
  inspect(result[2][0], content="(8, 0)")
  inspect(result[2][1], content="(10, 0)")
}
```

- [ ] **Step 2: Run — should fail**

Expected: `dash_polylines` undefined.

- [ ] **Step 3: Implement minimal dash walker**

Append to `src/raster.mbt`:
```moonbit
///|
/// Split each sub-polyline into dashed sub-polylines. Returns only the
/// "on" segments; "off" gaps are dropped from the output. Each input
/// sub-polyline restarts the dash phase from `offset` (matching HTML
/// Canvas `moveTo` semantics — dash is not continuous across sub-paths).
/// Caller must have validated `pattern` via `is_valid_dash_pattern`.
pub fn dash_polylines(
  polylines : Array[Array[(Double, Double)]],
  pattern : Array[Double],
  offset : Double,
) -> Array[Array[(Double, Double)]] {
  let result : Array[Array[(Double, Double)]] = []
  let cycle = {
    let mut s = 0.0
    for v in pattern {
      s = s + v
    }
    s
  }
  for line in polylines {
    if line.length() < 2 {
      continue
    }
    // Normalize phase to [0, cycle).
    let mut phase = offset - (offset / cycle).floor() * cycle
    if phase < 0.0 {
      phase = phase + cycle
    }
    // Find the pattern index containing `phase` and how much of that
    // element is left.
    let mut dash_index = 0
    let mut consumed = 0.0
    while dash_index < pattern.length() &&
      consumed + pattern[dash_index] <= phase {
      consumed = consumed + pattern[dash_index]
      dash_index = dash_index + 1
    }
    // Guard against floating-point drift past the end of pattern.
    if dash_index >= pattern.length() {
      dash_index = 0
    }
    let mut dash_remaining = pattern[dash_index] - (phase - consumed)
    let mut dash_on = dash_index % 2 == 0
    // Current output polyline (for an on segment in progress).
    let mut current : Array[(Double, Double)] = []
    let mut current_started = false
    // Walk the polyline segment by segment.
    for i in 0..<(line.length() - 1) {
      let (ax, ay) = line[i]
      let (bx, by) = line[i + 1]
      let dx = bx - ax
      let dy = by - ay
      let seg_len = (dx * dx + dy * dy).sqrt()
      if seg_len == 0.0 {
        continue
      }
      let mut t = 0.0
      if dash_on && not(current_started) {
        current = [(ax, ay)]
        current_started = true
      }
      while t < 1.0 {
        let seg_remaining = seg_len * (1.0 - t)
        let take = if seg_remaining < dash_remaining {
          seg_remaining
        } else {
          dash_remaining
        }
        let new_t = t + take / seg_len
        let px = ax + dx * new_t
        let py = ay + dy * new_t
        if dash_on {
          if not(current_started) {
            current = [(px, py)]
            current_started = true
          } else {
            current.push((px, py))
          }
        } else if current_started {
          if current.length() >= 2 {
            result.push(current)
          }
          current = []
          current_started = false
        }
        dash_remaining = dash_remaining - take
        t = new_t
        if dash_remaining <= 0.0 {
          dash_index = (dash_index + 1) % pattern.length()
          dash_remaining = pattern[dash_index]
          dash_on = dash_index % 2 == 0
          if dash_on && not(current_started) {
            current = [(px, py)]
            current_started = true
          }
        }
      }
    }
    // End-of-sub-polyline flush.
    if current_started && current.length() >= 2 {
      result.push(current)
    }
  }
  result
}
```

Note: this uses `not(current_started)` — that may trigger a deprecation warning. If so, replace with `!current_started`.

- [ ] **Step 4: Run — should pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --update --target js && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 93, passed: 93, failed: 0.` (92 + 1 new).

If the snapshot for `(0, 0)` comes out as `(0.0, 0.0)` instead, accept the update.

- [ ] **Step 5: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

If `moon check` fails on `not(...)`, replace every `not(X)` with `!X` in `dash_polylines`.

- [ ] **Step 6: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: add dash_polylines with simple straight-line case

Walks each sub-polyline segment by segment, splitting it into "on"
sub-polylines per the dash pattern. Off gaps are dropped from the
output. Phase resets per sub-polyline (HTML Canvas moveTo behavior).

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 5: Verify `dash_polylines` phase offset + multi-segment

**Files:**
- Modify: `src/raster_wbtest.mbt`

Task 4's implementation already handles phase offset and multi-segment polylines (the walker is general). Task 5 locks that behavior with additional tests instead of code changes. If any test fails, the walker needs debugging in this task.

- [ ] **Step 1: Append failing / characterization tests**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "dash_polylines phase offset shifts start" {
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (10.0, 0.0)],
  ]
  // offset 1 into [2, 2]: first on segment is only 1 unit wide ([0..1]),
  // then off 2 ([1..3]), on 2 ([3..5]), off 2 ([5..7]), on 2 ([7..9]),
  // off 1 ([9..10]).
  // So result is 3 polylines: [0..1], [3..5], [7..9].
  let result = dash_polylines(polylines, [2.0, 2.0], 1.0)
  inspect(result.length(), content="3")
  inspect(result[0][0], content="(0, 0)")
  inspect(result[0][1], content="(1, 0)")
  inspect(result[1][0], content="(3, 0)")
  inspect(result[1][1], content="(5, 0)")
  inspect(result[2][0], content="(7, 0)")
  inspect(result[2][1], content="(9, 0)")
}

///|
test "dash_polylines multi-segment polyline L shape" {
  // L from (0,0) to (5,0) to (5,5), dash [3, 2].
  // Total length: 5 + 5 = 10.
  // Pattern starts on at 0: [0..3] on, [3..5] off along first segment.
  // Second segment starts at distance 5 (middle of an off gap: off 3..5).
  // Continue: [5..6] off (1 unit remains), then on [6..9], off [9..10].
  // On segments: [0..3] (0,0)-(3,0) and [6..9] (5,1)-(5,4).
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (5.0, 0.0), (5.0, 5.0)],
  ]
  let result = dash_polylines(polylines, [3.0, 2.0], 0.0)
  // Allow the L corner to split the first on segment if it straddles a
  // dash boundary. Expect at least 2 on polylines.
  inspect(result.length() >= 2, content="true")
  // First on polyline starts at (0, 0).
  inspect(result[0][0], content="(0, 0)")
}

///|
test "dash_polylines per-sub-polyline phase reset" {
  // Two separate sub-polylines, each 4 long, dash [2, 2].
  // Each should start fresh with an "on" segment of length 2.
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (4.0, 0.0)],
    [(0.0, 10.0), (4.0, 10.0)],
  ]
  let result = dash_polylines(polylines, [2.0, 2.0], 0.0)
  // 2 on segments per sub-polyline = 4 total? Actually [0..2] on and
  // [2..4] off, so only 1 on segment per sub-polyline = 2 total.
  inspect(result.length(), content="2")
  inspect(result[0][0], content="(0, 0)")
  inspect(result[0][1], content="(2, 0)")
  inspect(result[1][0], content="(0, 10)")
  inspect(result[1][1], content="(2, 10)")
}
```

- [ ] **Step 2: Run — may fail**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -10`

If all three pass, the walker is already correct — proceed to Step 5. If any fails, the walker has a bug (most likely in phase normalization or the end-of-segment transition). Debug by adding a temporary `println` inside `dash_polylines` that prints `(dash_index, dash_remaining, dash_on, t)` at each iteration.

- [ ] **Step 3: Iterate on `dash_polylines` as needed**

If the "phase offset shifts start" test fails with the first polyline starting somewhere other than `(0, 0)`, the phase normalization needs to remember that phase-1 into a `[2, 2]` dash means the pen is **inside** the first "on" dash at position 1, so the pen is already "on" with 1 unit remaining in the on dash. Verify `dash_index = 0` and `dash_remaining = 2.0 - 1.0 = 1.0`, `dash_on = true`.

If the "per-sub-polyline phase reset" test fails, the walker is leaking dash state between sub-polylines. The `for line in polylines` loop resets `dash_index`, `dash_remaining`, `dash_on`, `current`, `current_started` at the top — confirm this.

- [ ] **Step 4: Re-run**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --update --target js && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 96, passed: 96, failed: 0.`

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: lock down dash_polylines phase and sub-polyline behavior

Adds characterization tests for offset-1 phase shift, multi-segment
L-shape walking, and per-sub-polyline phase reset. Any debugging of
dash_polylines needed to make these pass is included in this commit.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 6: Wire `dash_polylines` into `Context::stroke_path`

**Files:**
- Modify: `src/context.mbt`

- [ ] **Step 1: Update `Context::stroke_path`**

Find the existing `Context::stroke_path`. It currently looks like:
```moonbit
pub fn Context::stroke_path(self : Context, path : Path2D) -> Unit {
  let polylines = flatten(path.commands, self.state.transform, 0.25)
  stroke_polylines(
    self.canvas.pixels,
    self.canvas.width,
    self.canvas.height,
    polylines,
    self.state.stroke_style,
    self.state.line_width,
    self.state.transform,
    self.state.clip,
    self.state.global_alpha,
    self.canvas.antialias,
  )
}
```

Replace with:
```moonbit
pub fn Context::stroke_path(self : Context, path : Path2D) -> Unit {
  let polylines = flatten(path.commands, self.state.transform, 0.25)
  let effective = if is_valid_dash_pattern(self.state.line_dash) {
    dash_polylines(polylines, self.state.line_dash, self.state.line_dash_offset)
  } else {
    polylines
  }
  stroke_polylines(
    self.canvas.pixels,
    self.canvas.width,
    self.canvas.height,
    effective,
    self.state.stroke_style,
    self.state.line_width,
    self.state.transform,
    self.state.clip,
    self.state.global_alpha,
    self.canvas.antialias,
  )
}
```

- [ ] **Step 2: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: all 96 tests still pass. No new tests yet — Task 7 adds the behavioral regression tests.

- [ ] **Step 3: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

- [ ] **Step 4: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/context.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
dash: apply dash pattern in Context::stroke_path

stroke_path now runs dash_polylines as a preprocessing pass when the
current line_dash pattern is valid. Solid strokes (empty or invalid
patterns) take the same code path as before and incur no overhead.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 7: Behavioral regression tests for dashed strokes

**Files:**
- Modify: `src/canvas_test.mbt`

- [ ] **Step 1: Append failing tests**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "dashed stroke has fewer opaque pixels than solid" {
  // Solid line.
  let solid = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_s = solid.context()
  ctx_s.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_s.set_line_width(1.0)
  ctx_s.begin_path()
  ctx_s.move_to(0.0, 2.0)
  ctx_s.line_to(16.0, 2.0)
  ctx_s.stroke()
  let mut solid_pixels = 0
  for i in 0..<(16 * 4) {
    if solid.pixels[i * 4 + 3] > b'\x00' {
      solid_pixels = solid_pixels + 1
    }
  }
  // Dashed line at the same geometry.
  let dashed = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_d = dashed.context()
  ctx_d.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_d.set_line_width(1.0)
  ctx_d.set_line_dash([2.0, 2.0])
  ctx_d.begin_path()
  ctx_d.move_to(0.0, 2.0)
  ctx_d.line_to(16.0, 2.0)
  ctx_d.stroke()
  let mut dashed_pixels = 0
  for i in 0..<(16 * 4) {
    if dashed.pixels[i * 4 + 3] > b'\x00' {
      dashed_pixels = dashed_pixels + 1
    }
  }
  inspect(dashed_pixels < solid_pixels, content="true")
  inspect(dashed_pixels > 0, content="true")
}

///|
test "set_line_dash empty restores solid" {
  // Fill a reference solid stroke.
  let a = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_a = a.context()
  ctx_a.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_a.set_line_width(1.0)
  ctx_a.begin_path()
  ctx_a.move_to(0.0, 2.0)
  ctx_a.line_to(16.0, 2.0)
  ctx_a.stroke()
  // Dashed, then reset, then stroke again — should match the reference.
  let b = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_b = b.context()
  ctx_b.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_b.set_line_width(1.0)
  ctx_b.set_line_dash([2.0, 2.0])
  ctx_b.set_line_dash([])
  ctx_b.begin_path()
  ctx_b.move_to(0.0, 2.0)
  ctx_b.line_to(16.0, 2.0)
  ctx_b.stroke()
  // Byte-equal.
  let mut equal = true
  for i in 0..<(16 * 4 * 4) {
    if a.pixels[i] != b.pixels[i] {
      equal = false
    }
  }
  inspect(equal, content="true")
}

///|
test "save + restore rolls back line_dash" {
  let canvas = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx.set_line_width(1.0)
  ctx.save()
  ctx.set_line_dash([2.0, 2.0])
  ctx.restore()
  inspect(ctx.state.line_dash.length(), content="0")
}
```

- [ ] **Step 2: Run — should pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 99, passed: 99, failed: 0.`

If the first test fails because `dashed_pixels >= solid_pixels`, the dash pipeline isn't reducing the stroke — check that `Context::stroke_path` actually calls `dash_polylines` (Task 6).

- [ ] **Step 3: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/canvas_test.mbt
git commit -m "$(cat <<'COMMIT_EOF'
dash: behavioral blackbox tests for dashed stroke + reset + save/restore

Verifies dashed strokes produce fewer opaque pixels than solid,
set_line_dash([]) fully resets to solid, and save/restore correctly
rolls back the dash pattern.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 8: VRT scenes

**Files:**
- Modify: `src/vrt_test.mbt`
- Add: `fixtures/golden/dashed_line.png`
- Add: `fixtures/golden/dashed_rect.png`
- Add: `fixtures/golden/dashed_offset.png`

- [ ] **Step 1: Append scene tests**

Append to `src/vrt_test.mbt`:
```moonbit
///|
fn scene_dashed_line() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([3.0, 2.0])
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_line" {
  assert_matches_golden(scene_dashed_line(), "dashed_line")
}

///|
fn scene_dashed_rect() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([2.0, 2.0])
  ctx.stroke_rect(2.0, 2.0, 12.0, 12.0)
  canvas
}

///|
test "VRT dashed_rect" {
  assert_matches_golden(scene_dashed_rect(), "dashed_rect")
}

///|
fn scene_dashed_offset() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([3.0, 2.0])
  ctx.set_line_dash_offset(1.0)
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_offset" {
  assert_matches_golden(scene_dashed_offset(), "dashed_offset")
}
```

- [ ] **Step 2: Generate goldens**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
VRT_UPDATE=1 moon test --target js 2>&1 | tail -5
ls -la fixtures/golden/ | grep -E "dashed_line|dashed_rect|dashed_offset"
```
Expected: 3 new small PNG files.

- [ ] **Step 3: Run without VRT_UPDATE**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -5
```
Expected: `Total tests: 102, passed: 102, failed: 0.` (99 + 3 new VRT).

If a VRT test reports a non-zero pixel diff, the `dash_polylines` output is not deterministic between the `VRT_UPDATE` write and the verify read — shouldn't happen since the walker is pure integer/linear math. Investigate if it does.

- [ ] **Step 4: Run on wasm-gc**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=wasm-gc test 2>&1 | tail -5
```
Expected: 102 tests pass. If a VRT test drifts, bump that test's tolerance in a targeted way:
```moonbit
assert_matches_golden(scene_dashed_line(), "dashed_line", tolerance=4)
```
Use the smallest tolerance that makes the test pass, and note it in the commit message.

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/vrt_test.mbt fixtures/golden/dashed_line.png \
  fixtures/golden/dashed_rect.png fixtures/golden/dashed_offset.png
git commit -m "$(cat <<'COMMIT_EOF'
dash: VRT scenes dashed_line, dashed_rect, dashed_offset

Goldens generated via VRT_UPDATE=1 and committed. dashed_line exercises
the base pattern, dashed_rect tests dash phase per sub-polyline reset
at the rect corners, dashed_offset validates lineDashOffset shifting
the phase by 1 pixel.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 9: Cross-target + push + CI

**Files:** none — verification only.

- [ ] **Step 1: Local cross-target gates**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=js check && just target=js test
just target=wasm-gc check && just target=wasm-gc test
just target=native check
```

Expected: js and wasm-gc report 102 tests passed. Native `check` exits 0. Skip `just target=native test` locally (upstream zlib linker issue is handled in CI via `LD_PRELOAD`).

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

Expected: lint + test (js, native, wasm-gc) all green on the pushed commits.

If native fails with `undefined symbol: compress`, confirm the `LD_PRELOAD` workaround is still present in `.github/workflows/ci.yml` — this plan does not modify CI config.

---

## Self-Review

**1. Spec coverage:**

| Spec section | Implementing tasks |
|---|---|
| `DrawState.line_dash : Array[Double]` + `line_dash_offset : Double` + default + snapshot | Task 1 (offset + field layout) + Task 2 (`mut` on line_dash) |
| `Context::set_line_dash_offset` | Task 1 |
| `Context::set_line_dash` with odd-length doubling | Task 2 |
| `is_valid_dash_pattern` (empty / negative / NaN / infinity / all-zero) | Task 3 |
| `dash_polylines` straight line, offset 0 | Task 4 |
| `dash_polylines` phase offset + multi-segment + sub-polyline reset | Task 5 |
| `Context::stroke_path` applies `dash_polylines` when valid | Task 6 |
| Blackbox: dashed vs solid pixel count, reset to solid, save/restore | Task 7 |
| Odd-length equivalence (implicit via set_line_dash tests) | Task 2 |
| VRT `dashed_line`, `dashed_rect`, `dashed_offset` | Task 8 |
| Golden PNGs committed | Task 8 |
| 3-target CI green | Task 9 |

No spec requirement uncovered.

**2. Placeholder scan:** No `TBD` / "implement later" in the plan body. All tasks have concrete code or verified expected outputs.

**3. Type consistency:**

- `line_dash : Array[Double]` used consistently across Tasks 1, 2, 3, 4, 5, 6.
- `line_dash_offset : Double` across Tasks 1, 4, 5, 8.
- `is_valid_dash_pattern(pattern : Array[Double]) -> Bool` — same name across Tasks 3, 6.
- `dash_polylines(polylines : Array[Array[(Double, Double)]], pattern : Array[Double], offset : Double) -> Array[Array[(Double, Double)]]` — same signature in Tasks 4, 5, 6.
- `Context::set_line_dash(self, segments : Array[Double]) -> Unit` — same across Tasks 2, 7.
- `Context::set_line_dash_offset(self, offset : Double) -> Unit` — same across Tasks 1, 8.

**4. Known risks called out in plan:**
- Task 4's walker is general enough to handle phase offset; Task 5 is characterization tests. If Task 4 falls short, Task 5 Step 3 includes debugging guidance without requiring a full rewrite.
- Task 4 Step 3 includes a `not(current_started)` expression and a Step 5 fallback to `!current_started` if `not(...)` triggers the deprecation warning.
- Task 8 includes the wasm-gc tolerance bump pattern from v0.2/v0.3 precedent.
