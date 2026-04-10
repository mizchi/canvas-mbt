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
  inspect(ctx.state.transform.transform_point(1.0, 1.0), content="(4, 5)")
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
