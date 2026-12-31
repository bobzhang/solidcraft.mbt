// A face over an opening with four sides, blended from the curves round it. Ported from
// `solidcore/crates/solidcore-kernel/src/geom/form_fill/quad_cap.rs` and `coons` of
// `solidcore/crates/solidcore-nurbs/src/form_fill.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dist, dot}

///|
const MAX_PIECES : Int32 = 64

///|
const MAX_SIDE : Int32 = 256

///|
/// How far the ends of curves that meet may be apart, in mm.
const JOIN : Double = 1.0e-9

///|
/// A piece of a side: which part of the side it is, and its curve from 0 to 1.
pub(all) struct Piece {
  range : (Double, Double)
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
/// The same curve from its other end.
pub fn Piece::reversed(self : Piece) -> Piece {
  {
    range: (1.0 - self.range.1, 1.0 - self.range.0),
    degree: self.degree,
    knots: self.knots.rev().map(k => 1.0 - k),
    points: self.points.rev(),
  }
}

///|
priv struct Row {
  space : @nurbs.Space
  points : Array[@geom.HPoint]
}

///|
fn proper(h : @geom.HPoint) -> Bool {
  h.w > @double.min_positive && h.w.is_finite() && h.project() is Some(_)
}

///|
fn meet(a : @geom.HPoint, b : @geom.HPoint) -> Bool {
  match (a.project(), b.project()) {
    (Some(a), Some(b)) => a.dist(b) <= JOIN
    _ => false
  }
}

///|
/// They meet, and with the same weight.
fn same_corner(a : @geom.HPoint, b : @geom.HPoint) -> Bool {
  meet(a, b) &&
  (a.w - b.w).abs() <= 256.0 * 2.220446049250313e-16 * @cmp.maximum(a.w, b.w)
}

///|
fn space_of(
  degree : Int32,
  knots : ArrayView[Double],
) -> @nurbs.Space raise CapError {
  @nurbs.Space::new(degree, knots) catch {
    _ => refuse("invalid quad cap curve")
  }
}

///|
fn embedded(row : Row, target : @nurbs.Space) -> Row raise CapError {
  let points = @nurbs.embed(row.space, row.points, target) catch {
    _ => refuse("quad cap opposite sides have incompatible curves")
  }
  { space: target, points, }
}

///|
/// A side as one curve that starts at `before`, the end of the side before it, with its weight.
fn Row::of(side : Array[Piece], before : @geom.HPoint?) -> Row raise CapError {
  if side.is_empty() {
    refuse("quad cap needs four complete bounded sides")
  }
  let mut degree = 0
  for piece in side {
    degree = @cmp.maximum(degree, piece.degree)
  }
  let knots = Array::make(degree + 1, 0.0)
  let points : Array[@geom.HPoint] = []
  let mut end = 0.0
  let mut last = before
  for n, piece in side {
    let (a, b) = piece.range
    if a != end ||
      !(a < b && b <= 1.0) ||
      piece.points.length() > MAX_SIDE ||
      piece.knots.length() != piece.points.length() + piece.degree + 1 {
      refuse("quad cap curve pieces must partition a bounded unit side")
    }
    let space = space_of(piece.degree, piece.knots)
    if space.domain() != (0.0, 1.0) {
      refuse("quad cap piece has a non-unit curve domain")
    }
    if !piece.points.all(proper) {
      refuse("quad cap curve needs positive finite homogeneous controls")
    }
    let start = piece.points[0]
    if last is Some(old) && !meet(old, start) {
      refuse("quad cap boundary pieces do not meet")
    }
    let scale = (match last {
        Some(old) => old.w
        None => 1.0
      }) /
      start.w
    let own : Row = {
      space,
      points: piece.points.map(h => {
        x: h.x * scale,
        y: h.y * scale,
        z: h.z * scale,
        w: h.w * scale,
      }),
    }
    if !own.points.all(proper) {
      refuse("quad cap weights cannot be normalized")
    }
    let own = if piece.degree == degree {
      own
    } else {
      let raised = @nurbs.Space::polynomial(degree, 0.0, 1.0) catch {
        _ => refuse("invalid quad cap curve degree")
      }
      embedded(own, raised)
    }
    last = own.points.last()
    for i, h in own.points {
      if i > 0 || n == 0 {
        points.push(h)
      }
    }
    if points.length() > MAX_SIDE {
      refuse("a side of the opening has too many points for a quad cap")
    }
    let inner = own.space.knots()
    for i in (degree + 1)..<own.space.count() {
      knots.push(a + (b - a) * inner[i])
    }
    for _ in 0..<(if n + 1 == side.length() { degree + 1 } else { degree }) {
      knots.push(b)
    }
    end = b
  }
  if end != 1.0 {
    refuse("quad cap boundary side is incomplete")
  }
  { space: space_of(degree, knots), points, }
}

///|
fn Row::reversed(self : Row) -> Row raise CapError {
  let knots = self.space.knots().to_owned().rev().map(k => 1.0 - k)
  { space: space_of(self.space.degree(), knots), points: self.points.rev(), }
}

///|
/// The same two curves with the same knots.
fn alike(a : Row, b : Row) -> (Row, Row) raise CapError {
  let degree = @cmp.maximum(a.space.degree(), b.space.degree())
  // How often each knot inside is there.
  let breaks : Array[(Double, Int32)] = []
  for row in [a, b] {
    if row.space.degree() != degree &&
      row.space.count() != row.space.degree() + 1 {
      refuse("quad cap opposite sides have incompatible spline degrees")
    }
    let own : Map[Double, Int32] = Map([])
    for k in row.space.knots() {
      if k > 0.0 && k < 1.0 {
        own[k] = own.get(k).unwrap_or(0) + 1
      }
    }
    for k, count in own {
      match breaks.search_by(b => b.0 == k) {
        Some(i) => breaks[i] = (k, @cmp.maximum(breaks[i].1, count))
        None => breaks.push((k, count))
      }
    }
  }
  breaks.sort_by((a, b) => a.0.compare(b.0))
  let knots = Array::make(degree + 1, 0.0)
  for b in breaks {
    for _ in 0..<b.1 {
      knots.push(b.0)
    }
  }
  if knots.length() > MAX_SIDE {
    refuse("a side of the opening has too many points for a quad cap")
  }
  for _ in 0..<=degree {
    knots.push(1.0)
  }
  let target = space_of(degree, knots)
  (embedded(a, target), embedded(b, target))
}

///|
/// Of each point the mean of the knots that it answers to.
fn stations(space : @nurbs.Space) -> Array[Double] {
  let degree = space.degree()
  let knots = space.knots()
  Array::makei(space.count(), i => {
    let mut sum = 0.0
    for k in 1..<=degree {
      sum += knots[i + k]
    }
    sum / degree.to_double()
  })
}

///|
fn blend(a : @geom.HPoint, b : @geom.HPoint, t : Double) -> @geom.HPoint {
  let of = (a : Double, b : Double) => a * (1.0 - t) + b * t
  { x: of(a.x, b.x), y: of(a.y, b.y), z: of(a.z, b.z), w: of(a.w, b.w), }
}

///|
/// The patch over an opening with these four sides, each from its start to its end and one after the
/// other the way round. It has the sides as its own, from (0, 0) along u on. It is proved to fold
/// nowhere, or lies in a plane inside sides that go round simply: then only its sides count. `plane`
/// gives the coordinates in the plane that a patch lies in.
pub fn quad_cap(
  sides : Array[Array[Piece]],
  plane~ : (@nurbs.NurbsSurface) -> ((@values.Vec3) -> (Double, Double))?,
) -> @nurbs.NurbsSurface raise CapError {
  guard sides is [first, second, third, fourth] &&
    first.length() + second.length() + third.length() + fourth.length() <=
    MAX_PIECES else {
    refuse("quad cap needs four complete bounded sides")
  }
  let bottom = Row::of(first, None)
  let right = Row::of(second, bottom.points.last())
  let top = Row::of(third, right.points.last())
  let left = Row::of(fourth, top.points.last())
  if !same_corner(bottom.points[0], left.points[left.points.length() - 1]) {
    refuse("quad cap boundary positions or weights do not close")
  }
  let (bottom, top) = alike(bottom, top.reversed())
  let (left, right) = alike(left.reversed(), right)
  let xs = stations(bottom.space)
  let ys = stations(left.space)
  let (nu, nv) = (xs.length(), ys.length())
  let p00 = bottom.points[0]
  let p10 = bottom.points[nu - 1]
  let p01 = top.points[0]
  let p11 = top.points[nu - 1]
  if !(same_corner(p00, left.points[0]) &&
    same_corner(p10, right.points[0]) &&
    same_corner(p01, left.points[nv - 1]) &&
    same_corner(p11, right.points[nv - 1])) {
    refuse("Coons corner positions or homogeneous weights disagree")
  }
  let points = []
  let weights = []
  for j, y in ys {
    for i, x in xs {
      let h = if j == 0 {
        bottom.points[i]
      } else if j + 1 == nv {
        top.points[i]
      } else if i == 0 {
        left.points[j]
      } else if i + 1 == nu {
        right.points[j]
      } else {
        let a = blend(bottom.points[i], top.points[i], y)
        let b = blend(left.points[j], right.points[j], x)
        let c = blend(blend(p00, p10, x), blend(p01, p11, x), y)
        (
          {
            x: a.x + b.x - c.x,
            y: a.y + b.y - c.y,
            z: a.z + b.z - c.z,
            w: a.w + b.w - c.w,
          } : @geom.HPoint)
      }
      guard proper(h) && h.project() is Some(p) else {
        refuse("a rational Coons patch needs positive finite weights")
      }
      points.push(p)
      weights.push(h.w)
    }
  }
  let degree = (bottom.space.degree(), left.space.degree())
  let patch = @nurbs.NurbsSurface::new(
    degree,
    (bottom.space.knots(), left.space.knots()),
    points,
    weights,
  ) catch {
    _ => refuse("quad cap has invalid homogeneous tensor controls")
  }
  if !certify(degree, patch.knots(), (nu, nv), patch.homogeneous()) &&
    !(plane(patch) is Some(flat) && simple_rim(patch, flat)) {
    refuse("quad cap has no conservative regularity certificate")
  }
  patch
}

///|
/// Whether the sides of a flat patch go round simply: each advances along the line between its ends
/// and stays between the two ways from the centre to them, as its points do.
fn simple_rim(
  patch : @nurbs.NurbsSurface,
  flat : (@values.Vec3) -> (Double, Double),
) -> Bool {
  let (nu, nv) = patch.count()
  let net = patch.homogeneous()
  let n = net.length()
  let at = (side : Int32, i : Int32) => {
    let place = match side {
      0 => i
      1 => (i + 1) * nu - 1
      2 => n - 1 - i
      _ => (nv - 1 - i) * nu
    }
    net[place].project().map(flat)
  }
  guard (at(0, 0), at(1, 0), at(2, 0), at(3, 0))
    is (Some(a), Some(b), Some(c), Some(d)) else {
    return false
  }
  let corners = [a, b, c, d]
  let center = corners.fold(init=(0.0, 0.0), (sum, p) => {
    (sum.0 + p.0 * 0.25, sum.1 + p.1 * 0.25)
  })
  let sub = (a : (Double, Double), b : (Double, Double)) => {
    (a.0 - b.0, a.1 - b.1)
  }
  let cross = (a : (Double, Double), b : (Double, Double)) => {
    a.0 * b.1 - a.1 * b.0
  }
  let mut scale = 0.0
  for p in corners {
    let (x, y) = sub(p, center)
    scale = @cmp.maximum(scale, @cmp.maximum(x.abs(), y.abs()))
  }
  let margin = 128.0 * 2.220446049250313e-16 * scale * scale
  for side, start in corners {
    let end = corners[(side + 1) % 4]
    let count = if side % 2 == 0 { nu } else { nv }
    let (from, to) = (sub(start, center), sub(end, center))
    let chord = sub(end, start)
    if !(cross(from, to) > margin) {
      return false
    }
    let mut last = start
    for i in 1..<count {
      guard at(side, i) is Some(p) else { return false }
      let way = sub(p, center)
      let step = sub(p, last)
      if !(step.0 * chord.0 + step.1 * chord.1 > margin) ||
        (
          i + 1 < count &&
          !(cross(from, way) > margin && cross(way, to) > margin)
        ) {
        return false
      }
      last = p
    }
  }
  true
}
