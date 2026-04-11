///|
/// Convert an `@image.ImageData` (RGBA8 packed bytes) to a
/// `@pixelmatch.Image` (one `Int` per channel).
fn image_data_to_pm(img : @image.ImageData) -> @pixelmatch.Image {
  let n = img.width * img.height * 4
  let data : FixedArray[Int] = FixedArray::make(n, 0)
  for i in 0..<n {
    data[i] = img.data[i].to_int()
  }
  { width: img.width, height: img.height, data }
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
  tolerance? : Int = 0,
) -> Unit raise {
  let golden_path = "fixtures/golden/" + name + ".png"
  let rendered_img = canvas.to_image_data()
  match @sys.get_env_var("VRT_UPDATE") {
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
