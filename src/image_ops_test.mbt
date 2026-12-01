///|
test "draw_image nearest 2x2 -> 4x4" {
  let src : @image.ImageData = {
    width: 2,
    height: 2,
    data: b"\xff\x00\x00\xff\x00\xff\x00\xff\x00\x00\xff\xff\xff\xff\x00\xff",
  }
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.draw_image(src, 0.0, 0.0, scale=Some((2.0, 2.0)), smoothing=false)
  // top-left pixel should be red (255, 0, 0, 255)
  inspect(canvas.pixels[0], content="255")
  inspect(canvas.pixels[1], content="0")
  inspect(canvas.pixels[2], content="0")
  inspect(canvas.pixels[3], content="255")
  // bottom-right should be yellow
  let i = (3 * 4 + 3) * 4
  inspect(canvas.pixels[i], content="255")
  inspect(canvas.pixels[i + 1], content="255")
  inspect(canvas.pixels[i + 2], content="0")
}
