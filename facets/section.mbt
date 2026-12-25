// Ported from solidcore-meshfit's mesh_reconstruction/geometry.rs and mod.rs (`fit_loop`,
// `partial_arc`, `certify_nesting`): the outlines of a mesh's flat ends, with circles and arcs
// where the corners show them. That two outlines don't meet is found from the distances of their
// parts, where the original takes the area they share.

///|
using @values {type Loop2, type Region2, type Seg2, type Vec2, type Plane}

///|
extend Vec2 with @geom.Vec2Geom::{cross, dist, dot, len, len2, normalized}

///|
extend Loop2 with @profile.Loop2Geom::{ccw, contains, reversed, signed_area}

///|
extend Seg2 with @profile.Seg2Geom::{distance_to, end, length, start}

///|
extend Plane with @geom.PlaneGeom::{normal, to_local}

///|
const PI : Double = 3.14159265358979323846

///|
/// A step round an arc is no larger, or its corners are those of a polygon.
const MOST_STEP : Double = PI / 6.0 + 1.0e-8

///|
/// The most corners of an outline.
const MAX_BOUNDARY : Int32 = 8192

///|
/// The most outlines of an end.
const MAX_LOOPS : Int32 = 50

///|
/// How near two points are to be one, for a body of that size.
fn near_for(size : Double, tolerance : Double) -> Double {
  (size.fmax(1.0) * 1.0e-7).fmin(tolerance * 0.01).fmax(1.0e-9)
}

///|
/// The plane through `origin` across `normal`.
fn across(origin : Vec3, normal : Vec3) -> Plane? {
  guard unit(normal) is Some(normal) else { return None }
  let aside = if normal.z.abs() > 0.9 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(-normal.y, normal.x, 0.0)
  }
  guard unit(aside - normal.scale(aside.dot(normal))) is Some(x) &&
    unit(normal.cross(x)) is Some(y) else {
    return None
  }
  Some({ origin, x, y, })
}

///|
fn off_line(a : Vec2, b : Vec2, p : Vec2) -> Double {
  let way = b - a
  let square = way.len2()
  let t = if square > 0.0 { (p - a).dot(way) / square } else { 0.0 }
  (a + way.scale(t.fmax(0.0).fmin(1.0))).dist(p)
}

///|
/// The angle, from 0 to a whole turn.
fn round_turn(angle : Double) -> Double {
  let whole = 2.0 * PI
  let rest = angle - (angle / whole).floor() * whole
  if rest >= whole {
    0.0
  } else {
    rest
  }
}

///|
fn angle_of(p : Vec2) -> Double {
  @det.atan2(p.y, p.x)
}

///|
/// The points where the whole line of a side, or its whole circle, meets another's.
fn crossings(a : Seg2, b : Seg2) -> Array[Vec2] {
  match (a, b) {
    (Line(a=p, b=q), Line(a=r, b=s)) => {
      let (u, v) = (q - p, s - r)
      let turn = u.cross(v)
      if turn == 0.0 {
        return []
      }
      [p + u.scale((r - p).cross(v) / turn)]
    }
    (Line(a=p, b=q), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a=p, b=q)) => {
      guard (q - p).normalized() is Some(way) else { return [] }
      let off = p - center
      let along = -off.dot(way)
      let square = radius * radius - off.len2() + along * along
      if square < -1.0e-9 {
        return []
      }
      let half = square.fmax(0.0).sqrt()
      [p + way.scale(along + half), p + way.scale(along - half)]
    }
    (Arc(center=c, radius=r, ..), Arc(center=d, radius=s, ..)) => {
      let between = d - c
      let length = between.len()
      if length <= 1.0e-12 {
        return []
      }
      let x = (r * r - s * s + length * length) / (2.0 * length)
      let square = r * r - x * x
      if square < -1.0e-9 {
        return []
      }
      let way = between.over(length)
      let middle = c + way.scale(x)
      let aside = @values.vec2(-way.y, way.x).scale(square.fmax(0.0).sqrt())
      [middle + aside, middle - aside]
    }
    _ => []
  }
}

///|
/// How near two sides of outlines come.
fn sides_apart(a : Seg2, b : Seg2) -> Double {
  let mut least = 1.0 / 0.0
  for p in crossings(a, b) {
    least = least.fmin(a.distance_to(p).fmax(b.distance_to(p)))
  }
  for p in [a.start(), a.end()] {
    least = least.fmin(b.distance_to(p))
  }
  for p in [b.start(), b.end()] {
    least = least.fmin(a.distance_to(p))
  }
  // The nearest point of a circle is on the way from its centre.
  let toward = (round : Seg2, other : Seg2) => {
    guard round is Arc(center~, radius~, ..) else { return }
    let foot = match other {
      Line(a~, b~) => {
        guard (b - a).normalized() is Some(way) else { return }
        a + way.scale((center - a).dot(way))
      }
      Arc(center=c, ..) => c
      _ => return
    }
    guard (foot - center).normalized() is Some(way) else { return }
    for p in [center + way.scale(radius), center - way.scale(radius)] {
      least = least.fmin(round.distance_to(p) + other.distance_to(p))
    }
  }
  toward(a, b)
  toward(b, a)
  least
}

///|
/// The box about a side.
fn box_of(s : Seg2) -> (Double, Double, Double, Double) {
  match s {
    Arc(center=c, radius=r, ..) => (c.x - r, c.y - r, c.x + r, c.y + r)
    _ => {
      let (a, b) = (s.start(), s.end())
      (a.x.fmin(b.x), a.y.fmin(b.y), a.x.fmax(b.x), a.y.fmax(b.y))
    }
  }
}

///|
/// Whether no two outlines come within `near` of each other, nor two sides of one that don't
/// follow each other. False where that is too much to look at.
fn apart(loops : Array[Loop2], near : Double) -> Bool {
  let all = []
  for k, lp in loops {
    for i, s in lp.segs {
      all.push((box_of(s), k, i, s))
    }
  }
  all.sort_by((a, b) => a.0.0.compare(b.0.0))
  let mut work = 0
  for i, a in all {
    for j in (i + 1)..<all.length() {
      let b = all[j]
      if b.0.0 > a.0.2 + near {
        break
      }
      work += 1
      if work > 16_000_000 {
        return false
      }
      if b.0.1 > a.0.3 + near || a.0.1 > b.0.3 + near {
        continue
      }
      let n = loops[a.1].segs.length()
      if a.1 == b.1 && ((a.2 + 1) % n == b.2 || (b.2 + 1) % n == a.2) {
        // They meet in a corner; nowhere else.
        let ends = [b.3.start(), b.3.end()].filter(p => {
          a.3.distance_to(p) <= near
        })
        if crossings(a.3, b.3).any(p => {
            a.3.distance_to(p) <= near &&
            b.3.distance_to(p) <= near &&
            ends.all(q => q.dist(p) > 100.0 * near)
          }) {
          return false
        }
        continue
      }
      if sides_apart(a.3, b.3) <= near {
        return false
      }
    }
  }
  true
}

///|
/// The outlines as regions with holes, by which of the corners given lies in which; `fitted` are
/// the same outlines with arcs.
fn nest(raw : Array[Loop2], fitted : Array[Loop2]) -> Array[Region2]? {
  let regions : Array[Region2] = []
  let holes = []
  for i, lp in raw {
    let probe = lp.segs[0].start()
    let mut owners = 0
    for j, other in raw {
      if j != i && other.contains(probe) {
        owners += 1
      }
    }
    if owners % 2 == 0 {
      regions.push({ outer: fitted[i].ccw(), holes: [], })
    } else {
      holes.push((probe, fitted[i].ccw().reversed()))
    }
  }
  for hole in holes {
    let mut owner : Region2? = None
    let mut best = 1.0 / 0.0
    for region in regions {
      if region.outer.contains(hole.0) {
        let area = region.outer.signed_area().abs()
        if area < best {
          best = area
          owner = Some(region)
        }
      }
    }
    guard owner is Some(region) else { return None }
    region.holes.push(hole.1)
  }
  Some(regions)
}

///|
/// Without the corners between two sides in one line.
fn straight_corners(points : Array[Vec2], near : Double) -> Array[Vec2] {
  let points = points.copy()
  let near = near / points.length().max(1).to_double()
  let mut i = 0
  while points.length() > 3 && i < points.length() {
    let n = points.length()
    if off_line(points[(i + n - 1) % n], points[(i + 1) % n], points[i]) <= near {
      points.remove(i) |> ignore
      i = if i == n - 1 { 0 } else { (i - 1).max(0) }
    } else {
      i += 1
    }
  }
  points
}

///|
/// The corners from the sharpest on, and that one again.
fn from_sharpest(points : Array[Vec2]) -> Array[Vec2] {
  let n = points.length()
  let mut first = 0
  let mut most = -1.0
  for i in 0..<n {
    let a = points[i] - points[(i + n - 1) % n]
    let b = points[(i + 1) % n] - points[i]
    let turn = @det.atan2(a.cross(b), a.dot(b)).abs()
    if turn >= most {
      most = turn
      first = i
    }
  }
  Array::makei(n + 1, i => points[(first + i) % n])
}

///|
/// How far some corners in order go round a centre, all one way in small steps whose chords stay
/// within `tolerance` of the circle, `loose` being how far the corners are off it.
fn sweep_of(
  points : ArrayView[Vec2],
  center : Vec2,
  radius : Double,
  loose : Double,
  tolerance : Double,
) -> Double? {
  let mut sweep = 0.0
  for i in 1..<points.length() {
    let (a, b) = (points[i - 1] - center, points[i] - center)
    let angle = @det.atan2(a.cross(b), a.dot(b))
    if angle == 0.0 ||
      angle * sweep < 0.0 ||
      angle.abs() > MOST_STEP ||
      radius * (1.0 - @det.cos(angle * 0.5)) + loose > tolerance {
      return None
    }
    sweep += angle
  }
  Some(sweep)
}

///|
/// An arc through both ends of some corners in order, if all of them are on it.
fn arc_through(
  points : ArrayView[Vec2],
  tolerance : Double,
  near : Double,
) -> Seg2? {
  let n = points.length()
  guard n >= 5 else { return None }
  let (first, last) = (points[0], points[n - 1])
  let chord = last - first
  let length = chord.len()
  guard length > near * 10.0 else { return None }
  let mut sum = @values.vec2(0.0, 0.0)
  for p in points {
    sum = sum + p
  }
  let mean = sum.over(n.to_double())
  let mut xx = 0.0
  let mut xy = 0.0
  let mut yy = 0.0
  let mut xq = 0.0
  let mut yq = 0.0
  for p in points {
    let d = p - mean
    let q = d.len2()
    xx += d.x * d.x
    xy += d.x * d.y
    yy += d.y * d.y
    xq += d.x * q
    yq += d.y * q
  }
  let det = xx * yy - xy * xy
  guard det.abs() > (xx + yy) * (xx + yy) * 1.0e-10 else { return None }
  let seed = mean +
    @values.vec2(yy * xq - xy * yq, xx * yq - xy * xq).over(2.0 * det)
  let aside = @values.vec2(-chord.y, chord.x).over(length)
  let middle = (first + last).scale(0.5)
  let center = middle + aside.scale((seed - middle).dot(aside))
  let radius = center.dist(first)
  guard @values.is_finite(radius) && radius > near else { return None }
  let mut loose = 0.0
  for p in points {
    loose = loose.fmax((p.dist(center) - radius).abs())
  }
  guard loose <= near * 5.0 &&
    sweep_of(points, center, radius, loose + near * 10.0, tolerance)
    is Some(sweep) &&
    sweep.abs() >= 0.04 &&
    sweep.abs() <= 2.0 * PI - 0.01 else {
    return None
  }
  Some(Arc(center~, radius~, start=angle_of(first - center), sweep~))
}

///|
/// The whole circle all the corners are on, if there are enough of them to show one.
fn whole_circle(
  points : Array[Vec2],
  tolerance : Double,
  near : Double,
) -> Loop2? {
  let n = points.length()
  guard n >= 12 else { return None }
  let a = points[0]
  let (u, v) = (points[n / 3] - a, points[2 * n / 3] - a)
  let d = 2.0 * u.cross(v)
  guard d.abs() > near * near else { return None }
  let center = a +
    @values.vec2(
      v.y * u.len2() - u.y * v.len2(),
      u.x * v.len2() - v.x * u.len2(),
    ).over(d)
  let radius = center.dist(a)
  guard @values.is_finite(radius) &&
    radius > near &&
    points.all(p => (center.dist(p) - radius).abs() <= near * 3.0) &&
    sweep_of([..points, a], center, radius, near * 10.0, tolerance)
    is Some(sweep) &&
    (sweep.abs() - 2.0 * PI).abs() <= 1.0e-7 else {
    return None
  }
  Some(Loop2::circle(center, radius))
}

///|
/// The outline through some corners, with a circle or arcs where they are on one, else with
/// straight sides.
fn fit_loop(points : Array[Vec2], tolerance : Double, near : Double) -> Loop2 {
  if whole_circle(points, tolerance, near) is Some(circle) {
    return circle
  }
  let points = straight_corners(points, near)
  let n = points.length()
  if n < 5 {
    return Loop2::polygon(points)
  }
  let ring = from_sharpest(points)
  let mut at = 0
  let mut work = 0
  let segs = []
  while at < n {
    let mut fitted = None
    for end in (at + 4)..<=n {
      work += (end - at + 1) * 2
      if work > 4_000_000 {
        return Loop2::polygon(points)
      }
      guard arc_through(ring[at:end + 1], tolerance, near) is Some(arc) else {
        break
      }
      fitted = Some((end, arc))
    }
    if fitted is Some((end, arc)) {
      segs.push(arc)
      at = end
    } else {
      segs.push(Line(a=ring[at], b=ring[at + 1]))
      at += 1
    }
  }
  { segs, }
}
