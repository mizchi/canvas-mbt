///|
test "blend red opaque over transparent" {
  let pixels = FixedArray::make(4, b'\x00')
  blend_over(pixels, 0, Color::rgb(255, 0, 0), 256, 1.0)
  inspect(pixels[0], content="b'\\xFF'")
  inspect(pixels[1], content="b'\\x00'")
  inspect(pixels[2], content="b'\\x00'")
  inspect(pixels[3], content="b'\\xFF'")
}

///|
test "blend zero coverage is noop" {
  let pixels = FixedArray::make(4, b'\x00')
  pixels[0] = b'\x10'
  blend_over(pixels, 0, Color::rgb(255, 0, 0), 0, 1.0)
  inspect(pixels[0], content="b'\\x10'")
}

///|
test "blend half alpha half coverage" {
  let pixels = FixedArray::make(4, b'\x00')
  blend_over(pixels, 0, Color::rgba(200, 100, 50, 0.5), 128, 1.0)
  // src_a = 0.5 * 128/256 = 0.25
  // dst alpha is 0 so out_a = 0.25, and pixels[3] = round(0.25 * 255) = 64 = 0x40.
  inspect(pixels[3], content="b'\\x40'")
}
