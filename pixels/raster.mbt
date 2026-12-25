// Shaded pictures of bodies seen square on: the part of crates/render/src/job/image.rs that drawing
// views use, with the light of crates/viewport/src/raster.rs. A triangle's samples stand at the same
// places whatever window of the picture is asked for. Not here: finishes of metal or roughness.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, max, min, normalized}

///|
/// The most triangles a picture draws.
pub const MAX_TRIANGLES : Int32 = 262144

///|
/// The most samples the triangles of a picture may ask to be tested.
pub const MAX_PIXEL_TESTS : Int64 = 250000000L

///|
/// Samples of a pixel each way.
const SAMPLES : Int32 = 2

///|
/// The widest and tallest part drawn at once.
const TILE : Int32 = 1024

///|
/// Red, green and blue from 0 to 255, and an opacity from 0 to 1.
pub(all) struct Look {
  color : (Int32, Int32, Int32)
  opacity : Double
}

///|
/// A body as triangles where it stands.
pub(all) struct Solid {
  positions : Array[@values.Vec3]
  /// Three to a triangle, one for each corner.
  normals : Array[@values.Vec3]
  triangles : Array[(Int32, Int32, Int32)]
  /// The face each triangle is on.
  faces : Array[Int32]
  look : Look
  /// The faces that look otherwise.
  face_looks : Map[Int32, Look]
}

///|
/// How a body takes part in a picture.
#derive(Eq, @debug.Debug)
pub(all) enum Role {
  /// In its colours, lit.
  Painted
  /// In its colours without light.
  Unlit
  /// It hides what is behind it and draws nothing.
  DepthOnly
  Absent
}

///|
/// How a picture looks at its bodies: a point lies on paper where its place along `x` and `y` from
/// `origin`, times `scale`, is moved by `shift`.
pub(all) struct Eye {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  scale : Double
  shift : @values.Vec2
}

///|
/// The map onto the samples of a whole picture. A row of the matrix is a coordinate.
priv struct View {
  across : (Double, Double, Double, Double)
  up : (Double, Double, Double, Double)
  deep : (Double, Double, Double, Double)
  /// Towards the eye.
  back : @values.Vec3
  origin : @values.Vec3
  wide : Int32
  high : Int32
}

///|
fn View::new(
  eye : Eye,
  bounds : (@values.Vec3, @values.Vec3),
  grid : Grid,
) -> View raise PictureError {
  let { origin: o, x: bx, y: by, scale, shift, } = eye
  if !(finite(scale) && scale > 0.0 && finite(shift.x) && finite(shift.y)) {
    raise Invalid(
      "an orthographic frame needs a finite scale above 0 and a finite shift",
    )
  }
  let n = bx.cross(by)
  // Depth runs from the nearest corner of the design's box (0) to the farthest (1).
  let mut near = @double.infinity
  let mut far = @double.neg_infinity
  let (low, high) = bounds
  for corner in 0..<8 {
    let pick = (bit : Int32, lo : Double, hi : Double) => {
      if (corner & bit) == 0 {
        lo
      } else {
        hi
      }
    }
    let p = @values.vec3(
      pick(1, low.x, high.x),
      pick(2, low.y, high.y),
      pick(4, low.z, high.z),
    )
    let depth = -(p - o).dot(n)
    if depth < near {
      near = depth
    }
    if depth > far {
      far = depth
    }
  }
  let range = if far - near > 1.0e-9 { far - near } else { 1.0 }
  let near = if finite(near) { near } else { 0.0 }
  if !finite(range) {
    raise Invalid("invalid product bounds")
  }
  let wide = grid.width.to_double() * grid.pitch
  let high = grid.height.to_double() * grid.pitch
  let (kx, ky) = (2.0 * scale / wide, 2.0 * scale / high)
  let back = -o
  let cx = kx * back.dot(bx) + 2.0 * (shift.x - grid.x0) / wide - 1.0
  let cy = ky * back.dot(by) + 2.0 * (shift.y - grid.y0) / high - 1.0
  let across = (kx * bx.x, kx * bx.y, kx * bx.z, cx)
  let up = (ky * by.x, ky * by.y, ky * by.z, cy)
  let deep = (
    -(n.x / range),
    -(n.y / range),
    -(n.z / range),
    (o.dot(n) - near) / range,
  )
  for row in [across, up, deep] {
    if !(finite(row.0) && finite(row.1) && finite(row.2) && finite(row.3)) {
      raise Invalid("an orthographic frame too large for its pixel grid")
    }
  }
  {
    across,
    up,
    deep,
    back: n,
    origin: o,
    wide: grid.width * SAMPLES,
    high: grid.height * SAMPLES,
  }
}

///|
fn along(row : (Double, Double, Double, Double), p : @values.Vec3) -> Double {
  row.0 * p.x + row.1 * p.y + row.2 * p.z + row.3
}

///|
/// Where a triangle lies on the samples of the whole picture.
priv struct Placed {
  ax : Double
  ay : Double
  az : Double
  bx : Double
  by : Double
  bz : Double
  cx : Double
  cy : Double
  cz : Double
  area : Double
  x0 : Int32
  x1 : Int32
  y0 : Int32
  y1 : Int32
}

///|
/// `None` when it misses the picture or is seen from its edge.
fn View::place(
  self : View,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Placed? raise PictureError {
  let wide = self.wide.to_double()
  let high = self.high.to_double()
  let x = (p : @values.Vec3) => (along(self.across, p) + 1.0) * 0.5 * wide
  let y = (p : @values.Vec3) => (1.0 - along(self.up, p)) * 0.5 * high
  let (ax, bx, cx) = (x(a), x(b), x(c))
  let (ay, by, cy) = (y(a), y(b), y(c))
  let (az, bz, cz) = (
    along(self.deep, a),
    along(self.deep, b),
    along(self.deep, c),
  )
  let whole = ax + bx + cx + ay + by + cy + az + bz + cz
  if !finite(whole) {
    raise Invalid("product projection exceeds pixel precision")
  }
  let least = (p : Double, q : Double, r : Double) => {
    let m = if q < p { q } else { p }
    let m = if r < m { r } else { m }
    let m = m.floor()
    if m > 0.0 {
      m
    } else {
      0.0
    }
  }
  let most = (p : Double, q : Double, r : Double, limit : Double) => {
    let m = if q > p { q } else { p }
    let m = if r > m { r } else { m }
    let m = m.ceil()
    if m < limit {
      m
    } else {
      limit
    }
  }
  let (x0, x1) = (least(ax, bx, cx), most(ax, bx, cx, wide - 1.0))
  let (y0, y1) = (least(ay, by, cy), most(ay, by, cy, high - 1.0))
  let area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
  if !(x0 <= x1 && y0 <= y1) || area.abs() < 1.0e-12 {
    return None
  }
  Some({
    ax,
    ay,
    az,
    bx,
    by,
    bz,
    cx,
    cy,
    cz,
    area,
    x0: x0.to_int(),
    x1: x1.to_int(),
    y0: y0.to_int(),
    y1: y1.to_int(),
  })
}

///|
/// The samples of row `y` from `x0` to `x1` that may be the triangle's; none when the first is the
/// larger. It may let one through that isn't, never leave one out.
fn Placed::span(
  self : Placed,
  y : Int32,
  x0 : Int32,
  x1 : Int32,
) -> (Int32, Int32) {
  let row = y.to_double() + 0.5
  let sign = if self.area < 0.0 { -1.0 } else { 1.0 }
  let mut from = x0.to_double()
  let mut to = x1.to_double()
  for side in 0..<3 {
    let (px, py, qx, qy) = match side {
      0 => (self.bx, self.by, self.cx, self.cy)
      1 => (self.cx, self.cy, self.ax, self.ay)
      _ => (self.ax, self.ay, self.bx, self.by)
    }
    let slope = (py - qy) * sign
    let constant = (px * (qy - row) - qx * (py - row)) * sign
    let size = (px.abs() + qx.abs() + to.abs() + 1.0) *
      (py.abs() + qy.abs() + row)
    let margin = 1.0e-9 * self.area.abs() + 64.0 * 2.220446049250313e-16 * size
    if slope == 0.0 {
      if constant < -margin {
        return (1, 0)
      }
      continue
    }
    let at = (-margin - constant) / slope - 0.5
    if slope > 0.0 {
      let at = at.ceil()
      if at > from {
        from = at
      }
    } else {
      let at = at.floor()
      if at < to {
        to = at
      }
    }
  }
  if from <= to {
    (from.to_int(), to.to_int())
  } else {
    (1, 0)
  }
}

///|
/// Whether a sample on the side from p to q is this triangle's: one of the two that meet there.
fn owns(
  area : Double,
  px : Double,
  py : Double,
  qx : Double,
  qy : Double,
) -> Bool {
  let (dx, dy) = if area < 0.0 {
    (px - qx, py - qy)
  } else {
    (qx - px, qy - py)
  }
  dy < 0.0 || (dy == 0.0 && dx > 0.0)
}

///|
/// The light of a view: a key light above and beside the eye, one from the eye, and a highlight.
priv struct Light {
  back : @values.Vec3
  key : @values.Vec3
  half : @values.Vec3
}

///|
fn Light::new(back : @values.Vec3) -> Light {
  let key = (back.scale(0.8) + @values.vec3(-0.3, 0.2, 0.6))
    .normalized()
    .unwrap_or(back)
  let half = (key + back).normalized().unwrap_or(back)
  { back, key, half, }
}

///|
/// How much of a colour a surface sends back, and the white over it.
fn Light::on(self : Light, n : @values.Vec3) -> (Double, Double) {
  let n = if n.dot(self.back) < 0.0 { -n } else { n }
  let up = (v : Double) => if v > 0.0 { v } else { 0.0 }
  let key = up(n.dot(self.key))
  let fill = up(n.dot(self.back))
  let shine = up(n.dot(self.half))
  // To the power of 40, squared as Rust does it.
  let p2 = shine * shine
  let p4 = p2 * p2
  let p8 = p4 * p4
  let p16 = p8 * p8
  let p32 = p16 * p16
  (0.42 + 0.38 * key + 0.25 * fill, p8 * p32 * 0.25)
}

///|
/// The parts light is split into to look its code up: less than one code starts in each.
const LIGHT_PARTS : Int32 = 8192

///|
/// Each code as linear light, where each code from 1 up starts, and the code at the start of each
/// part of light.
priv struct Codes8 {
  light : FixedArray[Double]
  starts : FixedArray[Double]
  first : FixedArray[Int32]
}

///|
let codes8 : Codes8 = {
  let starts = FixedArray::makei(255, code => {
    linear((code.to_double() + 0.5) / 255.0)
  })
  let mut code = 0
  let first = FixedArray::makei(LIGHT_PARTS + 1, part => {
    let l = part.to_double() / LIGHT_PARTS.to_double()
    while code < 255 && starts[code] <= l {
      code += 1
    }
    code
  })
  {
    light: FixedArray::makei(256, code => linear(code.to_double() / 255.0)),
    starts,
    first,
  }
}

///|
/// The code of a linear value, as `encoded` gives it, without its power.
fn code_of(v : Double) -> Byte {
  // Also what isn't a number.
  if !(v > 0.0) {
    return encoded(v)
  }
  let l = if v < 1.0 { v } else { 1.0 }
  let { starts, first, .. } = codes8
  let mut code = first[(l * LIGHT_PARTS.to_double()).to_int()]
  if code < 255 && starts[code] <= l {
    code += 1
  }
  // Too near to where a code starts to tell without the power.
  if (code < 255 && starts[code] - l <= starts[code] * 1.0e-9) ||
    (code > 0 && l - starts[code - 1] <= starts[code - 1] * 1.0e-9) {
    return encoded(l)
  }
  code.to_byte()
}

///|
/// A triangle of a body, and how far towards the eye its middle is.
priv struct Draw {
  body : Int32
  triangle : Int32
  depth : Double
}

///|
/// The samples of a part of a picture, from sample (x0, y0) on.
priv struct Canvas {
  x0 : Int32
  y0 : Int32
  wide : Int32
  high : Int32
  depth : FixedArray[Float]
  dots : FixedArray[Byte]
}

///|
fn Canvas::new(x0 : Int32, y0 : Int32, wide : Int32, high : Int32) -> Canvas {
  {
    x0,
    y0,
    wide,
    high,
    depth: FixedArray::make(wide * high, @float.infinity),
    dots: FixedArray::make(wide * high * 4, b'\x00'),
  }
}

///|
/// Paints a triangle, or for one that only hides, takes away what is behind it.
fn Canvas::paint(
  self : Canvas,
  t : Placed,
  normals : (@values.Vec3, @values.Vec3, @values.Vec3),
  look : Look,
  role : Role,
  light : Light,
) -> Unit {
  let from_x = if t.x0 > self.x0 { t.x0 } else { self.x0 }
  let last = self.x0 + self.wide - 1
  let to_x = if t.x1 < last { t.x1 } else { last }
  let from_y = if t.y0 > self.y0 { t.y0 } else { self.y0 }
  let last = self.y0 + self.high - 1
  let to_y = if t.y1 < last { t.y1 } else { last }
  if from_x > to_x || from_y > to_y {
    return
  }
  let { ax, ay, az, bx, by, bz, cx, cy, cz, area, .. } = t
  let owns_a = owns(area, bx, by, cx, cy)
  let owns_b = owns(area, cx, cy, ax, ay)
  let owns_c = owns(area, ax, ay, bx, by)
  let red = codes8.light[look.color.0]
  let green = codes8.light[look.color.1]
  let blue = codes8.light[look.color.2]
  let (na, nb, nc) = normals
  let (depth, dots) = (self.depth, self.dots)
  for row in from_y..<=to_y {
    let (first, end) = t.span(row, from_x, to_x)
    let y = row.to_double() + 0.5
    for column in first..<=end {
      let x = column.to_double() + 0.5
      let w0 = ((bx - x) * (cy - y) - (by - y) * (cx - x)) / area
      let w1 = ((cx - x) * (ay - y) - (cy - y) * (ax - x)) / area
      let w2 = 1.0 - w0 - w1
      if w0 < -1.0e-9 || w1 < -1.0e-9 || w2 < -1.0e-9 {
        continue
      }
      if (w0.abs() <= 1.0e-9 && !owns_a) ||
        (w1.abs() <= 1.0e-9 && !owns_b) ||
        (w2.abs() <= 1.0e-9 && !owns_c) {
        continue
      }
      let z = Float::from_double(w0 * az + w1 * bz + w2 * cz)
      let at = (row - self.y0) * self.wide + (column - self.x0)
      if z > depth[at] {
        continue
      }
      let dot = at * 4
      let (r, g, b) = match role {
        DepthOnly | Absent => {
          depth[at] = z
          for i in 0..<4 {
            dots[dot + i] = b'\x00'
          }
          continue
        }
        Unlit => (red, green, blue)
        Painted => {
          let sum = w0 + w1 + w2
          if !(sum > 1.0e-12) {
            continue
          }
          let (u, v, w) = (w0 / sum, w1 / sum, w2 / sum)
          let n = @values.vec3(
            na.x * u + nb.x * v + nc.x * w,
            na.y * u + nb.y * v + nc.y * w,
            na.z * u + nb.z * v + nc.z * w,
          )
          let n = n.normalized().unwrap_or(@values.vec3(0.0, 0.0, 1.0))
          let (k, shine) = light.on(n)
          let lit = (c : Double) => {
            let c = c * k + shine
            if c < 1.0 {
              c
            } else {
              1.0
            }
          }
          (lit(red), lit(green), lit(blue))
        }
      }
      if look.opacity >= 1.0 {
        depth[at] = z
        dots[dot] = code_of(r)
        dots[dot + 1] = code_of(g)
        dots[dot + 2] = code_of(b)
        dots[dot + 3] = b'\xff'
      } else {
        let o = look.opacity
        let old = dots[dot + 3].to_int().to_double() / 255.0
        let alpha = o + old * (1.0 - o)
        for i in 0..<3 {
          let over = if i == 0 { r } else if i == 1 { g } else { b }
          let under = codes8.light[dots[dot + i].to_int()]
          dots[dot + i] = code_of((over * o + under * old * (1.0 - o)) / alpha)
        }
        dots[dot + 3] = (alpha * 255.0 + 0.5).floor().to_int().to_byte()
      }
    }
  }
}

///|
/// The mean of each pixel's samples in linear light, into `out` from row `y` and column `x` of
/// pixels on, `wide` to a row.
fn Canvas::shrink(
  self : Canvas,
  out : FixedArray[Byte],
  x : Int32,
  y : Int32,
  wide : Int32,
) -> Unit {
  let light = codes8.light
  for row in 0..<(self.high / SAMPLES) {
    for column in 0..<(self.wide / SAMPLES) {
      let to = ((y + row) * wide + x + column) * 4
      let one = (row * SAMPLES * self.wide + column * SAMPLES) * 4
      let under = one + self.wide * 4
      let mut same = true
      for i in 0..<4 {
        let v = self.dots[one + i]
        out[to + i] = v
        same = same &&
          self.dots[one + 4 + i] == v &&
          self.dots[under + i] == v &&
          self.dots[under + 4 + i] == v
      }
      if same {
        continue
      }
      for i in 0..<4 {
        out[to + i] = b'\x00'
      }
      let mut red = 0.0
      let mut green = 0.0
      let mut blue = 0.0
      let mut cover = 0.0
      for dy in 0..<SAMPLES {
        for dx in 0..<SAMPLES {
          let at = ((row * SAMPLES + dy) * self.wide + column * SAMPLES + dx) *
            4
          let a = self.dots[at + 3].to_int().to_double() / 255.0
          red += light[self.dots[at].to_int()] * a
          green += light[self.dots[at + 1].to_int()] * a
          blue += light[self.dots[at + 2].to_int()] * a
          cover += a
        }
      }
      if cover > 1.0e-12 {
        out[to] = code_of(red / cover)
        out[to + 1] = code_of(green / cover)
        out[to + 2] = code_of(blue / cover)
      }
      out[to + 3] = (cover * 255.0 / (SAMPLES * SAMPLES).to_double() + 0.5)
        .floor()
        .to_int()
        .to_byte()
    }
  }
}

///|
/// The box of the bodies, whether they are in a picture or not.
pub fn bounds_of(solids : Array[Solid]) -> (@values.Vec3, @values.Vec3) {
  let (inf, less) = (@double.infinity, @double.neg_infinity)
  let mut low = @values.vec3(inf, inf, inf)
  let mut high = @values.vec3(less, less, less)
  for solid in solids {
    for p in solid.positions {
      low = low.min(p)
      high = high.max(p)
    }
  }
  (low, high)
}

///|
/// The picture of `solids`, each in its role, on the pixels `window` of `grid`: four bytes a pixel,
/// the top row first, clear where nothing is. Glass is drawn over the rest from the back to the
/// front, by the middles of its triangles, and isn't bent light.
pub fn shaded(
  solids : Array[Solid],
  roles : Array[Role],
  eye : Eye,
  grid : Grid,
  window : Window,
) -> Bytes raise PictureError {
  let view = View::new(eye, bounds_of(solids), grid)
  let mut count = 0
  for i, solid in solids {
    if roles[i] != Absent {
      count += solid.triangles.length()
    }
  }
  if count > MAX_TRIANGLES {
    raise Invalid(
      "its bodies have \{count} triangles, over the cap of \{MAX_TRIANGLES} of a shaded picture",
    )
  }
  let look_of = (solid : Solid, role : Role, triangle : Int32) => {
    if role is DepthOnly {
      return { ..solid.look, opacity: 1.0, }
    }
    match solid.face_looks.get(solid.faces[triangle]) {
      Some(look) => look
      None => solid.look
    }
  }
  let corners = (solid : Solid, t : Int32) => {
    let (a, b, c) = solid.triangles[t]
    (solid.positions[a], solid.positions[b], solid.positions[c])
  }
  let left = window.x0 * SAMPLES
  let right = window.x1 * SAMPLES - 1
  let top = window.y0 * SAMPLES
  let bottom = window.y1 * SAMPLES - 1
  let (solid_draws, glass) : (Array[Draw], Array[Draw]) = ([], [])
  let mut tests = 0L
  for body, solid in solids {
    let role = roles[body]
    if role is Absent {
      continue
    }
    for triangle in 0..<solid.triangles.length() {
      let look = look_of(solid, role, triangle)
      if look.opacity <= 0.0 {
        continue
      }
      let (a, b, c) = corners(solid, triangle)
      guard view.place(a, b, c) is Some(t) else { continue }
      let x0 = if t.x0 > left { t.x0 } else { left }
      let x1 = if t.x1 < right { t.x1 } else { right }
      let y0 = if t.y0 > top { t.y0 } else { top }
      let y1 = if t.y1 < bottom { t.y1 } else { bottom }
      if x0 > x1 || y0 > y1 {
        continue
      }
      for y in y0..<=y1 {
        let (from, to) = t.span(y, x0, x1)
        tests += if from <= to { (to - from + 1).to_int64() } else { 1L }
      }
      if tests > MAX_PIXEL_TESTS {
        raise Invalid(
          "its shaded pictures exceed \{MAX_PIXEL_TESTS} pixel tests; reduce its scale or what it shows",
        )
      }
      let middle = a.over(3.0) + b.over(3.0) + c.over(3.0) - view.origin
      let draw = { body, triangle, depth: middle.dot(view.back), }
      if look.opacity >= 1.0 {
        solid_draws.push(draw)
      } else {
        glass.push(draw)
      }
    }
  }
  glass.sort_by((a, b) => {
    match a.depth.compare(b.depth) {
      0 =>
        match a.body.compare(b.body) {
          0 => a.triangle.compare(b.triangle)
          c => c
        }
      c => c
    }
  })
  let (wide, high) = (window.x1 - window.x0, window.y1 - window.y0)
  let out = FixedArray::make(wide * high * 4, b'\x00')
  let light = Light::new(view.back)
  for y = 0; y < high; y = y + TILE {
    for x = 0; x < wide; x = x + TILE {
      let tile_wide = if wide - x < TILE { wide - x } else { TILE }
      let tile_high = if high - y < TILE { high - y } else { TILE }
      let canvas = Canvas::new(
        (window.x0 + x) * SAMPLES,
        (window.y0 + y) * SAMPLES,
        tile_wide * SAMPLES,
        tile_high * SAMPLES,
      )
      for draws in [solid_draws, glass] {
        for draw in draws {
          let solid = solids[draw.body]
          let role = roles[draw.body]
          let (a, b, c) = corners(solid, draw.triangle)
          guard view.place(a, b, c) is Some(t) else { continue }
          let n = draw.triangle * 3
          canvas.paint(
            t,
            (solid.normals[n], solid.normals[n + 1], solid.normals[n + 2]),
            look_of(solid, role, draw.triangle),
            role,
            light,
          )
        }
      }
      canvas.shrink(out, x, y, wide)
    }
  }
  Bytes::from_array(out[:])
}
