# Path Primitives (ellipse / arcTo / roundRect) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add three HTML Canvas path primitives (`ellipse`, `arcTo`, `roundRect`) to `Path2D` and `Context`, with a shared cubic-arc helper that also simplifies the existing `arc`.

**Architecture:** A single private helper `emit_arc_cubics` emits ≤90° cubic Bezier segments for elliptical arcs. All four arc-emitting methods (`arc`, `ellipse`, `arc_to`, `round_rect`) delegate to it. `arc` is refactored to a thin `ellipse` wrapper (byte-identical output). Context methods delegate to `current_path` as usual.

**Tech Stack:** MoonBit, `moon` toolchain, `just` task runner, `mizchi/pixelmatch` VRT

---

## File Map

| File | Responsibility | Tasks |
|------|---------------|-------|
| `src/path.mbt` | `emit_arc_cubics` (private), `current_point` (private), `Path2D::ellipse`, `Path2D::arc` refactor, `Path2D::arc_to`, `Path2D::round_rect` | 1, 2, 3, 4 |
| `src/context.mbt` | `Context::ellipse`, `Context::arc_to`, `Context::round_rect`, `Context::round_rect_uniform` | 5 |
| `src/path_wbtest.mbt` | Whitebox + blackbox tests for all path-level additions | 1, 2, 3, 4 |
| `src/context_wbtest.mbt` | Context delegation tests | 5 |
| `src/vrt_test.mbt` | 3 new VRT scenes | 6 |
| `fixtures/golden/*.png` | 3 new goldens (existing unchanged) | 6 |
| `CHANGELOG.md` | v0.8.0 entry | 7 |
| `moon.mod.json` | Version bump to 0.8.0 | 7 |
| `TODO.md` | Remove implemented entries | 7 |

---

### Task 1: `emit_arc_cubics` helper + whitebox tests

**Files:**
- Modify: `src/path.mbt` — add `emit_arc_cubics` private fn before `Path2D::arc`
- Modify: `src/path_wbtest.mbt` — add 4 whitebox tests

**Context for implementer:** The current `Path2D::arc` (line 133–189 of `src/path.mbt`) contains a cubic-approximation loop that emits ≤90° Bezier segments using `k = 4/3 * tan(delta/4)`. We need to extract a generalized version of this loop that supports two radii (`rx`, `ry`) and a rotation angle. This helper will be used by `ellipse`, `arc_to`, and `round_rect` in later tasks.

**CRITICAL CONSTRAINT for implementer:** Do NOT re-associate or reorder multiply/add chains. `rx * (cos_a - k * sin_a)` must stay as-is — NOT be expanded to `rx * cos_a - rx * k * sin_a`. Any change to float evaluation order will break VRT tolerance=0 parity.

- [ ] **Step 1: Add `emit_arc_cubics` to `src/path.mbt`**

Insert immediately before the existing `Path2D::arc` function (before line 133). The existing `Path2D::arc` function remains unchanged for now.

```moonbit
///|
/// Append cubic Bezier segments approximating an elliptical arc.
/// Caller is responsible for the preceding `MoveTo`. No `MoveTo` is emitted.
///
/// - `rx, ry` — unsigned radii (caller normalizes negative values)
/// - `rotation` — rotation of the x-axis in radians
/// - `ccw` — if true, sweep counter-clockwise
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
      if a + step < a1 {
        a1
      } else {
        a + step
      }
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
    let q1x = rx * (cos_a - k * sin_a)
    let q1y = ry * (sin_a + k * cos_a)
    let q2x = rx * (cos_n + k * sin_n)
    let q2y = ry * (sin_n - k * cos_n)
    let q3x = rx * cos_n
    let q3y = ry * sin_n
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

- [ ] **Step 2: Write 4 whitebox tests in `src/path_wbtest.mbt`**

Append to the end of `src/path_wbtest.mbt`:

```moonbit
///|
test "emit_arc_cubics: unit circle quarter matches arc" {
  // Build arc via the helper (rx=ry=10, rotation=0, CW 0 → π/2)
  let p1 = Path2D::new()
  let half_pi = 1.5707963267948966
  p1.move_to(10.0, 0.0) // start point on circle
  emit_arc_cubics(p1, 0.0, 0.0, 10.0, 10.0, 0.0, 0.0, half_pi, false)
  // Build arc via existing Path2D::arc
  let p2 = Path2D::new()
  p2.arc(0.0, 0.0, 10.0, 0.0, half_pi, counterclockwise=false)
  // p2 has [MoveTo, CubicTo]; p1 has [MoveTo, CubicTo]
  inspect(p1.commands.length(), content="2")
  inspect(p2.commands.length(), content="2")
  // Compare the CubicTo commands (index 1)
  inspect(p1.commands[1] == p2.commands[1], content="true")
}

///|
test "emit_arc_cubics: zero angle emits no cubics" {
  let p = Path2D::new()
  emit_arc_cubics(p, 0.0, 0.0, 10.0, 10.0, 0.0, 1.0, 1.0, false)
  inspect(p.commands.length(), content="0")
}

///|
test "emit_arc_cubics: full 2pi emits 4 cubics" {
  let p = Path2D::new()
  let tau = 6.283185307179586
  emit_arc_cubics(p, 0.0, 0.0, 10.0, 10.0, 0.0, 0.0, tau, false)
  inspect(p.commands.length(), content="4")
}

///|
test "emit_arc_cubics: rotated ellipse endpoint" {
  let p = Path2D::new()
  let half_pi = 1.5707963267948966
  let quarter_pi = 0.7853981633974483
  // rx=2, ry=1, rotation=π/4, arc from 0 → π/2
  emit_arc_cubics(p, 0.0, 0.0, 2.0, 1.0, quarter_pi, 0.0, half_pi, false)
  inspect(p.commands.length(), content="1")
  // Expected endpoint: (rx*cos(π/2)*cos(π/4) - ry*sin(π/2)*sin(π/4),
  //                      rx*cos(π/2)*sin(π/4) + ry*sin(π/2)*cos(π/4))
  // cos(π/2) ≈ 0, sin(π/2) = 1
  // ≈ (0 - 1*sin(π/4), 0 + 1*cos(π/4)) = (-0.7071, 0.7071)
  match p.commands[0] {
    CubicTo(_, _, _, _, x, y) => {
      let sqrt2_2 = 0.7071067811865476
      let dx = x - (-sqrt2_2)
      let dy = y - sqrt2_2
      inspect(dx * dx + dy * dy < 1.0e-20, content="true")
    }
    _ => fail("expected CubicTo")
  }
}
```

- [ ] **Step 3: Run tests to verify they pass**

```bash
moon test --target js -p mizchi/canvas
```

Expected: all 4 new tests pass, all 119 existing tests still pass (total 123).

- [ ] **Step 4: Commit**

```bash
git add src/path.mbt src/path_wbtest.mbt
git commit -m "feat: add emit_arc_cubics private helper with whitebox tests"
```

---

### Task 2: `Path2D::ellipse` + `arc` refactor + blackbox tests

**Files:**
- Modify: `src/path.mbt` — add `Path2D::ellipse`, refactor `Path2D::arc` to delegate
- Modify: `src/path_wbtest.mbt` — add 3 blackbox tests

**Context:** `emit_arc_cubics` from Task 1 is now available. We add `Path2D::ellipse` which emits a `MoveTo` (computed start point on the rotated ellipse) then delegates to `emit_arc_cubics`. Then `Path2D::arc` is simplified to call `self.ellipse(cx, cy, radius, radius, 0.0, ...)`. The critical acceptance criterion: **all existing VRT goldens must remain byte-identical** (this is verified by running `moon test` which includes VRT).

- [ ] **Step 1: Add `Path2D::ellipse` in `src/path.mbt`**

Insert after `emit_arc_cubics` and before the existing `Path2D::arc`:

```moonbit
///|
/// Append an elliptical arc. Mirrors HTML Canvas `ellipse()`.
/// Emits `MoveTo` to the arc start, then ≤90° cubic Bezier segments.
/// Silent normalization: negative `rx`/`ry` → absolute value.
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
    self,
    cx,
    cy,
    rx_abs,
    ry_abs,
    rotation,
    start_angle,
    end_angle,
    counterclockwise,
  )
}
```

- [ ] **Step 2: Replace `Path2D::arc` body with delegation to `ellipse`**

Replace the entire body of `Path2D::arc` (currently lines 133-189) with:

```moonbit
///|
/// Approximate a circular arc with cubic Beziers of at most 90° per segment.
/// Angles are in radians, measured from the +X axis. The arc is traversed
/// counter-clockwise when `counterclockwise=true`, clockwise otherwise
/// (matching HTML Canvas semantics).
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
    cx,
    cy,
    radius,
    radius,
    0.0,
    start_angle,
    end_angle,
    counterclockwise~,
  )
}
```

- [ ] **Step 3: Run ALL tests to verify byte-identical VRT**

```bash
moon test --target js -p mizchi/canvas
```

Expected: all 123 tests pass (119 old + 4 from Task 1). **Critically**, VRT tests (`arc_circle`, `round_cap`, `round_join`, `rounded_rect_clip`, `dashed_round_cap`) must pass with 0 diff — if any fail, STOP and investigate float ordering in `emit_arc_cubics` before proceeding.

- [ ] **Step 4: Write 3 `ellipse` blackbox tests in `src/path_wbtest.mbt`**

Append:

```moonbit
///|
test "ellipse: emits MoveTo followed by cubics" {
  let p = Path2D::new()
  let tau = 6.283185307179586
  p.ellipse(0.0, 0.0, 10.0, 5.0, 0.0, 0.0, tau)
  // Full ellipse: 1 MoveTo + 4 CubicTo = 5 commands
  inspect(p.commands.length(), content="5")
  match p.commands[0] {
    MoveTo(_, _) => ()
    _ => fail("expected MoveTo at index 0")
  }
  for i in 1..<5 {
    match p.commands[i] {
      CubicTo(_, _, _, _, _, _) => ()
      _ => fail("expected CubicTo at index " + i.to_string())
    }
  }
}

///|
test "ellipse: negative rx/ry normalized" {
  let p1 = Path2D::new()
  p1.ellipse(0.0, 0.0, -3.0, -2.0, 0.0, 0.0, 3.141592653589793)
  let p2 = Path2D::new()
  p2.ellipse(0.0, 0.0, 3.0, 2.0, 0.0, 0.0, 3.141592653589793)
  inspect(p1.commands.length() == p2.commands.length(), content="true")
  for i in 0..<p1.commands.length() {
    inspect(p1.commands[i] == p2.commands[i], content="true")
  }
}

///|
test "ellipse: full 2pi emits 5 commands (MoveTo + 4 CubicTo)" {
  let p = Path2D::new()
  let tau = 6.283185307179586
  p.ellipse(5.0, 5.0, 8.0, 4.0, 0.5, 0.0, tau)
  inspect(p.commands.length(), content="5")
}
```

- [ ] **Step 5: Run tests**

```bash
moon test --target js -p mizchi/canvas
```

Expected: 126 tests pass (123 + 3 new).

- [ ] **Step 6: Commit**

```bash
git add src/path.mbt src/path_wbtest.mbt
git commit -m "feat: add Path2D::ellipse and refactor arc to delegate"
```

---

### Task 3: `current_point` helper + `Path2D::arc_to` + tests

**Files:**
- Modify: `src/path.mbt` — add `current_point` private fn, add `Path2D::arc_to`
- Modify: `src/path_wbtest.mbt` — add 4 `current_point` whitebox tests + 5 `arc_to` blackbox tests

**Context:** `arc_to` needs to know the current pen position. We extract a private `current_point(path) -> (Double, Double)?` helper that scans the last command. For `Close`, it back-scans for the most recent `MoveTo`.

- [ ] **Step 1: Add `current_point` helper in `src/path.mbt`**

Add after `emit_arc_cubics` and before `Path2D::ellipse`:

```moonbit
///|
/// Return the current pen position — the endpoint of the last command.
/// For `Close`, scans backward to the matching `MoveTo` (DOM semantics).
/// Returns `None` for an empty path.
fn current_point(path : Path2D) -> (Double, Double)? {
  let len = path.commands.length()
  if len == 0 {
    return None
  }
  match path.commands[len - 1] {
    MoveTo(x, y) => Some((x, y))
    LineTo(x, y) => Some((x, y))
    QuadTo(_, _, x, y) => Some((x, y))
    CubicTo(_, _, _, _, x, y) => Some((x, y))
    Close => {
      // Scan backward for most recent MoveTo
      for i = len - 2; i >= 0; i = i - 1 {
        match path.commands[i] {
          MoveTo(x, y) => return Some((x, y))
          _ => continue
        }
      }
      None
    }
  }
}
```

- [ ] **Step 2: Write 4 `current_point` whitebox tests in `src/path_wbtest.mbt`**

Append:

```moonbit
///|
test "current_point: empty returns None" {
  let p = Path2D::new()
  inspect(current_point(p), content="None")
}

///|
test "current_point: after MoveTo" {
  let p = Path2D::new()
  p.move_to(3.0, 4.0)
  inspect(current_point(p), content="Some((3, 4))")
}

///|
test "current_point: after Close returns subpath start" {
  let p = Path2D::new()
  p.move_to(1.0, 2.0)
  p.line_to(3.0, 4.0)
  p.close()
  inspect(current_point(p), content="Some((1, 2))")
}

///|
test "current_point: after CubicTo returns endpoint" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.bezier_curve_to(1.0, 2.0, 3.0, 4.0, 5.0, 6.0)
  inspect(current_point(p), content="Some((5, 6))")
}
```

- [ ] **Step 3: Run tests to verify `current_point` works**

```bash
moon test --target js -p mizchi/canvas
```

Expected: 130 tests pass.

- [ ] **Step 4: Add `Path2D::arc_to` in `src/path.mbt`**

Add after `Path2D::ellipse`:

```moonbit
///|
/// Append a tangent arc between two lines. Mirrors HTML Canvas `arcTo()`.
/// Silent normalization: negative `radius` → absolute value.
/// Degenerate cases (no current point, collinear, r=0) → `LineTo(x1, y1)`.
pub fn Path2D::arc_to(
  self : Path2D,
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  radius : Double,
) -> Unit {
  let r = if radius < 0.0 { -radius } else { radius }
  // 1. Current point
  let p0 = match current_point(self) {
    Some(pt) => pt
    None => {
      self.commands.push(PathCmd::MoveTo(x1, y1))
      return
    }
  }
  // 2. Vectors from p1 to p0, p1 to p2
  let v1x = p0.0 - x1
  let v1y = p0.1 - y1
  let v2x = x2 - x1
  let v2y = y2 - y1
  let len1 = @math.sqrt(v1x * v1x + v1y * v1y)
  let len2 = @math.sqrt(v2x * v2x + v2y * v2y)
  // 3. Degenerate checks
  if len1 == 0.0 || len2 == 0.0 || r == 0.0 {
    self.commands.push(PathCmd::LineTo(x1, y1))
    return
  }
  let cross = v1x * v2y - v1y * v2x
  if cross.abs() < 1.0e-12 * len1 * len2 {
    self.commands.push(PathCmd::LineTo(x1, y1))
    return
  }
  // 4. Normalize
  let n1x = v1x / len1
  let n1y = v1y / len1
  let n2x = v2x / len2
  let n2y = v2y / len2
  // 5. Half-angle geometry
  let cos_theta = n1x * n2x + n1y * n2y
  let sin_theta = @math.sqrt(1.0 - cos_theta * cos_theta)
  let d = r * (1.0 + cos_theta) / sin_theta
  // 6. Tangent points
  let t1x = x1 + d * n1x
  let t1y = y1 + d * n1y
  let t2x = x1 + d * n2x
  let t2y = y1 + d * n2y
  // 7. Arc center via perpendicular from t1
  let sign = if cross > 0.0 { 1.0 } else { -1.0 }
  let perp_x = -n1y
  let perp_y = n1x
  let cx = t1x + r * sign * perp_x
  let cy = t1y + r * sign * perp_y
  // 8. Start/end angles
  let a0 = @math.atan2(t1y - cy, t1x - cx)
  let a1 = @math.atan2(t2y - cy, t2x - cx)
  let ccw = cross > 0.0
  // 9. Emit
  self.commands.push(PathCmd::LineTo(t1x, t1y))
  emit_arc_cubics(self, cx, cy, r, r, 0.0, a0, a1, ccw)
}
```

- [ ] **Step 5: Write 5 `arc_to` blackbox tests in `src/path_wbtest.mbt`**

Append:

```moonbit
///|
test "arc_to: empty path emits MoveTo only" {
  let p = Path2D::new()
  p.arc_to(1.0, 2.0, 3.0, 4.0, 5.0)
  inspect(p.commands.length(), content="1")
  inspect(p.commands[0], content="MoveTo(1, 2)")
}

///|
test "arc_to: collinear falls back to LineTo" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.arc_to(5.0, 0.0, 10.0, 0.0, 2.0)
  inspect(p.commands.length(), content="2")
  inspect(p.commands[1], content="LineTo(5, 0)")
}

///|
test "arc_to: zero radius falls back to LineTo" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.arc_to(5.0, 5.0, 10.0, 10.0, 0.0)
  inspect(p.commands.length(), content="2")
  inspect(p.commands[1], content="LineTo(5, 5)")
}

///|
test "arc_to: negative radius normalized" {
  let p1 = Path2D::new()
  p1.move_to(0.0, 10.0)
  p1.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  let p2 = Path2D::new()
  p2.move_to(0.0, 10.0)
  p2.arc_to(0.0, 0.0, 10.0, 0.0, -5.0)
  inspect(p1.commands.length() == p2.commands.length(), content="true")
  for i in 0..<p1.commands.length() {
    inspect(p1.commands[i] == p2.commands[i], content="true")
  }
}

///|
test "arc_to: right-angle produces LineTo + cubic" {
  let p = Path2D::new()
  p.move_to(0.0, 10.0)
  p.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  // Expect: MoveTo(0,10) + LineTo(near 0,5) + CubicTo(end near 5,0)
  inspect(p.commands.length(), content="3")
  match p.commands[1] {
    LineTo(x, y) => {
      // Tangent point should be at (0, 5)
      let dx = x - 0.0
      let dy = y - 5.0
      inspect(dx * dx + dy * dy < 1.0e-10, content="true")
    }
    _ => fail("expected LineTo at index 1")
  }
  match p.commands[2] {
    CubicTo(_, _, _, _, x, y) => {
      // End point should be at (5, 0)
      let dx = x - 5.0
      let dy = y - 0.0
      inspect(dx * dx + dy * dy < 1.0e-10, content="true")
    }
    _ => fail("expected CubicTo at index 2")
  }
}
```

- [ ] **Step 6: Run tests**

```bash
moon test --target js -p mizchi/canvas
```

Expected: 135 tests pass (130 + 5 new).

- [ ] **Step 7: Commit**

```bash
git add src/path.mbt src/path_wbtest.mbt
git commit -m "feat: add current_point helper and Path2D::arc_to"
```

---

### Task 4: `Path2D::round_rect` + blackbox tests

**Files:**
- Modify: `src/path.mbt` — add `Path2D::round_rect`
- Modify: `src/path_wbtest.mbt` — add 7 blackbox tests

**Context:** `round_rect` emits a closed sub-path with 4 straight edges and 4 corner arcs. Each corner arc is a 90° CW arc via `emit_arc_cubics`. Radii are expanded from the `Array[Double]` (1/2/3/4 element forms), normalized, and proportionally scaled down if they exceed `min(w, h) / 2` per the HTML spec.

- [ ] **Step 1: Add `Path2D::round_rect` in `src/path.mbt`**

Add after `Path2D::arc_to`:

```moonbit
///|
/// Append a rounded rectangle sub-path. Mirrors HTML Canvas `roundRect()`.
///
/// `radii` length: 1 = uniform, 2 = (tl/br, tr/bl), 3 = (tl, tr/bl, br),
/// 4 = (tl, tr, br, bl). Invalid lengths → nothing emitted.
/// Negative radii → abs(). Negative w/h → rect flips.
/// Radii exceeding min(|w|,|h|)/2 are proportionally scaled.
pub fn Path2D::round_rect(
  self : Path2D,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  radii : Array[Double],
) -> Unit {
  // 1. Expand to 4 corners (tl, tr, br, bl)
  let (mut r_tl, mut r_tr, mut r_br, mut r_bl) = match radii.length() {
    1 => (radii[0], radii[0], radii[0], radii[0])
    2 => (radii[0], radii[1], radii[0], radii[1])
    3 => (radii[0], radii[1], radii[2], radii[1])
    4 => (radii[0], radii[1], radii[2], radii[3])
    _ => return // invalid length — emit nothing
  }
  // 2. Absolute value
  if r_tl < 0.0 {
    r_tl = -r_tl
  }
  if r_tr < 0.0 {
    r_tr = -r_tr
  }
  if r_br < 0.0 {
    r_br = -r_br
  }
  if r_bl < 0.0 {
    r_bl = -r_bl
  }
  // 3. Normalize negative dimensions
  let mut x = x
  let mut y = y
  let mut w = w
  let mut h = h
  if w < 0.0 {
    x = x + w
    w = -w
  }
  if h < 0.0 {
    y = y + h
    h = -h
  }
  // 4. Proportional scale-down (HTML Canvas spec)
  let mut scale = 1.0
  let top = r_tl + r_tr
  if top > 0.0 && w / top < scale {
    scale = w / top
  }
  let right = r_tr + r_br
  if right > 0.0 && h / right < scale {
    scale = h / right
  }
  let bottom = r_br + r_bl
  if bottom > 0.0 && w / bottom < scale {
    scale = w / bottom
  }
  let left = r_bl + r_tl
  if left > 0.0 && h / left < scale {
    scale = h / left
  }
  if scale < 1.0 {
    r_tl = r_tl * scale
    r_tr = r_tr * scale
    r_br = r_br * scale
    r_bl = r_bl * scale
  }
  // 5. Emit sub-path (clockwise, top edge first)
  let half_pi = @math.PI / 2.0
  let pi = @math.PI
  // Top edge
  self.commands.push(PathCmd::MoveTo(x + r_tl, y))
  self.commands.push(PathCmd::LineTo(x + w - r_tr, y))
  // Top-right corner
  emit_arc_cubics(
    self, x + w - r_tr, y + r_tr, r_tr, r_tr, 0.0, -half_pi, 0.0, false,
  )
  // Right edge
  self.commands.push(PathCmd::LineTo(x + w, y + h - r_br))
  // Bottom-right corner
  emit_arc_cubics(
    self, x + w - r_br, y + h - r_br, r_br, r_br, 0.0, 0.0, half_pi, false,
  )
  // Bottom edge
  self.commands.push(PathCmd::LineTo(x + r_bl, y + h))
  // Bottom-left corner
  emit_arc_cubics(
    self, x + r_bl, y + h - r_bl, r_bl, r_bl, 0.0, half_pi, pi, false,
  )
  // Left edge
  self.commands.push(PathCmd::LineTo(x, y + r_tl))
  // Top-left corner
  emit_arc_cubics(
    self, x + r_tl, y + r_tl, r_tl, r_tl, 0.0, pi, pi + half_pi, false,
  )
  self.commands.push(PathCmd::Close)
}
```

- [ ] **Step 2: Write 7 blackbox tests in `src/path_wbtest.mbt`**

Append:

```moonbit
///|
test "round_rect: length 1 uniform radii" {
  let p = Path2D::new()
  p.round_rect(0.0, 0.0, 20.0, 20.0, [5.0])
  // 1 MoveTo + 4 LineTo + 4 CubicTo (each corner 90°) + 1 Close = 10
  inspect(p.commands.length(), content="10")
  match p.commands[0] {
    MoveTo(x, _) => inspect(x, content="5")
    _ => fail("expected MoveTo")
  }
  match p.commands[p.commands.length() - 1] {
    Close => ()
    _ => fail("expected Close at end")
  }
}

///|
test "round_rect: length 2 array" {
  let p = Path2D::new()
  p.round_rect(0.0, 0.0, 20.0, 20.0, [3.0, 7.0])
  // tl=br=3, tr=bl=7
  inspect(p.commands.length(), content="10")
  // First command: MoveTo(x + r_tl, y) = MoveTo(3, 0)
  match p.commands[0] {
    MoveTo(x, y) => {
      inspect(x, content="3")
      inspect(y, content="0")
    }
    _ => fail("expected MoveTo")
  }
}

///|
test "round_rect: length 3 array" {
  let p = Path2D::new()
  p.round_rect(0.0, 0.0, 20.0, 20.0, [1.0, 2.0, 3.0])
  // tl=1, tr=bl=2, br=3
  inspect(p.commands.length(), content="10")
  match p.commands[0] {
    MoveTo(x, _) => inspect(x, content="1")
    _ => fail("expected MoveTo")
  }
}

///|
test "round_rect: length 4 array" {
  let p = Path2D::new()
  p.round_rect(0.0, 0.0, 20.0, 20.0, [1.0, 2.0, 3.0, 4.0])
  // tl=1, tr=2, br=3, bl=4
  inspect(p.commands.length(), content="10")
  match p.commands[0] {
    MoveTo(x, _) => inspect(x, content="1")
    _ => fail("expected MoveTo")
  }
}

///|
test "round_rect: length 5 emits nothing" {
  let p = Path2D::new()
  p.round_rect(0.0, 0.0, 10.0, 10.0, [1.0, 2.0, 3.0, 4.0, 5.0])
  inspect(p.commands.length(), content="0")
}

///|
test "round_rect: radii scale down" {
  let p = Path2D::new()
  // w=10, h=10, radii=[8] → each pair sums to 16 > 10
  // scale = 10 / 16 = 0.625, effective r = 8 * 0.625 = 5
  p.round_rect(0.0, 0.0, 10.0, 10.0, [8.0])
  match p.commands[0] {
    MoveTo(x, _) => inspect(x, content="5")
    _ => fail("expected MoveTo")
  }
}

///|
test "round_rect: negative w/h flips" {
  let p1 = Path2D::new()
  p1.round_rect(10.0, 10.0, -10.0, -10.0, [2.0])
  let p2 = Path2D::new()
  p2.round_rect(0.0, 0.0, 10.0, 10.0, [2.0])
  inspect(p1.commands.length() == p2.commands.length(), content="true")
  for i in 0..<p1.commands.length() {
    inspect(p1.commands[i] == p2.commands[i], content="true")
  }
}
```

- [ ] **Step 3: Run tests**

```bash
moon test --target js -p mizchi/canvas
```

Expected: 142 tests pass (135 + 7 new).

- [ ] **Step 4: Commit**

```bash
git add src/path.mbt src/path_wbtest.mbt
git commit -m "feat: add Path2D::round_rect with radii expansion and scale-down"
```

---

### Task 5: Context wrappers + delegation tests

**Files:**
- Modify: `src/context.mbt` — add 4 methods
- Modify: `src/context_wbtest.mbt` — add 4 tests

**Context:** All 4 Context methods are thin delegation wrappers that call the corresponding `Path2D` method on `self.current_path`. This is the same pattern as the existing `Context::arc`, `Context::rect`, etc.

- [ ] **Step 1: Add 4 Context methods in `src/context.mbt`**

Append before the closing of the file (after `set_line_join`):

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
    x,
    y,
    rx,
    ry,
    rotation,
    start_angle,
    end_angle,
    counterclockwise~,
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
/// Convenience for a rounded rect with all four corners at the same radius.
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

- [ ] **Step 2: Write 4 delegation tests in `src/context_wbtest.mbt`**

Append:

```moonbit
///|
test "Context::ellipse delegates to current_path" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  let tau = 6.283185307179586
  ctx.begin_path()
  ctx.ellipse(2.0, 2.0, 1.0, 0.5, 0.0, 0.0, tau)
  let p = Path2D::new()
  p.ellipse(2.0, 2.0, 1.0, 0.5, 0.0, 0.0, tau)
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::arc_to delegates to current_path" {
  let canvas = Canvas::new(16, 16)
  let ctx = canvas.context()
  ctx.begin_path()
  ctx.move_to(0.0, 10.0)
  ctx.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  let p = Path2D::new()
  p.move_to(0.0, 10.0)
  p.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::round_rect delegates to current_path" {
  let canvas = Canvas::new(16, 16)
  let ctx = canvas.context()
  ctx.begin_path()
  ctx.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  let p = Path2D::new()
  p.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::round_rect_uniform equals round_rect with [r]" {
  let c1 = Canvas::new(16, 16)
  let ctx1 = c1.context()
  ctx1.begin_path()
  ctx1.round_rect_uniform(2.0, 2.0, 12.0, 12.0, 3.0)
  let c2 = Canvas::new(16, 16)
  let ctx2 = c2.context()
  ctx2.begin_path()
  ctx2.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  inspect(
    ctx1.current_path.commands.length() == ctx2.current_path.commands.length(),
    content="true",
  )
  for i in 0..<ctx1.current_path.commands.length() {
    inspect(
      ctx1.current_path.commands[i] == ctx2.current_path.commands[i],
      content="true",
    )
  }
}
```

- [ ] **Step 3: Run tests**

```bash
moon test --target js -p mizchi/canvas
```

Expected: 146 tests pass (142 + 4 new).

- [ ] **Step 4: Commit**

```bash
git add src/context.mbt src/context_wbtest.mbt
git commit -m "feat: add Context::ellipse, arc_to, round_rect, round_rect_uniform"
```

---

### Task 6: VRT scenes + golden generation + cross-target validation

**Files:**
- Modify: `src/vrt_test.mbt` — add 3 VRT scenes + 3 tests
- Create: `fixtures/golden/ellipse_fill.png` (generated)
- Create: `fixtures/golden/arc_to_corner.png` (generated)
- Create: `fixtures/golden/round_rect_fill.png` (generated)

**Context:** VRT scenes render small canvases and compare against golden PNGs at tolerance=0. Goldens are generated via `VRT_UPDATE=1 moon test --target js`. After generation, verify all existing goldens are unchanged (critical for `arc` refactor validation), then run `moon test --target wasm-gc` to confirm cross-target determinism.

- [ ] **Step 1: Add 3 VRT scenes in `src/vrt_test.mbt`**

Append:

```moonbit
///|
fn scene_ellipse_fill() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  let pi_over_6 = 0.5235987755982988
  let tau = 6.283185307179586
  ctx.begin_path()
  ctx.ellipse(16.0, 16.0, 10.0, 5.0, pi_over_6, 0.0, tau)
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT ellipse_fill" {
  assert_matches_golden(scene_ellipse_fill(), "ellipse_fill")
}

///|
fn scene_arc_to_corner() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.begin_path()
  ctx.move_to(5.0, 25.0)
  ctx.arc_to(25.0, 25.0, 25.0, 5.0, 8.0)
  ctx.line_to(25.0, 5.0)
  ctx.stroke()
  canvas
}

///|
test "VRT arc_to_corner" {
  assert_matches_golden(scene_arc_to_corner(), "arc_to_corner")
}

///|
fn scene_round_rect_fill() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(128, 0, 255))
  ctx.begin_path()
  ctx.round_rect(4.0, 4.0, 24.0, 24.0, [2.0, 6.0, 10.0, 4.0])
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT round_rect_fill" {
  assert_matches_golden(scene_round_rect_fill(), "round_rect_fill")
}
```

- [ ] **Step 2: Generate golden PNGs**

```bash
VRT_UPDATE=1 moon test --target js -p mizchi/canvas
```

Expected: all tests pass. 3 new golden files created under `fixtures/golden/`.

- [ ] **Step 3: Verify existing goldens are unchanged**

```bash
git diff --stat fixtures/golden/
```

Expected: only 3 new files (`ellipse_fill.png`, `arc_to_corner.png`, `round_rect_fill.png`). **No modifications to existing goldens.** If any existing golden changed, STOP — the `arc` refactor introduced a numerical divergence. Investigate before proceeding.

- [ ] **Step 4: Run tests on both targets**

```bash
moon test --target js -p mizchi/canvas && moon test --target wasm-gc -p mizchi/canvas
```

Expected: 149 tests pass on both targets.

- [ ] **Step 5: Run full lint check**

```bash
moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc && moon check --deny-warn --target native
```

Expected: all green.

- [ ] **Step 6: Commit**

```bash
git add src/vrt_test.mbt fixtures/golden/ellipse_fill.png fixtures/golden/arc_to_corner.png fixtures/golden/round_rect_fill.png
git commit -m "vrt: add ellipse_fill, arc_to_corner, round_rect_fill scenes"
```

---

### Task 7: Release — CHANGELOG, version bump, TODO cleanup, tag, push, CI

**Files:**
- Modify: `CHANGELOG.md` — add v0.8.0 entry
- Modify: `moon.mod.json` — version `0.7.0` → `0.8.0`
- Modify: `TODO.md` — remove the 3 implemented entries

- [ ] **Step 1: Update `TODO.md`**

Remove these 3 entries from the **Canvas2D API surface** section:

```
- **`ellipse` / `arcTo`** — path primitives beyond `arc`. Can be
  implemented as adapters over the existing bezier flattener.
```

```
- **`roundRect`** — convenience rect with per-corner radii. Can layer on
  top of the existing border-radius path used by `clip()`.
```

- [ ] **Step 2: Add v0.8.0 entry to top of `CHANGELOG.md`**

Insert after the `## [0.7.0]` section heading line (before its content):

```markdown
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

```

- [ ] **Step 3: Bump version in `moon.mod.json`**

Change `"version": "0.7.0"` to `"version": "0.8.0"`.

- [ ] **Step 4: Run release check**

```bash
just release-check-all
```

Expected: all green (fmt + check + test on js, wasm-gc, native).

- [ ] **Step 5: Commit**

```bash
git add CHANGELOG.md moon.mod.json TODO.md
git commit -m "release: v0.8.0"
```

- [ ] **Step 6: Tag and push**

```bash
git tag -a v0.8.0 -m "canvas-mbt v0.8.0"
git push origin main --tags
```

- [ ] **Step 7: Monitor CI**

```bash
gh run list --limit 1
# Get the run ID, then:
gh run watch <run_id> --exit-status
```

Expected: all CI checks green.

---

## Self-Review Checklist

**Spec coverage:**
- § 2 `emit_arc_cubics` → Task 1 ✓
- § 3 `ellipse` + `arc` refactor → Task 2 ✓
- § 4 `arc_to` + `current_point` → Task 3 ✓
- § 5 `round_rect` → Task 4 ✓
- § 6 Context wrappers → Task 5 ✓
- § 7 Testing (whitebox 8, blackbox 15, context 4, VRT 3) → Tasks 1-6 ✓
- § 8 Risks (R1 VRT verification) → Task 2 step 3, Task 6 step 3 ✓
- § 9 Non-goals → not implemented, as intended ✓
- Spec: 30 new tests → 149 total. Plan tasks: 4+3+4+5+7+4+3 = 30 tests ✓

**Placeholder scan:** No TBD, TODO, or "fill in later" found.

**Type consistency:**
- `emit_arc_cubics` signature used in Tasks 1, 2, 4 — all consistent (9 params, same types)
- `current_point` return type `(Double, Double)?` used in Task 3 — consistent
- `Path2D::round_rect` param `radii : Array[Double]` consistent between Tasks 4, 5
- `counterclockwise? : Bool = false` optional param in `ellipse` — consistent between Tasks 2, 5
