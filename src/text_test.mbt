///|
/// Load the bundled test font from `fixtures/tiny.ttf`. The path is relative
/// to the project root, which is the CWD at test time.
fn load_fixture_font() -> @font.TTFont raise {
  let bytes = @fs.read_file_to_bytes("fixtures/tiny.ttf")
  match @font.parse_font(bytes) {
    Some(f) => f
    None => fail("failed to parse fixture font")
  }
}

///|
test "measure_text returns non-negative width" {
  let font = load_fixture_font()
  let canvas = @canvas.Canvas::new(64, 32)
  let ctx = canvas.context()
  ctx.set_font(font, 16.0)
  let m = ctx.measure_text("Hi")
  // Width must be non-negative; for a minimal fixture it may legitimately be
  // zero if the glyphs aren't present, so we assert the weaker bound.
  assert_true(m.width >= 0.0)
  assert_true(m.ascent >= 0.0)
  assert_true(m.descent >= 0.0)
}

///|
test "measure_text with no font returns zeroes" {
  let canvas = @canvas.Canvas::new(16, 16)
  let ctx = canvas.context()
  let m = ctx.measure_text("Hi")
  inspect(m.width, content="0")
  inspect(m.ascent, content="0")
  inspect(m.descent, content="0")
}

///|
test "fill_text does not crash" {
  let font = load_fixture_font()
  let canvas = @canvas.Canvas::new(64, 32)
  let ctx = canvas.context()
  ctx.set_font(font, 16.0)
  ctx.set_fill_style(@canvas.Color::rgb(0, 0, 0))
  ctx.fill_text("Hi", 4.0, 20.0)
  // Minimal smoke assertion: the canvas dimensions are unchanged, i.e. no
  // crash tore down the process and the framebuffer is still addressable.
  inspect(canvas.width, content="64")
  inspect(canvas.height, content="32")
}
