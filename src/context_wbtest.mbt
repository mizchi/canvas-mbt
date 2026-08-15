///|
test "save + restore returns to previous state" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_width(2.5)
  ctx.save()
  ctx.set_line_width(7.0)
  inspect(ctx.state.line_width, content="7")
  ctx.restore()
  inspect(ctx.state.line_width, content="2.5")
}

///|
test "restore without save is a no-op" {
  let canvas = Canvas::new(2, 2)
  let ctx = canvas.context()
  ctx.restore()
  inspect(ctx.state.line_width, content="1")
}

///|
test "translate composes with scale" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.translate(2.0, 3.0)
  ctx.scale(2.0, 2.0)
  @debug.debug_inspect(
    ctx.state.transform.transform_point(1.0, 1.0),
    content="(4, 5)",
  )
}

///|
test "reset_transform returns identity" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.translate(5.0, 6.0)
  ctx.reset_transform()
  inspect(
    ctx.state.transform,
    content="Matrix2D { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }",
  )
}

///|
test "Context::ellipse delegates to current_path" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  let tau = 6.283185307179586
  ctx.begin_path()
  ctx.ellipse(2.0, 2.0, 1.0, 0.5, 0.0, 0.0, tau)
  let p = Path2D::new()
  p.ellipse(2.0, 2.0, 1.0, 0.5, 0.0, 0.0, tau)
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::arc_to delegates to current_path" {
  let canvas = Canvas::new(16, 16)
  let ctx = canvas.context()
  ctx.begin_path()
  ctx.move_to(0.0, 10.0)
  ctx.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  let p = Path2D::new()
  p.move_to(0.0, 10.0)
  p.arc_to(0.0, 0.0, 10.0, 0.0, 5.0)
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::round_rect delegates to current_path" {
  let canvas = Canvas::new(16, 16)
  let ctx = canvas.context()
  ctx.begin_path()
  ctx.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  let p = Path2D::new()
  p.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  inspect(
    ctx.current_path.commands.length() == p.commands.length(),
    content="true",
  )
  for i in 0..<p.commands.length() {
    inspect(ctx.current_path.commands[i] == p.commands[i], content="true")
  }
}

///|
test "Context::round_rect_uniform equals round_rect with [r]" {
  let c1 = Canvas::new(16, 16)
  let ctx1 = c1.context()
  ctx1.begin_path()
  ctx1.round_rect_uniform(2.0, 2.0, 12.0, 12.0, 3.0)
  let c2 = Canvas::new(16, 16)
  let ctx2 = c2.context()
  ctx2.begin_path()
  ctx2.round_rect(2.0, 2.0, 12.0, 12.0, [3.0])
  inspect(
    ctx1.current_path.commands.length() == ctx2.current_path.commands.length(),
    content="true",
  )
  for i in 0..<ctx1.current_path.commands.length() {
    inspect(
      ctx1.current_path.commands[i] == ctx2.current_path.commands[i],
      content="true",
    )
  }
}

///|
test "glyph_cache is accessible on Context" {
  let canvas = Canvas::new(16, 16)
  let ctx = canvas.context()
  inspect(ctx.glyph_cache.length(), content="0")
}
