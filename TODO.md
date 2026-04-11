# canvas-mbt TODO

Deferred work items carried over from the v0.2–v0.7 design specs as
explicit non-goals. Entries are grouped by category and roughly ordered
by expected impact. Each refers to the spec where it was deferred.

## Canvas2D API surface

- **`miterLimit`** — `LineJoin::Miter` is implemented, but miters are
  currently not clipped by a max length. Needed for faithful HTML
  Canvas semantics on sharp joins.
- **`globalCompositeOperation`** — canvas-mbt only ships `source-over`
  blending. Other 28 composite modes are out of scope until a consumer
  needs them.
- **Shadows** — `shadowColor`, `shadowBlur`, `shadowOffsetX/Y`. Each
  draw call gains a blurred offscreen pass. Non-trivial; defer until a
  real use case.
- **Filters** — `ctx.filter` (`blur`, `drop-shadow`, `grayscale`, etc.).
  Same offscreen-pass story as shadows, plus per-filter math.
- **`createPattern`** — repeating image fill. Easiest-to-ship of the
  missing paint modes; would slot into `FillStyle`.
- **Conic gradients** — `createConicGradient`. Deferred from the v0.2
  gradients spec. Simple math but requires atan2 per pixel.
- **Even-odd fill rule** — `fill("evenodd")`. Current rasterizer uses
  non-zero winding only. Adding evenodd is a 1-line change in the
  scanline pairing step.
- **`isPointInPath` / `isPointInStroke`** — path-based hit testing.
  Requires a separate winding/point-in-polygon helper.
- **`getImageData` / `putImageData` / `createImageData`** — raw pixel
  read/write API. `drawImage` covers the write side for blit cases;
  direct pixel access is mainly for post-processing.
- **`ellipse` / `arcTo`** — path primitives beyond `arc`. Can be
  implemented as adapters over the existing bezier flattener.
- **`roundRect`** — convenience rect with per-corner radii. Can layer on
  top of the existing border-radius path used by `clip()`.

## Rasterizer internals

- **Analytical AA** — Freetype-style trapezoidal coverage instead of
  4×4 supersampling. Deferred from the v0.7 AA sub-pixel spec as a
  large rewrite.
- **AA sampling pattern** — the 4×4 (16 samples/pixel) pattern is
  hardcoded. A rotated-grid or stochastic pattern could reduce moiré
  on near-axis-aligned edges.
- **`build_edges` bucketing** — active-edge query is currently linear
  per scanline. A y-bucketed index would speed up scenes with hundreds
  of edges. Deferred as an optimization, not a correctness issue.
- **Vertex quantization** — rounding flattened polyline vertices to
  sub-pixel integers before rasterization would sidestep entire classes
  of sub-pixel edge cases. Different architectural choice from the
  current Double-endpoint approach; design-level decision.

## Performance

- **Benchmark harness** — no `just bench` yet. Baseline numbers for
  fill_rect, stroke, text, and gradient would guide optimization work.
- **Scanline SIMD** — the tight inner loop in `fill_polylines_aa`
  (16 samples × N edges) is a candidate for the `mizchi/simd` wrapper
  on the native target. Not yet profiled.
- **Glyph cache** — `fill_text` currently rasterizes each glyph run
  from scratch. A LRU bitmap cache keyed by `(glyph, size)` would help
  text-heavy scenes.

## Tooling & ecosystem

- **`just bench` recipe** — once a benchmark harness exists.
- **`crater` integration sample** — end-to-end snippet that embeds
  canvas-mbt into a browser workload, demonstrating the intended
  primary use case.
- **Doc-test screenshots** — VRT currently lives in `vrt_test.mbt`;
  the README shows only code. Embedding a few rendered PNGs (via a
  docs-only helper) would make the feature surface easier to scan.
