///|
test "Canvas::new allocates framebuffer" {
  let c = @canvas.Canvas::new(4, 4)
  inspect(c.width, content="4")
  inspect(c.height, content="4")
  // 4*4*4 = 64 bytes, all zero.
  let data = c.to_image_data().data
  inspect(data.length(), content="64")
  inspect(data[0], content="b'\\x00'")
}

///|
test "Canvas::clear zeroes the buffer" {
  let c = @canvas.Canvas::new(2, 2)
  c.pixels[0] = b'\xFF'
  c.clear()
  inspect(c.pixels[0], content="b'\\x00'")
}

///|
test "fill_rect writes red pixels" {
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(1.0, 1.0, 2.0, 2.0)
  // center pixel (2, 2)
  let px = canvas.pixels
  inspect(
    px[(2 * 4 + 2) * 4],
    content=(
      #|b'\xFF'
    ),
  )
  inspect(
    px[(2 * 4 + 2) * 4 + 3],
    content=(
      #|b'\xFF'
    ),
  )
  // corner pixel (0, 0) untouched
  inspect(px[0], content="b'\\x00'")
}

///|
test "clear_rect zeroes a region" {
  let canvas = @canvas.Canvas::new(2, 2)
  // Pre-fill canvas with opaque white.
  for i in 0..<(2 * 2) {
    canvas.pixels[i * 4] = b'\xFF'
    canvas.pixels[i * 4 + 1] = b'\xFF'
    canvas.pixels[i * 4 + 2] = b'\xFF'
    canvas.pixels[i * 4 + 3] = b'\xFF'
  }
  let ctx = canvas.context()
  ctx.clear_rect(0.0, 0.0, 1.0, 1.0)
  inspect(canvas.pixels[0], content="b'\\x00'")
  inspect(canvas.pixels[3], content="b'\\x00'")
  inspect(
    canvas.pixels[(1 * 2 + 1) * 4],
    content=(
      #|b'\xFF'
    ),
  )
}

///|
test "begin_path + line_to + fill renders a triangle" {
  let canvas = @canvas.Canvas::new(8, 8, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(0, 0, 255))
  ctx.begin_path()
  ctx.move_to(0.0, 0.0)
  ctx.line_to(8.0, 0.0)
  ctx.line_to(0.0, 8.0)
  ctx.close_path()
  ctx.fill()
  // (0,0) filled (blue) — check blue channel
  inspect(canvas.pixels[2], content="b'\\xFF'")
  // (7,7) not filled
  inspect(canvas.pixels[(7 * 8 + 7) * 4 + 3], content="b'\\x00'")
}

///|
test "fill_rect with linear gradient via set_fill_style_of" {
  let canvas = @canvas.Canvas::new(8, 4, antialias=false)
  let ctx = canvas.context()
  let gradient = @canvas.LinearGradient::new(0.0, 0.0, 8.0, 0.0, stops=[
    @canvas.ColorStop::new(0.0, @canvas.Color::rgb(255, 0, 0)),
    @canvas.ColorStop::new(1.0, @canvas.Color::rgb(0, 0, 255)),
  ])
  ctx.set_fill_style_of(@canvas.FillStyle::linear(gradient))
  ctx.fill_rect(0.0, 0.0, 8.0, 4.0)
  // Left column dominated by red, right column dominated by blue.
  inspect(canvas.pixels[0] > b'\x80', content="true")
  inspect(canvas.pixels[2] < b'\x80', content="true")
  let right = (0 * 8 + 7) * 4
  inspect(canvas.pixels[right] < b'\x80', content="true")
  inspect(canvas.pixels[right + 2] > b'\x80', content="true")
}

///|
test "existing set_fill_style with Color still works" {
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(10, 20, 30))
  ctx.fill_rect(0.0, 0.0, 4.0, 4.0)
  inspect(
    canvas.pixels[0],
    content=(
      #|b'\x0A'
    ),
  )
  inspect(canvas.pixels[1], content="b'\\x14'")
  inspect(
    canvas.pixels[2],
    content=(
      #|b'\x1E'
    ),
  )
}

///|
test "clip restricts fill_rect to clipped region" {
  let canvas = @canvas.Canvas::new(8, 8, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  // Clip to a 4x4 area at (2, 2).
  ctx.begin_path()
  ctx.rect(2.0, 2.0, 4.0, 4.0)
  ctx.clip()
  // Fill the whole canvas.
  ctx.fill_rect(0.0, 0.0, 8.0, 8.0)
  // Inside the clip — red.
  inspect(
    canvas.pixels[(3 * 8 + 3) * 4],
    content=(
      #|b'\xFF'
    ),
  )
  // Outside the clip — untouched (black, alpha 0).
  inspect(canvas.pixels[(0 * 8 + 0) * 4 + 3], content="b'\\x00'")
  inspect(canvas.pixels[(7 * 8 + 7) * 4 + 3], content="b'\\x00'")
}

///|
test "save + restore rolls back clip" {
  let canvas = @canvas.Canvas::new(8, 8, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(0, 255, 0))
  ctx.save()
  ctx.begin_path()
  ctx.rect(2.0, 2.0, 4.0, 4.0)
  ctx.clip()
  // Red fill is restricted to the 4x4 clip.
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(0.0, 0.0, 8.0, 8.0)
  ctx.restore()
  // Clip is gone, green fill covers everything (including the red area,
  // so the red is overwritten).
  ctx.set_fill_style(@canvas.Color::rgb(0, 255, 0))
  ctx.fill_rect(0.0, 0.0, 8.0, 8.0)
  // Corner (0, 0) is now green.
  inspect(
    canvas.pixels[0 + 1],
    content=(
      #|b'\xFF'
    ),
  )
  // Previously-clipped center (3, 3) is also green now.
  inspect(
    canvas.pixels[(3 * 8 + 3) * 4 + 1],
    content=(
      #|b'\xFF'
    ),
  )
}

///|
test "clear_rect bypasses clip" {
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 255, 255))
  ctx.fill_rect(0.0, 0.0, 4.0, 4.0)
  // All white.
  ctx.begin_path()
  ctx.rect(1.0, 1.0, 2.0, 2.0)
  ctx.clip()
  // Clear the full canvas — should zero everything, not just the clip region.
  ctx.clear_rect(0.0, 0.0, 4.0, 4.0)
  // Corner (0, 0) outside the clip — should be 0 (cleared despite clip).
  inspect(canvas.pixels[0], content="b'\\x00'")
  // Clip center (1, 1) — should also be 0.
  inspect(canvas.pixels[(1 * 4 + 1) * 4], content="b'\\x00'")
}

///|
test "set_line_dash stores pattern" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 3.0])
  inspect(ctx.state.line_dash.length(), content="2")
  inspect(ctx.state.line_dash[0], content="5")
  inspect(ctx.state.line_dash[1], content="3")
}

///|
test "set_line_dash doubles odd-length patterns" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 10.0, 15.0])
  inspect(ctx.state.line_dash.length(), content="6")
  inspect(ctx.state.line_dash[0], content="5")
  inspect(ctx.state.line_dash[1], content="10")
  inspect(ctx.state.line_dash[2], content="15")
  inspect(ctx.state.line_dash[3], content="5")
  inspect(ctx.state.line_dash[4], content="10")
  inspect(ctx.state.line_dash[5], content="15")
}

///|
test "set_line_dash with empty resets to solid" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_dash([5.0, 3.0])
  ctx.set_line_dash([])
  inspect(ctx.state.line_dash.length(), content="0")
}

///|
test "dashed stroke has fewer opaque pixels than solid" {
  // Solid line reference.
  let solid = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_s = solid.context()
  ctx_s.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_s.set_line_width(1.0)
  ctx_s.begin_path()
  ctx_s.move_to(0.0, 2.0)
  ctx_s.line_to(16.0, 2.0)
  ctx_s.stroke()
  let mut solid_pixels = 0
  for i in 0..<(16 * 4) {
    if solid.pixels[i * 4 + 3] > b'\x00' {
      solid_pixels = solid_pixels + 1
    }
  }
  // Dashed line at the same geometry.
  let dashed = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_d = dashed.context()
  ctx_d.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_d.set_line_width(1.0)
  ctx_d.set_line_dash([2.0, 2.0])
  ctx_d.begin_path()
  ctx_d.move_to(0.0, 2.0)
  ctx_d.line_to(16.0, 2.0)
  ctx_d.stroke()
  let mut dashed_pixels = 0
  for i in 0..<(16 * 4) {
    if dashed.pixels[i * 4 + 3] > b'\x00' {
      dashed_pixels = dashed_pixels + 1
    }
  }
  inspect(dashed_pixels < solid_pixels, content="true")
  inspect(dashed_pixels > 0, content="true")
}

///|
test "set_line_dash empty restores solid" {
  // Reference: pure solid stroke.
  let a = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_a = a.context()
  ctx_a.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_a.set_line_width(1.0)
  ctx_a.begin_path()
  ctx_a.move_to(0.0, 2.0)
  ctx_a.line_to(16.0, 2.0)
  ctx_a.stroke()
  // Dashed then reset then stroke — should match reference.
  let b = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx_b = b.context()
  ctx_b.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx_b.set_line_width(1.0)
  ctx_b.set_line_dash([2.0, 2.0])
  ctx_b.set_line_dash([])
  ctx_b.begin_path()
  ctx_b.move_to(0.0, 2.0)
  ctx_b.line_to(16.0, 2.0)
  ctx_b.stroke()
  let mut equal = true
  for i in 0..<(16 * 4 * 4) {
    if a.pixels[i] != b.pixels[i] {
      equal = false
    }
  }
  inspect(equal, content="true")
}

///|
test "save + restore rolls back line_dash" {
  let canvas = @canvas.Canvas::new(16, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(255, 0, 0))
  ctx.set_line_width(1.0)
  ctx.save()
  ctx.set_line_dash([2.0, 2.0])
  ctx.restore()
  inspect(ctx.state.line_dash.length(), content="0")
}

///|
test "set_line_cap stores value and save/restore rolls back" {
  let canvas = @canvas.Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.save()
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.set_line_join(@canvas.LineJoin::Round)
  inspect(ctx.state.line_cap, content="Round")
  inspect(ctx.state.line_join, content="Round")
  ctx.restore()
  inspect(ctx.state.line_cap, content="Butt")
  inspect(ctx.state.line_join, content="Miter")
}

///|
test "round cap context produces more pixels than butt" {
  // Use aa=true and line_width=6 so round cap extends measurably past butt.
  let butt_canvas = @canvas.Canvas::new(24, 12, antialias=true)
  let ctx_b = butt_canvas.context()
  ctx_b.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_b.set_line_width(6.0)
  ctx_b.set_line_cap(@canvas.LineCap::Butt)
  ctx_b.begin_path()
  ctx_b.move_to(6.0, 6.0)
  ctx_b.line_to(18.0, 6.0)
  ctx_b.stroke()
  let round_canvas = @canvas.Canvas::new(24, 12, antialias=true)
  let ctx_r = round_canvas.context()
  ctx_r.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_r.set_line_width(6.0)
  ctx_r.set_line_cap(@canvas.LineCap::Round)
  ctx_r.begin_path()
  ctx_r.move_to(6.0, 6.0)
  ctx_r.line_to(18.0, 6.0)
  ctx_r.stroke()
  // Sum alpha bytes — round cap should contribute measurably more alpha
  // (the semicircle ends) than butt.
  let mut butt_alpha = 0
  let mut round_alpha = 0
  for i in 0..<(24 * 12) {
    butt_alpha = butt_alpha + butt_canvas.pixels[i * 4 + 3].to_int()
    round_alpha = round_alpha + round_canvas.pixels[i * 4 + 3].to_int()
  }
  inspect(round_alpha > butt_alpha, content="true")
}

///|
test "round join context differs from miter on L-path" {
  // Use a 135-degree turn and aa=true for measurable round/miter divergence.
  let miter_canvas = @canvas.Canvas::new(24, 24, antialias=true)
  let ctx_m = miter_canvas.context()
  ctx_m.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_m.set_line_width(6.0)
  ctx_m.set_line_join(@canvas.LineJoin::Miter)
  ctx_m.begin_path()
  ctx_m.move_to(4.0, 4.0)
  ctx_m.line_to(20.0, 4.0)
  ctx_m.line_to(4.0, 20.0)
  ctx_m.stroke()
  let round_canvas = @canvas.Canvas::new(24, 24, antialias=true)
  let ctx_r = round_canvas.context()
  ctx_r.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx_r.set_line_width(6.0)
  ctx_r.set_line_join(@canvas.LineJoin::Round)
  ctx_r.begin_path()
  ctx_r.move_to(4.0, 4.0)
  ctx_r.line_to(20.0, 4.0)
  ctx_r.line_to(4.0, 20.0)
  ctx_r.stroke()
  // Canvas byte-equality check: they should NOT be byte-equal because
  // round join produces a different polygon at the corner.
  let mut equal = true
  for i in 0..<(24 * 24 * 4) {
    if miter_canvas.pixels[i] != round_canvas.pixels[i] {
      equal = false
    }
  }
  inspect(equal, content="false")
}
