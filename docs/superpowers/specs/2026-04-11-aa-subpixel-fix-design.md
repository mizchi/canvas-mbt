# canvas-mbt AA sub-pixel over-coverage fix Design (v0.7)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.6 (117 tests passing, build_edges scanline correction landed)

## Summary

Close the "AA sub-pixel over-coverage" limitation documented in the v0.6
spec. Add `sy : Double` and `ey : Double` fields to the private `Edge`
struct (the true edge endpoints after winding normalization) and use them
for the sub-row active-edge check in `fill_polylines_aa` and the
`rasterize_clip` AA branch. Sub-rows that fall outside the true edge range
no longer produce phantom crossings.

## Background: the remaining bug

v0.6 fixed the integer-row formulas in `build_edges` to use
`ceil(sy - 0.5)` / `ceil(ey - 0.5)`, matching the scanline-center sampling
convention. That was sufficient for the AA-off path (which samples once
per pixel row at `y + 0.5`).

The AA-on path samples each pixel row four times at
`sample_y ∈ {y+0.125, y+0.375, y+0.625, y+0.875}`. Its active-edge check is:

```moonbit
if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
  // edge contributes to this sub-row
}
```

This only verifies that `sample_y` falls inside the integer pixel-row
range. For an edge with `sy = 3.3, ey = 3.7`, the integer range is
`[3, 4)` and all four sub-rows `3.125, 3.375, 3.625, 3.875` pass the check
— but only `3.375` and `3.625` are actually inside the true edge range
`[3.3, 3.7)`. The other two sub-rows emit phantom crossings computed via
slope extrapolation, producing over-coverage.

The v0.6 spec documented this as a non-goal with a specific remedy: store
`sy`, `ey` on `Edge` and use them for a precise sub-row check. v0.7
implements that remedy.

## Goals

- Add `sy : Double, ey : Double` fields to the private `Edge` struct.
- Populate them in `build_edges` from the normalized (sy < ey) values.
- Change the sub-row check in `fill_polylines_aa` (one line) and
  `rasterize_clip` AA branch (one line) to use `e.sy <= sample_y < e.ey`.
- Add 2 regression tests that demonstrate the fix (one for
  `fill_polylines_aa`, one for `rasterize_clip`).
- Regenerate any VRT goldens that shift due to the fix, with visual review.
- Maintain tolerance=0 parity between js and wasm-gc.

## Non-goals (v0.8 or later)

Listed in priority order for future versions:

- `build_edges` batch optimization (e.g., edge bucketing by y_top for
  faster active-edge query). Deferred — irrelevant to correctness.
- Changing the AA sampling pattern from 4x4 (16 samples/pixel) to
  something else. 4x4 is sufficient.
- Analytical AA (Freetype-style trapezoidal coverage). Much larger
  rewrite; defer to a future architecture task.
- Moving `sy`, `ey` into a separate struct or splitting `Edge`. The 2-field
  addition is small enough not to justify reorganization.
- AA-off path changes. Already correct after v0.6.

## Dependencies

No new package deps. Pure internal fix to `src/raster.mbt`.

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/raster.mbt` | Add 2 fields to `Edge` struct. Populate in `build_edges` (2 fields in the record literal). Update 2 sub-row check lines (one in `fill_polylines_aa`, one in `rasterize_clip` AA branch). |
| `src/raster_wbtest.mbt` | Add 2 regression tests (one for `fill_polylines_aa`, one for `rasterize_clip`). |
| `fixtures/golden/*.png` | Conditionally regenerate any goldens that shift. Visual review each. |

No new files. No public API changes. No test file format changes.

## Public API impact

None. `Edge` is `priv struct` in `src/raster.mbt`; its layout is invisible
to consumers. `fill_polylines`, `fill_polylines_aa`, `stroke_polylines`,
`rasterize_clip`, and `intersect_clip` signatures are unchanged.

## Implementation details

### `Edge` struct

Current:
```moonbit
priv struct Edge {
  y_top : Int
  y_bot : Int
  x : Double
  dx : Double
  winding : Int
}
```

After:
```moonbit
priv struct Edge {
  y_top : Int      // integer scanline range bound (inclusive)
  y_bot : Int      // integer scanline range bound (exclusive)
  sy : Double      // NEW: real edge start y (normalized: sy < ey)
  ey : Double      // NEW: real edge end y
  x : Double       // x at y = y_top (may be extrapolation below sy)
  dx : Double      // dx/dy slope
  winding : Int
}
```

Memory impact: +16 bytes per edge. Typical paths have a few hundred edges
max; the overhead is negligible.

### `build_edges` patch

Current record literal (line 30):
```moonbit
edges.push({ y_top, y_bot, x: x_at_top, dx: slope, winding })
```

After:
```moonbit
edges.push({ y_top, y_bot, sy, ey, x: x_at_top, dx: slope, winding })
```

The `sy` and `ey` locals already exist from the earlier `if y0 < y1`
normalization step. No other changes to `build_edges`.

### `fill_polylines_aa` patch (1 line)

Current (line ~191):
```moonbit
for e in edges {
  if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
    let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
    active.push((x_at, e.winding))
  }
}
```

After:
```moonbit
for e in edges {
  if e.sy <= sample_y && sample_y < e.ey {
    let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
    active.push((x_at, e.winding))
  }
}
```

The `x_at` computation is unchanged. `e.x` was computed in `build_edges`
at `y = y_top` (possibly below `sy` for extrapolation), and
`sample_y - e.y_top.to_double()` gives the correct offset regardless of
whether `sample_y` is above `sy`. The math is continuous.

### `rasterize_clip` AA branch patch (1 line)

Current (line ~693):
```moonbit
if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
  let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
  active.push((x_at, e.winding))
}
```

After:
```moonbit
if e.sy <= sample_y && sample_y < e.ey {
  let x_at = e.x + e.dx * (sample_y - e.y_top.to_double())
  active.push((x_at, e.winding))
}
```

Identical to `fill_polylines_aa`.

### AA-off paths unchanged

`fill_polylines`, `clear_polylines`, and `rasterize_clip` AA-off branch
all sample at `y + 0.5` only. With the v0.6 formulas, the integer range
check `e.y_top <= y && y < e.y_bot` is already precise (equivalent to
`sy <= y + 0.5 < ey`). No changes.

### Outer loop bounds unchanged

`fill_polylines_aa` and `rasterize_clip` both compute `y_min / y_max`
from `e.y_top / e.y_bot` across all edges, then iterate
`for y in y_min..<y_max`. This is unchanged — the integer bounds are
sufficient for the outer loop; the precise sub-row check is only needed
inside the inner edge walk.

## Testing strategy

### Whitebox unit tests

**`raster_wbtest.mbt`** — append 2 tests:

1. **`"fill_polylines_aa skips sub-rows outside true edge range"`** — fills
   a rectangle `(2, 3.3)` to `(6, 3.7)` (0.4 pixel tall) with AA on.
   Verifies the center pixel on row 3 has partial alpha
   (`0 < alpha < 200`). Under OLD implementation, alpha would be
   approximately 255 (all 4 sub-rows active = full coverage × full
   horizontal overlap). Under the fix, alpha is approximately 128
   (2 of 4 sub-rows active = half coverage).

   ```moonbit
   test "fill_polylines_aa skips sub-rows outside true edge range" {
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
     inspect(center_alpha > 0, content="true")
     inspect(center_alpha < 200, content="true")
   }
   ```

2. **`"rasterize_clip AA skips sub-rows outside true edge range"`** —
   same geometry, verifies via `rasterize_clip` that the mask byte has
   partial value and row 4 stays empty.

   ```moonbit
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
     for x in 0..<8 {
       inspect(mask.data[4 * 8 + x], content="b'\\x00'")
     }
   }
   ```

### Existing tests

All 117 existing tests must continue to pass without snapshot updates.
Expected reasoning:

- AA tests using integer or ≥1-pixel-tall edges: the sub-row check has the
  same result before and after (all sub-rows in `[y_top, y_bot)` were
  already valid).
- Threshold-based assertions (`pixel > b'\x00'`, `pixel count > N`) are
  robust to small coverage changes.
- AA-off tests: no code path changed.

If any existing test fails, investigate. The most likely cause would be
an AA wbtest with a hand-coded pixel assertion that drops from "fully
covered" to "partial" due to the fix — verify geometrically, then either
update via `moon test --update` or widen the assertion.

### VRT regeneration

Run `VRT_UPDATE=1 moon test --target js`, then `git diff --stat
fixtures/golden/` to see which goldens shifted.

Expected:
- **No change** (most likely): `rect_red`, `stroke_line`, `aa_triangle`,
  `arc_circle`, `linear_horizontal`, `radial_center`, `linear_rotated`,
  `rounded_rect_clip`, `nested_clip`, `clip_save_restore`, `dashed_line`,
  `dashed_rect`, `dashed_offset`, `square_cap`, `round_cap`.
- **Possibly shifted**: scenes with edges spanning less than 1 pixel row
  in y — likely `round_join` (short arc samples at the rounded corner)
  and `dashed_round_cap` (short caps on dash ends).

Process:
1. `VRT_UPDATE=1 moon test --target js`.
2. `git diff --stat fixtures/golden/`.
3. For each changed PNG, use the ASCII-art dump script from v0.6 Task 2
   to visualize the change.
4. Verify the change represents a coverage *reduction* (not an increase)
   on near-horizontal edges — this is the expected direction of the fix.
5. Verify no geometry is lost (e.g., round_join arc must still curve
   on the outer side).
6. Commit only if visually correct.

### Target counts

- **Current**: 117 tests (js & wasm-gc).
- **After**: 117 + 2 (new wbtest) = **119 tests**.
- 0 existing tests removed.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green.
- `moon test --target {js, wasm-gc}` all 119 tests pass.
- `moon fmt --check` clean.
- `just release-check` clean.
- 3-target CI green after push.

## Risks and open questions

- **Unexpected existing test regression**: the fix reduces coverage in
  sub-pixel-height edge cases. If any existing AA test hardcodes a "fully
  covered" pixel value that relied on phantom over-coverage, it will now
  show partial coverage and need updating. Expected scope: 0-3 tests.
  Verify each update is geometrically correct before accepting.
- **Unexpected VRT regeneration count**: round_cap and round_join arcs may
  shift slightly if their arc samples include sub-pixel-height edges.
  Visual review in Task 2 catches this. If the ASCII art shows the arc
  going the wrong direction or collapsing, STOP and reconsider.
- **wasm-gc determinism**: the fix adds Double comparisons (`e.sy <=
  sample_y && sample_y < e.ey`), which are byte-deterministic across js
  and wasm-gc in v0.1-v0.6 VRT. Expected: tolerance=0 maintained. Bump
  only if CI flakes.
- **Memory overhead**: +16 bytes per Edge. Typical canvas-mbt paths have
  O(100) edges; overhead < 2 KB. Negligible.
- **Mathematical correctness of the fix**: for an edge `[sy, ey)` and a
  sub-row sample `s`, the edge contributes to `s` iff `sy <= s < ey`.
  This matches the half-open convention used throughout canvas-mbt
  (matching HTML Canvas fill semantics).
