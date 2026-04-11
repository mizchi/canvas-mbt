///|
test "ClipMask::new defaults to fully visible" {
  let m = ClipMask::new(4, 4)
  inspect(m.width, content="4")
  inspect(m.height, content="4")
  inspect(m.data.length(), content="16")
  inspect(
    m.data[0],
    content=(
      #|b'\xFF'
    ),
  )
  inspect(
    m.data[15],
    content=(
      #|b'\xFF'
    ),
  )
}

///|
test "ClipMask::clone is independent" {
  let m = ClipMask::new(2, 2)
  m.data[0] = b'\x80'
  let c = m.clone()
  m.data[0] = b'\x00'
  inspect(c.data[0], content="b'\\x80'")
  inspect(m.data[0], content="b'\\x00'")
}
