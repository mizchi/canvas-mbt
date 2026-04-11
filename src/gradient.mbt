///|
/// A single color stop in a gradient. `offset` is in 0.0..=1.0.
pub struct ColorStop {
  offset : Double
  color : Color
} derive(Eq)

///|
pub fn ColorStop::new(offset : Double, color : Color) -> ColorStop {
  { offset, color }
}

///|
pub impl Show for ColorStop with output(self, logger) {
  logger.write_string("ColorStop { offset: ")
  logger.write_object(self.offset)
  logger.write_string(", color: ")
  self.color.output(logger)
  logger.write_string(" }")
}

///|
/// Linear gradient from (x0, y0) to (x1, y1) in user space.
/// Stops are sorted by `offset` at construction time; out-of-range t values
/// clamp to the first/last color.
pub struct LinearGradient {
  x0 : Double
  y0 : Double
  x1 : Double
  y1 : Double
  stops : Array[ColorStop]
} derive(Eq)

///|
pub impl Show for LinearGradient with output(self, logger) {
  logger.write_string("LinearGradient { x0: ")
  logger.write_object(self.x0)
  logger.write_string(", y0: ")
  logger.write_object(self.y0)
  logger.write_string(", x1: ")
  logger.write_object(self.x1)
  logger.write_string(", y1: ")
  logger.write_object(self.y1)
  logger.write_string(", stops: ")
  logger.write_object(self.stops)
  logger.write_string(" }")
}

///|
/// Copies `stops` and sorts the copy ascending by `offset` via insertion
/// sort. Stops arrays are small (typically 2-5 entries) so O(n²) is fine.
fn sorted_stops(stops : Array[ColorStop]) -> Array[ColorStop] {
  let out : Array[ColorStop] = []
  for s in stops {
    out.push(s)
  }
  let n = out.length()
  for i in 1..<n {
    let cur = out[i]
    let mut j = i
    while j > 0 && out[j - 1].offset > cur.offset {
      out[j] = out[j - 1]
      j = j - 1
    }
    out[j] = cur
  }
  out
}

///|
pub fn LinearGradient::new(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
  stops~ : Array[ColorStop],
) -> LinearGradient {
  { x0, y0, x1, y1, stops: sorted_stops(stops) }
}

///|
/// Radial gradient from circle (x0, y0, r0) to circle (x1, y1, r1) in user
/// space. Matches HTML Canvas `createRadialGradient`.
pub struct RadialGradient {
  x0 : Double
  y0 : Double
  r0 : Double
  x1 : Double
  y1 : Double
  r1 : Double
  stops : Array[ColorStop]
} derive(Eq)

///|
pub impl Show for RadialGradient with output(self, logger) {
  logger.write_string("RadialGradient { x0: ")
  logger.write_object(self.x0)
  logger.write_string(", y0: ")
  logger.write_object(self.y0)
  logger.write_string(", r0: ")
  logger.write_object(self.r0)
  logger.write_string(", x1: ")
  logger.write_object(self.x1)
  logger.write_string(", y1: ")
  logger.write_object(self.y1)
  logger.write_string(", r1: ")
  logger.write_object(self.r1)
  logger.write_string(", stops: ")
  logger.write_object(self.stops)
  logger.write_string(" }")
}

///|
pub fn RadialGradient::new(
  x0 : Double,
  y0 : Double,
  r0 : Double,
  x1 : Double,
  y1 : Double,
  r1 : Double,
  stops~ : Array[ColorStop],
) -> RadialGradient {
  { x0, y0, r0, x1, y1, r1, stops: sorted_stops(stops) }
}

///|
/// A draw-time fill source — solid color or gradient.
pub enum FillStyle {
  Solid(Color)
  Linear(LinearGradient)
  Radial(RadialGradient)
} derive(Eq)

///|
pub impl Show for FillStyle with output(self, logger) {
  match self {
    Solid(c) => {
      logger.write_string("Solid(")
      c.output(logger)
      logger.write_string(")")
    }
    Linear(g) => {
      logger.write_string("Linear(")
      g.output(logger)
      logger.write_string(")")
    }
    Radial(g) => {
      logger.write_string("Radial(")
      g.output(logger)
      logger.write_string(")")
    }
  }
}

///|
pub fn FillStyle::solid(c : Color) -> FillStyle {
  FillStyle::Solid(c)
}

///|
pub fn FillStyle::linear(g : LinearGradient) -> FillStyle {
  FillStyle::Linear(g)
}

///|
pub fn FillStyle::radial(g : RadialGradient) -> FillStyle {
  FillStyle::Radial(g)
}
