# Changelog

All notable changes to `canvas-mbt` are documented here. Versions follow
semver; tags match `vMAJOR.MINOR.PATCH`. Dates are UTC.

## [0.9.2] - 2026-12-01

- Restore builds and tests on MoonBit 1.0 RC1 for JS, native, and Wasm GC.

## [0.9.0] - 2026-04-12

### Added

- **Benchmark harness** (`src/bench_test.mbt`) with 8 scenes covering
  fill, stroke, gradient, blend, and round_rect. Run via `just bench`
  or `moon bench --target js`.

### Performance

- **Active-edge array reuse.** `fill_polylines_aa` and `fill_polylines`
  now hoist the active-edge scratch array above the scanline loop and
  `clear()` per iteration, eliminating O(rows x 4) heap allocations per
  fill call. ~10% improvement on AA fills.
- **`blend_over` opaque fast path.** When source color is fully opaque
  (`a >= 1.0`), coverage is full (`256`), and `global_alpha >= 1.0`,
  skip all Double blending and write RGBA bytes directly. Non-AA solid
  fills ~2x faster.
- **Glyph bitmap cache.** `fill_text` now caches `@font.rasterize_glyph`
  results in a `Map[Int, GlyphBitmap]` keyed by `(glyph_id, size_bucket)`.
  Repeated text rendering at the same size reuses cached bitmaps. Cache
  is cleared on `set_font`.

### Tests

- **150** tests on js and wasm-gc targets (+1 from v0.8).

## [0.8.0] - 2026-04-12

### Added

- **`Path2D::ellipse`** / **`Context::ellipse`** — generalization of `arc`
  with two radii (`rx`, `ry`) and x-axis rotation. Mirrors HTML Canvas
  `ellipse()`. Negative radii silently normalized.
- **`Path2D::arc_to`** / **`Context::arc_to`** — tangent arc between two
  lines with given radius. Mirrors HTML Canvas `arcTo()`. Degenerate
  cases (collinear, zero radius) collapse to `LineTo`.
- **`Path2D::round_rect`** / **`Context::round_rect`** — rounded
  rectangle with per-corner radii (`Array[Double]`, 1/2/3/4 elements).
  Mirrors HTML Canvas `roundRect()`. Proportional scale-down when radii
  exceed dimensions.
- **`Context::round_rect_uniform`** — convenience for uniform-radius
  rounded rectangles.

### Changed

- **`Path2D::arc` refactored** to delegate to `Path2D::ellipse` via a
  shared private `emit_arc_cubics` helper. Output is mathematically
  identical; all existing VRT goldens unchanged at tolerance=0.

### Tests

- **149** tests on js and wasm-gc targets (+30 from v0.7).
- 3 new VRT scenes: `ellipse_fill`, `arc_to_corner`, `round_rect_fill`.

## [0.7.0] - 2026-04-12

### Fixed

- **AA sub-pixel over-coverage.** Edges spanning less than one pixel row
  in y (e.g. `sy=3.3, ey=3.7`) no longer emit phantom crossings at
  sub-rows outside the true edge range. The private `Edge` struct now
  carries the real `sy`/`ey` `Double` endpoints, and `fill_polylines_aa`
  plus the `rasterize_clip` AA branch use them for the sub-row active-edge
  check.
- Regenerated 5 VRT goldens whose arc / sub-pixel samples shifted under
  the reduced coverage (`arc_circle`, `round_cap`, `round_join`,
  `dashed_round_cap`, `rounded_rect_clip`). All shapes verified via ASCII
  review — coverage reductions only, no geometry regressions.

### Tests

- **119** tests on js and wasm-gc targets (+2 regression wbtest).

## [0.6.0] - 2026-04-11

### Fixed

- **`build_edges` scanline-center formula.** Replaced `ceil(sy)` /
  `ceil(ey)` with `ceil(sy - 0.5)` / `ceil(ey - 0.5)` so that near-horizontal
  and half-integer edges land on the correct integer scanlines. Near-horizontal
  edges (e.g. `sy=3.1, ey=3.8`) are no longer silently dropped, and
  `sy=2.5 → ey=4.5` now fills rows 2+3 instead of 3+4.
- Regenerated all VRT goldens affected by the formula change.

### Tests

- **117** tests (+2 regression wbtest for near-horizontal and half-integer
  edges).

## [0.5.0] - 2026-04-11

### Added

- **`lineCap`**: `Butt` (default), `Square`, `Round`. Round caps emit an
  N-sample arc on the outer side of each stroke endpoint.
- **`lineJoin`**: `Miter` (default), `Bevel`, `Round`. Round joins emit an
  N-sample arc on the outer side of each vertex.
- `Context::set_line_cap` / `Context::set_line_join` plus `save`/`restore`
  propagation.
- `stroke_polylines` restructured around an explicit polygon-build step so
  every cap/join combination shares one code path.
- VRT scenes: `round_cap`, `square_cap`, `round_join`, `dashed_round_cap`.

## [0.4.0] - 2026-04-11

### Added

- **Dashed strokes** via `Context::set_line_dash(Array[Double])` and
  `Context::set_line_dash_offset(Double)`. Odd-length patterns are
  automatically doubled to match HTML Canvas semantics.
- `dash_polylines` helper exposed at the module boundary.
- VRT scenes: `dashed_line`, `dashed_rect`, `dashed_offset`.

## [0.3.0] - 2026-04-11

### Added

- **`Context::clip()`** (intersection-only masking, mirroring HTML Canvas).
  Pairs with the existing `Path2D` API for arbitrary clip shapes and with
  border-radius rects for rounded-corner clipping.
- `ClipMask` public type with `new` / `clone`.
- `rasterize_clip` / `intersect_clip` helpers.
- `fill_text` now respects the active clip mask.
- VRT scenes: `rounded_rect_clip`, `nested_clip`, `clip_save_restore`.

## [0.2.0] - 2026-04-11

### Added

- **Linear and radial gradients** via `LinearGradient`, `RadialGradient`,
  `ColorStop`, and the `FillStyle` enum (`Solid` / `Linear` / `Radial`).
- `Context::set_fill_style_of` / `set_stroke_style_of` accept `FillStyle`.
  The `Color` variants of `set_fill_style` / `set_stroke_style` continue to
  work unchanged.
- Raster sampling helpers: `sample_linear`, `sample_radial`, `interp_stops`,
  `Matrix2D::invert` for gradient CTMs.
- **VRT** (visual regression tests) introduced via
  [`mizchi/pixelmatch`](https://github.com/mizchi/pixelmatch-mbt) at
  `tolerance=0` across js and wasm-gc.
- CI bumped to Node 24.

## [0.1.0] - 2026-04-11

### Added

- Initial release.
- Pure-MoonBit 2D canvas rasterizer mirroring the HTML
  `CanvasRenderingContext2D` API.
- Targets: js, native, wasm-gc.
- Features: rect / path / arc / bezier / quadratic / stroke / fill, text
  rendering via [`mizchi/font`](https://github.com/mizchi/font-mbt),
  `drawImage`, transforms (`translate` / `rotate` / `scale` / `transform` /
  `setTransform`), `save` / `restore`, 4×4 supersample AA, PNG output via
  [`mizchi/image`](https://github.com/mizchi/image-mbt).
