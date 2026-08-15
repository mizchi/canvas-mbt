///|
test "Path2D rect pushes 5 commands" {
  let p = Path2D::new()
  p.rect(1.0, 2.0, 3.0, 4.0)
  inspect(p.commands.length(), content="5")
  inspect(p.commands[0], content="MoveTo(1, 2)")
  inspect(p.commands[1], content="LineTo(4, 2)")
  inspect(p.commands[4], content="Close")
}

///|
test "Path2D line_to after move_to" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.line_to(10.0, 10.0)
  inspect(p.commands.length(), content="2")
}

///|
test "arc 0..pi/2 produces cubic segments" {
  let p = Path2D::new()
  p.arc(0.0, 0.0, 10.0, 0.0, 1.5707963267948966, counterclockwise=false)
  // Expect: 1 MoveTo + 1 CubicTo for a 90° arc.
  inspect(p.commands.length(), content="2")
  match p.commands[0] {
    PathCmd::MoveTo(_, _) => ()
    _ => fail("expected MoveTo at index 0")
  }
  match p.commands[1] {
    PathCmd::CubicTo(_, _, _, _, _, _) => ()
    _ => fail("expected CubicTo at index 1")
  }
}

///|
test "flatten straight line has 2 points" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::LineTo(10.0, 0.0),
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
  inspect(polylines[0].length(), content="2")
}

///|
test "flatten cubic has >4 points" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::CubicTo(10.0, 0.0, 10.0, 10.0, 0.0, 10.0),
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
  // At flatness 0.25 the default curve should subdivide into many points.
  let points = polylines[0]
  inspect(points.length() >= 5, content="true")
}

///|
test "flatten quadratic subdivides" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::QuadTo(5.0, 10.0, 10.0, 0.0),
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
  let points = polylines[0]
  // Must subdivide the quad beyond the naive 2 endpoints.
  inspect(points.length() >= 4, content="true")
}

///|
test "flatten multi-subpath yields multiple polylines" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::LineTo(1.0, 0.0),
    PathCmd::Close,
    PathCmd::MoveTo(10.0, 10.0),
    PathCmd::LineTo(11.0, 10.0),
    PathCmd::Close,
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="2")
}

///|
test "flatten double Close doesn't emit empty polyline" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::LineTo(1.0, 0.0),
    PathCmd::Close,
    PathCmd::Close,
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
}

///|
test "emit_arc_cubics: unit circle quarter matches arc" {
  let p1 = Path2D::new()
  let half_pi = 1.5707963267948966
  p1.move_to(10.0, 0.0)
  emit_arc_cubics(p1, 0.0, 0.0, 10.0, 10.0, 0.0, 0.0, half_pi, false)
  let p2 = Path2D::new()
  p2.arc(0.0, 0.0, 10.0, 0.0, half_pi, counterclockwise=false)
  inspect(p1.commands.length(), content="2")
  inspect(p2.commands.length(), content="2")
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
test "ellipse: emits MoveTo followed by cubics" {
  let p = Path2D::new()
  let tau = 6.283185307179586
  p.ellipse(0.0, 0.0, 10.0, 5.0, 0.0, 0.0, tau)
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

///|
test "emit_arc_cubics: rotated ellipse endpoint" {
  let p = Path2D::new()
  let half_pi = 1.5707963267948966
  let quarter_pi = 0.7853981633974483
  emit_arc_cubics(p, 0.0, 0.0, 2.0, 1.0, quarter_pi, 0.0, half_pi, false)
  inspect(p.commands.length(), content="1")
  match p.commands[0] {
    CubicTo(_, _, _, _, x, y) => {
      let sqrt2_2 = 0.7071067811865476
      let dx = x - -sqrt2_2
      let dy = y - sqrt2_2
      inspect(dx * dx + dy * dy < 1.0e-20, content="true")
    }
    _ => fail("expected CubicTo")
  }
}

///|
test "current_point: empty returns None" {
  let p = Path2D::new()
  @debug.debug_inspect(current_point(p), content="None")
}

///|
test "current_point: after MoveTo" {
  let p = Path2D::new()
  p.move_to(3.0, 4.0)
  @debug.debug_inspect(current_point(p), content="Some((3, 4))")
}

///|
test "current_point: after Close returns subpath start" {
  let p = Path2D::new()
  p.move_to(1.0, 2.0)
  p.line_to(3.0, 4.0)
  p.close()
  @debug.debug_inspect(current_point(p), content="Some((1, 2))")
}

///|
test "current_point: after CubicTo returns endpoint" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.bezier_curve_to(1.0, 2.0, 3.0, 4.0, 5.0, 6.0)
  @debug.debug_inspect(current_point(p), content="Some((5, 6))")
}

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
      let dx = x - 0.0
      let dy = y - 5.0
      inspect(dx * dx + dy * dy < 1.0e-10, content="true")
    }
    _ => fail("expected LineTo at index 1")
  }
  match p.commands[2] {
    CubicTo(_, _, _, _, x, y) => {
      let dx = x - 5.0
      let dy = y - 0.0
      inspect(dx * dx + dy * dy < 1.0e-10, content="true")
    }
    _ => fail("expected CubicTo at index 2")
  }
}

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
