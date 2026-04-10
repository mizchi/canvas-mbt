///|
test "identity transforms point unchanged" {
  let m = Matrix2D::identity()
  inspect(m.transform_point(3.0, 4.0), content="(3, 4)")
}

///|
test "translate transforms origin" {
  let m = Matrix2D::identity().translate(5.0, 7.0)
  inspect(m.transform_point(0.0, 0.0), content="(5, 7)")
}

///|
test "scale then translate" {
  let m = Matrix2D::identity().scale(2.0, 3.0).translate(1.0, 1.0)
  // multiply post-multiplies, so the scale column pre-multiplies the
  // translation (e, f): e = 1 * 2 = 2, f = 1 * 3 = 3. Applied to (0, 0) the
  // point maps to (e, f) = (2, 3).
  inspect(m.transform_point(0.0, 0.0), content="(2, 3)")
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
