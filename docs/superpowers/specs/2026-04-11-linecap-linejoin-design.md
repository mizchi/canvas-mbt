# canvas-mbt lineCap / lineJoin Design (v0.5)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.4 (102 tests passing, dashed strokes landed)

## Summary

Add HTML `CanvasRenderingContext2D.lineCap` + `lineJoin` compatible round /
square caps and round / bevel joins. The existing offset-polygon builder in
`stroke_polylines` grows two private helpers — `emit_cap` and `emit_join` —
that replace the inline "push one offset point per endpoint" logic with
branches over the new `LineCap` / `LineJoin` enums. Gradients, clip, and
dashed strokes all compose automatically: the polygon shape changes, but the
rest of the fill pipeline is unchanged.

## Goals

- `Context::set_line_cap(cap : LineCap)` with `Butt | Round | Square`.
- `Context::set_line_join(join : LineJoin)` with `Miter | Round | Bevel`.
- Round caps appear at every endpoint of a stroked path, including every
  dashed-stroke "on" segment.
- Round joins appear at every interior vertex of a stroked path.
- `miter_limit = 10.0` stays fixed (not exposed as a setter in v0.5).
- Existing miter → bevel auto-fallback is preserved when `lineJoin = Miter`.
- Explicit `lineJoin = Bevel` routes through the same geometry as the
  auto-fallback path.
- VRT coverage for `round_cap`, `square_cap`, `round_join`, and
  `dashed_round_cap`.

## Non-goals (v0.5)

Listed in priority order for future versions:

- `miter_limit` setter — v0.6 candidate when an actual user hits the 10.0
  limit.
- Non-standard cap/join mixes (e.g. `butt` start + `round` end) —
  unsupported by HTML Canvas, skipped.
- SVG `stroke-linecap` / `stroke-linejoin` string parsing (crater's
  responsibility).
- Dashed-stroke cap overlap trimming — HTML Canvas also doesn't trim, so
  `[0.5, 0.5]` + round cap can produce overlapping caps across the off gap.
- CSS `stroke-miterlimit` integration — v0.6+.
- Round cap / join shape caching (precomputed N-point arc tables) — perf
  optimization deferred.

## Dependencies

No new package deps. Uses existing `Context`, `DrawState`, `stroke_polylines`,
`@math.cos` / `@math.sin`, `@math.PI`.

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/state.mbt` | Add `pub enum LineCap` + `pub enum LineJoin` + manual Show impls + `::all()` helpers; extend `DrawState` with `mut line_cap`, `mut line_join`; update `default` + `snapshot` |
| `src/context.mbt` | Add `Context::set_line_cap` + `Context::set_line_join`; update `stroke_path` to pass `state.line_cap` + `state.line_join` to `stroke_polylines` |
| `src/raster.mbt` | `stroke_polylines` gains `line_cap : LineCap` + `line_join : LineJoin` parameters (inserted after `line_width`); inline cap/join logic replaced with private `emit_cap` / `emit_join` helpers |
| `src/raster_wbtest.mbt` | Mechanically update existing 4 stroke-related tests to pass `LineCap::Butt` + `LineJoin::Miter`; append 6 new tests for cap / join variants |
| `src/canvas_test.mbt` | Append 3 blackbox tests (round cap pixel count, round join pixel count, save/restore rollback) |
| `src/vrt_test.mbt` | Append 4 VRT scene tests |

### Golden fixtures (new)

- `fixtures/golden/round_cap.png` — 16×16 AA, horizontal thick stroke with `lineCap = Round`.
- `fixtures/golden/square_cap.png` — 16×16 AA, same line with `lineCap = Square` (squared end extending past the geometric endpoint).
- `fixtures/golden/round_join.png` — 16×16 AA, L-shaped thick stroke with `lineJoin = Round` (smoothly rounded outer corner).
- `fixtures/golden/dashed_round_cap.png` — 16×16 AA, dashed `[5, 3]` horizontal stroke with `lineCap = Round` (each dash bulges at both ends).

## Public API

### New types (`src/state.mbt`)

```moonbit
///|
/// Shape at the endpoints of a stroked path (and each dashed on-segment).
/// Matches HTML Canvas `CanvasRenderingContext2D.lineCap`.
pub enum LineCap {
  Butt
  Round
  Square
} derive(Eq)

// Manual pub impl Show for LineCap.

///|
/// `LineCap::all()` returns every variant once. Used to silence
/// `unused_constructor` warnings under `--deny-warn`. Consumers can also
/// iterate the full set for debugging.
pub fn LineCap::all() -> Array[LineCap]

///|
/// Shape at interior vertices (corners) of a stroked path. Matches HTML
/// Canvas `CanvasRenderingContext2D.lineJoin`.
pub enum LineJoin {
  Miter
  Round
  Bevel
} derive(Eq)

// Manual pub impl Show for LineJoin.

pub fn LineJoin::all() -> Array[LineJoin]
```

`Miter` preserves the v0.1–v0.4 miter-with-bevel-fallback semantics. Setting
`Bevel` explicitly forces the same bevel construction unconditionally.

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
  mut clip : ClipMask?
  mut line_dash : Array[Double]
  mut line_dash_offset : Double
  mut line_cap : LineCap        // NEW — default Butt
  mut line_join : LineJoin      // NEW — default Miter
}
```

`DrawState::default()` initializes `line_cap: LineCap::Butt` and
`line_join: LineJoin::Miter`.

`DrawState::snapshot()` copies both enum values as-is (enums are value types).

### Context setters

```moonbit
///|
/// Set the line cap shape for subsequent strokes. Matches HTML Canvas
/// `ctx.lineCap`. Applies to both path endpoints and dashed-stroke
/// on-segment endpoints.
pub fn Context::set_line_cap(self : Context, cap : LineCap) -> Unit

///|
/// Set the line join shape for subsequent strokes. Matches HTML Canvas
/// `ctx.lineJoin`. `Miter` keeps the existing automatic bevel fallback
/// at the fixed 10.0 miter limit.
pub fn Context::set_line_join(self : Context, join : LineJoin) -> Unit
```

### `stroke_polylines` signature change

```moonbit
// Before:
pub fn stroke_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  style : FillStyle,
  line_width : Double,
  matrix : Matrix2D,
  clip : ClipMask?,
  global_alpha : Double,
  aa : Bool,
) -> Unit

// After:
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
) -> Unit
```

`Context::stroke_path` passes `self.state.line_cap` and
`self.state.line_join` into the new parameters. All existing whitebox call
sites get updated mechanically with `LineCap::Butt` + `LineJoin::Miter`
defaults.

## Rasterization details

### `emit_cap(left, right, line, i, half_w, cap, in_nx, in_ny, out_nx, out_ny)`

Called for endpoints (`i == 0` or `i == line.length() - 1`).

- **Butt** (existing): push one offset point on each side using the single
  segment normal.
- **Square**: push `(x + n*h + ext, y)` on each side, where `ext` extends
  along the segment tangent by `half_w`. Direction is `-out_tangent` at the
  start and `+in_tangent` at the end.
- **Round**: push a semicircle of points into the `left` array (and leave
  `right` untouched for that index). The semicircle connects the two butt
  endpoints via `N + 1` sample points. Number of segments:
  `N = max(4, ceil(π * half_w / 2))`. For small `line_width` (≤ 2), this is
  the minimum of 4 segments.

The round cap's sample points are generated by rotating the segment normal
`(nx, ny)` through angles `0 ..= π`, stepping by `π / N`:
```
let origin_x = x
let origin_y = y
for k in 0..=N {
  let theta = PI * k.to_double() / N.to_double()
  let c = @math.cos(theta)
  let s = @math.sin(theta)
  // Rotate the butt endpoint (nx, ny) * half_w around the centerline.
  // Start: theta=0 => (nx, ny) * half_w (left side)
  // End:   theta=π => (-nx, -ny) * half_w (right side, opposite)
  let rot_x = c * nx - s * tangent_x
  let rot_y = c * ny - s * tangent_y
  left.push((origin_x + rot_x * half_w, origin_y + rot_y * half_w))
}
```
where `(tangent_x, tangent_y)` is the outward-pointing segment tangent at
the cap (reverse the incoming direction for the start cap, forward for the
end cap). The math ensures `k=0` lands on the butt-left point and `k=N`
lands on the butt-right point, so the semicircle replaces the pair and the
polygon still closes correctly through `left ++ reverse(right)`.

**Important**: for round caps, `right` gets NOTHING pushed for the endpoint
— the semicircle in `left` already covers both sides. This changes the
polygon-close step: if a line has round caps at both ends, `left` has
`N+1` points for the start cap + interior offsets + `N+1` points for the
end cap + interior right offsets reversed.

Alternative (clearer) encoding: use a single `polygon : Array[(Double, Double)]`
array built in order (start cap → left offsets → end cap → right offsets
reversed → close) and pass that directly to `fill_polylines`. The existing
`left ++ reverse(right)` two-array build can be replaced with this unified
`polygon` construction inside the rewrite.

### `emit_join(left, right, line, i, half_w, join, in_nx, in_ny, out_nx, out_ny)`

Called for interior vertices (`0 < i < line.length() - 1`).

- **Miter** (existing): average the two normals, check `dot < 1/miter_limit`,
  fall back to bevel if the miter is too sharp. Push one miter offset point
  on each side.
- **Bevel**: use the incoming normal only for one side, the outgoing normal
  for the same side (no averaging). This produces two distinct offset
  points at the outer corner — the "bevel cut". Inner corner still uses the
  average normal (single point).
- **Round**: on the outer side (determined by `cross(in_dir, out_dir)`
  sign), push `N + 1` sample points along the arc from the incoming-normal
  offset to the outgoing-normal offset, centered at the vertex. The inner
  side still pushes a single point (the average-normal offset or the
  incoming normal — whichever is easier).

**Outer side determination**: let `cross_z = in_dx * out_dy - in_dy * out_dx`.
If `cross_z > 0` the outer side is left (positive normal direction); if
`cross_z < 0` the outer side is right; if ~0 (collinear), treat as Butt/miter
edge case and use the average normal.

Number of arc segments for `Round` join:
`N = max(2, ceil(angle * half_w / 2))` where `angle` is the turn angle
(`acos(in_normal · out_normal)` clamped to `[0, π]`). For nearly-straight
vertices, `N = 2` suffices.

### `stroke_polylines` structural rewrite

The body is rewritten to use a single `polygon : Array[(Double, Double)]`
build order. Pseudocode:

```
for line in polylines {
  if line.length() < 2 continue
  polygon = []
  // forward pass: emit left offsets and start cap
  for i in 0..<line.length() {
    if i == 0 {
      emit_cap_start(polygon, ...)  // pushes N+1 points for round, 1 for butt
    } else if i < line.length() - 1 {
      emit_join_outer(polygon, ..., Left)  // pushes N+1 for round, 1 for miter
    }
    // interior left offsets done via emit_join_*; endpoint handled by emit_cap
  }
  // end cap
  emit_cap_end(polygon, ...)
  // reverse pass: emit right offsets back to the start
  for i in (line.length() - 1).down_to(0) {
    if 0 < i < line.length() - 1 {
      emit_join_outer(polygon, ..., Right)
    }
  }
  polygon.push(polygon[0])  // close
  outlined.push(polygon)
}
fill_polylines(outlined, ...)
```

This replaces the existing `left: Array / right: Array` bookkeeping. The
rewrite is the largest structural change in v0.5 and warrants a dedicated
implementation task.

## Testing strategy

### Whitebox unit tests

**`raster_wbtest.mbt`** — mechanical signature updates (4 tests) + 6 new tests:

1. `stroke_polylines` with `LineCap::Butt` + `LineJoin::Miter` produces the
   same pixel output as the v0.4 baseline for the "stroke horizontal line"
   test — pixel-byte equality check.
2. `LineCap::Square` extends the pixel range by `line_width / 2` past each
   endpoint compared to `Butt`.
3. `LineCap::Round` produces a pixel count strictly between `Butt` and
   `Square` (round cap shape is semicircle ⊂ square).
4. `LineJoin::Miter` on a 90° corner leaves a sharp outer corner (pixel at
   the "miter point" is filled).
5. `LineJoin::Bevel` on the same 90° corner leaves a flat cut (the outer
   miter pixel is NOT filled, but two pixels along the bevel chord are).
6. `LineJoin::Round` on the same 90° corner fills the arc between the two
   butt endpoints at the outer side (at least one "arc midpoint" pixel is
   non-zero, and neither the miter nor the bevel geometry matches).

### Show tests

**`matrix_wbtest.mbt`** (or a new `state_wbtest.mbt`) — append 2 Show tests
for `LineCap` and `LineJoin` variants. Simplest: `inspect(LineCap::Round, content="Round")`.

### Blackbox tests

**`canvas_test.mbt`** — append 3 tests:

7. `ctx.set_line_cap(Round); stroke` produces more non-zero alpha pixels
   than `Butt` for the same stroke geometry.
8. `ctx.set_line_join(Round); stroke` on an L-shaped path produces more
   non-zero alpha pixels than `Miter` (default) at the same geometry.
9. `save(); set_line_cap(Round); restore();` — after restore, `state.line_cap
   == Butt` again.

### VRT scenes

**`vrt_test.mbt`** — append 4 golden tests:

10. `round_cap` — 16×16 AA canvas, stroke `(2, 8) → (14, 8)` with
    `lineWidth = 4`, `lineCap = Round`, black ink.
11. `square_cap` — same geometry, `lineCap = Square`.
12. `round_join` — L-shaped path `(2, 2) → (14, 2) → (14, 14)` with
    `lineWidth = 4`, `lineJoin = Round`, black ink.
13. `dashed_round_cap` — `(1, 8) → (15, 8)` with `lineWidth = 3`,
    `set_line_dash([5, 3])`, `lineCap = Round`.

Generate all four goldens via `VRT_UPDATE=1 just test` and commit.

### Target counts

- **Current**: 102 tests (js & wasm-gc).
- **After this change**: 102 + 6 (raster) + 2 (Show) + 3 (blackbox) + 4
  (VRT) = **117 tests**.
- The 4 existing stroke whitebox tests are edited, not added.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green.
- `moon test --target {js, wasm-gc}` all 117 tests pass.
- `moon fmt --check` clean.
- `just release-check` clean.

## Risks and open questions

- **Round cap / join sample count**: starting with `N = max(4, ceil(π * r / 2))`
  for cap and `N = max(2, ceil(angle * r / 2))` for join. If VRT goldens
  show visible jagged arcs (especially in `square_cap` transition), bump
  the minimum. AA canvases absorb most of the jagged-ness.
- **Outer-side determination for round joins**: `cross(in, out)` sign is
  unreliable for degenerate cases (nearly collinear or self-intersecting
  paths). Fall back to bevel when `|cross_z| < 1e-9`. Document the
  threshold.
- **`stroke_polylines` rewrite scope**: the switch from `left / right` twin
  arrays to a single `polygon` array is the largest structural change in
  v0.5 and touches every existing stroke test. Plan the rewrite as its own
  task with a pre-change pixel snapshot so regressions are visible.
- **Dashed strokes + round cap overlap**: HTML Canvas doesn't trim
  overlapping round caps across narrow off gaps, and we won't either. The
  `dashed_round_cap` VRT golden locks the expected behavior.
- **wasm-gc determinism**: `@math.cos` / `@math.sin` have been
  byte-deterministic between js and wasm-gc in v0.2/v0.3/v0.4 VRT. The same
  expectation holds; start at tolerance=0 and only bump if CI flakes.
- **`unused_constructor` warnings**: `LineCap::Square` and `LineJoin::Bevel`
  may not be constructed by any production code in v0.5 (bevel is the
  fallback path, not directly emitted). Add `LineCap::all()` /
  `LineJoin::all()` helpers to touch every variant once and silence the
  warning.
