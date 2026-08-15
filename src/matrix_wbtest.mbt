///|
test "identity transforms point unchanged" {
  let m = Matrix2D::identity()
  @debug.debug_inspect(m.transform_point(3.0, 4.0), content="(3, 4)")
}

///|
test "translate transforms origin" {
  let m = Matrix2D::identity().translate(5.0, 7.0)
  @debug.debug_inspect(m.transform_point(0.0, 0.0), content="(5, 7)")
}

///|
test "scale then translate" {
  let m = Matrix2D::identity().scale(2.0, 3.0).translate(1.0, 1.0)
  // multiply post-multiplies, so the scale column pre-multiplies the
  // translation (e, f): e = 1 * 2 = 2, f = 1 * 3 = 3. Applied to (0, 0) the
  // point maps to (e, f) = (2, 3).
  @debug.debug_inspect(m.transform_point(0.0, 0.0), content="(2, 3)")
}

///|
test "rotate 90 degrees" {
  let m = Matrix2D::identity().rotate(1.5707963267948966)
  let (x, y) = m.transform_point(1.0, 0.0)
  // Expect approximately (0, 1). Round to 6 decimal places for snapshot stability.
  let rx = (x * 1.0e6).round() / 1.0e6
  let ry = (y * 1.0e6).round() / 1.0e6
  inspect(rx, content="0")
  inspect(ry, content="1")
}

///|
test "identity inverts to identity" {
  let inv = Matrix2D::identity().invert()
  @debug.debug_inspect(
    inv,
    content="Some({ a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 })",
  )
}

///|
test "translate+scale round-trips" {
  let m = Matrix2D::identity().translate(3.0, 4.0).scale(2.0, 2.0)
  let inv = match m.invert() {
    Some(x) => x
    None => fail("expected inverse")
  }
  let round = m.multiply(inv)
  // identity, within floating-point noise — check each field rounded to 6 places.
  let round_a = (round.a * 1.0e6).round() / 1.0e6
  let round_b = (round.b * 1.0e6).round() / 1.0e6
  let round_c = (round.c * 1.0e6).round() / 1.0e6
  let round_d = (round.d * 1.0e6).round() / 1.0e6
  let round_e = (round.e * 1.0e6).round() / 1.0e6
  let round_f = (round.f * 1.0e6).round() / 1.0e6
  inspect(round_a, content="1")
  inspect(round_b, content="0")
  inspect(round_c, content="0")
  inspect(round_d, content="1")
  inspect(round_e, content="0")
  inspect(round_f, content="0")
}

///|
test "singular matrix has no inverse" {
  let m = Matrix2D::identity().scale(0.0, 0.0)
  @debug.debug_inspect(m.invert(), content="None")
}

///|
test "LineCap Show" {
  inspect(LineCap::Butt, content="Butt")
  inspect(LineCap::Round, content="Round")
  inspect(LineCap::Square, content="Square")
}

///|
test "LineJoin Show" {
  inspect(LineJoin::Miter, content="Miter")
  inspect(LineJoin::Round, content="Round")
  inspect(LineJoin::Bevel, content="Bevel")
}
