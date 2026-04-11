# canvas-mbt clip() + border-radius clipping Design (v0.3)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.2 (73 tests passing, gradients landed)

## Summary

Add HTML `CanvasRenderingContext2D.clip()` compatible path clipping to
canvas-mbt. Introduces an 8-bit coverage `ClipMask` stored in `DrawState` and
applied inside the raster hot path. Supports the standard HTML Canvas
intersection-only semantics (new clip ∩ existing clip) and integrates with the
existing `save` / `restore` stack. The 4×4 supersample AA path produces smooth
rounded-rect clip edges, enabling crater's CSS `border-radius` +
`overflow: hidden` use case.

## Goals

- `Context::clip()` that intersects the current path with the active clip.
- Round-trip correctness with `save` / `restore` (clip is stacked).
- 4×4 supersampled anti-aliased clip edges when the canvas has `antialias=true`.
- Crisp edges when `antialias=false` (matching fill behavior).
- Lazy allocation: no memory cost when clip is not used.
- `clear_rect` bypasses the clip (matches HTML Canvas spec).
- VRT golden scenes for rounded-rect clip + nested clips + save/restore.

## Non-goals (v0.3)

Listed in priority order for future versions:

- `clip(path, "evenodd")` / non-zero vs even-odd fill rule parameterization —
  v0.4 candidate. v0.3 is non-zero winding only (matching existing fill).
- `Path2D` argument form `clip(path)` — v0.3 only clips the `current_path`.
- Non-standard `ctx.reset_clip()` — not in HTML Canvas, we use save/restore.
- Inverse / XOR mask composition — out of scope.
- Per-pixel clip mask compression (RLE, quadtree, etc.) — v0.5 perf task.
- Clip-aware gradient scissoring (e.g. skipping gradient sampling for fully-clipped tiles) — perf optimization deferred.

## Dependencies

No new package deps. Uses existing `Color`, `Matrix2D`, `Path2D`, `flatten`,
`build_edges` (private, from `raster.mbt`), and the 4×4 supersample AA logic
already in `fill_polylines_aa`.

## Architecture

### New files

| File | Responsibility |
|------|-----------------|
| `src/clip.mbt` | `ClipMask` struct, `ClipMask::new`, `ClipMask::clone`, manual Show impl |
| `src/clip_wbtest.mbt` | Unit tests for mask construction, clone, intersect |

### Modified files

| File | Changes |
|------|---------|
| `src/state.mbt` | `DrawState.clip : ClipMask?` field + `snapshot` deep-copies it |
| `src/context.mbt` | `Context::clip()` method + `fill_path` / `stroke_path` pass `self.state.clip` into raster |
| `src/raster.mbt` | New `rasterize_clip(target, polylines, aa)` + `intersect_clip(dst, src)`; `fill_polylines` / `fill_polylines_aa` / `stroke_polylines` take new `clip : ClipMask?` arg; `clear_polylines` unchanged |
| `src/raster_wbtest.mbt` | Existing 7 tests updated mechanically to new signature; +3 clip fill tests |
| `src/canvas_test.mbt` | +3 blackbox tests (rect clip, save/restore, clear_rect bypass) |
| `src/vrt_test.mbt` | +3 VRT scenes (rounded_rect_clip, nested_clip, clip_save_restore) |

### Golden fixtures (new)

- `fixtures/golden/rounded_rect_clip.png` — 32×32 canvas, rounded-rect clip (4 quadrant arcs) filled red, clip exterior black.
- `fixtures/golden/nested_clip.png` — two overlapping rectangular clips, intersection filled blue.
- `fixtures/golden/clip_save_restore.png` — clip + fill inside save/restore, then second fill outside.

## Public API

### Types (`src/clip.mbt`)

```moonbit
///|
/// An 8-bit coverage mask the size of the canvas framebuffer.
/// Each byte `data[y * width + x]` is the clip opacity at that pixel:
/// 0 = fully clipped out, 255 = fully visible.
///
/// Stored on `DrawState.clip` lazily: canvases without clip keep `clip = None`
/// and incur zero memory overhead.
pub struct ClipMask {
  width : Int
  height : Int
  data : FixedArray[Byte]
}

pub fn ClipMask::new(width : Int, height : Int) -> ClipMask
pub fn ClipMask::clone(self : ClipMask) -> ClipMask

// Manual impl Show for ClipMask (short form: width × height summary).
```

`ClipMask::new` returns a mask where every byte is `255` (fully visible).
Callers that want a zeroed mask (fully clipped out) must zero the buffer
themselves — this is what `Context::clip()` does when installing a fresh mask
before rasterizing the clip path into it.

### Raster helpers (`src/raster.mbt`)

```moonbit
///|
/// Rasterize `polylines` into `target.data` as an 8-bit coverage field.
/// Writes (not multiplies) per-pixel coverage for the non-zero winding
/// region. Caller must pre-zero `target` if needed. When `aa` is true,
/// coverage is computed via 4x4 supersampling (matching `fill_polylines_aa`).
pub fn rasterize_clip(
  target : ClipMask,
  polylines : Array[Array[(Double, Double)]],
  aa : Bool,
) -> Unit

///|
/// In-place intersection: `dst.data[i] = (dst.data[i] * src.data[i] + 127) / 255`.
/// Rounds half-to-up to avoid drift in successive intersections.
pub fn intersect_clip(dst : ClipMask, src : ClipMask) -> Unit
```

### Updated raster signatures

```moonbit
pub fn fill_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  style : FillStyle,
  matrix : Matrix2D,
  clip : ClipMask?,         // NEW
  global_alpha : Double,
  aa : Bool,
) -> Unit

pub fn stroke_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  style : FillStyle,
  line_width : Double,
  matrix : Matrix2D,
  clip : ClipMask?,         // NEW — positioned after matrix, before global_alpha
  global_alpha : Double,
  aa : Bool,
) -> Unit
```

`fill_polylines_aa` is private; its signature takes the same new `clip`
argument. `clear_polylines` is unchanged.

### Context method

```moonbit
///|
/// Intersects the current path with the active clip region. Subsequent
/// fills and strokes are masked to the intersection. Matches HTML Canvas
/// `ctx.clip()`.
///
/// On the first `clip()` call, allocates a zeroed `ClipMask` sized to the
/// canvas framebuffer and rasterizes the current path into it. On subsequent
/// calls, rasterizes the path into a temporary mask and multiplies it into
/// the existing mask (intersection). Uses the canvas's `antialias` setting
/// for smooth/crisp edges.
pub fn Context::clip(self : Context) -> Unit
```

No `Path2D` overload and no explicit fill-rule argument in v0.3.

### `DrawState` change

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
  mut clip : ClipMask?        // NEW
}
```

`DrawState::default()` initializes `clip: None`.

`DrawState::snapshot(self)` deep-copies the clip:
```moonbit
clip: match self.clip {
  None => None
  Some(m) => Some(m.clone())
}
```

`Context::save` / `Context::restore` are unchanged — they already push/pop
`DrawState` snapshots, which now include the clip mask.

## Rasterization details

### Clip application in the hot loop

In `fill_polylines` and `fill_polylines_aa`, after computing the base
`coverage` for each pixel, branch on `clip`:

```
match clip {
  None => {
    let color = resolve_color(style, matrix_inv, dev_x, dev_y)
    blend_over(pixels, offset, color, coverage, global_alpha)
  }
  Some(mask) => {
    let clip_cov = mask.data[y * width + px].to_int()
    if clip_cov == 0 {
      // fully clipped out — skip sampling and blending
    } else {
      let color = resolve_color(style, matrix_inv, dev_x, dev_y)
      let effective = if clip_cov == 255 {
        coverage
      } else {
        (coverage * clip_cov + 127) / 255
      }
      blend_over(pixels, offset, color, effective, global_alpha)
    }
  }
}
```

Fast path for `clip_cov == 255` preserves v0.2 performance inside the clip
interior. Fast path for `clip_cov == 0` skips both `resolve_color` (useful for
gradients) and `blend_over`.

### Clip mask rasterization

`rasterize_clip` shares the same non-zero winding scanline walker as
`fill_polylines_aa`. The difference: instead of calling `blend_over`, it
writes `coverage` (0..=255, scaled from the internal 0..=256 unit) directly
into `target.data[y * width + x]`. For the AA path, it accumulates 4×4
subpixel coverage the same way `fill_polylines_aa` does, then emits the clamp
to 0..=255.

AA off: each pixel fully inside the non-zero winding area gets `b'\xFF'`,
everything else stays at the pre-existing value (caller should have zeroed).

AA on: each pixel gets a value in 0..=255 proportional to its sub-pixel
coverage. Sub-pixel coverage is the same 16-sample grid used by
`fill_polylines_aa`, but values are scaled to 0..=255 (not 0..=256 — we're
writing mask bytes).

### `intersect_clip`

```moonbit
pub fn intersect_clip(dst : ClipMask, src : ClipMask) -> Unit {
  // dst and src must match in dimensions.
  let n = dst.data.length()
  for i in 0..<n {
    let a = dst.data[i].to_int()
    let b = src.data[i].to_int()
    dst.data[i] = ((a * b + 127) / 255).to_byte()
  }
}
```

Integer math with rounding. Successive intersections (clip → clip → clip)
may lose 1 LSB per step in pathological cases; this is acceptable for v0.3.

### `Context::clip()` implementation

```moonbit
pub fn Context::clip(self : Context) -> Unit {
  let polylines = flatten(
    self.current_path.commands,
    self.state.transform,
    0.25,
  )
  let aa = self.canvas.antialias
  match self.state.clip {
    None => {
      let mask = ClipMask::new(self.canvas.width, self.canvas.height)
      for i in 0..<mask.data.length() {
        mask.data[i] = b'\x00'
      }
      rasterize_clip(mask, polylines, aa)
      self.state.clip = Some(mask)
    }
    Some(existing) => {
      let tmp = ClipMask::new(self.canvas.width, self.canvas.height)
      for i in 0..<tmp.data.length() {
        tmp.data[i] = b'\x00'
      }
      rasterize_clip(tmp, polylines, aa)
      intersect_clip(existing, tmp)
    }
  }
}
```

### `clear_rect` does NOT respect clip

`clear_polylines` retains its v0.1 signature (no `clip` parameter). HTML
Canvas explicitly states that `clearRect` is not affected by the clip region.
Crater can rely on this behavior for scroll-view erasure even inside a
rounded-rect clipped container.

## Testing strategy

### Whitebox unit tests

**`clip_wbtest.mbt`** — new file, 3 tests:
1. `ClipMask::new(4, 4)` — all bytes == 255.
2. `ClipMask::clone(m)` — independent copy. Mutate source, clone unchanged.
3. `intersect_clip` arithmetic — 255×255 → 255; 255×128 → 128; 128×128 → 64.

**`raster_wbtest.mbt`** — update 7 existing tests to new signature
(`clip=None`), append 3 new tests:
4. `rasterize_clip` on 1×1 rect → inside pixel 255, outside 0.
5. `rasterize_clip` AA on 16×16 triangle → at least one boundary pixel with
   `0 < coverage < 255`.
6. `fill_polylines` with `clip = Some(half-masked mask)` — pixels on the
   masked side stay at 0, pixels on the visible side get the fill color.

### Blackbox tests

**`canvas_test.mbt`** — append 3 tests:
7. `ctx.rect(...); ctx.clip(); ctx.fill_rect(full canvas)` — exterior of the
   clipped rect untouched.
8. `ctx.save(); ctx.clip(...); ctx.fill_rect(...); ctx.restore(); ctx.fill_rect(...)`
   — second fill covers the full canvas (clip restored).
9. `clear_rect` bypass — after setting a clip, `clear_rect` over the full
   canvas zeros everything including clip interior.

### VRT scenes

**`vrt_test.mbt`** — append 3 golden tests:
10. `rounded_rect_clip` — 32×32 AA canvas, clip path = rounded rect with
    radius 6 (arc quadrants), fill red. Validates AA edge smoothness.
11. `nested_clip` — two overlapping rectangular clips; final fill shows only
    the intersection in blue.
12. `clip_save_restore` — save, clip, fill red inside clip, restore, fill
    green full canvas. Golden shows red rectangle inside green field.

Generate all three goldens via `VRT_UPDATE=1 just test` and commit.

### Target counts

- **Current**: 73 tests (js & wasm-gc)
- **After this change**: 73 + 3 (clip_wbtest) + 3 (raster new) + 3 (canvas) + 3 (VRT) = **85 tests**
- The 7 existing raster tests (4 solid + 3 gradient from v0.2) are edited, not added.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green
- `moon test --target {js, wasm-gc}` all 85 tests pass
- `moon fmt --check` clean
- Native CI via LD_PRELOAD libz workaround unchanged
- `just release-check` clean

## Risks and open questions

- **Rounding drift in `intersect_clip`.** `(a*b + 127) / 255` is accurate to ±1
  LSB. Successive intersections accumulate drift; after ~100 intersections a
  mask pixel that should be exactly 255 might drop to ~250. Acceptable for
  v0.3 (crater use case has ≤ 4 clip depth in practice); mitigation would be
  a more accurate formula like `(a * b * 257 + (1 << 15)) >> 16` (v0.5 perf).
- **Memory impact of deep save/restore with active clip.** Each `save()` with
  an active clip copies the full mask: at 1920×1080 that's ~2MB per level.
  Typical crater paint depth is 4-8, so ≤ 16MB worst case. No mitigation
  needed for v0.3; consider copy-on-write in v0.4 if profiling shows it.
- **VRT determinism on wasm-gc.** v0.2 showed tolerance=0 agreement between js
  and wasm-gc for gradient VRT. Clip rasterization uses the same integer math
  + AA coverage code, so the same determinism is expected. If a golden flakes
  on wasm-gc, start with tolerance=2 and investigate.
- **`resolve_color` bypass when `clip_cov == 0`.** Skipping gradient sampling
  inside fully-clipped tiles improves performance. Make sure the fast path is
  in both `fill_polylines` and `fill_polylines_aa` so the optimization applies
  to AA rendering too.
- **Clip + text**. `Context::fill_text` does NOT currently respect the clip
  mask (it blits glyphs directly via `blit_glyph`). Adding clip respect to
  text rendering is in-scope for this spec but will require updating
  `blit_glyph` to take and consult a `ClipMask?`. Flag if this ends up being
  a substantial change; otherwise include it in the clip implementation and
  add a test.
