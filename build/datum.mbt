// Planes, lines and points laid out on other geometry. Ported from
// `solidcore/crates/solidcore-kernel/src/geom/datum.rs`, its `surface.rs` and `curve.rs`,
// `plane_onto_line` of `solidcore/crates/cad-geom/src/affine.rs`, `Plane::from_normal` of
// `solidcore/crates/cad-geom/src/plane_geom.rs`, `onto_axis` and `angle_axis_plane` of
// `crates/doc/src/document.rs`, and the words of `crates/doc/src/construct.rs`.

///|
/// A line: a point of it and its unit direction.
priv struct Line {
  origin : @values.Vec3
  dir : @values.Vec3
}

///|
/// Why a construction has no one answer.
priv suberror DatumRefusal {
  ParallelPlanes
  ParallelLines
  LineParallelToPlane
  LineSquareToPlane
  CoincidentPoints
  CollinearPoints
  PointOnAxis
  NotCoplanar
  NotStraight
  NotCircular
  ReferenceAlongAxis
  BehindApex
  NoDirection
  NoAxis
  NotFinite
}

///|
fn DatumRefusal::text(self : DatumRefusal) -> String {
  match self {
    ParallelPlanes => "the planes are parallel"
    ParallelLines => "the lines are parallel"
    LineParallelToPlane => "the line is parallel to the plane"
    LineSquareToPlane => "the line is square to the plane"
    CoincidentPoints => "the points coincide"
    CollinearPoints => "the points are on one line"
    PointOnAxis => "the point is on the axis"
    NotCoplanar => "the lines are not in one plane"
    NotStraight => "the curve is not straight"
    NotCircular => "the curve is not circular"
    ReferenceAlongAxis => "the reference direction is parallel to the axis"
    BehindApex => "the point is behind the cone's apex"
    NoDirection => "the direction has no length"
    NoAxis => "the surface is not a cylinder, cone or torus"
    NotFinite => "a coordinate not finite"
  }
}

///|
/// How far apart points are still one.
const DATUM_LINEAR : Double = 1.0e-5

///|
/// How far past its given points a datum is used: a tilt is read over it.
const DATUM_REACH : Double = 50.0

///|
fn all_finite(points : Array[@values.Vec3]) -> Unit raise DatumRefusal {
  if !points.all(p => p.is_finite()) {
    raise NotFinite
  }
}

///|
fn unit_of(v : @values.Vec3) -> @values.Vec3 raise DatumRefusal {
  match @geom.directed_unit(v) {
    Some(u) => u
    None => raise NoDirection
  }
}

///|
/// The diagonal of the box that holds the points, grown by the model's size.
fn datum_extent(points : Array[@values.Vec3]) -> Double {
  let reach = (f : (@values.Vec3) -> Double) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for p in points {
      lo = fmin(lo, f(p))
      hi = fmax(hi, f(p))
    }
    hi - lo
  }
  let diagonal = if points.is_empty() {
    0.0
  } else {
    @values.vec3(reach(p => p.x), reach(p => p.y), reach(p => p.z)).len()
  }
  fmax(diagonal, DATUM_LINEAR) + DATUM_REACH
}

///|
/// Whether a tilt of that sine moves nothing out of tolerance over `extent`.
fn tilt_within(sine : Double, extent : Double) -> Bool {
  sine.abs() * extent <= DATUM_LINEAR
}

///|
fn parallel_over(a : @values.Vec3, b : @values.Vec3, extent : Double) -> Bool {
  tilt_within(a.cross(b).len(), extent)
}

///|
/// The plane at `origin` with a unit normal and an x axis square to it.
fn framed(
  origin : @values.Vec3,
  normal : @values.Vec3,
  x : @values.Vec3,
) -> @values.Plane {
  { origin, x, y: normal.cross(x), }
}

///|
/// Flat planes keep the world's x, others go along the horizontal (`Plane::from_normal`).
fn plane_from_normal(
  origin : @values.Vec3,
  normal : @values.Vec3,
) -> @values.Plane? {
  guard normal.normalized() is Some(n) else { return None }
  let to = if n.dot(@values.vec3_z).abs() > 0.9 {
    @values.vec3_x
  } else {
    @values.vec3_z.cross(n)
  }
  guard (to - n.scale(to.dot(n))).normalized() is Some(x) else { return None }
  @geom.plane_new(origin, x, n.cross(x))
}

///|
fn three_plane_point(
  planes : (
    (@values.Vec3, @values.Vec3),
    (@values.Vec3, @values.Vec3),
    (@values.Vec3, @values.Vec3),
  ),
) -> @values.Vec3? {
  let ((o1, n1), (o2, n2), (o3, n3)) = planes
  let det = n1.dot(n2.cross(n3))
  if det == 0.0 || !@values.is_finite(det) {
    return None
  }
  let work = n2.cross(n3).scale(o1.dot(n1)) +
    n3.cross(n1).scale(o2.dot(n2)) +
    n1.cross(n2).scale(o3.dot(n3))
  Some(@values.vec3(work.x / det, work.y / det, work.z / det))
}

///|
/// Where two planes meet.
fn planes_meet(a : @values.Plane, b : @values.Plane) -> Line raise DatumRefusal {
  let (na, nb) = (a.normal(), b.normal())
  all_finite([a.origin, na, b.origin, nb])
  if parallel_over(na, nb, datum_extent([a.origin, b.origin])) {
    raise ParallelPlanes
  }
  let dir = unit_of(na.cross(nb))
  // The point of the line nearest the middle of the origins.
  match
    three_plane_point(
      ((a.origin, na), (b.origin, nb), ((a.origin + b.origin).scale(0.5), dir)),
    ) {
    Some(origin) => { origin, dir, }
    None => raise ParallelPlanes
  }
}

///|
fn three_planes(
  a : @values.Plane,
  b : @values.Plane,
  c : @values.Plane,
) -> @values.Vec3 raise DatumRefusal {
  let (na, nb, nc) = (a.normal(), b.normal(), c.normal())
  all_finite([a.origin, na, b.origin, nb, c.origin, nc])
  let extent = datum_extent([a.origin, b.origin, c.origin])
  if parallel_over(na, nb, extent) ||
    parallel_over(na, nc, extent) ||
    parallel_over(nb, nc, extent) {
    raise ParallelPlanes
  }
  if tilt_within(planes_meet(a, b).dir.dot(nc), extent) {
    raise ParallelLines
  }
  match three_plane_point(((a.origin, na), (b.origin, nb), (c.origin, nc))) {
    Some(p) => p
    None => raise ParallelLines
  }
}

///|
fn line_meets_plane(
  l : Line,
  p : @values.Plane,
) -> @values.Vec3 raise DatumRefusal {
  let n = p.normal()
  all_finite([l.origin, l.dir, p.origin, n])
  let along = l.dir.dot(n)
  if tilt_within(along, datum_extent([l.origin, p.origin])) || along == 0.0 {
    raise LineParallelToPlane
  }
  l.origin + l.dir.scale((p.origin - l.origin).dot(n) / along)
}

///|
/// The middle of the shortest way between two lines, and its length.
fn lines_closest(
  a : Line,
  b : Line,
) -> (@values.Vec3, Double) raise DatumRefusal {
  all_finite([a.origin, a.dir, b.origin, b.dir])
  if parallel_over(a.dir, b.dir, datum_extent([a.origin, b.origin])) {
    raise ParallelLines
  }
  let across = unit_of(a.dir.cross(b.dir))
  let reach = (from : Line, to : Line) => {
    let n = unit_of(across.cross(to.dir))
    let along = from.dir.dot(n)
    if along == 0.0 {
      raise DatumRefusal::ParallelLines
    }
    from.origin + from.dir.scale((to.origin - from.origin).dot(n) / along)
  }
  let pa = reach(a, b)
  let pb = reach(b, a)
  ((pa + pb).scale(0.5), (pa - pb).len())
}

///|
fn line_through_points(
  a : @values.Vec3,
  b : @values.Vec3,
) -> Line raise DatumRefusal {
  all_finite([a, b])
  if (a - b).len() <= DATUM_LINEAR {
    raise CoincidentPoints
  }
  { origin: a, dir: unit_of(b - a), }
}

///|
/// How far `p` is from the line through `at` along `dir`, which may have any length.
fn off_line(at : @values.Vec3, dir : @values.Vec3, p : @values.Vec3) -> Double {
  let square = dir.dot(dir)
  let t = if square < 1.0e-24 { 0.0 } else { (p - at).dot(dir) / square }
  (at + dir.scale(t) - p).len()
}

///|
fn plane_through_lines(a : Line, b : Line) -> @values.Plane raise DatumRefusal {
  all_finite([a.origin, a.dir, b.origin, b.dir])
  let normal = if parallel_over(
      a.dir,
      b.dir,
      datum_extent([a.origin, b.origin]),
    ) {
    if off_line(a.origin, a.dir, b.origin) <= DATUM_LINEAR {
      raise CollinearPoints
    }
    unit_of(a.dir.cross(b.origin - a.origin))
  } else {
    if lines_closest(a, b).1 > DATUM_LINEAR {
      raise NotCoplanar
    }
    unit_of(a.dir.cross(b.dir))
  }
  framed(a.origin, normal, a.dir)
}

///|
fn plane_through_points(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> @values.Plane raise DatumRefusal {
  all_finite([a, b, c])
  if (a - b).len() <= DATUM_LINEAR ||
    (b - c).len() <= DATUM_LINEAR ||
    (a - c).len() <= DATUM_LINEAR {
    raise CoincidentPoints
  }
  let ab = b - a
  if off_line(a, ab, c) <= DATUM_LINEAR {
    raise CollinearPoints
  }
  framed(a, unit_of(ab.cross(c - a)), unit_of(ab))
}

///|
fn plane_through_line_and_point(
  l : Line,
  p : @values.Vec3,
) -> @values.Plane raise DatumRefusal {
  all_finite([l.origin, l.dir, p])
  if off_line(l.origin, l.dir, p) <= DATUM_LINEAR {
    raise PointOnAxis
  }
  framed(l.origin, unit_of(l.dir.cross(p - l.origin)), l.dir)
}

///|
/// Half way between parallel planes, or halving the angle of two that meet.
fn midplane(
  a : @values.Plane,
  b : @values.Plane,
) -> @values.Plane raise DatumRefusal {
  let (na, nb) = (a.normal(), b.normal())
  all_finite([a.origin, na, b.origin, nb])
  if parallel_over(na, nb, datum_extent([a.origin, b.origin])) {
    let h = (b.origin - a.origin).dot(na)
    return framed(a.origin + na.scale(h * 0.5), na, a.x)
  }
  let l = planes_meet(a, b)
  let sense = if na.dot(nb) > 0.0 { 1.0 } else { -1.0 }
  framed(l.origin, unit_of(na + nb.scale(sense)), l.dir)
}

///|
fn plane_perpendicular_through_line(
  p : @values.Plane,
  l : Line,
) -> @values.Plane raise DatumRefusal {
  let n = p.normal()
  all_finite([l.origin, l.dir, p.origin, n])
  if parallel_over(l.dir, n, datum_extent([l.origin, p.origin])) {
    raise LineSquareToPlane
  }
  framed(l.origin, unit_of(l.dir.cross(n)), l.dir)
}

///|
/// `base` moved along its normal to hold `p`.
fn plane_through_point(
  base : @values.Plane,
  p : @values.Vec3,
) -> @values.Plane raise DatumRefusal {
  all_finite([base.origin, base.x, base.y, p])
  let n = base.normal()
  { ..base, origin: base.origin + n.scale((p - base.origin).dot(n)), }
}

///|
/// `base` tilted the least that makes it parallel to the line, and moved to hold it.
fn onto_axis(
  base : @values.Plane,
  at : @values.Vec3,
  dir : @values.Vec3,
) -> @values.Plane raise Failure {
  let square = Failure::Invalid(
    "the axis is square to the plane, so no plane at an angle from it goes through the axis",
  )
  if ![base.origin, base.x, base.y, at, dir].all(p => p.is_finite()) {
    raise square
  }
  let n = base.x.cross(base.y)
  let along = n - dir.scale(dir.dot(n))
  if along.len() <= 1.0e-6 {
    raise square
  }
  guard @geom.directed_unit(along) is Some(to) else { raise square }
  let k = n.cross(to)
  let (sin, cos) = (k.len(), n.dot(to))
  let (x, y) = match @geom.directed_unit(k) {
    Some(k) if sin > 1.0e-12 => {
      let tilt = (v : @values.Vec3) => {
        v.scale(cos) + k.cross(v).scale(sin) + k.scale(k.dot(v) * (1.0 - cos))
      }
      (tilt(base.x), tilt(base.y))
    }
    _ => (base.x, base.y)
  }
  guard @geom.plane_new(base.origin - to.scale(to.dot(base.origin - at)), x, y)
    is Some(plane) else {
    raise Invalid("degenerate plane")
  }
  plane
}

///|
/// A plane through an axis alone: from XY, or from XZ where the axis is square to that.
fn angle_axis_plane(
  xy : @values.Plane,
  at : @values.Vec3,
  dir : @values.Vec3,
) -> @values.Plane raise Failure {
  onto_axis(xy, at, dir) catch {
    _ => onto_axis({ ..xy, y: -xy.normal(), }, at, dir)
  }
}

///|
/// A surface with an axis or a centre, by its parameters.
priv enum Analytic {
  Flat(@values.Vec3, @values.Vec3)
  Round(@values.Vec3, @values.Vec3, Double)
  /// The apex, the axis into the cone, the half angle.
  Pointed(@values.Vec3, @values.Vec3, Double)
  Ball(@values.Vec3, Double)
  Ring(@values.Vec3, @values.Vec3, Double, Double)
}

///|
fn analytic_of(surface : @brep.Surface) -> Analytic? {
  let axis = (frame : @brep.Frame) => {
    @geom.directed_unit(frame.x_axis.cross(frame.y_axis))
  }
  if flat_side(surface) is Some((origin, normal)) {
    return Some(Flat(origin, normal))
  }
  match surface {
    Cylinder(frame~, radius~) =>
      axis(frame).map(z => Analytic::Round(frame.origin, z, radius))
    Cone(frame~, radius_at_origin~, half_angle~) => {
      guard axis(frame) is Some(z) else { return None }
      let t = @det.tan(half_angle)
      if t == 0.0 {
        return Some(Round(frame.origin, z, radius_at_origin))
      }
      Some(
        Pointed(
          frame.origin - z.scale(radius_at_origin / t),
          if half_angle > 0.0 {
            z
          } else {
            -z
          },
          half_angle.abs(),
        ),
      )
    }
    Sphere(frame~, radius~) => Some(Ball(frame.origin, radius))
    BallPatch(center~, radius~) => Some(Ball(center, radius))
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      axis(frame).map(z => {
        Analytic::Ring(frame.origin, z, major_radius, minor_radius)
      })
    _ => None
  }
}

///|
fn Analytic::axis(self : Analytic) -> Line raise DatumRefusal {
  match self {
    Round(origin, dir, _) | Pointed(origin, dir, _) => { origin, dir, }
    // The inner part of a torus wider than its ring is read as no torus.
    Ring(origin, dir, major, _) if major >= 0.0 => { origin, dir, }
    _ => raise NoAxis
  }
}

///|
/// The point of the surface nearest `p`, and the normal there.
fn Analytic::foot(self : Analytic, p : @values.Vec3) -> Line raise DatumRefusal {
  all_finite([p])
  let round = (at : @values.Vec3, axis : @values.Vec3) => {
    let w = p - at
    let r = w - axis.scale(w.dot(axis))
    if r.len() <= DATUM_LINEAR {
      raise DatumRefusal::PointOnAxis
    }
    unit_of(r)
  }
  match self {
    Flat(at, n) => { origin: p - n.scale((p - at).dot(n)), dir: n, }
    Round(at, axis, radius) => {
      let rho = round(at, axis)
      {
        origin: at + axis.scale((p - at).dot(axis)) + rho.scale(radius),
        dir: rho,
      }
    }
    Ball(at, radius) => {
      if (p - at).len() <= DATUM_LINEAR {
        raise PointOnAxis
      }
      let rho = unit_of(p - at)
      { origin: at + rho.scale(radius), dir: rho, }
    }
    Pointed(apex, axis, half) => {
      let rho = round(apex, axis)
      let (s, c) = (@det.sin(half), @det.cos(half))
      let generator = axis.scale(c) + rho.scale(s)
      let along = (p - apex).dot(generator)
      if along <= DATUM_LINEAR {
        raise BehindApex
      }
      {
        origin: apex + generator.scale(along),
        dir: rho.scale(c) - axis.scale(s),
      }
    }
    Ring(at, axis, major, minor) => {
      let tube = at + round(at, axis).scale(major)
      let q = p - tube
      if q.len() <= DATUM_LINEAR {
        raise PointOnAxis
      }
      let n = unit_of(q)
      { origin: tube + n.scale(minor), dir: n, }
    }
  }
}

///|
/// Where the surface turns towards a direction, `angle` further about its axis, on the side
/// and at the height of `at`.
fn Analytic::facing(
  self : Analytic,
  at : @values.Vec3,
  towards : @values.Vec3,
  angle : Double,
) -> @values.Vec3 raise DatumRefusal {
  all_finite([at, towards])
  let around = (axis : @values.Vec3, anchor : @values.Vec3) => {
    let t = unit_of(towards)
    if tilt_within(t.cross(axis).len(), datum_extent([at, anchor])) {
      raise DatumRefusal::ReferenceAlongAxis
    }
    let d0 = unit_of(t - axis.scale(t.dot(axis)))
    let d = d0.scale(@det.cos(angle)) + axis.cross(d0).scale(@det.sin(angle))
    let w = at - anchor
    if d.dot(w - axis.scale(w.dot(axis))) < 0.0 {
      -d
    } else {
      d
    }
  }
  match self {
    Flat(_, _) => at
    Round(origin, axis, radius) => {
      let d = around(axis, origin)
      origin + axis.scale((at - origin).dot(axis)) + d.scale(radius)
    }
    Pointed(apex, axis, half) => {
      let d = around(axis, apex)
      let h = (at - apex).dot(axis)
      if h <= DATUM_LINEAR {
        raise BehindApex
      }
      apex + axis.scale(h) + d.scale(h * @det.tan(half))
    }
    Ring(origin, axis, major, minor) =>
      origin + around(axis, origin).scale(major + minor)
    Ball(origin, radius) => {
      if angle != 0.0 {
        raise NoAxis
      }
      let t = unit_of(towards)
      let t = if t.dot(at - origin) < 0.0 { -t } else { t }
      origin + t.scale(radius)
    }
  }
}

///|
/// The line an edge is, when it is straight.
fn edge_line(edge : @brep.Edge) -> Line raise DatumRefusal {
  let straight = (points : Array[@values.Vec3]) => {
    guard points is [first, .., last] else { raise DatumRefusal::NotStraight }
    all_finite(points)
    let chord = last - first
    if chord.len() <= DATUM_LINEAR ||
      points.any(q => off_line(first, chord, q) > DATUM_LINEAR) {
      raise DatumRefusal::NotStraight
    }
    ({ origin: first, dir: unit_of(chord), } : Line)
  }
  match edge.curve {
    Line(start~, end~) => {
      all_finite([start, end])
      if (end - start).len() <= DATUM_LINEAR {
        raise NoDirection
      }
      { origin: start, dir: unit_of(end - start), }
    }
    Spline(points~, ..) => straight(points)
    RationalSpline(homogeneous~, ..) => {
      if homogeneous.any(h => !(h.w > 0.0)) {
        raise NotFinite
      }
      straight(
        homogeneous.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)),
      )
    }
    _ => raise NotStraight
  }
}

///|
/// The centre and axis of a round edge.
fn edge_circle(edge : @brep.Edge) -> Line raise DatumRefusal {
  match edge.curve {
    Circle(frame~, ..) => {
      all_finite([frame.origin, frame.x_axis, frame.y_axis])
      { origin: frame.origin, dir: unit_of(frame.x_axis.cross(frame.y_axis)), }
    }
    _ => raise NotCircular
  }
}
