///|
test "bench: fill_rect 64x64 solid AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  b.bench(fn() {
    ctx.fill_rect(0.0, 0.0, 64.0, 64.0)
    b.keep(canvas.pixels[0])
  })
}

///|
test "bench: fill_rect 64x64 solid non-AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  b.bench(fn() {
    ctx.fill_rect(0.0, 0.0, 64.0, 64.0)
    b.keep(canvas.pixels[0])
  })
}

///|
test "bench: fill_circle r=30 AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 200, 0))
  let tau = 6.283185307179586
  b.bench(fn() {
    ctx.begin_path()
    ctx.arc(32.0, 32.0, 30.0, 0.0, tau)
    ctx.close_path()
    ctx.fill()
    b.keep(canvas.pixels[0])
  })
}

///|
test "bench: fill_rect 64x64 linear gradient AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  let gradient = @canvas.LinearGradient::new(0.0, 0.0, 64.0, 0.0, stops=[
    @canvas.ColorStop::new(0.0, @canvas.Color::rgb(255, 0, 0)),
    @canvas.ColorStop::new(1.0, @canvas.Color::rgb(0, 0, 255)),
  ])
  ctx.set_fill_style_of(@canvas.FillStyle::linear(gradient))
  b.bench(fn() {
    ctx.fill_rect(0.0, 0.0, 64.0, 64.0)
    b.keep(canvas.pixels[0])
  })
}

///|
test "bench: stroke rect 64x64 AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(2.0)
  b.bench(fn() {
    ctx.stroke_rect(2.0, 2.0, 60.0, 60.0)
    b.keep(canvas.pixels[0])
  })
}

///|
test "bench: blend_over 64x64" (b : @bench.T) {
  let pixels = FixedArray::make(64 * 64 * 4, b'\x00')
  let color = @canvas.Color::rgb(255, 0, 0)
  b.bench(fn() {
    for i in 0..<(64 * 64) {
      @canvas.blend_over(pixels, i * 4, color, 256, 1.0)
    }
    b.keep(pixels[0])
  })
}

///|
test "bench: blend_over 64x64 partial coverage" (b : @bench.T) {
  let pixels = FixedArray::make(64 * 64 * 4, b'\x00')
  let color = @canvas.Color::rgb(255, 0, 0)
  b.bench(fn() {
    for i in 0..<(64 * 64) {
      @canvas.blend_over(pixels, i * 4, color, 128, 0.8)
    }
    b.keep(pixels[0])
  })
}

///|
test "bench: round_rect fill 64x64 AA" (b : @bench.T) {
  let canvas = @canvas.Canvas::new(64, 64, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(128, 0, 255))
  b.bench(fn() {
    ctx.begin_path()
    ctx.round_rect(4.0, 4.0, 56.0, 56.0, [8.0])
    ctx.close_path()
    ctx.fill()
    b.keep(canvas.pixels[0])
  })
}
