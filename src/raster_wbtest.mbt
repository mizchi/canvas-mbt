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
    None,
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
    None,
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
    None,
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
    LineCap::Butt,
    LineJoin::Miter,
    Matrix2D::identity(),
    None,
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

///|
test "linear gradient fill produces interpolated row" {
  let pixels = FixedArray::make(8 * 4 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (8.0, 0.0), (8.0, 4.0), (0.0, 4.0), (0.0, 0.0)],
  ]
  let gradient = LinearGradient::new(0.0, 0.0, 8.0, 0.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0) },
    { offset: 1.0, color: Color::rgb(0, 0, 255) },
  ])
  fill_polylines(
    pixels,
    8,
    4,
    polylines,
    FillStyle::Linear(gradient),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  // Left column is red, right column is blue.
  inspect(
    pixels[0],
    content=(
      #|b'\xEF'
    ),
  )
  inspect(
    pixels[2],
    content=(
      #|b'\x10'
    ),
  )
  let right_offset = (0 * 8 + 7) * 4
  inspect(
    pixels[right_offset],
    content=(
      #|b'\x10'
    ),
  )
  inspect(
    pixels[right_offset + 2],
    content=(
      #|b'\xEF'
    ),
  )
}

///|
test "radial gradient centered fill" {
  let pixels = FixedArray::make(16 * 16 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (16.0, 0.0), (16.0, 16.0), (0.0, 16.0), (0.0, 0.0)],
  ]
  let gradient = RadialGradient::new(8.0, 8.0, 0.0, 8.0, 8.0, 8.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 255, 255) },
    { offset: 1.0, color: Color::rgb(0, 0, 0) },
  ])
  fill_polylines(
    pixels,
    16,
    16,
    polylines,
    FillStyle::Radial(gradient),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  // Center pixel (8, 8) should be nearly white, corner (0, 0) should be clamped to outer (black).
  let center_offset = (8 * 16 + 8) * 4
  inspect(
    pixels[center_offset],
    content=(
      #|b'\xE8'
    ),
  )
  inspect(pixels[0], content="b'\\x00'")
}

///|
test "linear gradient under rotated CTM varies by row" {
  let pixels = FixedArray::make(16 * 16 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (16.0, 0.0), (16.0, 16.0), (0.0, 16.0), (0.0, 0.0)],
  ]
  // Horizontal gradient in user space, rotated 90 degrees by the matrix,
  // so the rasterized output should vary vertically (row 0 vs row 15 differ).
  let gradient = LinearGradient::new(0.0, 0.0, 16.0, 0.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0) },
    { offset: 1.0, color: Color::rgb(0, 255, 0) },
  ])
  let matrix = Matrix2D::identity()
    .translate(8.0, 8.0)
    .rotate(1.5707963267948966)
    .translate(-8.0, -8.0)
  fill_polylines(
    pixels,
    16,
    16,
    polylines,
    FillStyle::Linear(gradient),
    matrix,
    None,
    1.0,
    false,
  )
  // With the CTM rotation the gradient should now vary vertically.
  // Check that top row != bottom row in the green channel.
  let row0_g = pixels[0 * 16 * 4 + 1].to_int()
  let row15_g = pixels[(15 * 16 + 0) * 4 + 1].to_int()
  inspect(row0_g != row15_g, content="true")
}

///|
test "rasterize_clip fills rectangle AA off" {
  let mask = ClipMask::new(4, 4)
  // Start zeroed — caller's responsibility.
  for i in 0..<mask.data.length() {
    mask.data[i] = b'\x00'
  }
  let polylines : Array[Array[(Double, Double)]] = [
    [(1.0, 1.0), (3.0, 1.0), (3.0, 3.0), (1.0, 3.0), (1.0, 1.0)],
  ]
  rasterize_clip(mask, polylines, false)
  // Inside (1,1), (2,2) should be 255.
  inspect(
    mask.data[1 * 4 + 1],
    content=(
      #|b'\xFF'
    ),
  )
  inspect(
    mask.data[2 * 4 + 2],
    content=(
      #|b'\xFF'
    ),
  )
  // Outside (0,0) stays 0.
  inspect(mask.data[0], content="b'\\x00'")
}

///|
test "rasterize_clip AA produces partial coverage on diagonal edge" {
  let mask = ClipMask::new(8, 8)
  for i in 0..<mask.data.length() {
    mask.data[i] = b'\x00'
  }
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (8.0, 0.0), (0.0, 8.0), (0.0, 0.0)],
  ]
  rasterize_clip(mask, polylines, true)
  let mut partial = 0
  for i in 0..<(8 * 8) {
    let c = mask.data[i]
    if c > b'\x00' && c < b'\xFF' {
      partial = partial + 1
    }
  }
  inspect(partial >= 1, content="true")
}

///|
test "is_valid_dash_pattern empty is solid" {
  inspect(is_valid_dash_pattern([]), content="false")
}

///|
test "is_valid_dash_pattern positive is valid" {
  inspect(is_valid_dash_pattern([5.0, 3.0]), content="true")
}

///|
test "is_valid_dash_pattern negative is invalid" {
  inspect(is_valid_dash_pattern([-1.0, 3.0]), content="false")
}

///|
test "is_valid_dash_pattern all-zero is invalid" {
  inspect(is_valid_dash_pattern([0.0, 0.0]), content="false")
}

///|
test "is_valid_dash_pattern NaN is invalid" {
  let nan = 0.0 / 0.0
  inspect(is_valid_dash_pattern([nan, 3.0]), content="false")
}

///|
test "dash_polylines simple line offset 0" {
  let polylines : Array[Array[(Double, Double)]] = [[(0.0, 0.0), (10.0, 0.0)]]
  let result = dash_polylines(polylines, [2.0, 2.0], 0.0)
  // Expect 3 "on" segments at [0..2], [4..6], [8..10].
  inspect(result.length(), content="3")
  inspect(result[0].length(), content="2")
  @debug.debug_inspect(result[0][0], content="(0, 0)")
  @debug.debug_inspect(result[0][1], content="(2, 0)")
  @debug.debug_inspect(result[1][0], content="(4, 0)")
  @debug.debug_inspect(
    result[1][1],
    content=(
      #|(6.000000000000001, 0)
    ),
  )
  @debug.debug_inspect(result[2][0], content="(8, 0)")
  @debug.debug_inspect(result[2][1], content="(10, 0)")
}

///|
test "dash_polylines phase offset shifts start" {
  let polylines : Array[Array[(Double, Double)]] = [[(0.0, 0.0), (10.0, 0.0)]]
  // offset 1 into [2, 2]: first on segment is only 1 unit wide ([0..1]),
  // then off 2 ([1..3]), on 2 ([3..5]), off 2 ([5..7]), on 2 ([7..9]),
  // off 1 ([9..10]).
  // So result is 3 polylines: [0..1], [3..5], [7..9].
  let result = dash_polylines(polylines, [2.0, 2.0], 1.0)
  inspect(result.length(), content="3")
  @debug.debug_inspect(result[0][0], content="(0, 0)")
  @debug.debug_inspect(result[0][1], content="(1, 0)")
  @debug.debug_inspect(
    result[1][0],
    content=(
      #|(3.0000000000000004, 0)
    ),
  )
  @debug.debug_inspect(result[1][1], content="(5, 0)")
  @debug.debug_inspect(result[2][0], content="(7, 0)")
  @debug.debug_inspect(result[2][1], content="(9, 0)")
}

///|
test "dash_polylines multi-segment L shape" {
  // L from (0,0) to (5,0) to (5,5), dash [3, 2].
  // Expect at least 2 on polylines (the dash walker may split or not
  // at the corner depending on dash phase at distance 5).
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (5.0, 0.0), (5.0, 5.0)],
  ]
  let result = dash_polylines(polylines, [3.0, 2.0], 0.0)
  inspect(result.length() >= 2, content="true")
  // First on polyline starts at (0, 0).
  @debug.debug_inspect(result[0][0], content="(0, 0)")
}

///|
test "dash_polylines per-sub-polyline phase reset" {
  // Two separate sub-polylines, each 4 long, dash [2, 2].
  // Each should start fresh with an "on" segment [0..2].
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (4.0, 0.0)],
    [(0.0, 10.0), (4.0, 10.0)],
  ]
  let result = dash_polylines(polylines, [2.0, 2.0], 0.0)
  inspect(result.length(), content="2")
  @debug.debug_inspect(result[0][0], content="(0, 0)")
  @debug.debug_inspect(result[0][1], content="(2, 0)")
  @debug.debug_inspect(result[1][0], content="(0, 10)")
  @debug.debug_inspect(result[1][1], content="(2, 10)")
}

///|
test "square cap extends stroke past endpoint" {
  // Thick horizontal line from (4, 4) to (12, 4), width 4.
  // With butt cap, pixel (2, 4) is NOT filled.
  // With square cap, pixel (2, 4) IS filled because the cap extends
  // half_w (=2) past the endpoint along the -x tangent.
  let polylines : Array[Array[(Double, Double)]] = [[(4.0, 4.0), (12.0, 4.0)]]
  let pixels_butt = FixedArray::make(16 * 8 * 4, b'\x00')
  stroke_polylines(
    pixels_butt,
    16,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    4.0,
    LineCap::Butt,
    LineJoin::Miter,
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  let pixels_square = FixedArray::make(16 * 8 * 4, b'\x00')
  stroke_polylines(
    pixels_square,
    16,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    4.0,
    LineCap::Square,
    LineJoin::Miter,
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  // Pixel (2, 4) alpha byte.
  let idx_left = (4 * 16 + 2) * 4 + 3
  inspect(pixels_butt[idx_left], content="b'\\x00'")
  inspect(pixels_square[idx_left] > b'\x00', content="true")
  // Pixel (13, 4) alpha byte.
  let idx_right = (4 * 16 + 13) * 4 + 3
  inspect(pixels_butt[idx_right], content="b'\\x00'")
  inspect(pixels_square[idx_right] > b'\x00', content="true")
}

///|
test "round cap is between butt and square in pixel extent" {
  let polylines : Array[Array[(Double, Double)]] = [[(4.0, 4.0), (12.0, 4.0)]]
  let caps = [LineCap::Butt, LineCap::Round, LineCap::Square]
  let counts : Array[Int] = [0, 0, 0]
  for ci in 0..<caps.length() {
    let pixels = FixedArray::make(16 * 8 * 4, b'\x00')
    stroke_polylines(
      pixels,
      16,
      8,
      polylines,
      FillStyle::Solid(Color::rgb(255, 255, 255)),
      4.0,
      caps[ci],
      LineJoin::Miter,
      Matrix2D::identity(),
      None,
      1.0,
      false,
    )
    let mut n = 0
    for i in 0..<(16 * 8) {
      if pixels[i * 4 + 3] > b'\x00' {
        n = n + 1
      }
    }
    counts[ci] = n
  }
  // Round cap should fill more pixels than butt but fewer than square.
  inspect(counts[1] > counts[0], content="true")
  inspect(counts[1] < counts[2], content="true")
}

///|
test "bevel join cuts the outer corner flat" {
  // 90-degree L-path. With miter (default), the outer corner has a sharp
  // point. With bevel, the outer corner is a flat cut with fewer pixels.
  let polylines : Array[Array[(Double, Double)]] = [
    [(4.0, 4.0), (12.0, 4.0), (12.0, 12.0)],
  ]
  let pixels_miter = FixedArray::make(16 * 16 * 4, b'\x00')
  stroke_polylines(
    pixels_miter,
    16,
    16,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    4.0,
    LineCap::Butt,
    LineJoin::Miter,
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  let pixels_bevel = FixedArray::make(16 * 16 * 4, b'\x00')
  stroke_polylines(
    pixels_bevel,
    16,
    16,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    4.0,
    LineCap::Butt,
    LineJoin::Bevel,
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  let mut miter_count = 0
  let mut bevel_count = 0
  for i in 0..<(16 * 16) {
    if pixels_miter[i * 4 + 3] > b'\x00' {
      miter_count = miter_count + 1
    }
    if pixels_bevel[i * 4 + 3] > b'\x00' {
      bevel_count = bevel_count + 1
    }
  }
  // Bevel cuts the outer corner, so bevel has fewer pixels than miter.
  inspect(bevel_count < miter_count, content="true")
}

///|
test "round join fills outer corner smoothly" {
  // L-path with a thicker stroke so the arc radius is large enough that the
  // outward bulge captures pixels the bevel chord misses. Round join should
  // produce MORE pixels than bevel (arc extends outward) but FEWER than
  // miter (sharp point extends further).
  // Sharp acute corner (135° turn) so the round-join arc covers a large
  // angular span (half-circle-ish) and its segments cross multiple
  // scanlines. A gentle 90° turn isn't enough: the arc's near-horizontal
  // segments fall inside a single scanline band and get dropped by
  // `build_edges`, so round and bevel end up byte-identical.
  let polylines : Array[Array[(Double, Double)]] = [
    [(4.0, 4.0), (20.0, 4.0), (4.0, 20.0)],
  ]
  let joins = [LineJoin::Miter, LineJoin::Round, LineJoin::Bevel]
  let counts : Array[Int] = [0, 0, 0]
  for ji in 0..<joins.length() {
    let pixels = FixedArray::make(24 * 24 * 4, b'\x00')
    stroke_polylines(
      pixels,
      24,
      24,
      polylines,
      FillStyle::Solid(Color::rgb(255, 255, 255)),
      6.0,
      LineCap::Butt,
      joins[ji],
      Matrix2D::identity(),
      None,
      1.0,
      true,
    )
    // Sum alpha (weighted coverage) so sub-pixel curvature differences
    // actually show up. Pixel-count comparisons are too coarse to
    // distinguish round from bevel at typical stroke widths.
    let mut n = 0
    for i in 0..<(24 * 24) {
      n = n + pixels[i * 4 + 3].to_int()
    }
    counts[ji] = n
  }
  // Expected ordering: bevel <= round <= miter.
  inspect(counts[1] >= counts[2], content="true")
  inspect(counts[1] <= counts[0], content="true")
  // Round should differ from bevel (proves arc is actually generated).
  inspect(counts[1] != counts[2], content="true")
}

///|
test "near-horizontal edge is not dropped" {
  // Triangle with all vertices between y=3 and y=4, so its edges are
  // sub-pixel in height. The edges (0, 3.1) -> (6, 3.9) and
  // (2, 3.8) -> (0, 3.1) both cross y = 3.5 (pixel row 3 center),
  // so at least one pixel on row 3 should be filled. (The vertices
  // are picked to be non-collinear so the triangle has non-zero area.)
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 3.1), (6.0, 3.9), (2.0, 3.8), (0.0, 3.1)],
  ]
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  let mut any_filled = false
  for x in 0..<8 {
    if pixels[(3 * 8 + x) * 4 + 3] > b'\x00' {
      any_filled = true
    }
  }
  inspect(any_filled, content="true")
}

///|
test "half-integer vertical edge fills correct rows" {
  // Rectangle from (2, 2.5) to (6, 4.5). Its vertical edges span
  // y=[2.5, 4.5). Scanline centers: row 2 center = 2.5 (boundary,
  // included in half-open [sy, ey)), row 3 center = 3.5 (interior),
  // row 4 center = 4.5 (upper boundary, excluded).
  // Expected: rows 2 and 3 filled, row 4 NOT filled.
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 2.5), (6.0, 2.5), (6.0, 4.5), (2.0, 4.5), (2.0, 2.5)],
  ]
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    false,
  )
  inspect(pixels[(2 * 8 + 3) * 4 + 3] > b'\x00', content="true")
  inspect(pixels[(3 * 8 + 3) * 4 + 3] > b'\x00', content="true")
  inspect(pixels[(4 * 8 + 3) * 4 + 3], content="b'\\x00'")
}

///|
test "fill_polylines_aa skips sub-rows outside true edge range" {
  // Rectangle 0.4 pixels tall: (2, 3.3) -> (6, 3.7). Its vertical edges
  // span sy=3.3, ey=3.7. Under the OLD integer-bound sub-row check,
  // sub-rows 3.125 and 3.875 would be marked active (they fall in
  // [y_top=3, y_bot=4) but OUTSIDE the true edge range [3.3, 3.7)).
  // That produces over-coverage.
  //
  // Under the fix (e.sy <= sample_y < e.ey), only sub-rows 3.375 and
  // 3.625 are active, so coverage is ~50% instead of ~100%.
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 3.3), (6.0, 3.3), (6.0, 3.7), (2.0, 3.7), (2.0, 3.3)],
  ]
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  fill_polylines(
    pixels,
    8,
    8,
    polylines,
    FillStyle::Solid(Color::rgb(255, 255, 255)),
    Matrix2D::identity(),
    None,
    1.0,
    true,
  )
  let center_alpha = pixels[(3 * 8 + 4) * 4 + 3].to_int()
  // Under OLD implementation: center_alpha ~= 255 (fully covered by
  // phantom sub-rows). Under fix: ~128 (2 of 4 sub-rows active).
  // Assert partial (between 0 and 200) — fails under OLD.
  inspect(center_alpha > 0, content="true")
  inspect(center_alpha < 200, content="true")
}

///|
test "rasterize_clip AA skips sub-rows outside true edge range" {
  let mask = ClipMask::new(8, 8)
  for i in 0..<mask.data.length() {
    mask.data[i] = b'\x00'
  }
  let polylines : Array[Array[(Double, Double)]] = [
    [(2.0, 3.3), (6.0, 3.3), (6.0, 3.7), (2.0, 3.7), (2.0, 3.3)],
  ]
  rasterize_clip(mask, polylines, true)
  let center = mask.data[3 * 8 + 4].to_int()
  inspect(center > 0, content="true")
  inspect(center < 200, content="true")
  // Row 4 must be empty — the rectangle is entirely above y=3.7.
  for x in 0..<8 {
    inspect(mask.data[4 * 8 + x], content="b'\\x00'")
  }
}
