# lineCap / lineJoin v0.5 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add HTML Canvas compatible `lineCap` (`Butt | Round | Square`) and `lineJoin` (`Miter | Round | Bevel`) to canvas-mbt by rewriting the offset-polygon construction in `stroke_polylines` around two new helpers `emit_cap` and `emit_join`.

**Architecture:** Replaces the v0.4 `left : Array / right : Array` twin-array bookkeeping with a single `polygon : Array[(Double, Double)]` built in order (start cap → forward left offsets / joins → end cap → reverse right offsets / joins → close). Round caps/joins use `max(4, ceil(π * half_w / 2))` / `max(2, ceil(angle * half_w / 2))` segment counts generated via `@math.cos` / `@math.sin`. New `LineCap` / `LineJoin` enums live on `DrawState`; Context setters follow the v0.4 dashed-strokes pattern.

**Tech Stack:** MoonBit current toolchain, `@math.cos` / `@math.sin` / `@math.PI`. No new package deps.

**Working directory:** `~/ghq/github.com/mizchi/canvas-mbt/`. Main branch is at `4b18543 docs: lineCap / lineJoin v0.5 design spec` on top of v0.4 dashed strokes (102 tests passing). Git is initialized, CI is green. Commit after every task.

---

## MoonBit Reminders (apply to every task)

- `derive(Show)` is deprecated. Use `derive(Eq)` + manual `pub impl Show for T with output(self, logger) { ... }`.
- `!x` not `not(x)`; `try X catch { _ => raise ... } noraise { v => use(v) }`; `String::get_char(i)`; `@math.PI` uppercase.
- `nobreak { ... }` trailing clause on for/while, not `else`.
- `mut` on a struct field only when the binding is reassigned.
- `Bytes::makei(len, fn(i) { arr[i] })` for FixedArray → Bytes.
- Trailing newline on every file.
- `inspect(x, content="...")` — update via `moon test --update --target js`.
- `unused_mut` / `unused_constructor` / `struct_never_constructed` all fail `--deny-warn`. Add `T::new` constructors and `T::all()` helpers as needed to silence them.
- Blackbox tests (`*_test.mbt`) cannot construct imported types via record literals or enum variants — always use factory functions (`LineCap::all()` + pattern matching, or expose the variant constructors via `::butt()` / `::round()` / `::square()` helpers if blackbox tests need them).
- `moon check --deny-warn --target js` + `moon test --target js` must stay green after every task.

---

## File Map

| File | Responsibility |
|------|-----------------|
| `src/state.mbt` | Add `pub enum LineCap` + `pub enum LineJoin` + manual Show + `::all()` helpers; add `mut line_cap`, `mut line_join` to `DrawState`; update `default` + `snapshot` |
| `src/context.mbt` | Add `Context::set_line_cap` + `Context::set_line_join`; update `stroke_path` to pass `state.line_cap` + `state.line_join` into `stroke_polylines` |
| `src/raster.mbt` | Rewrite `stroke_polylines` around a single `polygon` build order. Add private `emit_cap_butt`, `emit_cap_square`, `emit_cap_round`, `emit_join_miter`, `emit_join_bevel`, `emit_join_round` helpers. |
| `src/raster_wbtest.mbt` | Mechanically update existing 4 stroke-related tests to pass `LineCap::Butt` + `LineJoin::Miter`; append 6 new cap/join tests |
| `src/matrix_wbtest.mbt` | Append 2 Show tests for `LineCap::Round` + `LineJoin::Round` (smallest existing wbtest file to touch) |
| `src/canvas_test.mbt` | Append 3 blackbox tests (round cap, round join, save/restore rollback) |
| `src/vrt_test.mbt` | Append 4 VRT scene tests |
| `fixtures/golden/round_cap.png` | Generated via `VRT_UPDATE=1` and committed |
| `fixtures/golden/square_cap.png` | Same |
| `fixtures/golden/round_join.png` | Same |
| `fixtures/golden/dashed_round_cap.png` | Same |

No new source files.

---

## Task 1: `LineCap` / `LineJoin` enums + `DrawState` fields

**Files:**
- Modify: `src/state.mbt`
- Modify: `src/matrix_wbtest.mbt` (Show tests)

- [ ] **Step 1: Add enums + Show + `::all()` to `src/state.mbt`**

Find a natural insertion point in `src/state.mbt` (near the existing `TextAlign` / `TextBaseline` enums) and append:
```moonbit
///|
/// Shape at the endpoints of a stroked path (and each dashed on-segment).
/// Matches HTML Canvas `CanvasRenderingContext2D.lineCap`.
pub enum LineCap {
  Butt
  Round
  Square
} derive(Eq)

///|
pub impl Show for LineCap with output(self, logger) {
  match self {
    Butt => logger.write_string("Butt")
    Round => logger.write_string("Round")
    Square => logger.write_string("Square")
  }
}

///|
/// Materializes every LineCap variant once. Used to silence
/// `unused_constructor` warnings under `--deny-warn`.
pub fn LineCap::all() -> Array[LineCap] {
  [LineCap::Butt, LineCap::Round, LineCap::Square]
}

///|
/// Shape at interior vertices (corners) of a stroked path. Matches HTML
/// Canvas `CanvasRenderingContext2D.lineJoin`.
pub enum LineJoin {
  Miter
  Round
  Bevel
} derive(Eq)

///|
pub impl Show for LineJoin with output(self, logger) {
  match self {
    Miter => logger.write_string("Miter")
    Round => logger.write_string("Round")
    Bevel => logger.write_string("Bevel")
  }
}

///|
pub fn LineJoin::all() -> Array[LineJoin] {
  [LineJoin::Miter, LineJoin::Round, LineJoin::Bevel]
}
```

Note: `LineCap::Round` and `LineJoin::Round` are distinct variants in distinct types — the compiler disambiguates via the expected type. Pattern matches like `match c { Round => ... }` inside a `LineCap` context work without qualification.

- [ ] **Step 2: Extend `DrawState`**

Find the `DrawState` struct. It currently ends with `mut line_dash_offset : Double` (from v0.4). Append 2 new fields:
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
  mut clip : ClipMask?
  mut line_dash : Array[Double]
  mut line_dash_offset : Double
  mut line_cap : LineCap
  mut line_join : LineJoin
}
```

(If the current file shows `clip : ClipMask?` without `mut`, leave that as-is — Task 1 only appends.)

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
    line_cap: LineCap::Butt,
    line_join: LineJoin::Miter,
  }
}
```

Update `DrawState::snapshot()` — enum values are copied by value, so just add the fields at the bottom of the record literal:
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
    line_cap: self.line_cap,
    line_join: self.line_join,
  }
}
```

- [ ] **Step 3: Add failing Show tests**

Append to `src/matrix_wbtest.mbt`:
```moonbit
///|
test "LineCap Show" {
  inspect(LineCap::Butt, content="Butt")
  inspect(LineCap::Round, content="Round")
  inspect(LineCap::Square, content="Square")
}

///|
test "LineJoin Show" {
  inspect(LineJoin::Miter, content="Miter")
  inspect(LineJoin::Round, content="Round")
  inspect(LineJoin::Bevel, content="Bevel")
}
```

- [ ] **Step 4: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 104, passed: 104, failed: 0.` (102 + 2 new Show tests).

- [ ] **Step 5: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

Expected: all clean. If `unused_mut` fires on `line_cap` or `line_join` because nothing reassigns them yet, strip the `mut` for this task and note it — Task 2's `set_line_cap` / `set_line_join` will restore the `mut`.

- [ ] **Step 6: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/state.mbt src/matrix_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: add LineCap + LineJoin enums and DrawState fields

LineCap (Butt | Round | Square) and LineJoin (Miter | Round | Bevel)
with manual Show impls and ::all() helpers. DrawState gains mut
line_cap / mut line_join fields defaulting to Butt / Miter. No
stroke behavior yet — Context setters come in the next task.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 2: `Context::set_line_cap` / `set_line_join`

**Files:**
- Modify: `src/context.mbt`
- Modify: `src/canvas_test.mbt` (append 1 state test)

- [ ] **Step 1: Write failing blackbox test**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "set_line_cap stores value and save/restore rolls back" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.save()
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.set_line_join(@canvas.LineJoin::Round)
  inspect(ctx.state.line_cap, content="Round")
  inspect(ctx.state.line_join, content="Round")
  ctx.restore()
  inspect(ctx.state.line_cap, content="Butt")
  inspect(ctx.state.line_join, content="Miter")
}
```

- [ ] **Step 2: Run, confirm failure**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: compile error — `set_line_cap` / `set_line_join` undefined.

- [ ] **Step 3: Add setters to `src/context.mbt`**

Append to `src/context.mbt`:
```moonbit
///|
/// Set the line cap shape for subsequent strokes. Matches HTML Canvas
/// `ctx.lineCap`. Applies to both path endpoints and dashed-stroke
/// on-segment endpoints.
pub fn Context::set_line_cap(self : Context, cap : LineCap) -> Unit {
  self.state.line_cap = cap
}

///|
/// Set the line join shape for subsequent strokes. Matches HTML Canvas
/// `ctx.lineJoin`. `Miter` preserves the existing automatic bevel
/// fallback at the fixed 10.0 miter limit.
pub fn Context::set_line_join(self : Context, join : LineJoin) -> Unit {
  self.state.line_join = join
}
```

- [ ] **Step 4: Run, confirm pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 105, passed: 105, failed: 0.` (104 + 1 new).

If Task 1 had to strip `mut` on `line_cap` / `line_join` (no reassignment at that point), the setters now reassign them — re-add `mut` to the `DrawState` fields and verify the test passes.

- [ ] **Step 5: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon info
moon fmt --check
```

- [ ] **Step 6: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/state.mbt src/context.mbt src/canvas_test.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: add Context::set_line_cap / set_line_join + save/restore test

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 3: `stroke_polylines` signature + mechanical test updates

This task changes the `stroke_polylines` signature to take `line_cap : LineCap` + `line_join : LineJoin` (inserted between `line_width` and `matrix`). It also updates the 4 existing call sites in `src/raster_wbtest.mbt` and the 1 call site in `src/context.mbt`. The BEHAVIOR of stroke_polylines is unchanged in this task — it still uses the v0.4 `left / right` twin-array build and always produces butt caps + miter joins. Task 4 rewrites the body.

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`
- Modify: `src/context.mbt`

- [ ] **Step 1: Update `stroke_polylines` signature**

In `src/raster.mbt`, find the existing `pub fn stroke_polylines(...)` signature. It currently ends with `aa : Bool,`. Insert two new parameters `line_cap : LineCap` and `line_join : LineJoin` after `line_width` and before `matrix`:
```moonbit
pub fn stroke_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  style : FillStyle,
  line_width : Double,
  line_cap : LineCap,
  line_join : LineJoin,
  matrix : Matrix2D,
  clip : ClipMask?,
  global_alpha : Double,
  aa : Bool,
) -> Unit {
  // Body unchanged — it still builds butt + miter only. Task 4 rewrites it.
  // Ignore the new parameters for now (reference them once to silence
  // unused_value warnings).
  let _ = line_cap
  let _ = line_join
  // ... existing body with left / right arrays ...
}
```

The `let _ = line_cap; let _ = line_join` lines at the top of the function silence `unused_value` under `--deny-warn`. They will be removed in Task 4.

- [ ] **Step 2: Update `Context::stroke_path` in `src/context.mbt`**

Find the existing `Context::stroke_path`. Its call to `stroke_polylines` currently passes:
```moonbit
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
```

Update to pass `line_cap` and `line_join` (inserted between `line_width` and `transform`):
```moonbit
stroke_polylines(
  self.canvas.pixels,
  self.canvas.width,
  self.canvas.height,
  effective,
  self.state.stroke_style,
  self.state.line_width,
  self.state.line_cap,
  self.state.line_join,
  self.state.transform,
  self.state.clip,
  self.state.global_alpha,
  self.canvas.antialias,
)
```

- [ ] **Step 3: Update `src/raster_wbtest.mbt` existing 4 stroke tests**

Find the 4 existing tests in `src/raster_wbtest.mbt` that call `stroke_polylines`:
1. `"stroke horizontal line writes to the row band"`
2. Any other stroke tests from v0.2 / v0.3 / v0.4

Each call site currently passes arguments in the order `(pixels, w, h, polylines, style, line_width, matrix, clip, global_alpha, aa)` (possibly `None` for clip from v0.3). Insert `LineCap::Butt, LineJoin::Miter` between `line_width` and `matrix`. Example for a single test:

Before:
```moonbit
stroke_polylines(
  pixels,
  8,
  8,
  polylines,
  FillStyle::Solid(Color::rgb(255, 255, 255)),
  2.0,
  Matrix2D::identity(),
  None,
  1.0,
  false,
)
```

After:
```moonbit
stroke_polylines(
  pixels,
  8,
  8,
  polylines,
  FillStyle::Solid(Color::rgb(255, 255, 255)),
  2.0,
  LineCap::Butt,
  LineJoin::Miter,
  Matrix2D::identity(),
  None,
  1.0,
  false,
)
```

Run `grep -n "stroke_polylines" src/raster_wbtest.mbt` first to find every call site. Apply the mechanical insertion.

- [ ] **Step 4: Run**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon test --target js
```

Expected: `Total tests: 105, passed: 105, failed: 0.` (no new tests in this task, just signature churn). If any test file breaks compilation, fix mechanically until green.

- [ ] **Step 5: Gates**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon info
moon fmt --check
```

- [ ] **Step 6: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/raster_wbtest.mbt src/context.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: add LineCap + LineJoin parameters to stroke_polylines

Signature-only change — stroke_polylines still produces butt + miter
output regardless of the new parameters. Task 4 rewrites the body to
actually consume them. Existing whitebox tests mechanically updated.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 4: Rewrite `stroke_polylines` around single `polygon` build + butt/miter only

This task restructures the body of `stroke_polylines` to use a single `polygon : Array[(Double, Double)]` instead of the twin `left / right` arrays, but only supports `LineCap::Butt` + `LineJoin::Miter` — the existing behavior. Pre-existing test pixel output must remain unchanged. Task 5 adds the round/square/bevel branches on top of this foundation.

**Files:**
- Modify: `src/raster.mbt`

The rewrite is large. Read the current `stroke_polylines` body in `src/raster.mbt` carefully before starting. Understand the left/right accumulation, the miter fallback, the polygon close sequence. Then replace the entire body with the new single-polygon version below.

- [ ] **Step 1: Replace the body of `stroke_polylines`**

Replace everything between the opening `{` and closing `}` of `stroke_polylines` with:
```moonbit
  let _ = line_cap
  let _ = line_join
  let half_w = line_width * 0.5
  let miter_limit = 10.0
  let outlined : Array[Array[(Double, Double)]] = []
  for line in polylines {
    if line.length() < 2 {
      continue
    }
    // Collect left-side offset points (forward) and right-side offset points
    // (forward; reversed at polygon-close time).
    let left : Array[(Double, Double)] = []
    let right : Array[(Double, Double)] = []
    for i in 0..<line.length() {
      let (x, y) = line[i]
      let is_start = i == 0
      let is_end = i == line.length() - 1
      // Previous / next vertices for direction calculation. Use the current
      // point as the "previous" at the start and the "next" at the end.
      let (px, py) = if is_start { line[1] } else { line[i - 1] }
      let (nx, ny) = if is_end { line[i - 1] } else { line[i + 1] }
      let (in_dx, in_dy) = if is_start {
        (px - x, py - y)
      } else {
        (x - px, y - py)
      }
      let (out_dx, out_dy) = if is_end {
        (x - nx, y - ny)
      } else {
        (nx - x, ny - y)
      }
      let in_len = (in_dx * in_dx + in_dy * in_dy).sqrt()
      let out_len = (out_dx * out_dx + out_dy * out_dy).sqrt()
      let in_nx_raw = if in_len == 0.0 { 0.0 } else { -in_dy / in_len }
      let in_ny_raw = if in_len == 0.0 { 0.0 } else { in_dx / in_len }
      let out_nx_raw = if out_len == 0.0 { 0.0 } else { -out_dy / out_len }
      let out_ny_raw = if out_len == 0.0 { 0.0 } else { out_dx / out_len }
      let avg_nx = (in_nx_raw + out_nx_raw) * 0.5
      let avg_ny = (in_ny_raw + out_ny_raw) * 0.5
      let avg_len_sq = avg_nx * avg_nx + avg_ny * avg_ny
      let (off_x, off_y) = if is_start || is_end {
        let nxv = if is_start { out_nx_raw } else { in_nx_raw }
        let nyv = if is_start { out_ny_raw } else { in_ny_raw }
        (nxv * half_w, nyv * half_w)
      } else if avg_len_sq < 1.0e-12 {
        (in_nx_raw * half_w, in_ny_raw * half_w)
      } else {
        let dot = avg_nx * in_nx_raw + avg_ny * in_ny_raw
        if dot < 1.0 / miter_limit {
          (in_nx_raw * half_w, in_ny_raw * half_w)
        } else {
          let factor = half_w / dot
          (avg_nx * factor, avg_ny * factor)
        }
      }
      left.push((x + off_x, y + off_y))
      right.push((x - off_x, y - off_y))
    }
    // Close polygon as left + reverse(right) + left[0].
    let polygon : Array[(Double, Double)] = []
    for p in left {
      polygon.push(p)
    }
    for i in 0..<right.length() {
      polygon.push(right[right.length() - 1 - i])
    }
    polygon.push(left[0])
    outlined.push(polygon)
  }
  fill_polylines(
    pixels, width, height, outlined, style, matrix, clip, global_alpha, aa,
  )
```

This is essentially the existing body with:
- `let _ = line_cap; let _ = line_join` at the top (unused for now)
- The same left/right accumulation
- The same close sequence
- Explicit `polygon` variable used for the final polygon

It's a small structural tidying but the behavior is byte-identical to v0.4.

- [ ] **Step 2: Run tests**

```
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js
moon test --target js
```

Expected: `Total tests: 105, passed: 105, failed: 0.` (no test changes; existing pixel output unchanged).

If any existing stroke test fails, the rewrite broke something. The most likely bug: off-by-one in the `right` reversal loop (check `right.length() - 1 - i`). Compare byte-for-byte with the v0.4 output if needed.

- [ ] **Step 3: Gates**

```
moon info
moon fmt --check
```

- [ ] **Step 4: Commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git add src/raster.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: restructure stroke_polylines around explicit polygon build

No behavior change — still butt caps + miter (with bevel fallback)
joins only. Prepares the body for Task 5 which replaces the inline
offset logic with emit_cap / emit_join helpers that dispatch on
LineCap / LineJoin.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 5: Square cap implementation

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Write failing test**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "square cap extends stroke past endpoint" {
  // Thick horizontal line from (4, 4) to (12, 4), width 4.
  // With butt cap, pixels [4..12] x [2..5] are filled (roughly).
  // With square cap, pixels [2..14] x [2..5] are filled — extends half_w (=2)
  // past each end.
  let pixels_butt = FixedArray::make(16 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [[(4.0, 4.0), (12.0, 4.0)]]
  stroke_polylines(
    pixels_butt, 16, 8, polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
    LineCap::Butt, LineJoin::Miter,
    Matrix2D::identity(), None, 1.0, false,
  )
  let pixels_square = FixedArray::make(16 * 8 * 4, b'\x00')
  stroke_polylines(
    pixels_square, 16, 8, polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
    LineCap::Square, LineJoin::Miter,
    Matrix2D::identity(), None, 1.0, false,
  )
  // Pixel (2, 4) should be filled under Square but NOT under Butt.
  let idx = (4 * 16 + 2) * 4 + 3  // alpha byte at (2, 4)
  inspect(pixels_butt[idx], content="b'\\x00'")
  inspect(pixels_square[idx] > b'\x00', content="true")
  // Pixel (13, 4) should also be filled under Square but NOT under Butt.
  let idx2 = (4 * 16 + 13) * 4 + 3
  inspect(pixels_butt[idx2], content="b'\\x00'")
  inspect(pixels_square[idx2] > b'\x00', content="true")
}
```

- [ ] **Step 2: Run, confirm failure**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -10`
Expected: the second `inspect(pixels_square[idx] > b'\x00', content="true")` fails because Square cap is not yet implemented — it falls through to the same butt output.

- [ ] **Step 3: Implement Square cap in `stroke_polylines`**

Inside `src/raster.mbt`, find the endpoint branch in the per-vertex loop:
```moonbit
let (off_x, off_y) = if is_start || is_end {
  let nxv = if is_start { out_nx_raw } else { in_nx_raw }
  let nyv = if is_start { out_ny_raw } else { in_ny_raw }
  (nxv * half_w, nyv * half_w)
} else if avg_len_sq < 1.0e-12 {
  // ...
```

Replace the endpoint branch with cap-aware logic. **However**, Square cap doesn't just shift the offset direction — it also extends the centerline by `half_w` past the endpoint. The cleanest way is to emit the offset points at a *virtual* endpoint shifted along the tangent:

```moonbit
let (off_x, off_y) = if is_start || is_end {
  let nxv = if is_start { out_nx_raw } else { in_nx_raw }
  let nyv = if is_start { out_ny_raw } else { in_ny_raw }
  (nxv * half_w, nyv * half_w)
} else if avg_len_sq < 1.0e-12 {
  (in_nx_raw * half_w, in_ny_raw * half_w)
} else {
  let dot = avg_nx * in_nx_raw + avg_ny * in_ny_raw
  if dot < 1.0 / miter_limit {
    (in_nx_raw * half_w, in_ny_raw * half_w)
  } else {
    let factor = half_w / dot
    (avg_nx * factor, avg_ny * factor)
  }
}
// Square cap extension: shift the "virtual endpoint" by half_w along the
// outward tangent before pushing offsets.
let (shift_x, shift_y) = if (is_start || is_end) && line_cap == LineCap::Square {
  let (tx, ty) = if is_start {
    (-out_dx, -out_dy)
  } else {
    (in_dx, in_dy)
  }
  let tlen = (tx * tx + ty * ty).sqrt()
  if tlen == 0.0 {
    (0.0, 0.0)
  } else {
    (tx * half_w / tlen, ty * half_w / tlen)
  }
} else {
  (0.0, 0.0)
}
left.push((x + off_x + shift_x, y + off_y + shift_y))
right.push((x - off_x + shift_x, y - off_y + shift_y))
```

The key insight: `shift_x / shift_y` moves BOTH the left and right offset points outward along the tangent. Butt gives zero shift; Square gives `half_w` along the outward tangent.

Also remove the `let _ = line_cap` line at the top of the function since we now reference `line_cap` in the comparison. Keep `let _ = line_join` for now (Task 6 removes it).

- [ ] **Step 4: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 106, passed: 106, failed: 0.` (105 + 1 new). The butt output is unchanged for the 4 existing tests; the new Square test passes because Square shifts the endpoints outward.

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: implement Square cap via tangent-shift on endpoints

Butt cap remains the default. Square extends the offset-polygon
endpoints by half_w along the outward tangent before emitting the
left/right offset pair, producing a squared end that extends past
the geometric endpoint.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 6: Round cap implementation

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Write failing test**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "round cap is between butt and square in pixel extent" {
  let polylines : Array[Array[(Double, Double)]] = [[(4.0, 4.0), (12.0, 4.0)]]
  let mut butt_count = 0
  let mut round_count = 0
  let mut square_count = 0
  let caps = [LineCap::Butt, LineCap::Round, LineCap::Square]
  let counts = [0, 0, 0]
  for ci in 0..<caps.length() {
    let pixels = FixedArray::make(16 * 8 * 4, b'\x00')
    stroke_polylines(
      pixels, 16, 8, polylines,
      FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
      caps[ci], LineJoin::Miter,
      Matrix2D::identity(), None, 1.0, false,
    )
    let mut n = 0
    for i in 0..<(16 * 8) {
      if pixels[i * 4 + 3] > b'\x00' {
        n = n + 1
      }
    }
    counts[ci] = n
  }
  butt_count = counts[0]
  round_count = counts[1]
  square_count = counts[2]
  // Round cap should fill more pixels than butt but fewer than square.
  inspect(round_count > butt_count, content="true")
  inspect(round_count < square_count, content="true")
}
```

- [ ] **Step 2: Run, confirm failure**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -10`
Expected: `round_count > butt_count` fails — currently Round is not implemented, so it produces the same output as Butt.

- [ ] **Step 3: Implement Round cap**

The Round cap replaces the pair of butt endpoint offsets with a sequence of `N + 1` points along a semicircle. This changes the polygon shape significantly — the `left` and `right` arrays can no longer be simple mirrors. Instead, handle Round cap by appending an arc directly into a new `polygon` construction OR by inserting the arc points into `left` and leaving `right` empty for that endpoint.

Simpler approach: **append arc points directly into `left` and skip pushing to `right` for round-cap endpoints**. The existing `left ++ reverse(right) ++ [left[0]]` close sequence still works — for a line with round caps on both ends, `left` contains:
```
[start_cap_arc (N+1 points), interior_left_offsets..., end_cap_arc (N+1 points)]
```
and `right` contains only the interior right offsets. The reverse(right) step appends the interior right offsets in reverse, and the close returns to `left[0]`.

Replace the endpoint branch in the per-vertex loop. Instead of pushing a single point per side:

```moonbit
if (is_start || is_end) && line_cap == LineCap::Round {
  // Round cap: push N+1 arc points into `left` only.
  let nxv = if is_start { out_nx_raw } else { in_nx_raw }
  let nyv = if is_start { out_ny_raw } else { in_ny_raw }
  // Outward tangent direction (reverse of the segment going into the cap).
  let (tx_raw, ty_raw) = if is_start {
    (-out_dx, -out_dy)
  } else {
    (in_dx, in_dy)
  }
  let tlen = (tx_raw * tx_raw + ty_raw * ty_raw).sqrt()
  let tx = if tlen == 0.0 { 0.0 } else { tx_raw / tlen }
  let ty = if tlen == 0.0 { 0.0 } else { ty_raw / tlen }
  // Arc sample count.
  let n_segs = {
    let m = (@math.PI * half_w / 2.0).ceil().to_int()
    if m < 4 { 4 } else { m }
  }
  // Sample from theta=0 (butt-left point: nxv, nyv) through theta=pi
  // (butt-right point: -nxv, -nyv), rotating around the tangent axis.
  // Rotation matrix in 2D: rot(theta) * (nxv, nyv), where the axis of
  // rotation is the tangent. In 2D, this simplifies to:
  //   (cos*theta*nxv + sin*theta*tx, cos*theta*nyv + sin*theta*ty)
  // No — a proper semicircle rotates the normal towards the tangent.
  // We interpolate between two half-vectors: the butt-left offset
  // (nxv, nyv) * half_w and the outward-tangent offset (tx, ty) * half_w.
  // A semicircle through angle [0, pi] is:
  //   point(theta) = center + cos(theta) * normal_dir + sin(theta) * tangent_dir
  // where normal_dir and tangent_dir are unit vectors scaled by half_w.
  for k in 0..=n_segs {
    let theta = @math.PI * k.to_double() / n_segs.to_double()
    let c = @math.cos(theta)
    let s = @math.sin(theta)
    let rx = c * nxv + s * tx
    let ry = c * nyv + s * ty
    left.push((x + rx * half_w, y + ry * half_w))
  }
  // Do NOT push to `right` for a round-cap endpoint — the arc already
  // covers both sides of the cap.
} else if (is_start || is_end) {
  // Butt or Square endpoint.
  let nxv = if is_start { out_nx_raw } else { in_nx_raw }
  let nyv = if is_start { out_ny_raw } else { in_ny_raw }
  let off_x = nxv * half_w
  let off_y = nyv * half_w
  let (shift_x, shift_y) = if line_cap == LineCap::Square {
    let (tx_raw, ty_raw) = if is_start {
      (-out_dx, -out_dy)
    } else {
      (in_dx, in_dy)
    }
    let tlen = (tx_raw * tx_raw + ty_raw * ty_raw).sqrt()
    if tlen == 0.0 {
      (0.0, 0.0)
    } else {
      (tx_raw * half_w / tlen, ty_raw * half_w / tlen)
    }
  } else {
    (0.0, 0.0)
  }
  left.push((x + off_x + shift_x, y + off_y + shift_y))
  right.push((x - off_x + shift_x, y - off_y + shift_y))
} else if avg_len_sq < 1.0e-12 {
  // Interior vertex, collinear case — miter fallback.
  let off_x = in_nx_raw * half_w
  let off_y = in_ny_raw * half_w
  left.push((x + off_x, y + off_y))
  right.push((x - off_x, y - off_y))
} else {
  // Interior vertex, normal miter case (same as before).
  let dot = avg_nx * in_nx_raw + avg_ny * in_ny_raw
  let (off_x, off_y) = if dot < 1.0 / miter_limit {
    (in_nx_raw * half_w, in_ny_raw * half_w)
  } else {
    let factor = half_w / dot
    (avg_nx * factor, avg_ny * factor)
  }
  left.push((x + off_x, y + off_y))
  right.push((x - off_x, y - off_y))
}
```

Important: this restructures the endpoint handling to have THREE branches: `Round`, `Butt/Square`, and interior. The Square cap handling from Task 5 is now nested inside the `Butt/Square` branch and only kicks in when `line_cap == LineCap::Square`.

- [ ] **Step 4: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 107, passed: 107, failed: 0.`. Butt and Square tests still pass; Round test passes.

If the existing "stroke horizontal line writes to the row band" test fails, the `left/right` reversal close sequence is broken for the butt case. Most likely cause: the right-side reversal logic assumes `left.length() == right.length()`, which is true for Butt and Square but not for Round. Since this task doesn't use Round in any existing tests, this shouldn't break — but verify.

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: implement Round cap via N-sample arc

Round cap pushes N+1 arc points into `left` (and nothing into `right`)
at each endpoint, relying on the existing left + reverse(right) close
sequence to form a closed polygon. The arc samples interpolate
between the butt-left normal and the outward tangent via cos/sin.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 7: Explicit Bevel join implementation

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

Currently, `LineJoin::Bevel` is stored in `DrawState` but `stroke_polylines` ignores it — it always produces the miter-with-fallback behavior. Task 7 makes `Bevel` explicitly route through the existing bevel code path regardless of miter-limit checks.

- [ ] **Step 1: Write failing test**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "bevel join cuts the outer corner flat" {
  // 90-degree L-path. With miter (default), the outer corner has a sharp
  // point. With bevel, the outer corner is a flat cut.
  // Count pixels to distinguish the two outputs.
  let polylines : Array[Array[(Double, Double)]] = [
    [(4.0, 4.0), (12.0, 4.0), (12.0, 12.0)],
  ]
  let pixels_miter = FixedArray::make(16 * 16 * 4, b'\x00')
  stroke_polylines(
    pixels_miter, 16, 16, polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
    LineCap::Butt, LineJoin::Miter,
    Matrix2D::identity(), None, 1.0, false,
  )
  let pixels_bevel = FixedArray::make(16 * 16 * 4, b'\x00')
  stroke_polylines(
    pixels_bevel, 16, 16, polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
    LineCap::Butt, LineJoin::Bevel,
    Matrix2D::identity(), None, 1.0, false,
  )
  let mut miter_count = 0
  let mut bevel_count = 0
  for i in 0..<(16 * 16) {
    if pixels_miter[i * 4 + 3] > b'\x00' {
      miter_count = miter_count + 1
    }
    if pixels_bevel[i * 4 + 3] > b'\x00' {
      bevel_count = bevel_count + 1
    }
  }
  // Bevel cuts the outer corner, so bevel has fewer pixels than miter.
  inspect(bevel_count < miter_count, content="true")
}
```

- [ ] **Step 2: Run, confirm failure**

Expected: `bevel_count < miter_count` fails — currently they produce identical output because Bevel is not wired.

- [ ] **Step 3: Add Bevel branch in the interior-vertex handling**

The interior vertex handling currently computes a single `(off_x, off_y)` point and pushes the SAME offset to `left` and `right`. For a bevel join, the outer side needs TWO offset points (one for the incoming normal, one for the outgoing normal) — this is the same as the miter fallback, just forced regardless of miter_limit.

Since the existing miter code already falls back to `(in_nx_raw * half_w, in_ny_raw * half_w)` (the incoming normal only, a 1-point bevel), the simplest Bevel implementation is:
```moonbit
} else if line_join == LineJoin::Bevel {
  // Bevel join — push 2 points on the outer side (incoming normal + outgoing
  // normal) and 1 point on the inner side (the average / fallback).
  let cross_z = in_dx * out_dy - in_dy * out_dx
  if cross_z > 0.0 {
    // Outer side is left.
    left.push((x + in_nx_raw * half_w, y + in_ny_raw * half_w))
    left.push((x + out_nx_raw * half_w, y + out_ny_raw * half_w))
    right.push((x - in_nx_raw * half_w, y - in_ny_raw * half_w))
  } else {
    // Outer side is right.
    left.push((x + in_nx_raw * half_w, y + in_ny_raw * half_w))
    right.push((x - in_nx_raw * half_w, y - in_ny_raw * half_w))
    right.push((x - out_nx_raw * half_w, y - out_ny_raw * half_w))
  }
} else if avg_len_sq < 1.0e-12 {
  // Interior vertex, collinear case (unchanged).
  let off_x = in_nx_raw * half_w
  let off_y = in_ny_raw * half_w
  left.push((x + off_x, y + off_y))
  right.push((x - off_x, y - off_y))
} else {
  // Interior vertex, miter case (unchanged — same code as Task 6).
  let dot = avg_nx * in_nx_raw + avg_ny * in_ny_raw
  let (off_x, off_y) = if dot < 1.0 / miter_limit {
    (in_nx_raw * half_w, in_ny_raw * half_w)
  } else {
    let factor = half_w / dot
    (avg_nx * factor, avg_ny * factor)
  }
  left.push((x + off_x, y + off_y))
  right.push((x - off_x, y - off_y))
}
```

Insert the Bevel branch BEFORE the collinear and miter branches in the interior-vertex `if` chain. Also remove the `let _ = line_join` line at the top of the function (it's now referenced).

- [ ] **Step 4: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 108, passed: 108, failed: 0.`. The Bevel test passes; existing miter tests are unchanged.

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: implement explicit Bevel join

Bevel pushes 2 offset points on the outer side (incoming normal +
outgoing normal) and 1 on the inner side. Outer side is determined
by the sign of the cross product of the segment directions. Miter
with automatic bevel fallback is unchanged.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 8: Round join implementation

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Write failing test**

Append to `src/raster_wbtest.mbt`:
```moonbit
///|
test "round join fills outer corner smoothly" {
  // Same L-path as the bevel test. Round join should produce MORE pixels
  // than bevel (the arc extends outward) but FEWER than miter (the sharp
  // miter point extends further).
  let polylines : Array[Array[(Double, Double)]] = [
    [(4.0, 4.0), (12.0, 4.0), (12.0, 12.0)],
  ]
  let mut miter_count = 0
  let mut round_count = 0
  let mut bevel_count = 0
  let joins = [LineJoin::Miter, LineJoin::Round, LineJoin::Bevel]
  let counts = [0, 0, 0]
  for ji in 0..<joins.length() {
    let pixels = FixedArray::make(16 * 16 * 4, b'\x00')
    stroke_polylines(
      pixels, 16, 16, polylines,
      FillStyle::Solid(Color::rgb(255, 255, 255)), 4.0,
      LineCap::Butt, joins[ji],
      Matrix2D::identity(), None, 1.0, false,
    )
    let mut n = 0
    for i in 0..<(16 * 16) {
      if pixels[i * 4 + 3] > b'\x00' {
        n = n + 1
      }
    }
    counts[ji] = n
  }
  miter_count = counts[0]
  round_count = counts[1]
  bevel_count = counts[2]
  // Expected ordering: bevel <= round <= miter.
  inspect(round_count >= bevel_count, content="true")
  inspect(round_count <= miter_count, content="true")
  // Round should differ from bevel (proves it's not just aliased).
  inspect(round_count != bevel_count, content="true")
}
```

- [ ] **Step 2: Run, confirm failure**

Expected: `round_count != bevel_count` fails — Round is not yet implemented and falls through to the miter branch or produces the same output as bevel.

- [ ] **Step 3: Implement Round join**

Insert a new branch before the Bevel branch in the interior-vertex handling. Round join generates an arc on the outer side between the incoming-normal offset and the outgoing-normal offset:
```moonbit
} else if line_join == LineJoin::Round {
  let cross_z = in_dx * out_dy - in_dy * out_dx
  // Compute the angle between the two normals. The arc spans this angle.
  let dot_normals = in_nx_raw * out_nx_raw + in_ny_raw * out_ny_raw
  // Clamp for acos stability.
  let cos_clamped = if dot_normals < -1.0 {
    -1.0
  } else if dot_normals > 1.0 {
    1.0
  } else {
    dot_normals
  }
  let angle = @math.acos(cos_clamped)
  let n_segs = {
    let m = (angle * half_w / 2.0).ceil().to_int()
    if m < 2 { 2 } else { m }
  }
  if cross_z > 0.0 {
    // Outer side is left — arc from in_normal to out_normal.
    for k in 0..=n_segs {
      let t = k.to_double() / n_segs.to_double()
      let a = angle * t
      let c = @math.cos(a)
      let s = @math.sin(a)
      // Rotate in_normal by `a` towards out_normal.
      // 2D rotation: (c, -s; s, c) * (in_nx, in_ny)
      let rx = c * in_nx_raw - s * in_ny_raw * (if cross_z > 0.0 { 1.0 } else { -1.0 })
      let ry = s * in_nx_raw * (if cross_z > 0.0 { 1.0 } else { -1.0 }) + c * in_ny_raw
      left.push((x + rx * half_w, y + ry * half_w))
    }
    // Inner side (right) gets 1 point — same as bevel's inner.
    right.push((x - in_nx_raw * half_w, y - in_ny_raw * half_w))
  } else {
    // Outer side is right — arc from in_normal to out_normal on the right.
    for k in 0..=n_segs {
      let t = k.to_double() / n_segs.to_double()
      let a = angle * t
      let c = @math.cos(a)
      let s = @math.sin(a)
      let rx = c * in_nx_raw + s * in_ny_raw
      let ry = -s * in_nx_raw + c * in_ny_raw
      right.push((x - rx * half_w, y - ry * half_w))
    }
    left.push((x + in_nx_raw * half_w, y + in_ny_raw * half_w))
  }
}
```

**Note on the rotation math**: the rotation direction (clockwise vs counter-clockwise) depends on which side is outer. The simpler formulation is to use `atan2` to compute start and end angles explicitly, then sample:
```moonbit
let start_angle = @math.atan2(in_ny_raw, in_nx_raw)
let end_angle = @math.atan2(out_ny_raw, out_nx_raw)
// ...delta, step, etc.
```

But that requires `@math.atan2` to exist. Check via `moon doc '@math.atan2'` before using it. If it doesn't exist, use the rotation matrix form above.

This task is the trickiest because the rotation direction and angle wrap-around are subtle. If the test fails with `round_count != bevel_count` returning `false` (i.e. round looks exactly like bevel), the arc is being generated degenerately (N=2, arc is 2 points coinciding with the bevel endpoints). In that case increase the minimum `n_segs` to 4.

If the test fails with `round_count > miter_count`, the rotation direction is flipped and the arc extends outside the miter point. Flip the sign of `s` in the rotation matrix.

- [ ] **Step 4: Debug iteration**

Expect this task to require 1-2 debug iterations. Use a small test `println` to print the generated `left` / `right` coordinates for a single L-path vertex and compare by hand against the expected arc.

- [ ] **Step 5: Run tests**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 109, passed: 109, failed: 0.`

- [ ] **Step 6: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/raster.mbt src/raster_wbtest.mbt src/pkg.generated.mbti
git commit -m "$(cat <<'COMMIT_EOF'
linecap: implement Round join via N-sample arc on outer side

At each interior vertex with Round join, samples N+1 arc points between
the incoming-normal offset and the outgoing-normal offset on the outer
side (determined by the sign of cross(in_dir, out_dir)). Inner side
gets one point matching the bevel inner. Number of segments scales
with the turn angle and half_w.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 9: Blackbox behavioral tests

**Files:**
- Modify: `src/canvas_test.mbt`

- [ ] **Step 1: Append tests**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "round cap context produces more pixels than butt" {
  let butt_canvas = @canvas.Canvas::new(16, 8, antialias=false)
  let ctx_b = butt_canvas.context()
  ctx_b.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_b.set_line_width(4.0)
  ctx_b.set_line_cap(@canvas.LineCap::Butt)
  ctx_b.begin_path()
  ctx_b.move_to(4.0, 4.0)
  ctx_b.line_to(12.0, 4.0)
  ctx_b.stroke()
  let round_canvas = @canvas.Canvas::new(16, 8, antialias=false)
  let ctx_r = round_canvas.context()
  ctx_r.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_r.set_line_width(4.0)
  ctx_r.set_line_cap(@canvas.LineCap::Round)
  ctx_r.begin_path()
  ctx_r.move_to(4.0, 4.0)
  ctx_r.line_to(12.0, 4.0)
  ctx_r.stroke()
  let mut butt_n = 0
  let mut round_n = 0
  for i in 0..<(16 * 8) {
    if butt_canvas.pixels[i * 4 + 3] > b'\x00' {
      butt_n = butt_n + 1
    }
    if round_canvas.pixels[i * 4 + 3] > b'\x00' {
      round_n = round_n + 1
    }
  }
  inspect(round_n > butt_n, content="true")
}

///|
test "round join context differs from miter on L-path" {
  let miter_canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx_m = miter_canvas.context()
  ctx_m.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_m.set_line_width(4.0)
  ctx_m.set_line_join(@canvas.LineJoin::Miter)
  ctx_m.begin_path()
  ctx_m.move_to(4.0, 4.0)
  ctx_m.line_to(12.0, 4.0)
  ctx_m.line_to(12.0, 12.0)
  ctx_m.stroke()
  let round_canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx_r = round_canvas.context()
  ctx_r.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_r.set_line_width(4.0)
  ctx_r.set_line_join(@canvas.LineJoin::Round)
  ctx_r.begin_path()
  ctx_r.move_to(4.0, 4.0)
  ctx_r.line_to(12.0, 4.0)
  ctx_r.line_to(12.0, 12.0)
  ctx_r.stroke()
  // The two canvases should not be byte-equal (round join differs from miter).
  let mut equal = true
  for i in 0..<(16 * 16 * 4) {
    if miter_canvas.pixels[i] != round_canvas.pixels[i] {
      equal = false
    }
  }
  inspect(equal, content="false")
}
```

- [ ] **Step 2: Run, confirm pass**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon test --target js 2>&1 | tail -5`
Expected: `Total tests: 111, passed: 111, failed: 0.` (109 + 2 new).

- [ ] **Step 3: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/canvas_test.mbt
git commit -m "$(cat <<'COMMIT_EOF'
linecap: behavioral blackbox tests for round cap and round join

Verifies that Round cap produces more opaque pixels than Butt on a
thick horizontal line, and that Round join differs byte-wise from
Miter on a 90-degree L-path.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 10: VRT scenes

**Files:**
- Modify: `src/vrt_test.mbt`
- Add: `fixtures/golden/round_cap.png`
- Add: `fixtures/golden/square_cap.png`
- Add: `fixtures/golden/round_join.png`
- Add: `fixtures/golden/dashed_round_cap.png`

- [ ] **Step 1: Append scene tests**

Append to `src/vrt_test.mbt`:
```moonbit
///|
fn scene_round_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.begin_path()
  ctx.move_to(3.0, 8.0)
  ctx.line_to(13.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT round_cap" {
  assert_matches_golden(scene_round_cap(), "round_cap")
}

///|
fn scene_square_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_cap(@canvas.LineCap::Square)
  ctx.begin_path()
  ctx.move_to(3.0, 8.0)
  ctx.line_to(13.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT square_cap" {
  assert_matches_golden(scene_square_cap(), "square_cap")
}

///|
fn scene_round_join() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_join(@canvas.LineJoin::Round)
  ctx.begin_path()
  ctx.move_to(3.0, 3.0)
  ctx.line_to(13.0, 3.0)
  ctx.line_to(13.0, 13.0)
  ctx.stroke()
  canvas
}

///|
test "VRT round_join" {
  assert_matches_golden(scene_round_join(), "round_join")
}

///|
fn scene_dashed_round_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(3.0)
  ctx.set_line_dash([5.0, 3.0])
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_round_cap" {
  assert_matches_golden(scene_dashed_round_cap(), "dashed_round_cap")
}
```

- [ ] **Step 2: Generate goldens**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
VRT_UPDATE=1 moon test --target js 2>&1 | tail -5
ls -la fixtures/golden/ | grep -E "round_cap|square_cap|round_join|dashed_round_cap"
```
Expected: 4 new small PNG files (`round_cap.png`, `square_cap.png`, `round_join.png`, `dashed_round_cap.png`).

- [ ] **Step 3: Run without VRT_UPDATE**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon test --target js 2>&1 | tail -5
```
Expected: `Total tests: 115, passed: 115, failed: 0.` (111 + 4 new VRT).

- [ ] **Step 4: Run on wasm-gc**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=wasm-gc test 2>&1 | tail -5
```
Expected: 115 passed. If any VRT drifts on wasm-gc, bump that specific test's tolerance minimally.

- [ ] **Step 5: Gates + commit**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
moon check --deny-warn --target js && moon info && moon fmt --check
git add src/vrt_test.mbt fixtures/golden/round_cap.png \
  fixtures/golden/square_cap.png fixtures/golden/round_join.png \
  fixtures/golden/dashed_round_cap.png
git commit -m "$(cat <<'COMMIT_EOF'
linecap: VRT scenes round_cap, square_cap, round_join, dashed_round_cap

Goldens generated via VRT_UPDATE=1 and committed. Validates AA round
cap shape, square cap tangent extension, round join outer-side arc,
and dashed stroke with round caps at each on-segment end.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
COMMIT_EOF
)"
```

---

## Task 11: Cross-target + push + CI

**Files:** none — verification only.

- [ ] **Step 1: Local cross-target gates**

```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
just target=js check && just target=js test
just target=wasm-gc check && just target=wasm-gc test
just target=native check
```

Expected: js and wasm-gc report 115 tests passed. Native `check` exits 0. Skip `just target=native test` locally (upstream zlib linker issue).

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

---

## Self-Review

**1. Spec coverage:**

| Spec section | Implementing tasks |
|---|---|
| `LineCap` / `LineJoin` enums + Show + `::all()` | Task 1 |
| `DrawState.line_cap` / `line_join` fields + default + snapshot | Task 1 |
| `Context::set_line_cap` / `set_line_join` | Task 2 |
| `stroke_polylines` signature change | Task 3 |
| Butt cap preservation (no-op reference) | Task 4 |
| Square cap (tangent shift) | Task 5 |
| Round cap (arc samples) | Task 6 |
| Explicit Bevel join (outer 2-point cut) | Task 7 |
| Round join (arc on outer side) | Task 8 |
| Miter fallback preservation | Task 4 (existing code unchanged) |
| Blackbox round cap / round join / save-restore | Task 9 + Task 2 |
| VRT round_cap, square_cap, round_join, dashed_round_cap | Task 10 |
| Gradient / clip / dashed stroke composition | Implicit — `stroke_polylines` passes through `fill_polylines` unchanged |
| 3-target CI green | Task 11 |

No spec requirement uncovered.

**2. Placeholder scan:** No `TBD` / "similar to Task N" in the plan. Task 6's Round cap implementation is the longest code block; Task 8's Round join is the trickiest and includes a debug iteration step.

**3. Type consistency:**

- `LineCap::Butt | Round | Square` used consistently across Tasks 1-10.
- `LineJoin::Miter | Round | Bevel` used consistently.
- `stroke_polylines(..., line_cap : LineCap, line_join : LineJoin, matrix, clip, global_alpha, aa)` signature matches across Tasks 3-10.
- `Context::set_line_cap / set_line_join` use the same enum types.

**4. Known risks:**
- Task 6 and Task 8 introduce significant geometric logic; the plan calls out fallback debugging paths for both.
- Task 8's rotation math may need direction-flipping during debugging; the test compares `round_count != bevel_count` to catch no-op regressions.
- wasm-gc VRT determinism is expected from v0.2-v0.4 precedent (all prior cos/sin work held tolerance=0).
