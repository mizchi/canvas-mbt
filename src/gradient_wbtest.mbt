///|
test "ColorStop construction" {
  let s : ColorStop = { offset: 0.5, color: Color::rgb(10, 20, 30), }
  inspect(
    s,
    content="ColorStop { offset: 0.5, color: Color { r: 10, g: 20, b: 30, a: 1 } }",
  )
}

///|
test "LinearGradient exposes fields" {
  let g = LinearGradient::new(0.0, 0.0, 10.0, 0.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ])
  inspect(g.x0, content="0")
  inspect(g.x1, content="10")
  inspect(g.stops.length(), content="2")
}

///|
test "FillStyle variants Show" {
  let solid : FillStyle = FillStyle::Solid(Color::black())
  inspect(solid, content="Solid(Color { r: 0, g: 0, b: 0, a: 1 })")
}

///|
test "LinearGradient::new sorts stops by offset" {
  let g = LinearGradient::new(0.0, 0.0, 10.0, 0.0, stops=[
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 0.5, color: Color::rgb(0, 255, 0), },
  ])
  inspect(g.stops[0].offset, content="0")
  inspect(g.stops[1].offset, content="0.5")
  inspect(g.stops[2].offset, content="1")
}

///|
test "interp_stops exact endpoints" {
  let stops = [
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ]
  inspect(
    interp_stops(stops, 0.0),
    content="Color { r: 255, g: 0, b: 0, a: 1 }",
  )
  inspect(
    interp_stops(stops, 1.0),
    content="Color { r: 0, g: 0, b: 255, a: 1 }",
  )
}

///|
test "interp_stops midpoint" {
  let stops = [
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ]
  inspect(
    interp_stops(stops, 0.5),
    content="Color { r: 128, g: 0, b: 128, a: 1 }",
  )
}

///|
test "interp_stops clamp out of range" {
  let stops = [
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ]
  inspect(
    interp_stops(stops, -0.5),
    content="Color { r: 255, g: 0, b: 0, a: 1 }",
  )
  inspect(
    interp_stops(stops, 1.5),
    content="Color { r: 0, g: 0, b: 255, a: 1 }",
  )
}

///|
test "interp_stops single-stop fallback" {
  let stops = [{ offset: 0.5, color: Color::rgb(10, 20, 30), }]
  inspect(
    interp_stops(stops, 0.0),
    content="Color { r: 10, g: 20, b: 30, a: 1 }",
  )
  inspect(
    interp_stops(stops, 1.0),
    content="Color { r: 10, g: 20, b: 30, a: 1 }",
  )
}

///|
test "sample_linear along the axis" {
  let g = LinearGradient::new(0.0, 0.0, 10.0, 0.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ])
  inspect(
    sample_linear(g, 0.0, 0.0),
    content="Color { r: 255, g: 0, b: 0, a: 1 }",
  )
  inspect(
    sample_linear(g, 10.0, 0.0),
    content="Color { r: 0, g: 0, b: 255, a: 1 }",
  )
  inspect(
    sample_linear(g, 5.0, 0.0),
    content="Color { r: 128, g: 0, b: 128, a: 1 }",
  )
}

///|
test "sample_linear projects perpendicular component" {
  let g = LinearGradient::new(0.0, 0.0, 10.0, 0.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ])
  // y varies but only x contributes to t since gradient axis is (10, 0).
  inspect(
    sample_linear(g, 5.0, 99.0),
    content="Color { r: 128, g: 0, b: 128, a: 1 }",
  )
}

///|
test "sample_linear degenerate zero-length" {
  let g = LinearGradient::new(3.0, 3.0, 3.0, 3.0, stops=[
    { offset: 0.0, color: Color::rgb(10, 20, 30), },
    { offset: 1.0, color: Color::rgb(40, 50, 60), },
  ])
  inspect(
    sample_linear(g, 0.0, 0.0),
    content="Color { r: 10, g: 20, b: 30, a: 1 }",
  )
}

///|
test "sample_radial center of concentric" {
  // Concentric circles (dr != 0): center at (4, 4), r from 0 to 4.
  let g = RadialGradient::new(4.0, 4.0, 0.0, 4.0, 4.0, 4.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 255, 255), },
    { offset: 1.0, color: Color::rgb(0, 0, 0), },
  ])
  inspect(
    sample_radial(g, 4.0, 4.0),
    content="Color { r: 255, g: 255, b: 255, a: 1 }",
  )
  // Distance 4 from center -> outer color.
  inspect(
    sample_radial(g, 8.0, 4.0),
    content="Color { r: 0, g: 0, b: 0, a: 1 }",
  )
}

///|
test "sample_radial concentric midpoint" {
  let g = RadialGradient::new(0.0, 0.0, 0.0, 0.0, 0.0, 10.0, stops=[
    { offset: 0.0, color: Color::rgb(255, 0, 0), },
    { offset: 1.0, color: Color::rgb(0, 0, 255), },
  ])
  // Distance 5 -> t = 0.5
  inspect(
    sample_radial(g, 5.0, 0.0),
    content="Color { r: 128, g: 0, b: 128, a: 1 }",
  )
}
