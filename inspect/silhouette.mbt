// Ported from crates/engine/src/cmd/silhouette.rs, with the cameras of
// crates/viewport/src/camera.rs: the shape bodies cover together in a view.

///|
/// The most squares a silhouette has.
const MOST_PIXELS : Double = 4194304.0

///|
/// How bodies are looked at: from `distance` before `target`. Angles are in radians; at yaw 0
/// and pitch 0 the view is along +Y, and the pitch is how high the eye stands. With an angle of
/// view of 0 nothing gets smaller with distance.
pub(all) struct Eye {
  target : @values.Vec3
  yaw : Double
  pitch : Double
  distance : Double
  fov : Double
}

///|
/// A view by its name: front, back, left, right, top, bottom, or iso.
pub fn Eye::named(name : String) -> Eye? {
  let quarter = 1.5707963267948966
  let (yaw, pitch) = match name.to_lower() {
    "front" => (0.0, 0.0)
    "back" => (2.0 * quarter, 0.0)
    "right" => (-quarter, 0.0)
    "left" => (quarter, 0.0)
    "top" => (0.0, quarter)
    "bottom" => (0.0, -quarter)
    "iso" | "home" | "isometric" => (-quarter / 2.0, 0.6154797086703874)
    _ => return None
  }
  Some({
    target: @values.vec3(0.0, 0.0, 0.0),
    yaw,
    pitch,
    distance: 200.0,
    fov: 0.0,
  })
}

///|
fn is_real(x : Double) -> Bool {
  !x.is_nan() && !x.is_inf()
}

///|
/// Right, up and towards the eye.
fn Eye::frame(
  self : Eye,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise Refused {
  guard self.target.is_finite() &&
    is_real(self.yaw) &&
    is_real(self.pitch) &&
    is_real(self.distance) &&
    self.distance > 0.0 else {
    raise Refused("The camera must be finite with a positive distance.")
  }
  guard self.fov >= 0.0 && self.fov < 3.141592653589793 else {
    raise Refused(
      "The camera's angle of view is \{self.fov}, but must be from 0 up to, but not including, π (0 is parallel).",
    )
  }
  let (sy, cy) = (@det.sin(self.yaw), @det.cos(self.yaw))
  let (sp, cp) = (@det.sin(self.pitch), @det.cos(self.pitch))
  let back = @values.vec3(-sy * cp, -cy * cp, sp)
  let right = @values.vec3(cy, -sy, 0.0)
  let up = back
    .cross(right)
    .normalized()
    .unwrap_or(@values.vec3(0.0, 0.0, 1.0))
  (right, up, back)
}

///|
/// What bodies cover in a view, on a grid of squares that just holds them.
pub struct Silhouette {
  width : Int32
  height : Int32
  mm_per_px : Double
  /// The grid's place in the plane of the view, in mm: along `right`, then along `up`.
  lo : (Double, Double)
  hi : (Double, Double)
  right : @values.Vec3
  up : @values.Vec3
  perspective : Bool
  triangles : Int32
  /// The covered squares of each row from the top: from the first number up to the second.
  rows : Array[Array[(Int32, Int32)]]
}

///|
/// How many squares a length takes; a hair over a whole number is that number.
fn squares(span : Double, size : Double) -> Int32 raise Refused {
  let ratio = span / size
  guard is_real(ratio) && ratio <= MOST_PIXELS else {
    raise Refused("The outline has too many squares.")
  }
  let nearest = ratio.round()
  let ratio = if (ratio - nearest).abs() < 1.0e-9 { nearest } else { ratio }
  ratio.ceil().to_int()
}

///|
fn across(
  a : (Double, Double),
  b : (Double, Double),
  p : (Double, Double),
) -> Double {
  (b.0 - a.0) * (p.1 - a.1) - (b.1 - a.1) * (p.0 - a.0)
}

///|
/// What these meshes cover together, on `rows` (16 to 1024) rows of squares, or on fewer where
/// they are more than four times as wide as high.
pub fn silhouette(
  meshes : Array[@tess.BodyMesh],
  eye : Eye,
  rows? : Int32 = 240,
) -> Silhouette raise Refused {
  let rows = rows.clamp(min=16, max=1024)
  let (right, up, back) = eye.frame()
  let perspective = eye.fov > 0.0
  let (u0, v0) = (eye.target.dot(right), eye.target.dot(up))
  let inf = 1.0 / 0.0
  let mut u_lo = inf
  let mut u_hi = -inf
  let mut v_lo = inf
  let mut v_hi = -inf
  let mut triangles = 0
  let flat : Array[Array[(Double, Double)]] = []
  for mesh in meshes {
    triangles += mesh.triangles.length()
    let points = []
    for p in mesh.positions {
      let d = p - eye.target
      let scale = if perspective {
        let depth = eye.distance - d.dot(back)
        guard is_real(depth) && depth > 0.0 else {
          raise Refused(
            "Part of the model is at or behind the camera: move the camera back, or name the bodies in front of it.",
          )
        }
        eye.distance / depth
      } else {
        1.0
      }
      let (u, v) = (u0 + d.dot(right) * scale, v0 + d.dot(up) * scale)
      guard is_real(u) && is_real(v) else {
        raise Refused("The model is too large to outline.")
      }
      u_lo = u_lo.fmin(u)
      u_hi = u_hi.fmax(u)
      v_lo = v_lo.fmin(v)
      v_hi = v_hi.fmax(v)
      points.push((u, v))
    }
    flat.push(points)
  }
  let (wide, high) = (u_hi - u_lo, v_hi - v_lo)
  guard is_real(wide) && is_real(high) && (wide > 0.0 || high > 0.0) else {
    raise Refused("There is nothing to outline.")
  }
  let size = (high / rows.to_double()).fmax(wide / (4 * rows).to_double())
  guard is_real(size) && size > 0.0 else {
    raise Refused("The model is too small to outline.")
  }
  let (width, height) = (squares(wide, size), squares(high, size))
  guard width > 0 && height > 0 else {
    raise Refused("There is nothing to outline.")
  }
  guard width.to_double() * height.to_double() <= MOST_PIXELS else {
    raise Refused("The outline has too many squares.")
  }
  let covered = Array::make(width * height, false)
  let within = (x : Double, most : Int32) => {
    x.fmax(0.0).fmin(most.to_double()).to_int()
  }
  for m, mesh in meshes {
    let points = flat[m]
    let at = (i : Int32) => {
      points
      .get(i)
      .map(p => ((p.0 - u_lo) / size, (v_hi - p.1) / size))
    }
    for t in mesh.triangles {
      guard (at(t.0), at(t.1), at(t.2)) is (Some(a), Some(b), Some(c)) else {
        continue
      }
      let area = across(a, b, c)
      guard area != 0.0 && is_real(area) else { continue }
      let x0 = within(a.0.fmin(b.0).fmin(c.0).floor(), width)
      let x1 = within(a.0.fmax(b.0).fmax(c.0).ceil(), width)
      let y0 = within(a.1.fmin(b.1).fmin(c.1).floor(), height)
      let y1 = within(a.1.fmax(b.1).fmax(c.1).ceil(), height)
      for y in y0..<y1 {
        for x in x0..<x1 {
          let p = (x.to_double() + 0.5, y.to_double() + 0.5)
          let (e, f, g) = (across(a, b, p), across(b, c, p), across(c, a, p))
          if (e >= -1.0e-9 && f >= -1.0e-9 && g >= -1.0e-9) ||
            (e <= 1.0e-9 && f <= 1.0e-9 && g <= 1.0e-9) {
            covered[y * width + x] = true
          }
        }
      }
    }
  }
  let spans = Array::makei(height, y => {
    let row = []
    let mut from = -1
    for x in 0..<width {
      let on = covered[y * width + x]
      if on && from < 0 {
        from = x
      } else if !on && from >= 0 {
        row.push((from, x))
        from = -1
      }
    }
    if from >= 0 {
      row.push((from, width))
    }
    row
  })
  {
    width,
    height,
    mm_per_px: size,
    lo: (u_lo, v_lo),
    hi: (u_hi, v_hi),
    right,
    up,
    perspective,
    triangles,
    rows: spans,
  }
}
