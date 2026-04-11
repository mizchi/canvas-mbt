///|
test "fill rect 1x1 at (0,0) without AA" {
  let pixels = FixedArray::make(4 * 4 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0), (0.0, 0.0)],
  ]
  fill_polylines(
    pixels,
    4,
    4,
    polylines,
    FillStyle::Solid(Color::rgb(255, 0, 0)),
    Matrix2D::identity(),
    1.0,
    false,
  )
  inspect(pixels[0], content="b'\\xFF'")
  inspect(pixels[3], content="b'\\xFF'")
  // next pixel must remain clear
  inspect(pixels[4], content="b'\\x00'")
}

///|
test "fill rect 2x2 at (1,1) without AA" {
  let pixels = FixedArray::make(4 * 4 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(1.0, 1.0), (3.0, 1.0), (3.0, 3.0), (1.0, 3.0), (1.0, 1.0)],
  ]
  fill_polylines(
    pixels,
    4,
    4,
    polylines,
    FillStyle::Solid(Color::rgb(0, 255, 0)),
    Matrix2D::identity(),
    1.0,
    false,
  )
  // (1,1) green
  inspect(pixels[(1 * 4 + 1) * 4 + 1], content="b'\\xFF'")
  // (2,2) green
  inspect(pixels[(2 * 4 + 2) * 4 + 1], content="b'\\xFF'")
  // (0,0) untouched
  inspect(pixels[0], content="b'\\x00'")
}

///|
test "AA triangle produces partial coverage on edge" {
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (8.0, 0.0), (0.0, 8.0), (0.0, 0.0)],
  ]
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    1.0,
    true,
  )
  // Count pixels whose alpha is strictly between 0 and 255 — that's the AA
  // border we expect for a diagonal edge.
  let mut partial = 0
  for i in 0..<(8 * 8) {
    let a = pixels[i * 4 + 3]
    if a > b'\x00' && a < b'\xFF' {
      partial = partial + 1
    }
  }
  inspect(partial >= 1, content="true")
}

///|
test "stroke horizontal line writes to the row band" {
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [[(1.0, 4.0), (7.0, 4.0)]]
  stroke_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    2.0,
    Matrix2D::identity(),
    1.0,
    false,
  )
  // y = 3 and y = 4 should have some opaque pixels; y = 0 should not.
  let mut hit_row3 = false
  let mut hit_row4 = false
  for x in 0..<8 {
    if pixels[(3 * 8 + x) * 4 + 3] > b'\x00' {
      hit_row3 = true
    }
    if pixels[(4 * 8 + x) * 4 + 3] > b'\x00' {
      hit_row4 = true
    }
  }
  inspect(hit_row3, content="true")
  inspect(hit_row4, content="true")
}
