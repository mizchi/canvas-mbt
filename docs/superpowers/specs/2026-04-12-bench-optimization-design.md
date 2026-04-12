# canvas-mbt Benchmark + Optimization Design (v0.9)

- **Status**: Draft for implementation
- **Date**: 2026-04-12
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.8 (149 tests passing, path primitives landed)

## Summary

Add a benchmark harness (`moon bench` + `just bench`) and optimize the two
highest-impact hot paths: the AA scanline rasterizer (`fill_polylines_aa`)
and text rendering (`fill_text`). The rasterizer gains active-array reuse
and an integer fast path in `blend_over`. Text rendering gains a glyph
bitmap cache keyed by `(glyph_id, size_bucket)`.

## Background

canvas-mbt v0.8 has no benchmarks. The TODO.md lists "Benchmark harness"
and "Glyph cache" as deferred work items. Profiling by code inspection
reveals three hot paths:

1. `fill_polylines_aa` (raster.mbt:148) — 4 sub-rows × N edges × pixel
   columns per scanline row. Allocates a fresh `Array` for active edges
   on every sub-row.
2. `blend_over` (blend.mbt:10) — called per filled pixel. Uses 8 Double
   multiplications and 4 Byte conversions. No fast path for the common
   case of solid opaque color.
3. `fill_text` → `@font.rasterize_glyph` + `blit_glyph` — re-rasterizes
   every glyph from font outlines on each call. No caching.

## Goals

- Add 8 benchmark scenes covering fill, stroke, gradient, text, and
  blend_over throughput.
- Add `just bench` recipe.
- Optimize A-1: reuse active-edge array across sub-rows in
  `fill_polylines_aa`.
- Optimize A-3: add integer fast path in `blend_over` for
  Solid + global_alpha=1.0 + coverage=256 (fully opaque, no AA edge).
- Optimize B: add glyph bitmap cache in `Context`, keyed by
  `(glyph_id, size_bucket)`.
- Maintain all 149 existing tests + VRT tolerance=0.
- Target: js only for benchmarks (preferred-target).

## Non-goals (v0.10 or later)

- **LRU eviction for glyph cache.** No capacity limit in v0.9; typical
  text scenes produce a few hundred entries. Add eviction if memory
  pressure becomes an issue.
- **Scanline SIMD** (native target only). Requires `mizchi/simd` wrapper.
  The bench harness enables future measurement.
- **`build_edges` y-bucket sorting.** Edge count in typical scenes is
  tens to low hundreds. Bucket sorting helps only at 1000+ edges.
- **Premultiplied alpha pipeline.** Eliminates division in `blend_over`
  but requires API-level conversion. Large refactor.
- **Gradient sampling optimization.** `resolve_color` per-pixel cost.
  Defer until bench shows it's dominant.
- **Edge sort + range scan (A-2).** Sort edges by `y_top` and advance
  `start_idx` per row. Effective only with many edges. Defer until bench
  data confirms benefit.

## Dependencies

No new package deps. Uses `@bench` from `moonbitlang/core/bench`
(built-in, no import needed in moon.pkg.json).

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/bench_test.mbt` | **New.** 8 benchmark scenes. |
| `justfile` | Add `bench` recipe. |
| `src/raster.mbt` | A-1: hoist `active` array allocation out of sub-row loop, reuse with `clear()`. |
| `src/blend.mbt` | A-3: add integer fast path for opaque solid fills. |
| `src/text.mbt` | B: look up glyph cache before calling `rasterize_glyph`. |
| `src/context.mbt` | B: add `glyph_cache` field to `Context`, clear on `set_font`. |
| `src/context_wbtest.mbt` | +1 test: glyph cache cleared on `set_font`. |
| `CHANGELOG.md` | Add v0.9.0 entry. |
| `moon.mod.json` | Bump version to 0.9.0. |
| `TODO.md` | Remove "Benchmark harness" and "Glyph cache" entries. |

No new public API. All changes are internal optimizations.

## Implementation details

### Benchmarks (`src/bench_test.mbt`)

8 benchmark scenes using `moon bench` syntax:

```moonbit
test "bench: fill_rect 64x64 solid AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  b.bench(fn() {
    ctx.fill_rect(0.0, 0.0, 64.0, 64.0)
    b.keep(canvas.pixels[0])
  })
}
```

| Bench name | Scene | Measures |
|---|---|---|
| `fill_rect 64x64 solid AA` | Red fill_rect on 64x64 AA canvas | AA fill baseline |
| `fill_rect 64x64 solid non-AA` | Red fill_rect on 64x64 non-AA canvas | Non-AA comparison |
| `fill_circle r=30 AA` | Yellow circle via arc on 64x64 AA canvas | Curved path + edge count |
| `fill_rect 64x64 linear gradient AA` | Horizontal gradient fill on 64x64 AA | Gradient sampling overhead |
| `stroke path 64x64 AA` | Black 2px stroke of rect on 64x64 AA | Stroke flatten+fill pipeline |
| `fill_text "Hello" 16px` | 5-glyph text render (requires font setup) | Text baseline (pre-cache) |
| `fill_text "Hello" x10` | Same 5 glyphs rendered 10 times | Glyph cache effect |
| `blend_over 64x64` | Direct blend_over call on 4096 pixels | blend_over throughput |

**Font for text benchmarks:** Text benchmarks require a `@font.TTFont`.
If no font is available at bench time (the package doesn't bundle a font),
the text benchmarks will be skipped (early return when `font` is `None`).
The bench file should include a note about this. To get text bench numbers,
the user must call `ctx.set_font(font, 16.0)` with an available font.

**Alternative for text bench:** Use a minimal synthetic `GlyphBitmap`
approach — call `blit_glyph` directly with a small synthetic bitmap to
isolate the blit cost from `rasterize_glyph`. This allows benchmarking
the blit path without requiring a font file.

### `just bench` recipe

```justfile
bench:
    moon bench --target js -p mizchi/canvas
```

### Optimization A-1: Active array reuse

**Current** (`fill_polylines_aa` line 191):
```moonbit
for sy in 0..<4 {
  let active : Array[(Double, Int)] = []  // ← alloc every sub-row
  for e in edges {
    if ... { active.push(...) }
  }
  ...
}
```

**After:**
```moonbit
let active : Array[(Double, Int)] = []  // ← hoist outside sub-row loop
for sy in 0..<4 {
  active.clear()  // ← reuse, just clear
  for e in edges {
    if ... { active.push(...) }
  }
  ...
}
```

This eliminates `4 * (y_max - y_min)` array allocations per fill call.
The `active` array grows to its max size on the first sub-row and stays
that size (no re-alloc on subsequent sub-rows).

**Also apply the same optimization to `fill_polylines` (non-AA path)**
at line 86, where `active` is allocated once per row. Hoist it above
the `for y` loop.

### Optimization A-3: `blend_over` integer fast path

The most common case is:
- Solid color (no gradient)
- `global_alpha == 1.0`
- `coverage == 256` (non-AA fully-covered pixel, or AA pixel at full coverage)
- Destination is fully transparent (`da == 0`)

For the **opaque source** case (`src.a == 1.0` + `coverage == 256` +
`global_alpha == 1.0`), the source-over formula simplifies to direct
pixel write (no blending needed):

```moonbit
pub fn blend_over(
  pixels : FixedArray[Byte],
  offset : Int,
  src : Color,
  coverage : Int,
  global_alpha : Double,
) -> Unit {
  if coverage == 0 {
    return
  }
  // Fast path: fully opaque source, full coverage, no global alpha scaling
  if src.a >= 1.0 && coverage == 256 && global_alpha >= 1.0 {
    pixels[offset] = src.r.to_byte()
    pixels[offset + 1] = src.g.to_byte()
    pixels[offset + 2] = src.b.to_byte()
    pixels[offset + 3] = b'\xFF'
    return
  }
  // ... existing Double-based blending ...
}
```

This avoids all 8 Double multiplications and 4 `clamp_u8` calls for the
majority of non-AA solid fills.

**Note:** `Int.to_byte()` — verify MoonBit supports this. If not, use
`clamp_u8(src.r.to_double())` which is still faster than the full blend
path since `da * one_minus_src_a` terms are skipped.

### Optimization B: Glyph cache

**Location:** `Context` struct gets a new field:

```moonbit
pub struct Context {
  canvas : Canvas
  mut state : DrawState
  stack : Array[DrawState]
  mut current_path : Path2D
  glyph_cache : Map[Int, @font.GlyphBitmap]  // NEW
}
```

**Key computation:**
```moonbit
fn glyph_cache_key(glyph_id : Int, size_px : Double) -> Int {
  let size_bucket = (size_px * 4.0).to_int()  // 0.25px quantization
  glyph_id * 10000 + size_bucket
}
```

10000 multiplier ensures no collision for glyph IDs < 10000 (covers all
practical fonts). Size buckets at 0.25px resolution cover 0–2500px
(bucket range 0–9999).

**Cache lookup in `fill_text`:**
```moonbit
let gid = font.glyph_index(codepoint)
let key = glyph_cache_key(gid, size)
let bitmap = match self.glyph_cache[key] {
  Some(cached) => cached
  None => {
    match @font.rasterize_glyph(font, codepoint, size) {
      None => { pen_x = pen_x + advance; continue }
      Some(bm) => {
        self.glyph_cache[key] = bm
        bm
      }
    }
  }
}
```

Note: `Map[key]` in MoonBit returns the value directly (not Option).
Use `self.glyph_cache.get(key)` for `Option` return.

**Cache invalidation in `set_font`:**
```moonbit
pub fn Context::set_font(self : Context, font : @font.TTFont, size_px : Double) -> Unit {
  // Clear glyph cache if font instance changes
  match self.state.font {
    Some(prev) =>
      if prev != font {  // identity check (same TTFont instance?)
        self.glyph_cache.clear()
      }
    None => ()
  }
  self.state.font = Some(font)
  self.state.font_size = size_px
}
```

**Font identity check:** `@font.TTFont` is a struct. `prev != font`
compares by value if `Eq` is derived. If `TTFont` does not derive `Eq`,
we skip the identity check and always clear (conservative approach that
still helps the common case of repeated `fill_text` calls without
changing the font).

**`Context::new` initialization:**
```moonbit
pub fn Context::new(canvas : Canvas) -> Context {
  {
    canvas,
    state: DrawState::default(),
    stack: [],
    current_path: Path2D::new(),
    glyph_cache: {},  // empty Map
  }
}
```

## Testing strategy

### Existing tests

All 149 existing tests must pass unchanged. The optimizations are purely
internal (same algorithm, same output). VRT goldens remain byte-identical
at tolerance=0.

### New test

**`context_wbtest.mbt` — 1 test:**

`"glyph_cache cleared on set_font with different font"` — set font A,
call fill_text, verify cache is non-empty, set font B (different
instance), verify cache is cleared.

If `@font.TTFont` doesn't support `Eq` or we can't construct two
different font instances in a whitebox test, simplify to: verify that
`glyph_cache` is a `Map` field on `Context` and that `set_font` calls
`clear()` (structural test).

### Benchmark validation

Run `moon bench --target js -p mizchi/canvas` before and after each
optimization. Record baseline numbers and compare:

- A-1 (array reuse): expect improvement on all AA fills
- A-3 (blend fast path): expect improvement on non-AA solid fills
- B (glyph cache): expect improvement on `fill_text x10`

Exact speedup targets are not set — the bench harness exists to measure,
not to gate.

### Coverage targets

- **Current:** 149 tests
- **After:** 149 + 1 (glyph cache test) = **150 tests**
- 0 existing tests removed

### Gates

- `moon check --deny-warn --target {js, wasm-gc}` all green
- `moon test --target {js, wasm-gc}` all 150 tests pass
- `moon bench --target js -p mizchi/canvas` runs and produces output
- `moon fmt --check` clean
- `just release-check` clean
- Existing VRT goldens unchanged at tolerance=0

## Risks

- **R1: `blend_over` fast path correctness.** The opaque fast path skips
  blending entirely. If `src.a` is 0.999 due to floating-point rounding,
  the fast path won't trigger (correct behavior — threshold is `>= 1.0`).
  The existing tests cover opaque fills and will catch regressions.
- **R2: Glyph cache key collision.** The `glyph_id * 10000 + size_bucket`
  scheme collides if `glyph_id >= 10000`. Practical fonts have < 65536
  glyphs, but the multiplier handles up to 10000. For fonts with more
  than 10000 glyphs at sizes > 2500px, collisions are possible but
  harmless (wrong cached glyph would render incorrectly but not crash).
  Future: use `(glyph_id, size_bucket)` tuple as key if MoonBit Map
  supports tuple keys, or use `glyph_id << 16 | size_bucket`.
- **R3: `@font.TTFont` equality.** If TTFont doesn't derive Eq, the
  font-change check in `set_font` can't compare instances. Fallback:
  always clear the cache on `set_font` (still helps repeated `fill_text`
  between font changes).
- **R4: Array.clear() availability.** Verify MoonBit's `Array` has a
  `clear()` method. If not, use `while active.length() > 0 { ignore(active.pop()) }`
  or reassign to empty `[]` (less efficient but simpler).
- **R5: bench_test.mbt text benchmarks.** Without a bundled font,
  `fill_text` benches are no-ops. Acceptable for v0.9 — the bench
  infrastructure exists and works when a font is available. Alternative:
  benchmark `blit_glyph` directly with a synthetic bitmap.

## References

- [MoonBit `moon bench` docs](https://docs.moonbitlang.com/) — `@bench.T` API
- `src/raster.mbt:148` — `fill_polylines_aa` hot loop
- `src/blend.mbt:10` — `blend_over` per-pixel blend
- `src/text.mbt:64` — `fill_text` glyph rasterization
- `TODO.md` entries: "Benchmark harness", "Glyph cache"
