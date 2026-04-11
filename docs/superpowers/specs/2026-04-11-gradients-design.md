# canvas-mbt Gradients Design (v0.2)

- **Status**: Draft for implementation
- **Date**: 2026-04-11
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.1 (49 tests passing, CI green on js / native / wasm-gc)

## Summary

Add HTML `CanvasRenderingContext2D` compatible **linear** and **radial**
gradients to canvas-mbt. Introduces a new `FillStyle` enum (`Solid | Linear |
Radial`) and switches `DrawState.fill_style` / `stroke_style` from bare
`Color` to `FillStyle`. The existing `set_fill_style(c : Color)` API is kept
as a backward-compatible wrapper around `FillStyle::Solid(c)`.

Gradient coordinates live in user space; the current transform is applied at
paint time (matching HTML Canvas semantics). Interpolation is component-wise
sRGB between color stops, with clamping at both ends.

## Goals

- HTML Canvas compatible linear (`createLinearGradient`) and radial
  (`createRadialGradient`, 2-circle form) gradients.
- Both `fill_*` and `stroke_*` accept gradients through the same `FillStyle`
  type.
- Gradient coordinates transformed by the current CTM at paint time.
- Backward-compatible API: existing `set_fill_style(Color)` / `set_stroke_style(Color)`
  still compile unchanged.
- VRT coverage for 3 new gradient scenes (linear horizontal, radial center,
  linear rotated under CTM).

## Non-goals (v0.2)

Listed in priority order for future versions:

- Conic gradients (`createConicGradient`) — v0.3 candidate.
- Pattern fill (`createPattern`) — v0.3 candidate.
- Non-sRGB interpolation (linear-light, OKLab, Display P3, etc.).
- Imperative `addColorStop(offset, color)` method on gradient objects.
- Extension modes other than clamp (no `repeat` / `reflect`).
- 1D lookup table acceleration — per-pixel sampling only; LUT optimization is
  a separate follow-up task.

## Dependencies

No new package deps. Uses only existing types (`Color`, `Matrix2D`, `Path2D`)
and raster primitives (`fill_polylines`, `stroke_polylines`).

## Architecture

### New files

| File | Responsibility |
|------|-----------------|
| `src/gradient.mbt` | `ColorStop`, `LinearGradient`, `RadialGradient`, `FillStyle` types + constructors + interpolation helpers |
| `src/gradient_wbtest.mbt` | Unit tests for stop sorting, interpolation clamping, radial degenerate cases |

### Modified files

| File | Changes |
|------|---------|
| `src/state.mbt` | `DrawState.fill_style : FillStyle`, `stroke_style : FillStyle` |
| `src/context.mbt` | `set_fill_style(Color)` delegates to `set_fill_style_of(FillStyle::Solid(c))`; new `set_fill_style_of` / `set_stroke_style_of`; `fill_path` / `stroke_path` pass `state.transform` into raster |
| `src/raster.mbt` | `fill_polylines` / `fill_polylines_aa` / `stroke_polylines` accept `FillStyle` and `Matrix2D` (for CTM inverse); pixel write loop branches on `FillStyle` variant |
| `src/matrix.mbt` | Add `Matrix2D::invert(self) -> Matrix2D?` (returns None for singular matrices) |
| `src/matrix_wbtest.mbt` | Add 3 `invert` tests |
| `src/raster_wbtest.mbt` | Update existing call sites to pass `FillStyle::Solid(c)` + `Matrix2D::identity()`; add 3 gradient fill tests |
| `src/canvas_test.mbt` | Add 2 blackbox tests for `set_fill_style_of` with gradients |
| `src/vrt_test.mbt` | Add 3 gradient VRT scenes |

### Golden fixtures (new)

- `fixtures/golden/linear_horizontal.png` — 4-stop rainbow linear from (0,0) to (16,0)
- `fixtures/golden/radial_center.png` — 2-stop radial from (8,8,0) to (8,8,8)
- `fixtures/golden/linear_rotated.png` — Linear gradient with `ctx.rotate(π/4)` applied

## Public API

### Types (`src/gradient.mbt`)

```moonbit
///|
/// A single color stop in a gradient. `offset` is in 0..=1.
pub struct ColorStop {
  offset : Double
  color : Color
} derive(Eq)

// Manual impl Show for ColorStop — project-wide pattern.

///|
/// Linear gradient from (x0, y0) to (x1, y1) in user space.
/// Stops are sorted by `offset` at construction; out-of-range t values
/// clamp to the first/last color.
pub struct LinearGradient {
  x0 : Double
  y0 : Double
  x1 : Double
  y1 : Double
  stops : Array[ColorStop]
} derive(Eq)

// Manual impl Show.

///|
/// Radial gradient from circle (x0, y0, r0) to circle (x1, y1, r1).
/// Matches HTML Canvas `createRadialGradient(x0, y0, r0, x1, y1, r1)`.
pub struct RadialGradient {
  x0 : Double
  y0 : Double
  r0 : Double
  x1 : Double
  y1 : Double
  r1 : Double
  stops : Array[ColorStop]
} derive(Eq)

// Manual impl Show.

///|
/// A draw-time fill source — solid color or gradient.
pub enum FillStyle {
  Solid(Color)
  Linear(LinearGradient)
  Radial(RadialGradient)
} derive(Eq)

// Manual impl Show.
```

### Constructors

```moonbit
pub fn LinearGradient::new(
  x0 : Double, y0 : Double,
  x1 : Double, y1 : Double,
  stops~ : Array[ColorStop],
) -> LinearGradient

pub fn RadialGradient::new(
  x0 : Double, y0 : Double, r0 : Double,
  x1 : Double, y1 : Double, r1 : Double,
  stops~ : Array[ColorStop],
) -> RadialGradient

pub fn FillStyle::solid(c : Color) -> FillStyle
pub fn FillStyle::linear(g : LinearGradient) -> FillStyle
pub fn FillStyle::radial(g : RadialGradient) -> FillStyle
```

Both `LinearGradient::new` and `RadialGradient::new` sort the passed `stops`
array by `offset` internally (stable sort).

### Context setters (`src/context.mbt`)

```moonbit
// preserved — backward compatible
pub fn Context::set_fill_style(self : Context, c : Color) -> Unit
pub fn Context::set_stroke_style(self : Context, c : Color) -> Unit

// new — accept any FillStyle
pub fn Context::set_fill_style_of(self : Context, style : FillStyle) -> Unit
pub fn Context::set_stroke_style_of(self : Context, style : FillStyle) -> Unit
```

Internally, `set_fill_style(c)` is `set_fill_style_of(FillStyle::Solid(c))`.
Existing blackbox tests pass unchanged.

### `DrawState` changes

```moonbit
pub struct DrawState {
  mut fill_style : FillStyle        // was: Color
  mut stroke_style : FillStyle      // was: Color
  mut line_width : Double
  mut global_alpha : Double
  mut transform : Matrix2D
  mut font : @font.TTFont?
  mut font_size : Double
  mut text_align : TextAlign
  mut text_baseline : TextBaseline
}

pub fn DrawState::default() -> DrawState {
  {
    fill_style: FillStyle::Solid(Color::black()),
    stroke_style: FillStyle::Solid(Color::black()),
    // ... unchanged
  }
}
```

### Raster signature changes

```moonbit
// Old:
pub fn fill_polylines(
  pixels, width, height, polylines, color : Color, global_alpha, aa,
) -> Unit

// New:
pub fn fill_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  style : FillStyle,
  matrix : Matrix2D,
  global_alpha : Double,
  aa : Bool,
) -> Unit

// stroke_polylines takes the same new `style : FillStyle` + `matrix : Matrix2D`
// parameters.
```

`clear_polylines` is unchanged — it writes literal zeros, no fill style.

## Rasterization

### Fill dispatch

Inside each pixel-write step of `fill_polylines` and `fill_polylines_aa`, the
hot loop branches on `FillStyle`:

```moonbit
match style {
  FillStyle::Solid(c) =>
    blend_over(pixels, offset, c, coverage, global_alpha)
  FillStyle::Linear(g) => {
    let (u, v) = matrix_inv.transform_point(px_center, py_center)
    let c = sample_linear(g, u, v)
    blend_over(pixels, offset, c, coverage, global_alpha)
  }
  FillStyle::Radial(g) => {
    let (u, v) = matrix_inv.transform_point(px_center, py_center)
    let c = sample_radial(g, u, v)
    blend_over(pixels, offset, c, coverage, global_alpha)
  }
}
```

`matrix_inv = matrix.invert()` is computed **once** at the top of
`fill_polylines` / `stroke_polylines` and captured. If `matrix.invert()`
returns `None` (singular CTM), gradient pixels are skipped (effectively
transparent); solid-color fills still work because they don't need the
inverse.

`px_center` = `px.to_double() + 0.5`, `py_center` = `py.to_double() + 0.5`.

### `sample_linear`

```
dx = g.x1 - g.x0
dy = g.y1 - g.y0
len_sq = dx*dx + dy*dy
if len_sq == 0.0 {
  return g.stops[0].color  // degenerate
}
t_raw = ((u - g.x0) * dx + (v - g.y0) * dy) / len_sq
t = clamp(t_raw, 0.0, 1.0)
return interp_stops(g.stops, t)
```

### `sample_radial`

Solves the HTML Canvas 2-circle gradient quadratic:

```
dx = g.x1 - g.x0;  dy = g.y1 - g.y0;  dr = g.r1 - g.r0
fx = u - g.x0;     fy = v - g.y0
a = dx*dx + dy*dy - dr*dr
b = -2.0 * (fx*dx + fy*dy + g.r0*dr)
c = fx*fx + fy*fy - g.r0*g.r0

// Degenerate: two circles coincide -> a == 0, solve linear.
if abs(a) < 1.0e-12 {
  if abs(b) < 1.0e-12 {
    return Color::transparent()
  }
  t = -c / b
  if t < 0.0 || g.r0 + t * dr < 0.0 {
    return Color::transparent()
  }
  return interp_stops(g.stops, clamp(t, 0.0, 1.0))
}

// General: pick the larger root whose circle radius is non-negative.
discr = b*b - 4.0*a*c
if discr < 0.0 {
  return Color::transparent()
}
sq = sqrt(discr)
t_plus = (-b + sq) / (2.0 * a)
t_minus = (-b - sq) / (2.0 * a)

// Prefer the larger valid t (outer circle contribution).
let t = if g.r0 + t_plus * dr >= 0.0 {
  t_plus
} else if g.r0 + t_minus * dr >= 0.0 {
  t_minus
} else {
  return Color::transparent()
}
return interp_stops(g.stops, clamp(t, 0.0, 1.0))
```

### `interp_stops`

```
// stops is non-empty and sorted by offset.
if stops.length() == 1 {
  return stops[0].color
}
if t <= stops[0].offset {
  return stops[0].color
}
if t >= stops[stops.length() - 1].offset {
  return stops[stops.length() - 1].color
}
for i in 0 ..< stops.length() - 1 {
  let lo = stops[i]
  let hi = stops[i + 1]
  if t >= lo.offset && t <= hi.offset {
    let u =
      if hi.offset == lo.offset { 0.0 }
      else { (t - lo.offset) / (hi.offset - lo.offset) }
    return Color {
      r: lerp_u8(lo.color.r, hi.color.r, u),
      g: lerp_u8(lo.color.g, hi.color.g, u),
      b: lerp_u8(lo.color.b, hi.color.b, u),
      a: lo.color.a + (hi.color.a - lo.color.a) * u,
    }
  }
}
stops[stops.length() - 1].color
```

`lerp_u8(a, b, u)` is `((a.to_double() * (1.0 - u) + b.to_double() * u) + 0.5).to_int()`.

sRGB component-wise (no gamma correction, no linear-light conversion) — this
matches HTML Canvas default behavior.

### Matrix inverse

```moonbit
pub fn Matrix2D::invert(self : Matrix2D) -> Matrix2D? {
  let det = self.a * self.d - self.b * self.c
  if det == 0.0 {
    None
  } else {
    let inv_det = 1.0 / det
    Some({
      a:  self.d * inv_det,
      b: -self.b * inv_det,
      c: -self.c * inv_det,
      d:  self.a * inv_det,
      e: (self.c * self.f - self.d * self.e) * inv_det,
      f: (self.b * self.e - self.a * self.f) * inv_det,
    })
  }
}
```

Follows the standard formula for affine 2×3 matrices (ignoring the implicit
third row `[0, 0, 1]`). `det == 0.0` exactly catches singular scale matrices;
epsilon checks are not needed because fill-time transforms come from accumulated
user operations and `0.0` is the exact singular value for e.g. `scale(0, *)`.

## Testing strategy

### Whitebox unit tests

**`gradient_wbtest.mbt`** — new file:

1. `LinearGradient::new` sorts unsorted stops.
2. `interp_stops([0→red, 1→blue], 0.0)` == red.
3. `interp_stops([0→red, 1→blue], 1.0)` == blue.
4. `interp_stops([0→red, 1→blue], 0.5)` == (128, 0, 128) rounded.
5. `interp_stops([0→red, 1→blue], -0.5)` == red (clamp).
6. `interp_stops([0→red, 1→blue], 1.5)` == blue (clamp).
7. `sample_radial` with `dr == 0` (concentric) on a single point inside range.

**`matrix_wbtest.mbt`** — append 3 tests:

8. `Matrix2D::identity().invert()` == `Some(identity)`.
9. `translate(3, 4).scale(2, 2).invert()` round-trips: `m.multiply(m.invert().unwrap()) ≈ identity` within 1e-10.
10. `scale(0, 0).invert()` == `None`.

**`raster_wbtest.mbt`** — update existing 4 tests to new signature, add 3 gradient tests:

11. Linear horizontal fill on an 8×4 canvas: left column ≈ stops[0], right column ≈ stops[last], center column is interpolated.
12. Radial centered fill on an 8×8 canvas: center pixel ≈ stops[0], corner pixels (outside circle) ≈ stops[last] (clamped).
13. Linear gradient with `rotate(π/2)` CTM: fills vertically instead of horizontally.

### Blackbox tests

**`canvas_test.mbt`** — append 2 tests:

14. `set_fill_style_of(FillStyle::linear(...)); fill_rect(0,0,8,8)` writes the expected gradient into `canvas.pixels`.
15. Existing `set_fill_style(Color::rgb(...))` continues to work after the DrawState type change (regression).

### VRT scenes

**`vrt_test.mbt`** — append 3 golden tests:

16. `linear_horizontal` — 16×16, 4-stop rainbow along (0,0)→(16,0).
17. `radial_center` — 16×16, 2-stop center-to-edge (white→black) at (8,8,0)→(8,8,8).
18. `linear_rotated` — 16×16, the same horizontal gradient but with `ctx.rotate(π/4)` applied first. Validates CTM integration.

Generate all three goldens via `VRT_UPDATE=1 just test` and commit.

### Target counts

- **Current**: 49 tests (js & wasm-gc).
- **After this change**: 49 + 7 (gradient_wbtest) + 3 (matrix invert) + 3 (raster gradient) + 2 (canvas blackbox) + 3 (VRT) = **67 tests**.
- The 4 existing raster_wbtest tests are edited, not added.

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green.
- `moon test --target {js, wasm-gc}` all 67 tests pass.
- `moon fmt --check` clean.
- Native CI: unchanged (LD_PRELOAD libz workaround still in place).
- `just release-check` clean.

## Risks and open questions

- **Performance impact on solid-color paths.** Branching on `FillStyle` in the
  hot loop costs one match per pixel even when the answer is "Solid". Mitigation:
  structure the match so `Solid` is the first arm (branch-predictor friendly) and
  inline `blend_over` if profiling shows it's the bottleneck. Not measured in v0.2.
- **Existing raster whitebox tests break.** The 4 existing tests call
  `fill_polylines` / `stroke_polylines` with `Color` directly; they need to be
  rewritten to pass `FillStyle::Solid(c)` and `Matrix2D::identity()`. Blackbox
  tests going through `Context` are unaffected.
- **Radial degenerate cases.** The quadratic solver handles the most common
  degenerate (`dr == 0`, concentric) explicitly. Other edge cases (`a ≈ 0`
  with small perturbation, negative discriminant due to floating-point noise
  near the gradient boundary) fall through to `Color::transparent()`, which
  may produce a visible artifact at the exact gradient edge. Acceptable for
  v0.2; a cleaner treatment is a follow-up if VRT flakes.
- **Golden determinism on wasm-gc.** Goldens are generated on js. The wasm-gc
  target runs the same tests against the same PNGs. If floating-point rounding
  differs between targets (unlikely for the simple ops used here), VRT may
  need a tolerance > 0. Start at `tolerance = 0` and bump if CI flakes.
