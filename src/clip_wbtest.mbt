///|
test "ClipMask::new defaults to fully visible" {
  let m = ClipMask::new(4, 4)
  inspect(m.width, content="4")
  inspect(m.height, content="4")
  inspect(m.data.length(), content="16")
  inspect(m.data[0], content="255")
  inspect(m.data[15], content="255")
}

///|
test "ClipMask::clone is independent" {
  let m = ClipMask::new(2, 2)
  m.data[0] = b'\x80'
  let c = m.clone()
  m.data[0] = b'\x00'
  inspect(c.data[0], content="128")
  inspect(m.data[0], content="0")
}

///|
test "intersect_clip multiplies pixel-wise" {
  let a = ClipMask::new(2, 2)
  let b = ClipMask::new(2, 2)
  a.data[0] = b'\xFF'
  b.data[0] = b'\xFF'
  a.data[1] = b'\xFF'
  b.data[1] = b'\x80'
  a.data[2] = b'\x80'
  b.data[2] = b'\x80'
  a.data[3] = b'\x00'
  b.data[3] = b'\xFF'
  intersect_clip(a, b)
  // 255 * 255 / 255 = 255
  inspect(a.data[0], content="255")
  // 255 * 128 / 255 = 128
  inspect(a.data[1], content="128")
  // 128 * 128 / 255 = 64 (0x40)
  inspect(a.data[2], content="64")
  // 0 * anything = 0
  inspect(a.data[3], content="0")
}
