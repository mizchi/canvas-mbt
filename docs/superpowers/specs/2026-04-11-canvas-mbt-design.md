# canvas-mbt Design (v0)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Module name**: `mizchi/canvas`

## Summary

`canvas-mbt` is a pure-MoonBit headless 2D rasterizer that mirrors the HTML
`CanvasRenderingContext2D` API (as bound by `mizchi/js.mbt`
`src/browser/canvas/`). It rasterizes into an in-memory RGBA8 framebuffer and
can emit a PNG via `mizchi/image`. Text rendering is provided by `mizchi/font`.

The library is designed to be embedded into `mizchi/crater` (a pure-MoonBit CSS
layout engine) as its paint backend, removing the current dependency on a JS
host canvas for rendering output.

## Goals

- Offer a `CanvasRenderingContext2D`-compatible API (subset scoped to v0 below)
  in **pure MoonBit**, callable from `js`, `native`, and `wasm-gc` targets.
- Headless rendering: `Canvas::new(w, h) -> … -> canvas.to_png() -> Bytes` in
  one short call chain.
- Zero FFI. No `extern "js"`, no `extern "c"`, no `extern "wasm"`. Only pure
  MoonBit and dependencies that are themselves pure MoonBit.
- Usable as the rendering backend for `mizchi/crater`'s `paint/` module,
  replacing its current reliance on `mizchi/js.mbt` canvas bindings.
- Keep state and logic cleanly separated — rasterization code is pure-function
  style operating on framebuffer slices.

## Non-goals (v0)

Listed in priority order for future versions:

- Gradients (`createLinearGradient`, `createRadialGradient`) — flat colors only.
- Patterns (`createPattern`).
- Arbitrary path clipping (`clip()`). Only full-canvas clipping is supported.
- `globalCompositeOperation` other than `source-over`.
- Shadows (`shadowBlur`, `shadowColor`, …).
- Dashed strokes (`setLineDash`).
- `filter` property.
- Configurable `lineCap` / `lineJoin` — `butt` + `miter` (with bevel fallback)
  only.
- `stroke_text` (no outline stroking in `mizchi/font` yet).
- `arc_to`, `ellipse`, `is_point_in_path`.
- `get_image_data`, `put_image_data`.
- Image output formats other than PNG and raw `ImageData`.

## Dependencies

| Dep             | Version (baseline) | Purpose                               |
|-----------------|--------------------|---------------------------------------|
| `mizchi/font`   | `0.7.x`            | TTF/OTF parse + glyph rasterization   |
| `mizchi/image`  | `0.3.0`            | `ImageData` type + `encode_png`       |

Both deps are pure MoonBit (no target-specific files for the subset we use),
which satisfies the multi-target requirement.

## Architecture

### Project layout

```
canvas-mbt/
  moon.mod.json        # name: "mizchi/canvas", preferred-target: js
  justfile             # copied from moonbit-template with wasm-gc added
  .github/workflows/ci.yml
  README.md            # symlink -> README.mbt.md
  src/
    moon.pkg.json
    top.mbt            # re-exports
    canvas.mbt         # Canvas type, constructor, to_image_data, to_png
    context.mbt        # Context (= CanvasRenderingContext2D), state stack
    state.mbt          # DrawState record
    color.mbt          # Color + CSS parser
    matrix.mbt         # Matrix2D (affine 2x3)
    path.mbt           # Path2D, PathCmd, flatten
    raster.mbt         # scanline filler, stroke polyline, AA supersample
    blend.mbt          # source-over composite
    image_ops.mbt      # draw_image (nearest / bilinear)
    text.mbt           # fill_text, measure_text (mizchi/font wrap)
    lib_test.mbt       # public blackbox tests (inspect)
    raster_wbtest.mbt
    color_wbtest.mbt
    path_wbtest.mbt
    matrix_wbtest.mbt
    blend_wbtest.mbt
    canvas_test.mbt
    text_test.mbt
    image_ops_test.mbt
    README.mbt.md      # doc tests
```

Single MoonBit package — every file lives under `src/`. Split into multiple
files for clarity and test isolation, but one `moon.pkg.json` only.

### Data flow (one draw call)

```
  user code
    │
    ▼
  Context.fill_rect / fill / fill_text / draw_image   (reads DrawState)
    │
    ├─ Path2D -> flatten curves to polyline  (path.mbt)
    │
    ├─ raster.mbt: scanline filler
    │    ├─ AA off : 1x, coverage ∈ {0, 256}
    │    └─ AA on  : 4x4 supersample, coverage ∈ 0..256 (16 steps)
    │
    ├─ blend.mbt: source-over -> framebuffer  (Canvas.pixels : RGBA8)
    │
    ▼
  Canvas.to_image_data() -> @image.ImageData   (wrap Bytes, no copy)
  Canvas.to_png()        -> Bytes              (delegate to @image.encode_png)
```

### State & logic separation

- `DrawState` is a plain record. `save` / `restore` push/pop it onto
  `Array[DrawState]`. Mutation of current state always goes through
  `context.state`.
- Pure helpers in `color.mbt`, `matrix.mbt`, `path.mbt`, `raster.mbt`,
  `blend.mbt`, `image_ops.mbt` do NOT touch `Canvas` directly — they operate on
  primitive arguments (`pixels`, `width`, `height`, ...), which makes them
  easily testable in isolation.

## Public API

Method names use `snake_case` (MoonBit convention). The original camelCase is
not re-exported in v0.

### Canvas (`src/canvas.mbt`)

```moonbit
pub struct Canvas {
  width : Int
  height : Int
  mut pixels : FixedArray[Byte]   // width * height * 4, RGBA8, non-premultiplied
  antialias : Bool
}

pub fn Canvas::new(width : Int, height : Int, antialias~ : Bool = true) -> Canvas
pub fn Canvas::context(self : Canvas) -> Context
pub fn Canvas::to_image_data(self : Canvas) -> @image.ImageData
pub fn Canvas::to_png(self : Canvas) -> Bytes raise @image.EncodeError
pub fn Canvas::clear(self : Canvas) -> Unit
```

`Bytes` is emitted only at the `to_image_data` / `to_png` boundary; internally
we use `FixedArray[Byte]` for mutation.

### Color (`src/color.mbt`)

```moonbit
pub struct Color {
  r : Int        // 0..255
  g : Int
  b : Int
  a : Double     // 0.0 .. 1.0
} derive(Eq, Show)

pub fn Color::rgb(r : Int, g : Int, b : Int) -> Color
pub fn Color::rgba(r : Int, g : Int, b : Int, a : Double) -> Color
pub fn Color::black() -> Color
pub fn Color::white() -> Color
pub fn Color::transparent() -> Color
pub fn Color::parse(css : String) -> Color raise ColorParseError
```

Supported CSS syntaxes in v0:

- `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`
- `rgb(r,g,b)`, `rgba(r,g,b,a)` (whitespace-tolerant, commas only)
- Basic named colors (CSS Level 1 + `transparent`):
  `black`, `white`, `red`, `green`, `blue`, `yellow`, `cyan`, `magenta`, `gray`,
  `silver`, `maroon`, `olive`, `lime`, `teal`, `navy`, `purple`, `transparent`.

Not in v0: `hsl(...)`, `color(...)`, space-separated modern syntax.

### Matrix2D (`src/matrix.mbt`)

```moonbit
pub struct Matrix2D {
  a : Double; b : Double; c : Double
  d : Double; e : Double; f : Double
} derive(Eq, Show)

pub fn Matrix2D::identity() -> Matrix2D
pub fn Matrix2D::translate(self : Matrix2D, x : Double, y : Double) -> Matrix2D
pub fn Matrix2D::scale(self : Matrix2D, sx : Double, sy : Double) -> Matrix2D
pub fn Matrix2D::rotate(self : Matrix2D, angle : Double) -> Matrix2D
pub fn Matrix2D::multiply(self : Matrix2D, other : Matrix2D) -> Matrix2D
pub fn Matrix2D::transform_point(self : Matrix2D, x : Double, y : Double) -> (Double, Double)
```

Column order follows the Canvas2D convention
(`[a c e; b d f; 0 0 1]`), same as `setTransform(a, b, c, d, e, f)`.

### Path2D (`src/path.mbt`)

```moonbit
pub enum PathCmd {
  MoveTo(Double, Double)
  LineTo(Double, Double)
  QuadTo(Double, Double, Double, Double)
  CubicTo(Double, Double, Double, Double, Double, Double)
  Close
}

pub struct Path2D {
  mut commands : Array[PathCmd]
}

pub fn Path2D::new() -> Path2D
pub fn Path2D::move_to(self : Path2D, x : Double, y : Double) -> Unit
pub fn Path2D::line_to(self : Path2D, x : Double, y : Double) -> Unit
pub fn Path2D::quadratic_curve_to(
  self : Path2D, cpx : Double, cpy : Double, x : Double, y : Double
) -> Unit
pub fn Path2D::bezier_curve_to(
  self : Path2D,
  cp1x : Double, cp1y : Double,
  cp2x : Double, cp2y : Double,
  x : Double, y : Double,
) -> Unit
pub fn Path2D::arc(
  self : Path2D,
  x : Double, y : Double, radius : Double,
  start_angle : Double, end_angle : Double,
  counterclockwise~ : Bool = false,
) -> Unit
pub fn Path2D::rect(self : Path2D, x : Double, y : Double, w : Double, h : Double) -> Unit
pub fn Path2D::close(self : Path2D) -> Unit
```

### Context (`src/context.mbt`)

```moonbit
pub struct Context {
  canvas : Canvas
  mut state : DrawState
  stack : Array[DrawState]
  mut current_path : Path2D
}

// --- State setters ---
pub fn Context::set_fill_style(self : Context, c : Color) -> Unit
pub fn Context::set_stroke_style(self : Context, c : Color) -> Unit
pub fn Context::set_line_width(self : Context, w : Double) -> Unit
pub fn Context::set_global_alpha(self : Context, a : Double) -> Unit
pub fn Context::set_font(self : Context, font : @font.TTFont, size_px : Double) -> Unit
pub fn Context::set_text_align(self : Context, align : TextAlign) -> Unit
pub fn Context::set_text_baseline(self : Context, baseline : TextBaseline) -> Unit

// --- State stack ---
pub fn Context::save(self : Context) -> Unit
pub fn Context::restore(self : Context) -> Unit

// --- Transforms ---
pub fn Context::translate(self : Context, x : Double, y : Double) -> Unit
pub fn Context::scale(self : Context, sx : Double, sy : Double) -> Unit
pub fn Context::rotate(self : Context, angle : Double) -> Unit
pub fn Context::transform(
  self : Context, a : Double, b : Double, c : Double,
  d : Double, e : Double, f : Double,
) -> Unit
pub fn Context::set_transform(
  self : Context, a : Double, b : Double, c : Double,
  d : Double, e : Double, f : Double,
) -> Unit
pub fn Context::reset_transform(self : Context) -> Unit

// --- Rect ---
pub fn Context::fill_rect(self : Context, x : Double, y : Double, w : Double, h : Double) -> Unit
pub fn Context::stroke_rect(self : Context, x : Double, y : Double, w : Double, h : Double) -> Unit
pub fn Context::clear_rect(self : Context, x : Double, y : Double, w : Double, h : Double) -> Unit

// --- Path ---
pub fn Context::begin_path(self : Context) -> Unit
pub fn Context::close_path(self : Context) -> Unit
pub fn Context::move_to(self : Context, x : Double, y : Double) -> Unit
pub fn Context::line_to(self : Context, x : Double, y : Double) -> Unit
pub fn Context::quadratic_curve_to(
  self : Context, cpx : Double, cpy : Double, x : Double, y : Double
) -> Unit
pub fn Context::bezier_curve_to(
  self : Context,
  cp1x : Double, cp1y : Double,
  cp2x : Double, cp2y : Double,
  x : Double, y : Double,
) -> Unit
pub fn Context::arc(
  self : Context,
  x : Double, y : Double, radius : Double,
  start_angle : Double, end_angle : Double,
  counterclockwise~ : Bool = false,
) -> Unit
pub fn Context::rect(self : Context, x : Double, y : Double, w : Double, h : Double) -> Unit
pub fn Context::fill(self : Context) -> Unit
pub fn Context::fill_path(self : Context, path : Path2D) -> Unit
pub fn Context::stroke(self : Context) -> Unit
pub fn Context::stroke_path(self : Context, path : Path2D) -> Unit

// --- Text ---
pub fn Context::fill_text(self : Context, text : String, x : Double, y : Double) -> Unit
pub fn Context::measure_text(self : Context, text : String) -> TextMetrics

// --- Image ---
pub fn Context::draw_image(
  self : Context,
  image : @image.ImageData,
  dx : Double, dy : Double,
  scale~ : (Double, Double)? = None,
  src_rect~ : (Double, Double, Double, Double)? = None,
  smoothing~ : Bool = true,
) -> Unit

pub struct TextMetrics {
  width : Double
  ascent : Double
  descent : Double
}

pub enum TextAlign { Start; End; Left; Right; Center }
pub enum TextBaseline { Alphabetic; Top; Middle; Bottom }
```

### Errors

```moonbit
pub suberror ColorParseError String derive(Show)
pub suberror CanvasError String derive(Show)
```

`Canvas::to_png` re-raises `@image.EncodeError`.

## Rasterization details

### Framebuffer

- `FixedArray[Byte]` of length `width * height * 4`.
- Pixel offset: `(y * width + x) * 4`, order `[r, g, b, a]`, non-premultiplied,
  `a` range `0..=255`.
- `to_image_data()` returns `@image.ImageData { width, height, data }` where
  `data : Bytes` is produced once from the internal `FixedArray` via
  `Bytes::from_fixedarray`.

### Blend (`src/blend.mbt`)

Source-over only, non-premultiplied in/out:

```
src_a     = s.a * coverage * global_alpha   // 0..1
out_a     = src_a + dst.a * (1 - src_a)
out_c     = (s.c * src_a + dst.c * dst.a * (1 - src_a)) / out_a    // if out_a > 0
```

`coverage` is passed from the rasterizer as an integer in `0..=256`
(`256` = fully covered). Fast paths:

- `coverage == 0` — return immediately.
- Opaque fast path: `src_a == 1.0` and `coverage == 256` — overwrite with
  `src` directly.

Everything is done in integer math where possible; `out_a` uses `Double`
division only when both `src` and `dst` have partial alpha.

### Scanline filler (`src/raster.mbt`)

Single non-zero winding filler that powers both `fill` and `stroke` (stroke
expands the polyline into an outlined polygon first).

```
fill_path(pixels, w, h, cmds, color, matrix, global_alpha, aa):
    polyline = flatten(cmds, matrix, flatness = 0.25)
    bbox     = clip(compute_bbox(polyline), (0, 0, w, h))
    edges    = emit_edges(polyline)                    // (y_min, y_max, x, dx_per_y, winding)

    if aa:
        coverage : FixedArray[Int] = make(bbox.w, 0)  // 0..256 per pixel
        for sy in 0 ..< 4:
            for sx in 0 ..< 4:
                process_subpixel_row(edges, sy/4, sx/4, coverage)
        commit_row(pixels, y, coverage, color, global_alpha)
    else:
        process_row(edges, y, pixels, color, global_alpha)
```

- `flatten` uses adaptive de Casteljau subdivision (`flatness = 0.25px` in
  destination space after applying the matrix).
- Edge storage: bucket `Array[Array[Edge]]` by integer `y` for fast row
  iteration.
- AA implementation: 4×4 subpixel grid. Each subpixel contributes `256 / 16 =
  16` coverage units. The coverage buffer is reused row-to-row inside a single
  `fill_path` call.
- Winding rule: non-zero (matches `Path2D` default semantics in Canvas2D).

### Stroke

- Flatten the path to a polyline, then offset left and right by `lineWidth / 2`
  to produce a polygon per segment.
- `lineCap` = butt (just two perpendicular endpoints).
- `lineJoin` = miter with a hard miter limit of `10.0`; beyond the limit,
  degrade to bevel (drawing a triangle between outer offsets).
- Delegate the filled polygon back to `fill_path` with `color = strokeStyle`.
  This keeps the AA path shared.

### Arc

- `arc(cx, cy, r, a0, a1, ccw)` is implemented by splitting into ≤ 90° arcs and
  approximating each with a cubic Bezier via the standard
  `k = 4 * (sqrt(2) - 1) / 3` control-point offset.
- `Path2D::ellipse` is NOT implemented in v0.

### draw_image (`src/image_ops.mbt`)

- Input: `@image.ImageData { width, height, data : Bytes }`.
- `smoothing = false` → nearest neighbor: `src_y = floor((dy + 0.5) * sh / dh)`.
- `smoothing = true`  → bilinear: 4-neighbor weighted average.
- The destination rect is determined by `dx, dy`, the optional `scale`, or the
  optional `src_rect` (HTML Canvas `drawImage(image, sx, sy, sw, sh, dx, dy,
  dw, dh)`).
- Pixels go through `blend.source_over` so `global_alpha` and the current
  transform apply.

### Complexity

- One filled rectangle of area `A` with AA on: `~16 * A` samples plus `~16 * E`
  edge evaluations where `E` is the number of edges.
- Target: 1920×1080 full-frame AA fill in `< 200 ms` on js, `< 30 ms` on
  native. These are soft targets, not CI gates.
- Expected max vertices per frame: 10k (crater's typical layout paint).

## Testing strategy

All test files sit under `src/`, matching the `*_test.mbt` / `*_wbtest.mbt`
convention. TDD order: **explore → Red → Green → Refactor**. Prefer `inspect`
+ `moon test --update` over `assert_eq` wherever snapshots are stable.

### Whitebox unit tests

1. **`matrix_wbtest.mbt`**
   - `identity().transform_point(x, y)` == `(x, y)` for sampled points.
   - `translate(3, 4).transform_point(0, 0)` == `(3, 4)`.
   - `scale(2, 3).rotate(pi/2)` applied to `(1, 0)` and `(0, 1)`.
   - Composition order: `translate(3, 0).scale(2, 2)` vs `scale(2, 2).translate(3, 0)`.
2. **`color_wbtest.mbt`**
   - All hex widths (`#abc`, `#abcd`, `#aabbcc`, `#aabbccdd`) parse correctly.
   - `rgb(1, 2, 3)` / `rgba(1, 2, 3, 0.5)` with and without spaces.
   - Every named color listed above resolves.
   - Invalid strings raise `ColorParseError` with a descriptive message.
3. **`path_wbtest.mbt`**
   - `Path2D::rect(0, 0, 10, 10)` emits `MoveTo + 3 LineTo + Close`.
   - `arc(0, 0, 10, 0, pi/2)` flattens into ≥ 8 points within 0.5 px error
     from the ideal circle.
   - Cubic flattening halts and produces a bounded number of segments.
4. **`raster_wbtest.mbt`** (most critical)
   - 1×1 canvas, `fill_rect(0,0,1,1)` → single opaque pixel.
   - 4×4 canvas, `fill_rect(1,1,2,2)` → correct pixel mask (AA off).
   - Diagonal stroke line produces expected ≥ 1 coverage along the diagonal.
   - AA on: fill a triangle and inspect at least one edge pixel with coverage
     strictly between 0 and 255.
   - Self-intersecting polygon gives non-zero winding fill.
5. **`blend_wbtest.mbt`**
   - Over-empty: blending `(255, 0, 0, 0.5)` over `(0, 0, 0, 0)` yields
     `(255, 0, 0, 0.5 rounded)`.
   - Opaque fast path: full overwrite hits the fast branch (inspect result).
   - `coverage * global_alpha` combined scaling is correct.

### Blackbox tests

6. **`canvas_test.mbt`**
   - `Canvas::new(4, 4).to_image_data()` has correct `width`/`height`/`data.length`.
   - `clear()` after fill resets all pixels to 0.
   - Deterministic PNG snapshot for a trivial scene (inspect the first 16 bytes
     via `inspect`).
   - `save` → mutate → `restore` returns state to previous values.
   - Nested `save`/`restore` interleaved with transforms.
7. **`text_test.mbt`**
   - Load a small TTF fixture (reuse one of `mizchi/font`'s fixtures) via
     `@font.parse(bytes)`, call `fill_text("Hi", 0, 16)`, assert the resulting
     canvas has ≥ 1 non-zero alpha pixel.
   - `measure_text("Hello")` matches `@font.font.measure_text` for the same
     size.
8. **`image_ops_test.mbt`**
   - Nearest and bilinear 2×2 → 4×4 expansion, inspect a known pixel.
   - `src_rect` cropping works (inspect final coverage rectangle).

### Doc test

9. **`README.mbt.md`** doubles as a doc test. The Getting Started snippet:
   ```moonbit
   let canvas = @canvas.Canvas::new(200, 100)
   let ctx = canvas.context()
   ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
   ctx.fill_rect(10.0, 10.0, 50.0, 50.0)
   let _png : Bytes = canvas.to_png()
   ```
   must compile and run.

### Golden PNG snapshots (deferred)

- Not in v0. Track in a follow-up issue: `fixtures/golden/{border_radius,
  stroke, text}.png` committed, tests compare bytes; will likely need
  per-target handling because AA intermediate pixel values may differ
  slightly.

### Coverage targets

Run `moon coverage analyze` in CI. Targets:

- `raster.mbt`, `blend.mbt`, `path.mbt` — **≥ 85 %**
- Everything else — **≥ 70 %**

## Tooling

`justfile` adapted from `moonbit-template` with `wasm-gc` added:

```makefile
target := "js"

default: check test
fmt:          moon fmt
fmt-check:    moon fmt --check
check:        moon check --deny-warn --target {{target}}
test:         moon test --target {{target}}
test-update:  moon test --update --target {{target}}
info:         moon info
info-check:   moon info && git diff --exit-code -- ':(glob)**/*.generated.mbti'
clean:        moon clean
release-check: fmt info check test
release-check-all:
    just release-check
    just target=native check test
    just target=wasm-gc check test
ci: fmt-check info-check check test
ci-all:
    just ci
    just target=native check test
    just target=wasm-gc check test
```

`.github/workflows/ci.yml` runs `just ci-all` on pushes and PRs to ensure all
three targets stay green. Since the user requires pure MoonBit, a single-target
failure must break CI.

## Known limitations

- **Local macOS `moon test --target native` fails** at the `libzlib.dylib` link
  step because `mizchi/zlib`'s `cc-link-flags: -lz` is not applied to the
  shared-library build on macOS (upstream moon tool issue). `moon check
  --target native` passes; only the test-runner link fails locally. On Linux
  CI, `libz` is resolved via standard system paths and native tests pass, so
  the CI matrix covers js + native + wasm-gc successfully. Treat local macOS
  native tests as best-effort.

## Open questions / risks

- `FixedArray[Byte]` → `Bytes` conversion cost for large canvases: measure and
  revisit if it becomes a bottleneck. Fallback: expose `to_image_data_owned()`
  that moves the internal buffer out (leaving the canvas empty).
- `mizchi/font` glyph bitmaps currently come out as `Array[Int]` (RGBA as
  ints). A wrapper in `text.mbt` must translate them to our `FixedArray[Byte]`
  per draw. If this shows up in profiles, cache glyph bitmaps in `Context`
  keyed by `(font_id, codepoint, size_px)`.
- `wasm-gc` target: need to confirm `mizchi/font` and `mizchi/image` actually
  build on `wasm-gc` before relying on it in CI. First implementation step
  verifies this on an empty project.
- Supersample AA memory: a row buffer of `width` Ints is allocated per fill.
  For very wide canvases (> 16k) this is noticeable but still fine at our
  target sizes.
