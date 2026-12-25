// The pixels a picture on paper is drawn with: crates/geom/src/pixel_grid.rs. The grid stands at the
// picture's lower left corner and is rounded outward; its rows run from the top down.

///|
/// The longest side a grid may have, in pixels.
pub const MAX_SIDE_PX : Int32 = 65536

///|
/// The most pixels a picture may have.
pub const MAX_IMAGE_PIXELS : Int64 = 64000000L

///|
/// Why a picture has no pixels.
pub(all) suberror PictureError {
  Invalid(String)
  NotYet(String)
}

///|
pub impl Show for PictureError with fn output(self, logger) {
  match self {
    Invalid(why) => logger.write_string(why)
    NotYet(what) => logger.write_string("This port can't do that yet: \{what}")
  }
}

///|
pub extend PictureError with Show::{to_string}

///|
/// The pixels of one rectangle on paper.
#derive(Eq, @debug.Debug)
pub(all) struct Grid {
  /// The lower left corner, in millimetres.
  x0 : Double
  y0 : Double
  /// The side of a pixel in millimetres.
  pitch : Double
  width : Int32
  height : Int32
}

///|
/// Columns `x0` to `x1` and rows `y0` to `y1` of a grid, the ends left out.
#derive(Eq, @debug.Debug)
pub(all) struct Window {
  x0 : Int32
  y0 : Int32
  x1 : Int32
  y1 : Int32
}

///|
fn finite(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
/// The grid of the rectangle `width` by `height` whose lower left corner is (x0, y0).
pub fn Grid::new(
  x0 : Double,
  y0 : Double,
  width : Double,
  height : Double,
  dpi : Double,
) -> Grid raise PictureError {
  if ![x0, y0, width, height, dpi].iter().all(finite) ||
    width <= 0.0 ||
    height <= 0.0 ||
    dpi <= 0.0 {
    raise Invalid(
      "a picture needs a finite position and a size and dpi above 0",
    )
  }
  let pitch = 25.4 / dpi
  let side = (mm : Double) => {
    let up = (mm / pitch - 1.0e-9).ceil()
    let pixels = if up > 1.0 { up } else { 1.0 }
    if pixels <= MAX_SIDE_PX.to_double() {
      pixels.to_int()
    } else {
      raise Invalid(
        "a picture side of \{pixels} px is over the limit of \{MAX_SIDE_PX} px",
      )
    }
  }
  { x0, y0, pitch, width: side(width), height: side(height), }
}

///|
/// The columns and rows that meet `rect`; none when it shares no pixel with the grid.
pub fn Grid::window(self : Grid, rect : @geom.Aabb2) -> Window? {
  if !(rect.min.x <= rect.max.x && rect.min.y <= rect.max.y) ||
    ![rect.min.x, rect.min.y, rect.max.x, rect.max.y].iter().all(finite) {
    return None
  }
  let top = self.y0 + self.height.to_double() * self.pitch
  let low = (v : Double) => {
    let v = (v + 1.0e-9).floor()
    if v > 0.0 {
      v
    } else {
      0.0
    }
  }
  let high = (v : Double, most : Int32) => {
    let v = (v - 1.0e-9).ceil()
    if v < most.to_double() {
      v
    } else {
      most.to_double()
    }
  }
  let x0 = low((rect.min.x - self.x0) / self.pitch)
  let x1 = high((rect.max.x - self.x0) / self.pitch, self.width)
  let y0 = low((top - rect.max.y) / self.pitch)
  let y1 = high((top - rect.min.y) / self.pitch, self.height)
  if x0 < x1 && y0 < y1 {
    Some({ x0: x0.to_int(), y0: y0.to_int(), x1: x1.to_int(), y1: y1.to_int(), })
  } else {
    None
  }
}

///|
/// The range of x of column `i`.
pub fn Grid::column(self : Grid, i : Int32) -> (Double, Double) {
  (
    self.x0 + i.to_double() * self.pitch,
    self.x0 + (i.to_double() + 1.0) * self.pitch,
  )
}

///|
/// The range of y of row `r`.
pub fn Grid::row(self : Grid, r : Int32) -> (Double, Double) {
  let from_bottom = self.height.to_double() - r.to_double()
  (
    self.y0 + (from_bottom - 1.0) * self.pitch,
    self.y0 + from_bottom * self.pitch,
  )
}
