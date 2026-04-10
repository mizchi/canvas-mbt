///|
test "Color rgb constructs 0..255" {
  let c = Color::rgb(10, 20, 30)
  inspect(c.r, content="10")
  inspect(c.g, content="20")
  inspect(c.b, content="30")
  inspect(c.a, content="1")
}

///|
test "Color rgba stores alpha" {
  let c = Color::rgba(0, 0, 0, 0.5)
  inspect(c.a, content="0.5")
}

///|
test "Color black / white / transparent" {
  inspect(
    Color::black(),
    content=(
      #|Color { r: 0, g: 0, b: 0, a: 1 }
    ),
  )
  inspect(
    Color::white(),
    content=(
      #|Color { r: 255, g: 255, b: 255, a: 1 }
    ),
  )
  inspect(
    Color::transparent(),
    content=(
      #|Color { r: 0, g: 0, b: 0, a: 0 }
    ),
  )
}

///|
test "Color parse #rgb" {
  inspect(
    Color::parse("#abc"),
    content="Color { r: 170, g: 187, b: 204, a: 1 }",
  )
}

///|
test "Color parse #rrggbb" {
  inspect(
    Color::parse("#ff0080"),
    content="Color { r: 255, g: 0, b: 128, a: 1 }",
  )
}

///|
test "Color parse #rrggbbaa" {
  inspect(
    Color::parse("#11223344"),
    content="Color { r: 17, g: 34, b: 51, a: 0.26666666666666666 }",
  )
}

///|
test "Color parse #rgba short" {
  inspect(
    Color::parse("#f00a"),
    content="Color { r: 255, g: 0, b: 0, a: 0.6666666666666666 }",
  )
}

///|
test "Color parse rgb" {
  inspect(
    Color::parse("rgb(10,20,30)"),
    content="Color { r: 10, g: 20, b: 30, a: 1 }",
  )
}

///|
test "Color parse rgba with spaces" {
  inspect(
    Color::parse("rgba( 1 , 2 , 3 , 0.25 )"),
    content="Color { r: 1, g: 2, b: 3, a: 0.25 }",
  )
}

///|
test "Color parse named black" {
  inspect(Color::parse("black"), content="Color { r: 0, g: 0, b: 0, a: 1 }")
}

///|
test "Color parse named transparent" {
  inspect(
    Color::parse("transparent"),
    content="Color { r: 0, g: 0, b: 0, a: 0 }",
  )
}

///|
test "Color parse named red" {
  inspect(Color::parse("red"), content="Color { r: 255, g: 0, b: 0, a: 1 }")
}
