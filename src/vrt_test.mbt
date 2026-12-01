///|
/// Convert an `@image.ImageData` (RGBA8 packed bytes) to a
/// `@pixelmatch.Image` (one `Int` per channel).
fn image_data_to_pm(img : @image.ImageData) -> @pixelmatch.Image {
  let n = img.width * img.height * 4
  let data : FixedArray[Int32] = FixedArray::make(n, 0)
  for i in 0..<n {
    data[i] = img.data[i].to_int()
  }
  { width: img.width, height: img.height, data, }
}

///|
/// Compares the canvas to a golden PNG at `fixtures/golden/<name>.png`.
/// If the env var `VRT_UPDATE=1` is set, writes the canvas as the new
/// golden instead of comparing.
///
/// `tolerance` is the maximum allowed different-pixel count (default 0).
fn assert_matches_golden(
  canvas : @canvas.Canvas,
  name : String,
  tolerance~ : Int32 = 0,
) -> Unit raise {
  let golden_path = "fixtures/golden/" + name + ".png"
  let rendered_img = canvas.to_image_data()
  match @env.get_env_var("VRT_UPDATE") {
    Some("1") | Some("true") => {
      let png_bytes = @image.encode_png(rendered_img)
      @fs.write_bytes_to_file(golden_path, png_bytes)
      return
    }
    _ => ()
  }
  let golden_bytes = @fs.read_file_to_bytes(golden_path)
  let golden_img = @image.decode_png(golden_bytes)
  if golden_img.width != rendered_img.width ||
    golden_img.height != rendered_img.height {
    fail(
      "Golden size mismatch for " +
      name +
      ": rendered=" +
      rendered_img.width.to_string() +
      "x" +
      rendered_img.height.to_string() +
      ", golden=" +
      golden_img.width.to_string() +
      "x" +
      golden_img.height.to_string(),
    )
  }
  let a = image_data_to_pm(rendered_img)
  let b = image_data_to_pm(golden_img)
  let diff = @pixelmatch.pixelmatch(a, b, None, @pixelmatch.Options::default())
  if diff > tolerance {
    fail(
      "VRT diff for " +
      name +
      ": " +
      diff.to_string() +
      " pixels differ (tolerance=" +
      tolerance.to_string() +
      ")",
    )
  }
}

///|
fn scene_rect_red() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(8, 8, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(1.0, 1.0, 6.0, 6.0)
  canvas
}

///|
test "VRT rect_red" {
  assert_matches_golden(scene_rect_red(), "rect_red")
}

///|
fn scene_aa_triangle() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(0, 128, 255))
  ctx.begin_path()
  ctx.move_to(2.0, 2.0)
  ctx.line_to(14.0, 4.0)
  ctx.line_to(4.0, 14.0)
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT aa_triangle" {
  assert_matches_golden(scene_aa_triangle(), "aa_triangle")
}

///|
fn scene_stroke_line() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(2.0)
  ctx.begin_path()
  ctx.move_to(2.0, 8.0)
  ctx.line_to(14.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT stroke_line" {
  assert_matches_golden(scene_stroke_line(), "stroke_line")
}

///|
fn scene_arc_circle() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 200, 0))
  ctx.begin_path()
  ctx.arc(8.0, 8.0, 5.0, 0.0, 2.0 * @math.PI)
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT arc_circle" {
  assert_matches_golden(scene_arc_circle(), "arc_circle")
}

///|
fn scene_linear_horizontal() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  let gradient = @canvas.LinearGradient::new(0.0, 0.0, 16.0, 0.0, stops=[
    @canvas.ColorStop::new(0.0, @canvas.Color::rgb(255, 0, 0)),
    @canvas.ColorStop::new(0.33, @canvas.Color::rgb(255, 255, 0)),
    @canvas.ColorStop::new(0.66, @canvas.Color::rgb(0, 255, 255)),
    @canvas.ColorStop::new(1.0, @canvas.Color::rgb(0, 0, 255)),
  ])
  ctx.set_fill_style_of(@canvas.FillStyle::linear(gradient))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  canvas
}

///|
test "VRT linear_horizontal" {
  assert_matches_golden(scene_linear_horizontal(), "linear_horizontal")
}

///|
fn scene_radial_center() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  let gradient = @canvas.RadialGradient::new(8.0, 8.0, 0.0, 8.0, 8.0, 8.0, stops=[
    @canvas.ColorStop::new(0.0, @canvas.Color::rgb(255, 255, 255)),
    @canvas.ColorStop::new(1.0, @canvas.Color::rgb(0, 0, 0)),
  ])
  ctx.set_fill_style_of(@canvas.FillStyle::radial(gradient))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  canvas
}

///|
test "VRT radial_center" {
  assert_matches_golden(scene_radial_center(), "radial_center")
}

///|
fn scene_linear_rotated() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.translate(8.0, 8.0)
  ctx.rotate(0.7853981633974483) // pi/4
  ctx.translate(-8.0, -8.0)
  let gradient = @canvas.LinearGradient::new(0.0, 0.0, 16.0, 0.0, stops=[
    @canvas.ColorStop::new(0.0, @canvas.Color::rgb(255, 0, 0)),
    @canvas.ColorStop::new(1.0, @canvas.Color::rgb(0, 255, 0)),
  ])
  ctx.set_fill_style_of(@canvas.FillStyle::linear(gradient))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  canvas
}

///|
test "VRT linear_rotated" {
  assert_matches_golden(scene_linear_rotated(), "linear_rotated")
}

///|
fn scene_rounded_rect_clip() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  // Build a rounded-rect clip: 4 corners are quarter-arcs with radius 6.
  // Rect covers (2, 2) to (30, 30), so 28x28 inner.
  let r = 6.0
  let x0 = 2.0
  let y0 = 2.0
  let x1 = 30.0
  let y1 = 30.0
  let half_pi = 1.5707963267948966
  let pi = 3.141592653589793
  ctx.begin_path()
  ctx.move_to(x0 + r, y0)
  ctx.line_to(x1 - r, y0)
  ctx.arc(x1 - r, y0 + r, r, -half_pi, 0.0)
  ctx.line_to(x1, y1 - r)
  ctx.arc(x1 - r, y1 - r, r, 0.0, half_pi)
  ctx.line_to(x0 + r, y1)
  ctx.arc(x0 + r, y1 - r, r, half_pi, pi)
  ctx.line_to(x0, y0 + r)
  ctx.arc(x0 + r, y0 + r, r, pi, pi + half_pi)
  ctx.close_path()
  ctx.clip()
  // Fill the whole canvas red; only the rounded-rect interior should show.
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(0.0, 0.0, 32.0, 32.0)
  canvas
}

///|
test "VRT rounded_rect_clip" {
  assert_matches_golden(scene_rounded_rect_clip(), "rounded_rect_clip")
}

///|
fn scene_nested_clip() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  // First clip: left 10 columns.
  ctx.begin_path()
  ctx.rect(0.0, 0.0, 10.0, 16.0)
  ctx.clip()
  // Second clip: top 8 rows. Intersection = top-left 10x8 region.
  ctx.begin_path()
  ctx.rect(0.0, 0.0, 16.0, 8.0)
  ctx.clip()
  ctx.set_fill_style(@canvas.Color::rgb(0, 0, 255))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  canvas
}

///|
test "VRT nested_clip" {
  assert_matches_golden(scene_nested_clip(), "nested_clip")
}

///|
fn scene_clip_save_restore() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  // Base: fill everything green.
  ctx.set_fill_style(@canvas.Color::rgb(0, 128, 0))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  // Save, clip, draw red inside clip, restore.
  ctx.save()
  ctx.begin_path()
  ctx.rect(4.0, 4.0, 8.0, 8.0)
  ctx.clip()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(0.0, 0.0, 16.0, 16.0)
  ctx.restore()
  // After restore, clip is gone. Fill a cyan strip across the top.
  ctx.set_fill_style(@canvas.Color::rgb(0, 255, 255))
  ctx.fill_rect(0.0, 0.0, 16.0, 2.0)
  canvas
}

///|
test "VRT clip_save_restore" {
  assert_matches_golden(scene_clip_save_restore(), "clip_save_restore")
}

///|
fn scene_dashed_line() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([3.0, 2.0])
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_line" {
  assert_matches_golden(scene_dashed_line(), "dashed_line")
}

///|
fn scene_dashed_rect() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([2.0, 2.0])
  ctx.stroke_rect(2.0, 2.0, 12.0, 12.0)
  canvas
}

///|
test "VRT dashed_rect" {
  assert_matches_golden(scene_dashed_rect(), "dashed_rect")
}

///|
fn scene_dashed_offset() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=false)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.set_line_dash([3.0, 2.0])
  ctx.set_line_dash_offset(1.0)
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_offset" {
  assert_matches_golden(scene_dashed_offset(), "dashed_offset")
}

///|
fn scene_round_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.begin_path()
  ctx.move_to(3.0, 8.0)
  ctx.line_to(13.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT round_cap" {
  assert_matches_golden(scene_round_cap(), "round_cap")
}

///|
fn scene_square_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_cap(@canvas.LineCap::Square)
  ctx.begin_path()
  ctx.move_to(3.0, 8.0)
  ctx.line_to(13.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT square_cap" {
  assert_matches_golden(scene_square_cap(), "square_cap")
}

///|
fn scene_round_join() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(4.0)
  ctx.set_line_join(@canvas.LineJoin::Round)
  ctx.begin_path()
  ctx.move_to(3.0, 3.0)
  ctx.line_to(13.0, 3.0)
  ctx.line_to(13.0, 13.0)
  ctx.stroke()
  canvas
}

///|
test "VRT round_join" {
  assert_matches_golden(scene_round_join(), "round_join")
}

///|
fn scene_dashed_round_cap() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(16, 16, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(3.0)
  ctx.set_line_dash([5.0, 3.0])
  ctx.set_line_cap(@canvas.LineCap::Round)
  ctx.begin_path()
  ctx.move_to(1.0, 8.0)
  ctx.line_to(15.0, 8.0)
  ctx.stroke()
  canvas
}

///|
test "VRT dashed_round_cap" {
  assert_matches_golden(scene_dashed_round_cap(), "dashed_round_cap")
}

///|
fn scene_ellipse_fill() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  let pi_over_6 = 0.5235987755982988
  let tau = 6.283185307179586
  ctx.begin_path()
  ctx.ellipse(16.0, 16.0, 10.0, 5.0, pi_over_6, 0.0, tau)
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT ellipse_fill" {
  assert_matches_golden(scene_ellipse_fill(), "ellipse_fill")
}

///|
fn scene_arc_to_corner() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_stroke_style(@canvas.Color::rgb(0, 0, 0))
  ctx.set_line_width(1.0)
  ctx.begin_path()
  ctx.move_to(5.0, 25.0)
  ctx.arc_to(25.0, 25.0, 25.0, 5.0, 8.0)
  ctx.line_to(25.0, 5.0)
  ctx.stroke()
  canvas
}

///|
test "VRT arc_to_corner" {
  assert_matches_golden(scene_arc_to_corner(), "arc_to_corner")
}

///|
fn scene_round_rect_fill() -> @canvas.Canvas {
  let canvas = @canvas.Canvas::new(32, 32, antialias=true)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(128, 0, 255))
  ctx.begin_path()
  ctx.round_rect(4.0, 4.0, 24.0, 24.0, [2.0, 6.0, 10.0, 4.0])
  ctx.close_path()
  ctx.fill()
  canvas
}

///|
test "VRT round_rect_fill" {
  assert_matches_golden(scene_round_rect_fill(), "round_rect_fill")
}
