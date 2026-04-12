# canvas-mbt path primitives Design (v0.8)

- **Status**: Draft for implementation
- **Date**: 2026-04-12
- **Author**: mizchi (brainstorming with Claude)
- **Repository**: `~/ghq/github.com/mizchi/canvas-mbt/`
- **Base version**: v0.7 (119 tests passing, AA sub-pixel fix landed)

## Summary

Add three HTML Canvas path primitives — `ellipse`, `arcTo`, `roundRect` — to
both `Path2D` and `Context`. Introduce a shared private helper
`emit_arc_cubics` that all four arc-emitting methods (`arc`, `ellipse`,
`arc_to`, `round_rect`) delegate to, eliminating duplication of the
`k = 4/3 * tan(delta/4)` control-point formula. Refactor the existing
`Path2D::arc` to a thin wrapper around `Path2D::ellipse` (mathematically
equivalent, VRT byte-identical). All inputs are silently normalized
(negative radii → `abs()`, degenerate cases → `LineTo` fallback), matching
the existing non-raising Context API style.

## Background

canvas-mbt v0.7 ships `arc`, `bezier_curve_to`, `quadratic_curve_to`,
and `rect` as path primitives. Missing from the HTML Canvas path-method
surface are:

- `ellipse` — generalization of `arc` with two radii and x-axis rotation
- `arcTo` — tangent arc between two lines with given radius (common for
  rounded-corner UI)
- `roundRect` — convenience rect with per-corner radii

All three are flagged in `TODO.md` as implementable via adapters over the
existing bezier flattener. The VRT scene `rounded_rect_clip` currently
builds its rounded rect by calling `arc` four times manually; adding
`round_rect` removes that boilerplate and brings canvas-mbt closer to
Canvas2D parity.

Additionally, the existing `Path2D::arc` duplicates the cubic-approximation
math that all three new primitives need. Extracting it into a shared
helper is a prerequisite for DRY.

## Goals

- Add `Path2D::ellipse`, `Path2D::arc_to`, `Path2D::round_rect`.
- Add `Context::ellipse`, `Context::arc_to`, `Context::round_rect`,
  `Context::round_rect_uniform`.
- Extract shared private helper `emit_arc_cubics` for elliptical-arc cubic
  emission.
- Refactor `Path2D::arc` to a thin wrapper around `Path2D::ellipse`,
  preserving byte-identical VRT output.
- Add 29 new tests (8 whitebox + 18 blackbox + 3 VRT).
- Silent normalization for all invalid inputs — no raising, no panics.
- Maintain tolerance=0 VRT parity between js and wasm-gc.

## Non-goals (v0.9 or later)

Listed for clarity:

- **Elliptical per-corner radii for `roundRect`**. HTML spec allows each
  corner to be `{x, y}` for elliptical radii; v0.8 ships the common
  `Array[Double]` form only. Future: `round_rect_xy(x, y, w, h, radii :
  Array[(Double, Double)])` as a separate method.
- **Strict full-circle `ellipse`**. HTML spec requires exactly one full
  turn when `|end_angle - start_angle| >= 2π`. The current
  shortest-wrap normalization matches the existing `arc` behavior and is
  practically indistinguishable.
- **`isPointInPath` / `isPointInStroke`**. Independent feature; already in
  TODO.md.
- **Analytical AA**. Independent of new primitives; already in TODO.md.
- **`miterLimit`**. Independent; already in TODO.md.
- **`Path2D::elliptical_arc_to`** (SVG `A` command form). Canvas2D has no
  equivalent.

## Dependencies

No new package deps. Pure internal additions to `src/path.mbt` and
`src/context.mbt`.

## Architecture

### Modified files

| File | Changes |
|------|---------|
| `src/path.mbt` | Add private helper `emit_arc_cubics` before `Path2D::arc`. Refactor `Path2D::arc` to delegate to `Path2D::ellipse` (or directly to the helper). Add `Path2D::ellipse`, `Path2D::arc_to`, `Path2D::round_rect`. Add private `current_point` helper for `arc_to`. |
| `src/context.mbt` | Add `Context::ellipse`, `Context::arc_to`, `Context::round_rect`, `Context::round_rect_uniform` (all delegate to `self.current_path`). |
| `src/path_wbtest.mbt` | +22 tests (8 helper whitebox, 14 path-level blackbox). |
| `src/context_wbtest.mbt` | +4 tests (Context delegation). |
| `src/vrt_test.mbt` | +3 VRT scenes (`ellipse_fill`, `arc_to_corner`, `round_rect_fill`). |
| `fixtures/golden/` | +3 new PNG goldens. Existing goldens remain unchanged (refactor is mathematically equivalent). |
| `CHANGELOG.md` | Add v0.8.0 entry. |
| `moon.mod.json` | Bump version to 0.8.0. |
| `TODO.md` | Remove the three entries being implemented. |

No new files. No breaking API changes.

### Module boundaries

- All new features land in the `Path2D` layer; `Context` is a thin
  delegation wrapper (matching existing `arc` / `rect` / `bezier_curve_to`
  structure).
- `emit_arc_cubics` and `current_point` are `priv fn` — invisible outside
  the package.

## Public API impact

**Additions only:**

```moonbit
// Path2D
pub fn Path2D::ellipse(
  Self, Double, Double, Double, Double, Double, Double, Double,
  counterclockwise? : Bool,
) -> Unit

pub fn Path2D::arc_to(Self, Double, Double, Double, Double, Double) -> Unit

pub fn Path2D::round_rect(Self, Double, Double, Double, Double, Array[Double]) -> Unit

// Context
pub fn Context::ellipse(
  Self, Double, Double, Double, Double, Double, Double, Double,
  counterclockwise? : Bool,
) -> Unit

pub fn Context::arc_to(Self, Double, Double, Double, Double, Double) -> Unit

pub fn Context::round_rect(Self, Double, Double, Double, Double, Array[Double]) -> Unit

pub fn Context::round_rect_uniform(Self, Double, Double, Double, Double, Double) -> Unit
```

**Signature of `Path2D::arc` unchanged.** The refactor is an internal
reorganization only.

## Implementation details

### Shared helper: `emit_arc_cubics`

Located in `src/path.mbt` **immediately before** `Path2D::arc` so that
readers encounter the helper before its consumers.

```moonbit
///|
/// Append a sequence of cubic Bezier segments approximating an
/// (optionally-rotated) elliptical arc to `path.commands`. The caller is
/// responsible for emitting a prior `MoveTo` (or ensuring the current
/// sub-path ends at the arc's start point).
///
/// Parameters:
/// - `cx, cy`        — ellipse center
/// - `rx, ry`        — unsigned radii (caller normalizes)
/// - `rotation`      — rotation of the ellipse's x-axis, in radians
/// - `start_angle`   — starting angle on the unrotated ellipse, radians
/// - `end_angle`     — ending angle on the unrotated ellipse, radians
/// - `ccw`           — if true, sweep counter-clockwise
fn emit_arc_cubics(
  path : Path2D,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rotation : Double,
  start_angle : Double,
  end_angle : Double,
  ccw : Bool,
) -> Unit {
  let tau = 2.0 * @math.PI
  let half_pi = @math.PI / 2.0
  let a0 = start_angle
  let mut a1 = end_angle
  if ccw {
    while a1 > a0 {
      a1 = a1 - tau
    }
  } else {
    while a1 < a0 {
      a1 = a1 + tau
    }
  }
  let step = if ccw { -half_pi } else { half_pi }
  let cos_rot = @math.cos(rotation)
  let sin_rot = @math.sin(rotation)
  let mut a = a0
  while (not(ccw) && a < a1) || (ccw && a > a1) {
    let next = if ccw {
      if a + step < a1 { a1 } else { a + step }
    } else if a + step > a1 {
      a1
    } else {
      a + step
    }
    let delta = next - a
    let k = 4.0 / 3.0 * @math.tan(delta / 4.0)
    let cos_a = @math.cos(a)
    let sin_a = @math.sin(a)
    let cos_n = @math.cos(next)
    let sin_n = @math.sin(next)
    // Axis-aligned ellipse control points:
    let q1x = rx * (cos_a - k * sin_a)
    let q1y = ry * (sin_a + k * cos_a)
    let q2x = rx * (cos_n + k * sin_n)
    let q2y = ry * (sin_n - k * cos_n)
    let q3x = rx * cos_n
    let q3y = ry * sin_n
    // Rotate by `rotation` and translate to (cx, cy) inline:
    let p1x = cx + q1x * cos_rot - q1y * sin_rot
    let p1y = cy + q1x * sin_rot + q1y * cos_rot
    let p2x = cx + q2x * cos_rot - q2y * sin_rot
    let p2y = cy + q2x * sin_rot + q2y * cos_rot
    let p3x = cx + q3x * cos_rot - q3y * sin_rot
    let p3y = cy + q3x * sin_rot + q3y * cos_rot
    path.commands.push(PathCmd::CubicTo(p1x, p1y, p2x, p2y, p3x, p3y))
    a = next
  }
}
```

**Mathematical equivalence to existing `arc`:** when `rx == ry == radius`
and `rotation == 0`, we have `cos_rot == 1`, `sin_rot == 0`, so the
post-rotation step collapses to `pNx = cx + qNx`, `pNy = cy + qNy`. Then:

- `q1x = radius * (cos_a - k*sin_a)` → `p1x = cx + radius*(cos_a - k*sin_a)`

Which matches the existing `Path2D::arc` formula exactly. The `@math.tan`,
`@math.cos`, `@math.sin` calls occur at identical angles in identical
order, so IEEE 754 evaluation is bit-identical. Existing VRT goldens
(`arc_circle`, `round_cap`, `round_join`, `rounded_rect_clip`, etc.) are
expected to remain byte-identical post-refactor.

**Float order caveat:** the implementer must NOT re-associate or reorder
the multiply/add chains (e.g., do NOT expand `rx*(cos_a - k*sin_a)` into
`rx*cos_a - rx*k*sin_a`). Any deviation risks breaking tolerance=0 VRT
parity.

### `Path2D::arc` refactor

Two options with identical numerical output:

**Option 1 (preferred): delegate to `ellipse`.**

```moonbit
pub fn Path2D::arc(
  self : Path2D,
  cx : Double,
  cy : Double,
  radius : Double,
  start_angle : Double,
  end_angle : Double,
  counterclockwise? : Bool = false,
) -> Unit {
  self.ellipse(
    cx, cy, radius, radius, 0.0, start_angle, end_angle, counterclockwise~,
  )
}
```

**Option 2: directly emit `MoveTo` and call `emit_arc_cubics` with
`rx=ry=radius, rotation=0`.** Avoids the extra method-call indirection but
duplicates the MoveTo-emission boilerplate between `arc` and `ellipse`.

**Chosen: Option 1** — `arc` becomes a thin specialization of `ellipse`,
making the relationship between the two explicit.

### `Path2D::ellipse`

```moonbit
///|
/// Append an elliptical arc to the path. Mirrors HTML Canvas
/// `ellipse(x, y, rx, ry, rotation, startAngle, endAngle, counterclockwise?)`.
///
/// Emits a `MoveTo` to the arc start, followed by ≤ 90° cubic Bezier
/// segments via the shared `emit_arc_cubics` helper. Silent normalization:
/// negative `rx` / `ry` are replaced with their absolute values.
/// `rx == 0` or `ry == 0` degenerates gracefully (zero-extent arc).
pub fn Path2D::ellipse(
  self : Path2D,
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  rotation : Double,
  start_angle : Double,
  end_angle : Double,
  counterclockwise? : Bool = false,
) -> Unit {
  let rx_abs = if rx < 0.0 { -rx } else { rx }
  let ry_abs = if ry < 0.0 { -ry } else { ry }
  let cos_rot = @math.cos(rotation)
  let sin_rot = @math.sin(rotation)
  let qx = rx_abs * @math.cos(start_angle)
  let qy = ry_abs * @math.sin(start_angle)
  let sx = cx + qx * cos_rot - qy * sin_rot
  let sy = cy + qx * sin_rot + qy * cos_rot
  self.commands.push(PathCmd::MoveTo(sx, sy))
  emit_arc_cubics(
    self, cx, cy, rx_abs, ry_abs, rotation, start_angle, end_angle,
    counterclockwise,
  )
}
```

### `Path2D::arc_to`

```moonbit
///|
/// Append a tangent arc between two lines to the path. Mirrors HTML Canvas
/// `arcTo(x1, y1, x2, y2, radius)`. The arc is tangent to the line from
/// the current point to `(x1, y1)` and to the line from `(x1, y1)` to
/// `(x2, y2)`, with the given `radius`.
///
/// A straight `LineTo` to the first tangent point is emitted before the
/// arc. Silent normalization: negative `radius` is replaced with its
/// absolute value. Degenerate cases (no current point, collinear points,
/// `radius` near 0, `p0 == p1`, `p1 == p2`) collapse to `LineTo(x1, y1)`.
pub fn Path2D::arc_to(
  self : Path2D,
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  radius : Double,
) -> Unit
```

**Algorithm:**

1. `p0 = current_point(self)`. If `None`, emit `MoveTo(x1, y1)` and
   return (DOM: ensure a current point exists).
2. `r = if radius < 0.0 { -radius } else { radius }`.
3. Compute `v1 = p0 - (x1, y1)`, `v2 = (x2, y2) - (x1, y1)`.
   `len1 = sqrt(v1.x² + v1.y²)`, `len2 = sqrt(v2.x² + v2.y²)`.
4. **Degenerate checks** — any triggers `LineTo(x1, y1)` and return:
   - `len1 == 0.0 || len2 == 0.0`
   - `r == 0.0`
   - `cross = v1.x * v2.y - v1.y * v2.x; |cross| < 1.0e-12 * len1 * len2`
     (collinear)
5. Normalize: `n1 = v1 / len1`, `n2 = v2 / len2`.
6. `cos_theta = n1.x * n2.x + n1.y * n2.y`
   `sin_theta = sqrt(1 - cos_theta * cos_theta)` (strictly positive since
   not collinear).
7. Half-angle tangent distance: `d = r * (1.0 + cos_theta) / sin_theta`.
8. First tangent point: `t1 = (x1 + d * n1.x, y1 + d * n1.y)`.
9. Second tangent point: `t2 = (x1 + d * n2.x, y1 + d * n2.y)`.
10. **Center via perpendicular offset from `t1`** (numerically safer than
    bisector):
    - `perp_n1 = (-n1.y, n1.x)` (90° CCW rotation of n1)
    - `sign = if cross > 0.0 { 1.0 } else { -1.0 }`
    - `(cx_arc, cy_arc) = (t1.x + r * sign * perp_n1.x, t1.y + r * sign * perp_n1.y)`
11. Compute start/end angles:
    - `a0 = atan2(t1.y - cy_arc, t1.x - cx_arc)`
    - `a1 = atan2(t2.y - cy_arc, t2.x - cx_arc)`
12. Sweep direction: `ccw = cross > 0.0` (arc bends toward the interior
    of the polyline turn).
13. Emit:
    ```moonbit
    self.commands.push(PathCmd::LineTo(t1.0, t1.1))
    emit_arc_cubics(self, cx_arc, cy_arc, r, r, 0.0, a0, a1, ccw)
    ```

**`current_point` helper:**

```moonbit
///|
/// Return the current pen position — the endpoint of the last command in
/// `path.commands`, or `None` for an empty path. For `Close`, scans
/// backward to find the matching `MoveTo` and returns its position (DOM
/// semantics: after `closePath`, the current point is the sub-path start).
priv fn current_point(path : Path2D) -> (Double, Double)?
```

- Empty commands → `None`
- Last command `MoveTo(x, y)` / `LineTo(x, y)` → `Some((x, y))`
- Last `QuadTo(_, _, x, y)` → `Some((x, y))`
- Last `CubicTo(_, _, _, _, x, y)` → `Some((x, y))`
- Last `Close` → backward scan for most recent `MoveTo`, return its (x, y);
  if no prior MoveTo, return `None`.

### `Path2D::round_rect`

```moonbit
///|
/// Append a rounded rectangle sub-path. Mirrors HTML Canvas
/// `roundRect(x, y, w, h, radii)`.
///
/// `radii` length determines per-corner radii:
/// - length 1: all four corners
/// - length 2: [top-left & bottom-right, top-right & bottom-left]
/// - length 3: [top-left, top-right & bottom-left, bottom-right]
/// - length 4: [top-left, top-right, bottom-right, bottom-left]
///
/// Silent normalization:
/// - Negative `w` / `h` flip the rect (matching HTML `rect`).
/// - Negative radii are replaced with their absolute value.
/// - `radii.length() ∉ {1, 2, 3, 4}` → nothing is emitted.
/// - Radii exceeding `min(|w|, |h|) / 2` are proportionally scaled down
///   following the HTML Canvas algorithm.
///
/// Always emits a closed sub-path.
pub fn Path2D::round_rect(
  self : Path2D,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  radii : Array[Double],
) -> Unit
```

**Algorithm:**

1. **Length check.** If `radii.length() ∉ {1, 2, 3, 4}`, return without
   touching `commands`.

2. **Expand to 4 corners** (order: tl, tr, br, bl):
   ```
   match radii.length() {
     1 => (r[0], r[0], r[0], r[0])
     2 => (r[0], r[1], r[0], r[1])
     3 => (r[0], r[1], r[2], r[1])
     4 => (r[0], r[1], r[2], r[3])
   }
   ```

3. **Absolute value.** Each corner radius → `abs()`.

4. **Negative dimensions.** `if w < 0.0 { x += w; w = -w }`,
   `if h < 0.0 { y += h; h = -h }`.

5. **Proportional scale-down** (HTML Canvas spec):
   ```
   top    = r_tl + r_tr
   right  = r_tr + r_br
   bottom = r_br + r_bl
   left   = r_bl + r_tl
   scale = 1.0
   if top    > 0.0 && w / top    < scale { scale = w / top }
   if right  > 0.0 && h / right  < scale { scale = h / right }
   if bottom > 0.0 && w / bottom < scale { scale = w / bottom }
   if left   > 0.0 && h / left   < scale { scale = h / left }
   if scale < 1.0 {
     r_tl *= scale; r_tr *= scale; r_br *= scale; r_bl *= scale
   }
   ```

6. **Emit sub-path** (clockwise, top edge first):
   ```moonbit
   self.commands.push(PathCmd::MoveTo(x + r_tl, y))
   self.commands.push(PathCmd::LineTo(x + w - r_tr, y))
   emit_arc_cubics(self, x + w - r_tr, y + r_tr, r_tr, r_tr, 0.0,
                   -half_pi, 0.0, false)
   self.commands.push(PathCmd::LineTo(x + w, y + h - r_br))
   emit_arc_cubics(self, x + w - r_br, y + h - r_br, r_br, r_br, 0.0,
                   0.0, half_pi, false)
   self.commands.push(PathCmd::LineTo(x + r_bl, y + h))
   emit_arc_cubics(self, x + r_bl, y + h - r_bl, r_bl, r_bl, 0.0,
                   half_pi, pi, false)
   self.commands.push(PathCmd::LineTo(x, y + r_tl))
   emit_arc_cubics(self, x + r_tl, y + r_tl, r_tl, r_tl, 0.0,
                   pi, pi + half_pi, false)
   self.commands.push(PathCmd::Close)
   ```
   where `half_pi = @math.PI / 2.0`, `pi = @math.PI`.

7. **Zero-radius corners.** `r_* == 0.0` degenerate cubics are emitted
   (control points collapse to the corner), but the surrounding `LineTo`
   commands ensure a visually sharp corner. No early-exit branches.

### `Context` wrappers

```moonbit
///|
pub fn Context::ellipse(
  self : Context,
  x : Double,
  y : Double,
  rx : Double,
  ry : Double,
  rotation : Double,
  start_angle : Double,
  end_angle : Double,
  counterclockwise? : Bool = false,
) -> Unit {
  self.current_path.ellipse(
    x, y, rx, ry, rotation, start_angle, end_angle, counterclockwise~,
  )
}

///|
pub fn Context::arc_to(
  self : Context,
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  radius : Double,
) -> Unit {
  self.current_path.arc_to(x1, y1, x2, y2, radius)
}

///|
pub fn Context::round_rect(
  self : Context,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  radii : Array[Double],
) -> Unit {
  self.current_path.round_rect(x, y, w, h, radii)
}

///|
/// Convenience for a rounded rect with all four corners at the same
/// radius. Equivalent to `round_rect(x, y, w, h, [r])`.
pub fn Context::round_rect_uniform(
  self : Context,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  r : Double,
) -> Unit {
  self.current_path.round_rect(x, y, w, h, [r])
}
```

## Testing strategy

### Whitebox unit tests (`path_wbtest.mbt`)

**Helper whitebox — 8 tests:**

`emit_arc_cubics` — 4 tests:

1. `"emit_arc_cubics: unit circle quarter matches Path2D::arc"` — build
   two `Path2D`s, one via the helper (+ manual `MoveTo`) with
   `(cx=0, cy=0, rx=1, ry=1, rotation=0, 0 → π/2, ccw=false)`, one via
   `Path2D::arc(0, 0, 1, 0, π/2)`. Assert `commands` are byte-identical.
2. `"emit_arc_cubics: zero angle emits no cubics"` — start == end, assert
   `commands.length() == 0`.
3. `"emit_arc_cubics: full 2π emits 4 cubics"` — `(0 → 2π)`, assert
   4 `CubicTo` commands.
4. `"emit_arc_cubics: rotated ellipse endpoint"` — `(cx=0, cy=0, rx=2,
   ry=1, rotation=π/4, 0 → π/2)`. Expected endpoint (post-rotation,
   translation 0):
   `(rx*cos(π/2)*cos(π/4) - ry*sin(π/2)*sin(π/4),
     rx*cos(π/2)*sin(π/4) + ry*sin(π/2)*cos(π/4))
   = (-sin(π/4), cos(π/4))`. Assert last `CubicTo` endpoint within
   `1e-10`.

`current_point` — 4 tests:

5. `"current_point: empty returns None"`.
6. `"current_point: after MoveTo returns (x, y)"`.
7. `"current_point: after Close returns subpath start"` — build path with
   `MoveTo(1, 2), LineTo(3, 4), Close`, assert `Some((1, 2))`.
8. `"current_point: after CubicTo returns final endpoint"`.

### Blackbox `Path2D` tests (`path_wbtest.mbt`)

**`Path2D::ellipse` — 3 tests:**

1. `"ellipse: emits MoveTo followed by cubics"` — verify first command is
   `MoveTo`, rest are `CubicTo`.
2. `"ellipse: negative rx/ry normalized"` — `ellipse(0,0,-3,-2,0,0,π)`
   and `ellipse(0,0,3,2,0,0,π)` produce identical `commands`.
3. `"ellipse: full 2π rotation emits 4 cubics plus MoveTo"` — 5 commands
   total.

**`Path2D::arc_to` — 5 tests:**

1. `"arc_to: empty path emits MoveTo only"` — `arc_to(1,2,3,4,5)` on
   empty path produces `[MoveTo(1, 2)]`.
2. `"arc_to: collinear falls back to LineTo"` — build `MoveTo(0,0)`,
   then `arc_to(5, 0, 10, 0, 2)`. Final command is `LineTo(5, 0)`, no
   cubics added.
3. `"arc_to: zero radius falls back to LineTo"` — `arc_to(5,5,10,10,0)`.
4. `"arc_to: negative radius normalized"` — r=-5 and r=5 yield identical
   `commands`.
5. `"arc_to: right-angle produces LineTo + 1 cubic"` — `MoveTo(0,10)` →
   `arc_to(0, 0, 10, 0, 5)`. Assert `commands.length() == 3` (MoveTo
   + LineTo + CubicTo), LineTo endpoint near `(0, 5)`, CubicTo endpoint
   near `(5, 0)` within `1e-10`.

**`Path2D::round_rect` — 7 tests:**

1. `"round_rect: length 1 array uniform radii"` — `[5]` produces 4
   corners with r=5. Verify corner center positions match expected.
2. `"round_rect: length 2 array"` — `[3, 7]` → tl=br=3, tr=bl=7.
3. `"round_rect: length 3 array"` — `[1, 2, 3]` → tl=1, tr=bl=2, br=3.
4. `"round_rect: length 4 array"` — `[1, 2, 3, 4]` → tl, tr, br, bl in
   order.
5. `"round_rect: length 5 emits nothing"` — `commands.length() == 0`
   after call.
6. `"round_rect: radii scale down"` — `w=10, h=10, radii=[8]` → effective
   radius `5` (half of `min(w, h)`). Verify tl corner center at `(5, 5)`.
7. `"round_rect: negative w/h flips"` — `round_rect(10, 10, -10, -10, [2])`
   equals `round_rect(0, 0, 10, 10, [2])` byte-for-byte.

### Blackbox `Context` tests (`context_wbtest.mbt`)

**Delegation tests — 4 tests:**

1. `"Context::ellipse delegates to current_path.ellipse"` — after both
   calls, `ctx.current_path.commands` equals a standalone `Path2D::ellipse`
   with the same args.
2. `"Context::arc_to delegates"` — same pattern.
3. `"Context::round_rect delegates"` — same pattern.
4. `"Context::round_rect_uniform equals round_rect([r])"` — both produce
   identical `commands`.

### VRT scenes (`vrt_test.mbt`)

**3 new scenes:**

| Scene | Description |
|---|---|
| `ellipse_fill` | 32×32 canvas. Red fill of ellipse at (16, 16) with rx=10, ry=5, rotation=π/6, start=0, end=2π. |
| `arc_to_corner` | 32×32 canvas. Black 1px stroke of path: `MoveTo(5, 25)` → `arc_to(25, 25, 25, 5, 8)` → `LineTo(25, 5)`. Produces an L-shape with a rounded bottom-right corner. |
| `round_rect_fill` | 32×32 canvas. Purple fill of `round_rect(4, 4, 24, 24, [2, 6, 10, 4])`. |

**Existing VRT expectation:** all current goldens (`arc_circle`,
`round_cap`, `round_join`, `rounded_rect_clip`, `dashed_round_cap`, etc.)
remain byte-identical. If any shift:
1. STOP — do not regenerate.
2. ASCII-dump the difference.
3. Investigate the `arc` refactor for IEEE 754 order breakage.
4. Fix the refactor; re-run.
5. Only regenerate after confirming mathematical intent.

### Coverage targets

- **Current**: 119 tests (js & wasm-gc)
- **After**:
  - Helper whitebox: +8 (`emit_arc_cubics` × 4, `current_point` × 4)
  - Path2D blackbox: +15 (ellipse 3, arc_to 5, round_rect 7)
  - Context blackbox: +4
  - VRT: +3
  - **Total: 119 + 30 = 149 tests**
- 0 existing tests removed

### Gates

- `moon check --deny-warn --target {js, native, wasm-gc}` all green
- `moon test --target {js, wasm-gc}` all 149 tests pass
- `moon fmt --check` clean
- `just release-check-all` clean
- 3-target CI green after push
- **VRT tolerance=0 maintained** (js/wasm-gc byte parity, existing
  goldens unchanged)

## Risks and open questions

- **R1: `arc` refactor numerical drift.** The refactor reorders nothing
  and preserves all `@math` call sites and their arguments, but an
  implementer could inadvertently expand `rx*(cos_a - k*sin_a)` into
  `rx*cos_a - rx*k*sin_a`, breaking bit-exact equivalence. Mitigation:
  implementer prompt explicitly forbids re-association. Detection: VRT
  run immediately after the refactor commit.
- **R2: `arc_to` near-parallel stability.** For `|cross|` just above the
  `1e-12 * len1 * len2` threshold, `sin_theta` is small and `d` grows
  large. Mitigation: collinear threshold is multiplicative in lengths, so
  it scales. Center computation via `t1 + r * perp(n1)` is more stable
  than bisector form. Detection: whitebox test with angle difference of
  `1e-6` rad verifies collinear fallback.
- **R3: `round_rect` division by zero.** All four scale-factor candidates
  are gated on the denominator being `> 0.0`. Detection: test with
  `[0]` radii array.
- **R4: wasm-gc determinism for new `@math.atan2` / `@math.sqrt`.**
  Existing VRT uses `@math.cos`, `@math.sin`, `@math.tan`, `@math.PI`
  — all deterministic across js/wasm-gc at tolerance=0. `atan2` and
  `sqrt` route through the same `@math` module; expected to be
  deterministic. If CI flakes, consider bumping tolerance to 1 as a
  last resort (document the reason in CHANGELOG).
- **R5: `current_point` after `Close` with no prior `MoveTo`.** Malformed
  path where `Close` precedes any `MoveTo`. Fall back to `None`, which
  triggers the `arc_to` empty-path branch (emit `MoveTo(x1, y1)`). This
  is a deliberate choice — the DOM path fixup would move to (0, 0), but
  canvas-mbt's existing `flatten` treats unclosed sub-paths by ignoring
  a dangling current without a `MoveTo`.

## References

- [HTML Canvas 2D spec — `CanvasPath`](https://html.spec.whatwg.org/multipage/canvas.html#canvaspath)
  — `ellipse`, `arcTo`, `roundRect` definitions
- Existing `Path2D::arc` — `src/path.mbt:133` (cubic approximation pattern
  being generalized)
- `scene_rounded_rect_clip` — `src/vrt_test.mbt:195` (existing manual
  rounded-rect construction, kept as VRT-only, not migrated to
  `round_rect`)
- `TODO.md` entries: `ellipse / arcTo`, `roundRect`
