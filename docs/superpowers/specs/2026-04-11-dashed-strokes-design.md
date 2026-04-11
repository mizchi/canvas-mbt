# canvas-mbt dashed strokes Design (v0.4)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.3 (84 tests passing, clip + border-radius clipping landed)

## Summary

Add HTML `CanvasRenderingContext2D.setLineDash` + `lineDashOffset` compatible
dashed strokes to canvas-mbt. A new dash pre-processor runs before
`stroke_polylines`: it walks each flattened sub-polyline, splits it into
"on" segments per the dash pattern, and feeds only those segments into the
existing stroke → offset-polygon → fill pipeline. No changes to
`stroke_polylines` itself; all raster work is reused.

## Goals

- `Context::set_line_dash(segments : Array[Double])` with HTML Canvas
  semantics (empty → solid, odd-length doubled, invalid → solid).
- `Context::set_line_dash_offset(offset : Double)` for dash phase shift
  (enables "marching ants" animations and CSS `stroke-dashoffset`).
- `stroke()` / `stroke_path()` / `stroke_rect()` automatically respect the
  active dash pattern without API changes.
- Dashed strokes compose correctly with gradients (FillStyle) and clip.
- VRT coverage for `dashed_line`, `dashed_rect`, `dashed_offset`.

## Non-goals (v0.4)

Listed in priority order for future versions:

- `getLineDash() -> Array[Double]` — getter, YAGNI for v0.4.
- Non-butt line caps (`round`, `square`) — canvas-mbt has been butt-only
  since v0.1 and this spec keeps that constraint.
- Dash-aware sub-pixel rounding for very short `[0.5, 0.5]` patterns.
- Dash continuity across sub-paths (HTML Canvas restarts on every `moveTo`,
  and so do we — this is spec-compliant, not a limitation).
- SVG `stroke-dasharray` string parsing (crater's responsibility).
- `setLineDash` behavior change when `Infinity` patterns exist — treated as
  invalid, falling back to solid.

## Dependencies

No new package deps. Uses existing `Context`, `DrawState`, `stroke_polylines`,
`flatten`. Adds one new private helper file or extends `src/raster.mbt`.

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/state.mbt` | Add `mut line_dash : Array[Double]` + `mut line_dash_offset : Double` fields; update `default` + `snapshot` |
| `src/context.mbt` | Add `Context::set_line_dash` + `Context::set_line_dash_offset`; update `stroke_path` to apply dashing |
| `src/raster.mbt` | Add `pub fn dash_polylines(polylines, pattern, offset) -> Array[Array[(Double, Double)]]` + private `is_valid_dash_pattern` |
| `src/raster_wbtest.mbt` | Add dash unit tests (valid/invalid, on-segment count, phase shift, odd-length handling) |
| `src/canvas_test.mbt` | Add blackbox tests (dashed stroke, reset via empty, save/restore regression) |
| `src/vrt_test.mbt` | Add 3 VRT scenes (dashed_line, dashed_rect, dashed_offset) |

### Golden fixtures (new)

- `fixtures/golden/dashed_line.png` — 16×16 canvas, horizontal line with `[3, 2]` dash.
- `fixtures/golden/dashed_rect.png` — 16×16, rect stroke with `[2, 2]` dash.
- `fixtures/golden/dashed_offset.png` — same as dashed_line but with `lineDashOffset = 1.0`.

## Public API

### Types (none new)

`line_dash` is `Array[Double]` in user space (same units as `line_width`);
`line_dash_offset` is `Double` in the same units.

### `DrawState` changes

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
  clip : ClipMask?                    // pre-existing, from v0.3
  mut line_dash : Array[Double]       // NEW
  mut line_dash_offset : Double       // NEW
}
```

`DrawState::default()` initializes `line_dash: []` and `line_dash_offset: 0.0`.

`DrawState::snapshot(self)` deep-copies `line_dash`:
```moonbit
line_dash: {
  let copy : Array[Double] = []
  for v in self.line_dash {
    copy.push(v)
  }
  copy
},
line_dash_offset: self.line_dash_offset,
```

### Context methods

```moonbit
///|
/// Set the dash pattern for subsequent strokes. An empty array produces a
/// solid line. If the array length is odd, it is internally doubled
/// (e.g. `[5, 10, 15]` becomes `[5, 10, 15, 5, 10, 15]`). Negative, NaN,
/// or infinite values cause the pattern to be silently ignored at stroke
/// time (treated as solid). Matches HTML Canvas `setLineDash` semantics.
pub fn Context::set_line_dash(
  self : Context,
  segments : Array[Double],
) -> Unit

///|
/// Set the dash phase offset. Subsequent strokes begin their dash pattern
/// `offset` pixels into the cycle. Defaults to 0.0. Matches HTML Canvas
/// `lineDashOffset`.
pub fn Context::set_line_dash_offset(
  self : Context,
  offset : Double,
) -> Unit
```

`Context::stroke_path` is updated to call `dash_polylines` before
`stroke_polylines` when `is_valid_dash_pattern(state.line_dash)` returns
`true`:

```moonbit
pub fn Context::stroke_path(self : Context, path : Path2D) -> Unit {
  let polylines = flatten(path.commands, self.state.transform, 0.25)
  let effective = if is_valid_dash_pattern(self.state.line_dash) {
    dash_polylines(
      polylines,
      self.state.line_dash,
      self.state.line_dash_offset,
    )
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

### `set_line_dash` body

```moonbit
pub fn Context::set_line_dash(
  self : Context,
  segments : Array[Double],
) -> Unit {
  let n = segments.length()
  if n == 0 {
    self.state.line_dash = []
    return
  }
  // Odd-length arrays are doubled per HTML Canvas spec.
  let len = if n % 2 == 0 { n } else { n * 2 }
  let copy : Array[Double] = []
  for i in 0..<len {
    copy.push(segments[i % n])
  }
  self.state.line_dash = copy
}

pub fn Context::set_line_dash_offset(
  self : Context,
  offset : Double,
) -> Unit {
  self.state.line_dash_offset = offset
}
```

Validation (negative / NaN / Infinity) is deferred to
`is_valid_dash_pattern` at stroke time — matches HTML Canvas: invalid
patterns are stored as-is but skipped at render time.

## Dash processing

### `is_valid_dash_pattern`

```moonbit
fn is_valid_dash_pattern(pattern : Array[Double]) -> Bool {
  let n = pattern.length()
  if n == 0 {
    return false
  }
  let mut any_positive = false
  for v in pattern {
    if v < 0.0 {
      return false
    }
    if v.is_nan() || v.is_inf() {
      return false
    }
    if v > 0.0 {
      any_positive = true
    }
  }
  any_positive
}
```

Returns `false` for:
- Empty arrays (solid default).
- Any negative value.
- Any NaN or infinity.
- All-zero patterns (prevents infinite loops).

If `Double::is_nan` / `is_inf` are named differently in current MoonBit,
the implementation discovers the right API (`v != v` for NaN is a portable
fallback).

### `dash_polylines`

```moonbit
///|
/// Split each sub-polyline into dashed sub-polylines. Returns only the
/// "on" segments; "off" gaps are dropped from the output. Each input
/// sub-polyline restarts the dash phase from `offset` (matching HTML
/// Canvas `moveTo` semantics — dash is not continuous across sub-paths).
pub fn dash_polylines(
  polylines : Array[Array[(Double, Double)]],
  pattern : Array[Double],
  offset : Double,
) -> Array[Array[(Double, Double)]]
```

**Algorithm for each sub-polyline:**

1. Compute `cycle = sum(pattern)`. Assume `cycle > 0` (validated by caller).
2. Normalize `phase = offset mod cycle`; if `phase < 0.0`, add `cycle`.
3. Determine initial dash index `i` (the pattern element phase falls into)
   and `dash_remaining = pattern[i] - phase_within_element` (the amount
   of this dash element still "ahead" of the pen).
4. `dash_state = (i % 2 == 0)` — even indices are "on" dashes, odd are
   "off" gaps. (Same convention as SVG `stroke-dasharray`.)
5. Walk the polyline vertex pairs:
   - For each segment `(p_a, p_b)`:
     - Start with the pen at `p_a`. If `dash_state` is on and there is no
       current output polyline for this sub-path, begin one with `p_a`.
     - Compute `seg_len = distance(p_a, p_b)`. Let `t = 0` (position along
       segment from 0 to 1).
     - While `t < 1`:
       - `seg_remaining = seg_len * (1 - t)`.
       - `take = min(seg_remaining, dash_remaining)`.
       - Move pen along segment by `take` pixels, reaching `t' = t + take / seg_len`.
       - Let `p_cur` = interpolated point at `t'`.
       - If `dash_state` is on:
         - Append `p_cur` to the current output polyline.
       - Else (off):
         - If there is a current output polyline (started on the previous
           on segment), finalize it by pushing it into `result`; null it.
       - `dash_remaining -= take`; `t = t'`.
       - If `dash_remaining == 0`:
         - Advance `i = (i + 1) % pattern.length`; `dash_state = !dash_state`.
         - `dash_remaining = pattern[i]`.
         - If the new state is on, start a new output polyline at `p_cur`
           (the transition point becomes the first vertex of the next on
           segment).
6. After the last segment, if a current output polyline is non-empty
   and has ≥ 2 vertices, push it into `result`.
7. Reset dash phase for the next sub-polyline (start a fresh walk from
   step 2 using the original `offset`).

### Gradient and clip composition

No changes needed: `dash_polylines` returns plain `Array[Array[(Double, Double)]]`
in the same device-space coordinate system, which feeds `stroke_polylines`
and ultimately `fill_polylines` — the existing gradient sampling
(`resolve_color` with `matrix_inv`) and clip masking hold unchanged.

## Testing strategy

### Whitebox unit tests

**`raster_wbtest.mbt`** — append 6 tests:

1. `is_valid_dash_pattern([])` → `false`.
2. `is_valid_dash_pattern([5.0, 3.0])` → `true`.
3. `is_valid_dash_pattern([-1.0, 3.0])` → `false`.
4. `is_valid_dash_pattern([0.0, 0.0])` → `false` (all-zero guard).
5. `dash_polylines` on the straight line `[(0,0), (10,0)]` with pattern
   `[2, 2]` and offset `0` → 3 output polylines with endpoints
   `(0,0)-(2,0)`, `(4,0)-(6,0)`, `(8,0)-(10,0)`.
6. `dash_polylines` on the same line with offset `1` → 3 output polylines
   with endpoints `(0,0)-(1,0)`, `(3,0)-(5,0)`, `(7,0)-(9,0)` (phase
   shifted by 1).

### Blackbox tests

**`canvas_test.mbt`** — append 3 tests:

7. After `set_line_dash([3, 2])`, the non-zero alpha pixel count along a
   stroked line is less than the count for the same line stroked solid
   (dash creates gaps).
8. After `set_line_dash([3, 2])` then `set_line_dash([])`, the next stroke
   is solid (same non-zero pixel count as a never-dashed stroke).
9. `save()` → `set_line_dash([5, 3])` → `stroke()` → `restore()` → second
   `stroke()` uses the pre-save pattern (empty in this test).

### Odd-length doubling test

**`canvas_test.mbt`** — append 1 regression test:

10. After `ctx.set_line_dash([5, 10, 15])`, the stored `state.line_dash`
    has length 6 (via a whitebox peek or a behavioral check that a fresh
    set_line_dash([5, 10, 15]) matches set_line_dash([5, 10, 15, 5, 10, 15])).
    Simplest form: stroke the same line with both patterns and assert the
    two canvases are byte-equal.

### VRT scenes

**`vrt_test.mbt`** — append 3 golden tests:

11. `dashed_line` — 16×16 canvas (antialias=false), horizontal stroke
    from (1, 8) to (15, 8) with `set_line_dash([3, 2])`.
12. `dashed_rect` — 16×16 canvas, stroke rect from (2, 2) to (14, 14)
    with `set_line_dash([2, 2])`.
13. `dashed_offset` — same geometry as `dashed_line` but with
    `set_line_dash_offset(1.0)` before the stroke — should show dash
    phase shifted by 1 pixel.

Generate all three goldens via `VRT_UPDATE=1 just test` and commit.

### Target counts

- **Current**: 84 tests (js & wasm-gc).
- **After this change**: 84 + 6 (raster) + 4 (canvas blackbox) + 3 (VRT)
  = **97 tests**.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green.
- `moon test --target {js, wasm-gc}` all 97 tests pass.
- `moon fmt --check` clean.
- Native CI via `LD_PRELOAD libz` workaround unchanged.
- `just release-check` clean.

## Risks and open questions

- **Short sub-pixel dashes**: patterns like `[0.5, 0.5]` produce "on"
  sub-polylines with 2 nearly-identical vertices. The existing
  `stroke_polylines` offset-polygon math handles this degenerately
  (the offset polygon collapses to a tiny area, blends negligibly).
  HTML Canvas renders such tiny dashes as approximately 1 pixel. v0.4
  accepts the divergence; a perceptual fix is deferred to a v0.5 polish
  task.
- **Dash crossing a sub-polyline boundary**: HTML Canvas restarts the
  dash phase at every `moveTo`; our `dash_polylines` does the same by
  processing each sub-polyline independently. Matches spec.
- **Gradient sampling inside dashed segments**: gradients are evaluated
  in user space at each pixel, so a dash's "on" segment correctly shows
  the gradient color at that position. No special-casing needed.
- **`Double::is_nan` / `is_inf` API discovery**: if these aren't the
  current MoonBit method names, fall back to the portable `v != v` check
  for NaN and `v * 0.0 != 0.0` for infinity. Discovered during
  implementation.
- **wasm-gc VRT determinism**: v0.2 and v0.3 both shipped VRT at
  tolerance=0 across targets. Dash uses the same deterministic integer /
  linear math, so tolerance=0 is expected. Start there, bump on CI
  flake only.
- **Dash memory allocation per stroke**: `dash_polylines` allocates a
  fresh `Array[Array[(Double, Double)]]`. For typical stroke counts this
  is negligible; a future optimization could reuse buffers across calls,
  deferred to a perf task.
