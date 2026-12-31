// What a cloud shows: its properties, their ranges and colours, and the parts that its filters keep.
// Ported from `crates/doc/src/point_cloud.rs` and `point_cloud_distribution.rs`; the histograms of
// the latter aren't here.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, len, normalized}

///|
/// The colour of what has no other.
let plain : Color = { r: 0.59, g: 0.63, b: 0.69, }

///|
/// How many points the range of heights is worked out from, and the part of them left below and
/// above it, so that a few stray points don't flatten the ramp.
const HEIGHT_SAMPLES : Int32 = 200_000

///|
const HEIGHT_TAIL : Double = 0.02

///|
/// The most parts that filters may cut a cloud's segments and triangles into.
const MAX_PARTS : Int32 = 20_000_000

///|
fn channel(v : Float) -> Byte {
  channel_of(v.to_double() * 255.0)
}

///|
fn Color::bytes(self : Color) -> (Byte, Byte, Byte) {
  (channel(self.r), channel(self.g), channel(self.b))
}

///|
let stops : FixedArray[(Double, Double, Double)] = [
  (40.0, 70.0, 200.0),
  (30.0, 170.0, 230.0),
  (60.0, 200.0, 90.0),
  (240.0, 220.0, 60.0),
  (230.0, 70.0, 50.0),
]

///|
/// The ramp's colour from 0, low, to 1, high: blue, cyan, green, yellow, red.
pub fn ramp(t : Double) -> (Byte, Byte, Byte) {
  let k = if @values.is_finite(t) {
    t.clamp(min=0.0, max=1.0) * 4.0
  } else {
    0.0
  }
  let i = if k >= 3.0 { 3 } else { k.to_int() }
  let f = k - i.to_double()
  let (a, b) = (stops[i], stops[i + 1])
  let mix = (a : Double, b : Double) => channel_of(a * (1.0 - f) + b * f)
  (mix(a.0, b.0), mix(a.1, b.1), mix(a.2, b.2))
}

///|
let palette : FixedArray[(Byte, Byte, Byte)] = [
  (240, 140, 40),
  (245, 205, 65),
  (230, 65, 65),
  (165, 75, 190),
  (65, 190, 115),
  (75, 150, 220),
  (240, 120, 180),
  (140, 105, 75),
  (120, 215, 215),
  (190, 190, 80),
]

///|
/// The colour of a whole number; negative ones are grey.
pub fn label_color(v : Double) -> (Byte, Byte, Byte) {
  if !(@values.is_finite(v) && v >= 0.0) {
    return plain.bytes()
  }
  // A double's remainder is exact; numbers past 2^64 are taken as that, as Rust does.
  let v = if v >= 18446744073709551615.0 {
    5.0
  } else {
    @values.round_half_away(v) % 10.0
  }
  palette[v.to_int()]
}

///|
/// The properties that the cloud can be coloured and filtered by: the coordinates, then the file's.
pub fn PointCloud::property_names(self : PointCloud) -> Array[String] {
  let out = [..coordinates]
  for c in self.complex.columns {
    if !out.contains(c.name) {
      out.push(c.name)
    }
  }
  out
}

///|
/// The smallest and largest value of a property.
pub fn PointCloud::span(
  self : PointCloud,
  property : String,
) -> (Double, Double)? {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for c in self.complex.columns {
    if c.name == property {
      for v in c.values {
        let v = v.to_double()
        if @values.is_finite(v) {
          lo = least(lo, v)
          hi = most(hi, v)
        }
      }
    }
  }
  if lo <= hi {
    return Some((lo, hi))
  }
  guard self.bounds() is Some((a, b)) else { return None }
  match property {
    "x" => Some((a.x, b.x))
    "y" => Some((a.y, b.y))
    "z" => Some((a.z, b.z))
    _ => None
  }
}

///|
/// The heights between which all but the lowest and highest 2 % of the points are.
fn PointCloud::auto_heights(self : PointCloud) -> (Double, Double)? {
  let n = self.length()
  if n == 0 {
    return None
  }
  let step = (n + HEIGHT_SAMPLES - 1) / HEIGHT_SAMPLES
  let z = []
  for i = 0; i < n; i = i + step {
    z.push(self.point(i).z)
  }
  z.sort_by((a, b) => a.compare(b))
  let last = (z.length() - 1).to_double()
  let lo = z[@values.round_half_away(last * HEIGHT_TAIL).to_int()]
  let hi = z[@values.round_half_away(last * (1.0 - HEIGHT_TAIL)).to_int()]
  Some(if hi - lo > 1.0e-9 { (lo, hi) } else { (lo - 0.5, lo + 0.5) })
}

///|
/// The heights that the ramp runs between: its own, or those worked out from the points.
pub fn PointCloud::heights(self : PointCloud) -> (Double, Double)? {
  match self.height_range {
    Some(r) => Some(r)
    None => self.auto_heights()
  }
}

///|
/// A range for a ramp: a single value gets one unit around it.
fn ramp_range(r : (Double, Double)) -> (Double, Double) {
  if r.1 > r.0 {
    r
  } else {
    (r.0 - 0.5, r.0 + 0.5)
  }
}

///|
/// What the ramp of colours runs between: what is set, or else, by a property, just the values that
/// it has on what the filters keep. `None` when no ramp is shown.
pub fn PointCloud::color_range(self : PointCloud) -> (Double, Double)? {
  let property = match (self.color_by, self.color_property) {
    (Height, _) => return self.heights()
    (Property, Some(name)) => name
    _ => return None
  }
  if self.height_range is Some(r) {
    return Some(r)
  }
  guard self.span(property) is Some(span) else { return None }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let whole = self.each_part(part => {
    guard self.source(property, part.on) is Some(source) else { return }
    if part.size > 0.0 {
      for c in part.corners {
        let v = self.at_corner(source, part, c)
        if @values.is_finite(v) {
          lo = least(lo, v)
          hi = most(hi, v)
        }
      }
    }
  })
  if whole && lo <= hi {
    return Some(ramp_range((lo, hi)))
  }
  // Nothing is kept: the span within the ranges that filter this property.
  let mut shown = span
  for f in self.filters {
    if f.property == property && f.keep is Range(a, b) {
      shown = (most(shown.0, a), least(shown.1, b))
    }
  }
  Some(if shown.0 <= shown.1 { ramp_range(shown) } else { span })
}

///|
/// Where the values of a property come from on one kind of element.
priv enum Source {
  /// A coordinate of each corner in the design.
  Coordinate(Int32)
  /// The number of each corner's point.
  Corners(Array[Float])
  /// The element's own number.
  Element(Array[Float])
}

///|
fn PointCloud::source(
  self : PointCloud,
  name : String,
  on : @meshio.On,
) -> Source? {
  if coordinates.search(name) is Some(k) {
    return Some(Coordinate(k))
  }
  if self.complex.column(name, on) is Some(c) {
    return Some(Element(c.values))
  }
  self.complex.column(name, Point).map(c => Corners(c.values))
}

///|
/// Part of an element that the filters keep: a point, a stretch of a segment or a polygon in a
/// triangle.
priv struct Part {
  on : @meshio.On
  /// Which element of its kind it is part of, and that one's points.
  element : Int32
  points : Array[Int32]
  /// The length or area of the element; 1 for a point.
  size : Double
  /// Each corner as the weights of the element's second and third points.
  corners : Array[(Double, Double)]
}

///|
/// The value at each of an element's points.
fn PointCloud::values_of(
  self : PointCloud,
  source : Source,
  element : Int32,
  points : Array[Int32],
) -> Array[Double] {
  match source {
    Coordinate(k) =>
      points.map(i => {
        let p = self.point(i)
        match k {
          0 => p.x
          1 => p.y
          _ => p.z
        }
      })
    Corners(v) => points.map(i => v[i].to_double())
    Element(v) => points.map(_ => v[element].to_double())
  }
}

///|
fn mixed(values : Array[Double], at : (Double, Double)) -> Double {
  let mut out = values[0]
  if values.length() > 1 {
    out += (values[1] - values[0]) * at.0
  }
  if values.length() > 2 {
    out += (values[2] - values[0]) * at.1
  }
  out
}

///|
fn PointCloud::at_corner(
  self : PointCloud,
  source : Source,
  part : Part,
  corner : (Double, Double),
) -> Double {
  mixed(self.values_of(source, part.element, part.points), corner)
}

///|
/// Whether a filter keeps a value.
fn Keep::has(self : Keep, v : Double) -> Bool {
  match self {
    Range(lo, hi) => v >= lo && v <= hi
    Values(list) => {
      let n = (v + 0.5).floor()
      list.any(k => k.to_double() == n)
    }
  }
}

///|
/// The part of a stretch or polygon where a linear function isn't negative.
fn clip(
  corners : Array[(Double, Double)],
  f : (Double, Double) -> Double,
) -> Array[(Double, Double)] {
  let out = []
  let n = corners.length()
  for i, p in corners {
    // A stretch has one side, a polygon as many as corners.
    let q = if n == 2 && i == 1 { p } else { corners[(i + 1) % n] }
    let a = f(p.0, p.1)
    let b = f(q.0, q.1)
    if a >= 0.0 {
      out.push(p)
    }
    if (a >= 0.0) != (b >= 0.0) {
      let t = a / (a - b)
      out.push((p.0 + (q.0 - p.0) * t, p.1 + (q.1 - p.1) * t))
    }
  }
  out
}

///|
/// The parts of `corners` that a filter keeps, `values` being its property's at the element's points.
fn Keep::cut(
  self : Keep,
  corners : Array[(Double, Double)],
  values : Array[Double],
  out : Array[Array[(Double, Double)]],
) -> Unit {
  let at = (s : Double, t : Double) => mixed(values, (s, t))
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for c in corners {
    let v = at(c.0, c.1)
    if v.is_nan() {
      return
    }
    lo = least(lo, v)
    hi = most(hi, v)
  }
  let between = (a : Double, b : Double) => {
    if !(hi > lo) || (lo >= a && hi <= b) {
      if self.has(lo) {
        out.push(corners)
      }
      return
    }
    if !(most(a, lo) < least(b, hi)) {
      return
    }
    let mut rest = corners
    if lo < a {
      rest = clip(rest, (s, t) => at(s, t) - a)
    }
    if hi > b {
      rest = clip(rest, (s, t) => b - at(s, t))
    }
    if rest.length() >= corners.length().clamp(min=1, max=3) {
      out.push(rest)
    }
  }
  match self {
    Range(a, b) => between(a, b)
    Values(list) => {
      if !(hi > lo) {
        between(lo, hi)
        return
      }
      for i, v in list {
        if !list[:i].contains(v) {
          between(v.to_double() - 0.5, v.to_double() + 0.5)
        }
      }
    }
  }
}

///|
/// The points that no segment or triangle ends on: those shown as dots.
fn PointCloud::dots(self : PointCloud) -> Array[Bool] {
  let out = Array::make(self.length(), true)
  for list in [self.complex.segments, self.complex.triangles] {
    for i in list {
      out[i.reinterpret_as_int()] = false
    }
  }
  out
}

///|
/// How many points no segment or triangle ends on.
pub fn PointCloud::isolated_points(self : PointCloud) -> Int32 {
  if self.complex.segments.is_empty() && self.complex.triangles.is_empty() {
    return self.length()
  }
  let mut n = 0
  for dot in self.dots() {
    if dot {
      n += 1
    }
  }
  n
}

///|
/// Go through all parts that every filter keeps. An element without a filter's property isn't
/// filtered by it. `false` when there are too many: then not all were given.
fn PointCloud::each_part(self : PointCloud, visit : (Part) -> Unit) -> Bool {
  let filtered = (on : @meshio.On) => {
    self.filters.filter_map(f => {
      self.source(f.property, on).map(s => (f.keep, s))
    })
  }
  let on_points = filtered(Point)
  for i, dot in self.dots() {
    if dot {
      let points = [i]
      if on_points.all(f => f.0.has(self.values_of(f.1, i, points)[0])) {
        visit({
          on: Point,
          element: i,
          points,
          size: 1.0,
          corners: [(0.0, 0.0)],
        })
      }
    }
  }
  let mut count = 0
  let kinds : Array[(@meshio.On, Array[UInt32], Int32)] = [
    (Segment, self.complex.segments, 2),
    (Triangle, self.complex.triangles, 3),
  ]
  for kind in kinds {
    let (on, list, n) = kind
    let filters = filtered(on)
    for element in 0..<(list.length() / n) {
      let points = Array::makei(n, k => {
        list[element * n + k].reinterpret_as_int()
      })
      let start : Array[(Double, Double)] = if n == 2 {
        [(0.0, 0.0), (1.0, 0.0)]
      } else {
        [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0)]
      }
      let mut parts = [start]
      for f in filters {
        let values = self.values_of(f.1, element, points)
        let next = []
        for part in parts {
          f.0.cut(part, values, next)
        }
        parts = next
        count += parts.length()
        if count > MAX_PARTS {
          return false
        }
      }
      if parts.is_empty() {
        continue
      }
      let a = self.point(points[0])
      let u = self.point(points[1]) - a
      let size = if n == 2 {
        u.len()
      } else {
        0.5 * u.cross(self.point(points[2]) - a).len()
      }
      for corners in parts {
        visit({ on, element, points, size, corners, })
      }
    }
  }
  true
}

///|
/// The colour of point `i`, the ramp over `range` (`color_range`).
pub fn PointCloud::color_of(
  self : PointCloud,
  i : Int32,
  range : (Double, Double)?,
) -> (Byte, Byte, Byte) {
  self.color_at(Point, i, [i], (0.0, 0.0), range)
}

///|
/// The colour in an element.
fn PointCloud::color_at(
  self : PointCloud,
  on : @meshio.On,
  element : Int32,
  points : Array[Int32],
  corner : (Double, Double),
  range : (Double, Double)?,
) -> (Byte, Byte, Byte) {
  let ramp_at = (v : Double) => {
    match range {
      Some((lo, hi)) if hi > lo && !v.is_nan() => ramp((v - lo) / (hi - lo))
      _ => plain.bytes()
    }
  }
  match self.color_by {
    Single => self.color.unwrap_or(plain).bytes()
    Height => ramp_at(mixed(points.map(i => self.point(i).z), corner))
    Property => {
      guard self.color_property is Some(name) &&
        self.source(name, on) is Some(source) else {
        return plain.bytes()
      }
      let v = mixed(self.values_of(source, element, points), corner)
      if self.complex.integer(name) {
        label_color(v)
      } else {
        ramp_at(v)
      }
    }
    File => {
      if self.colors.is_empty() {
        return plain.bytes()
      }
      let mix = (k : Int32) => {
        channel_of(
          mixed(points.map(i => self.colors[i * 3 + k].to_double()), corner),
        )
      }
      (mix(0), mix(1), mix(2))
    }
  }
}

///|
/// What there is to draw of a cloud: only what its filters keep, cut where they cut it.
pub struct Drawn {
  /// Where the positions are measured from, in the design.
  origin : @values.Vec3
  /// x, y and z of each dot, of the ends of each line and of the corners of each triangle, and
  /// red, green and blue of the same.
  dots : Array[Float]
  dot_colors : Array[Byte]
  lines : Array[Float]
  line_colors : Array[Byte]
  triangles : Array[Float]
  triangle_colors : Array[Byte]
}

///|
/// What to draw of a cloud, whether it is visible or not. Raises when its filters cut it into too
/// many parts.
pub fn PointCloud::drawn(self : PointCloud) -> Drawn raise Refused {
  let origin = self.transform.point(self.origin)
  let out = {
    origin,
    dots: [],
    dot_colors: [],
    lines: [],
    line_colors: [],
    triangles: [],
    triangle_colors: [],
  }
  let range = self.color_range()
  let put = (
    to : Array[Float],
    colors : Array[Byte],
    part : Part,
    corner : (Double, Double),
  ) => {
    let at = part.points.map(i => self.point(i))
    let p = @values.vec3(
      mixed(at.map(p => p.x), corner),
      mixed(at.map(p => p.y), corner),
      mixed(at.map(p => p.z), corner),
    )
    to.push(Float::from_double(p.x - origin.x))
    to.push(Float::from_double(p.y - origin.y))
    to.push(Float::from_double(p.z - origin.z))
    let c = self.color_at(part.on, part.element, part.points, corner, range)
    colors.push(c.0)
    colors.push(c.1)
    colors.push(c.2)
  }
  let whole = self.each_part(part => {
    let c = part.corners
    match part.on {
      Point => put(out.dots, out.dot_colors, part, c[0])
      Segment =>
        for corner in c {
          put(out.lines, out.line_colors, part, corner)
        }
      Triangle =>
        for i in 1..<(c.length() - 1) {
          for corner in [c[0], c[i], c[i + 1]] {
            put(out.triangles, out.triangle_colors, part, corner)
          }
        }
    }
  })
  if !whole {
    refuse(
      "point cloud `\{self.name}`: its filters cut it into more parts than can be shown",
    )
  }
  out
}
