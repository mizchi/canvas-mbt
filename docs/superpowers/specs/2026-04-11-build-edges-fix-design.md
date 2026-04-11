# canvas-mbt build_edges scanline correction Design (v0.6)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.5 (115 tests passing, lineCap / lineJoin landed)

## Summary

Fix a correctness bug in `build_edges` (the private scanline edge builder
used by `fill_polylines`, `fill_polylines_aa`, and `rasterize_clip`). The
current formula `y_top = ceil(sy)` / `y_bot = ceil(ey)` drops edges that
cross a scanline center (`y + 0.5`) but happen to span less than one pixel
row, and also misplaces pixel rows for edges with half-integer endpoints
like `sy = 2.5, ey = 4.5`. The fix replaces the formula with
`y_top = ceil(sy - 0.5)` / `y_bot = ceil(ey - 0.5)`, which precisely matches
the "sample at pixel center `y + 0.5`" convention used by the rest of the
rasterizer.

## Background: the bug

The AA-off path samples each pixel row at its center `y + 0.5` and checks
whether any edges cross it. The current `build_edges`:

```moonbit
let y_top = sy.ceil().to_int()
let y_bot = ey.ceil().to_int()
if y_top < y_bot { /* push edge */ }
```

fails in two cases:

1. **Near-horizontal edges**: `sy = 3.1, ey = 3.8`. The edge crosses
   `y = 3.5` (pixel row 3's center), but `ceil(3.1) == ceil(3.8) == 4`, so
   `y_top == y_bot` and the edge is dropped entirely.
2. **Half-integer edges**: `sy = 2.5, ey = 4.5`. The edge should contribute
   to rows 2 and 3 (half-open `[2.5, 4.5)` containing centers 2.5 and 3.5).
   Current formula gives `y_top = 3, y_bot = 5` → active rows 3, 4. One row
   off in both directions.

Both were uncovered during L-Task 8 of the lineCap/lineJoin plan when the
Round join arc samples produced invisible output at small scales. The
`round_join.png` VRT golden works despite this bug only because the rest
of the L-shape contributes enough pixels to mask the lost arc samples.

## Goals

- Correct `build_edges` to use the scanline-center convention
  `y_top = ceil(sy - 0.5)`, `y_bot = ceil(ey - 0.5)`.
- Add two new whitebox tests that specifically exercise the fixed cases
  (near-horizontal edge and half-integer vertical edge).
- Regenerate all 18 VRT goldens and visually verify each; accept byte
  differences only when they represent a geometrically correct shift.
- Fix any whitebox pixel assertions that shift due to the new formula.
- Maintain tolerance=0 VRT parity between js and wasm-gc.

## Non-goals (v0.7 or later)

Listed in priority order:

- **AA sub-pixel over-coverage**: edges where `sy` and `ey` both fall
  strictly inside a single pixel row (e.g., `sy = 3.3, ey = 3.7`) still
  trigger phantom sub-row crossings in `fill_polylines_aa` because the
  check `e.y_top <= sample_y < e.y_bot` uses integer row bounds, not the
  real `sy, ey`. The fix requires storing `sy`, `ey` as `Double` fields on
  `Edge` — deferred to a dedicated task.
- **`clear_polylines` formula change**: `clear_polylines` has its own
  scanline loop and ALSO uses the integer `ceil(sy)` pattern. The fix
  should apply there for consistency. For v0.6 we include it in the main
  patch if it doesn't break VRT goldens.
- **Non-scanline rasterization**: analytic AA (Freetype-style) or
  trapezoidal coverage — out of scope, much larger rewrite.
- **Vertex quantization**: rounding all flattened polyline vertices to
  sub-pixel integers before rasterization would also avoid the issue, but
  it's a different architectural choice.

## Dependencies

No new package deps. Pure internal fix to `src/raster.mbt`.

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/raster.mbt` | Change 2 lines in `build_edges` (y_top, y_bot formulas). Optionally apply the same patch to `clear_polylines` if it uses the same formula. |
| `src/raster_wbtest.mbt` | Add 2 new tests for the fixed cases. Update any existing tests with hand-coded pixel assertions that shift under the new formula. |
| `src/canvas_test.mbt` | Update any existing blackbox tests with hand-coded pixel assertions that shift. Expected: 0-3 updates. |
| `fixtures/golden/*.png` | Regenerate all 18 goldens via `VRT_UPDATE=1 just test`. Visual review each. |

No new files. No public API changes.

## Implementation details

### Patch to `build_edges`

Current (lines 25-26 in `src/raster.mbt`):
```moonbit
let y_top = sy.ceil().to_int()
let y_bot = ey.ceil().to_int()
```

Replace with:
```moonbit
let y_top = (sy - 0.5).ceil().to_int()
let y_bot = (ey - 0.5).ceil().to_int()
```

The `if y_top < y_bot` guard is unchanged — it now correctly filters out
edges whose entire extent falls within `[y + 0.5, y + 0.5)` of a single
scanline (impossible, so drops edges that truly don't cross any center).

The `x_at_top = sx + slope * (y_top.to_double() - sy)` computation remains
valid even when `y_top < sy` (which happens for edges like `sy=3.1, ey=3.8`
where `y_top=3`). The value `x_at_top` is an extrapolation of the edge line
to `y = 3`, which the downstream intersection math then steps forward from
via `e.x + e.dx * (y.to_double() + 0.5 - e.y_top.to_double())`.

### `clear_polylines` patch (if applicable)

`clear_polylines` in `src/raster.mbt` has its own scanline loop with the
same `y_top = e.y_top, y_bot = e.y_bot` structure. It does NOT call
`build_edges` directly; review the function during implementation and apply
the same formula change if needed. Skip if doing so causes VRT
regressions on clip-based goldens.

### Impact on `fill_polylines` and `fill_polylines_aa`

Neither function needs changes. They already use the scanline-center
convention:

- AA-off: `e.y_top <= y && y < e.y_bot`, then compute `x_at_center = e.x +
  e.dx * (y + 0.5 - e.y_top)`. With the new `y_top`, this correctly
  identifies the single scanline the edge crosses.
- AA-on: `e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double()`
  for 4x4 subpixel sample_y values. This check now matches the new integer
  row range. Sub-pixel over-coverage for edges narrower than 1 row remains
  (non-goal).

### Impact on `stroke_polylines`

No direct change. `stroke_polylines` builds an offset polygon and forwards
to `fill_polylines`, which picks up the fix.

## New tests

### `"near-horizontal edge is not dropped"`

Validates that edges crossing a scanline center (but spanning less than one
pixel row in y) are no longer dropped.

```moonbit
test "near-horizontal edge is not dropped" {
  // Triangle with all vertices between y=3 and y=4, so its edges are
  // sub-pixel in height. The edges (0, 3.1) -> (4, 3.9) and
  // (4, 3.9) -> (2, 3.5) both cross y = 3.5 (pixel row 3 center).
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
  // At least one pixel on row 3 should be filled.
  let mut any_filled = false
  for x in 0..<8 {
    if pixels[(3 * 8 + x) * 4 + 3] > b'\x00' {
      any_filled = true
    }
  }
  inspect(any_filled, content="true")
}
```

Under the OLD formula this test fails (the triangle is invisible). Under
the NEW formula at least one pixel on row 3 is filled.

### `"half-integer vertical edge fills correct rows"`

Validates that edges starting/ending at `y = n + 0.5` are placed on the
correct pixel rows per the half-open `[sy, ey)` convention.

```moonbit
test "half-integer vertical edge fills correct rows" {
  // Rectangle from (2, 2.5) to (6, 4.5). Its vertical edges span
  // y=[2.5, 4.5). Scanline centers: row 2 = 2.5 (lower bound, included),
  // row 3 = 3.5 (inside), row 4 = 4.5 (upper bound, excluded).
  // Expected filled rows: 2, 3. Row 4 must NOT be filled.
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

Under the OLD formula this test fails with rows 3 and 4 filled (one row
off). Under the NEW formula rows 2 and 3 are correctly filled.

## Regression management

### Existing whitebox tests

The hand-coded pixel assertions in `src/raster_wbtest.mbt` and
`src/canvas_test.mbt` must be re-verified after the formula change. Most
tests use integer vertices and should be byte-identical. The at-risk tests
are:

- Any test involving stroke expansion with L-shaped paths or rotations
  (non-integer normal vectors).
- Any test using `Matrix2D::rotate` + `fill_polylines` (non-integer
  flattened vertices).
- Any test with a triangle whose vertices fall on half-integer boundaries.

**Process**: run `moon test --target js` after the patch. For every failure,
verify manually (ASCII-art the 8×8 or 16×16 framebuffer) that the new output
is geometrically more correct than the old. Then either:

1. Update the `inspect` content literal with `moon test --update --target js`.
2. Keep the test but widen the assertion (e.g., from an exact byte to
   `> b'\x00'`) if the geometric intent is preserved.

Do NOT accept a test update that represents a regression (fewer pixels on
a known-good geometry, or pixels shifted into visibly wrong positions).

### VRT goldens

All 18 goldens will be regenerated:

- Likely byte-identical (integer-vertex polygons): `rect_red`, `stroke_line`,
  `linear_horizontal`, `radial_center`, `nested_clip`, `clip_save_restore`,
  `dashed_line`, `dashed_rect`, `dashed_offset`, `square_cap`.
- Likely small shifts: `aa_triangle`, `arc_circle`, `linear_rotated`,
  `rounded_rect_clip`, `round_cap`, `round_join`, `dashed_round_cap`.

Process:
1. `VRT_UPDATE=1 moon test --target js` regenerates all goldens.
2. For each PNG that changed, use the ASCII-art scripts from L-Task 10 to
   visually inspect the output. Confirm geometry is correct (arc on outer
   side, triangle sharp at vertex, rectangle corners at integer pixel
   boundaries when applicable).
3. If any golden looks wrong, STOP and reconsider the formula — do NOT
   commit regressed goldens.
4. Run `moon test --target wasm-gc` to verify tolerance=0 parity is
   maintained for the regenerated goldens.

## Testing strategy

### Whitebox unit tests

**`raster_wbtest.mbt`** — append 2 new tests (see above).

### Blackbox tests

**`canvas_test.mbt`** — no new tests. Existing tests serve as regression
coverage; update pixel literals if they shift.

### VRT

**`vrt_test.mbt`** — no new scenes. Regenerate all existing goldens.

### Target counts

- **Current**: 115 tests (js & wasm-gc).
- **After**: 115 + 2 (new wbtest) = **117 tests**.
- 0 existing tests removed.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green.
- `moon test --target {js, wasm-gc}` all 117 tests pass.
- `moon fmt --check` clean.
- `just release-check` clean.
- 3-target CI green after push.

## Risks and open questions

- **Unexpected existing test failures from pixel shifts**: the biggest risk.
  Stroke expansion, rotated CTM, and arc-based path tests may shift by 1
  row. Process: investigate each failure, verify geometric correctness,
  update or reject.
- **VRT golden visual regressions**: a wrong formula could shift arcs the
  wrong way or make rectangles look broken. The visual-review step is
  mandatory. If any VRT looks wrong and the math doesn't obviously explain
  it, the plan should be paused and re-brainstormed.
- **AA sub-pixel over-coverage** (acknowledged non-goal): edges narrower
  than 1 row still produce phantom sub-row crossings in the AA path. This
  is a known limitation documented in this spec, not a regression
  introduced by the fix. A future task can address it by storing `sy, ey`
  on `Edge`.
- **`clear_polylines` same-formula update**: if `clear_polylines` uses the
  same OLD formula, it should be updated for consistency. Verify during
  implementation. If clip-based VRT shifts unexpectedly, leave the clear
  formula untouched and note the inconsistency.
- **wasm-gc determinism**: `(sy - 0.5).ceil()` is a pure integer-producing
  operation on `Double`. No new float drift expected. Start VRT at
  tolerance=0, bump only if CI flakes.
- **Negative y_top**: edges whose top is above y=0 may produce
  `y_top = -1` with the new formula. The existing
  `if y_min < 0 { y_min = 0 }` clamp in `fill_polylines` handles this
  correctly — the edge is still emitted with `y_top = -1` but the row loop
  skips negative y. Verified by hand: no corruption possible.
