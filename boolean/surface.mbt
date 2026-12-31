// Not a port (see error.mbt): the surfaces of the engine. Each is known by its signed
// distance and unit gradient, outward positive (away from the axis, the centre, along a
// plane's normal), and by a chart: arc length and height on a cylinder, angle and height on
// a cone, longitude and latitude on a sphere, all about the frame's z.

///|
priv enum Srf {
  Plane(
    o~ : @values.Vec3,
    x~ : @values.Vec3,
    y~ : @values.Vec3,
    n~ : @values.Vec3,
  )
  Cylinder(Axis, r~ : Double)
  /// `r0` at the axis' origin, `k` the radius gained per unit height, `c` the cosine of the
  /// half angle.
  Cone(Axis, r0~ : Double, k~ : Double, c~ : Double)
  Sphere(Axis, r~ : Double)
  /// A tube of radius `r` about the circle of radius `big` round the axis, `r < big`.
  Torus(Axis, big~ : Double, r~ : Double)
  /// A free-form curve swept along a line.
  Wall(Wall)
  /// Any other free-form surface.
  Net(Net)
  Spun(Spun)
  Cap(Cap)
  /// Anything else, by the name of its kind: carried along where nothing meets it.
  Other(String)
}

///|
priv struct Axis {
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
fn Axis::new(f : @brep.Frame) -> Axis {
  { o: f.origin, x: f.x_axis, y: f.y_axis, z: f.x_axis.cross(f.y_axis), }
}

///|
/// The point's coordinates on the axis' frame.
fn Axis::in_frame(self : Axis, p : @values.Vec3) -> (Double, Double, Double) {
  let v = p - self.o
  (v.dot(self.x), v.dot(self.y), v.dot(self.z))
}

///|
/// The unit vector away from the axis at angle `th`, and the one along the turn.
fn Axis::spoke(self : Axis, th : Double) -> (@values.Vec3, @values.Vec3) {
  let (s, c) = @det.sin_cos(th)
  (along(self.x.scale(c), s, self.y), along(self.y.scale(c), -s, self.x))
}

///|
fn Srf::name(self : Srf) -> String {
  match self {
    Plane(..) => "plane"
    Cylinder(_, ..) => "cylinder"
    Cone(_, ..) => "cone"
    Sphere(_, ..) => "sphere"
    Torus(_, ..) => "torus"
    Wall(_) | Net(_) | Spun(_) | Cap(_) => "spline surface"
    Other(s) => s
  }
}

///|
/// The signed distance from the surface (a cone's from its near nappe, first order near it).
fn Srf::dist(self : Srf, p : @values.Vec3) -> Double {
  match self {
    Plane(o~, n~, ..) => (p - o).dot(n)
    Cylinder(a, r~) => {
      let (x, y, _) = a.in_frame(p)
      @det.hypot(x, y) - r
    }
    Cone(a, r0~, k~, c~) => {
      let (x, y, z) = a.in_frame(p)
      (@det.hypot(x, y) - r0 - k * z) * c
    }
    Sphere(a, r~) => (p - a.o).len() - r
    Torus(a, big~, r~) => {
      let (x, y, z) = a.in_frame(p)
      @det.hypot(@det.hypot(x, y) - big, z) - r
    }
    Wall(w) => w.foot(p).off
    Net(w) => w.foot(p).off
    Spun(w) => w.foot(p).off
    Cap(w) => w.foot(p).off
    Other(_) => inf
  }
}

///|
/// The unit gradient of `dist`; on an axis or at a centre any unit vector.
fn Srf::grad(self : Srf, p : @values.Vec3) -> @values.Vec3 {
  match self {
    Plane(n~, ..) => n
    Cylinder(a, ..) => {
      let (x, y, _) = a.in_frame(p)
      match unit(along(a.x.scale(x), y, a.y)) {
        Some(u) => u
        None => a.x
      }
    }
    Cone(a, k~, c~, ..) => {
      let (x, y, _) = a.in_frame(p)
      let u = match unit(along(a.x.scale(x), y, a.y)) {
        Some(u) => u
        None => a.x
      }
      along(u, -k, a.z).scale(c)
    }
    Sphere(a, ..) => unit_or_z(p - a.o)
    Torus(a, big~, ..) => {
      let (x, y, z) = a.in_frame(p)
      let u = match unit(along(a.x.scale(x), y, a.y)) {
        Some(u) => u
        None => a.x
      }
      match unit(along(u.scale(@det.hypot(x, y) - big), z, a.z)) {
        Some(g) => g
        None => u
      }
    }
    Wall(w) => w.foot(p).n
    Net(w) => w.grad(p)
    Spun(w) => w.foot(p).n
    Cap(w) => w.foot(p).n
    Other(_) => @values.vec3_z
  }
}

///|
/// The chart point: on a plane its frame's coordinates, on a cylinder `(r·θ, z)`, on a cone
/// and a sphere the angles times a length, on a torus both turns times theirs. The angles
/// are those within half a turn of `near` (angles).
fn Srf::chart(
  self : Srf,
  p : @values.Vec3,
  near : @values.Vec2,
) -> @values.Vec2 {
  match self {
    Plane(o~, x~, y~, ..) => {
      let v = p - o
      { x: v.dot(x), y: v.dot(y), }
    }
    Cylinder(a, r~) => {
      let (x, y, z) = a.in_frame(p)
      { x: r * near_angle(@det.atan2(y, x), near.x), y: z, }
    }
    Cone(a, ..) => {
      let (x, y, z) = a.in_frame(p)
      { x: near_angle(@det.atan2(y, x), near.x), y: z, }
    }
    Sphere(a, r~) => {
      let (x, y, z) = a.in_frame(p)
      {
        x: r * near_angle(@det.atan2(y, x), near.x),
        y: r * @det.atan2(z, @det.hypot(x, y)),
      }
    }
    Torus(a, big~, r~) => {
      let (x, y, z) = a.in_frame(p)
      {
        x: big * near_angle(@det.atan2(y, x), near.x),
        y: r * near_angle(@det.atan2(z, @det.hypot(x, y) - big), near.y),
      }
    }
    Wall(w) => {
      let f = w.foot(p)
      { x: w.rho * near_angle(w.angle(f.u), near.x) + f.past, y: w.height(p), }
    }
    Net(w) => w.chart(p, near)
    Spun(w) => w.chart(p, near)
    Cap(w) => w.chart(p, near)
    Other(_) => @values.vec2_zero
  }
}

///|
/// The angle a chart's first coordinate stands for (0 on a plane, which has none).
fn Srf::angle_of(self : Srf, u : Double) -> Double {
  match self {
    Cylinder(_, r~) | Sphere(_, r~) => u / r
    Cone(_, ..) => u
    Torus(_, big~, ..) => u / big
    Wall(w) => u / w.rho
    Net(w) => u / w.rho.x
    Spun(w) => u / w.r
    Cap(w) => u / w.r
    Plane(..) | Other(_) => 0.0
  }
}

///|
/// The angles a chart point stands for, 0 where the surface doesn't turn that way.
fn Srf::angles_of(self : Srf, q : @values.Vec2) -> @values.Vec2 {
  match self {
    Torus(_, big~, r~) => { x: q.x / big, y: q.y / r, }
    Net(w) => { x: q.x / w.rho.x, y: q.y / w.rho.y, }
    _ => { x: self.angle_of(q.x), y: 0.0, }
  }
}

///|
/// A chart point moved by the given turns.
fn Srf::turned(self : Srf, q : @values.Vec2, by : @values.Vec2) -> @values.Vec2 {
  match self {
    Torus(_, big~, r~) => { x: q.x + by.x * big, y: q.y + by.y * r, }
    Cylinder(_, r~) | Sphere(_, r~) => { x: q.x + by.x * r, y: q.y, }
    Wall(w) => { x: q.x + by.x * w.rho, y: q.y, }
    Net(w) => { x: q.x + by.x * w.rho.x, y: q.y + by.y * w.rho.y, }
    Spun(w) => { x: q.x + by.x * w.r, y: q.y, }
    Cap(w) => { x: q.x + by.x * w.r, y: q.y, }
    Cone(_, ..) => { x: q.x + by.x, y: q.y, }
    Plane(..) | Other(_) => q
  }
}

///|
/// The point at a chart point.
fn Srf::lift(self : Srf, q : @values.Vec2) -> @values.Vec3 {
  match self {
    Plane(o~, x~, y~, ..) => along(along(o, q.x, x), q.y, y)
    Cylinder(a, r~) => along(along(a.o, q.y, a.z), r, a.spoke(q.x / r).0)
    Cone(a, r0~, k~, ..) =>
      along(along(a.o, q.y, a.z), r0 + k * q.y, a.spoke(q.x).0)
    Sphere(a, r~) => {
      let (s, c) = @det.sin_cos(q.y / r)
      along(along(a.o, r * s, a.z), r * c, a.spoke(q.x / r).0)
    }
    Torus(a, big~, r~) => {
      let (s, c) = @det.sin_cos(q.y / r)
      along(along(a.o, r * s, a.z), big + r * c, a.spoke(q.x / big).0)
    }
    Wall(w) => along(w.flat.at(w.at_angle(q.x / w.rho)).0, q.y, w.z)
    Net(w) => w.lift(q)
    Spun(w) => w.lift(q)
    Cap(w) => w.lift(q)
    Other(_) => @values.vec3_zero
  }
}

///|
/// Whether the surface turns about an axis, or its chart is an angle all the same.
fn Srf::turns(self : Srf) -> Bool {
  match self {
    Cylinder(_, ..)
    | Cone(_, ..)
    | Sphere(_, ..)
    | Torus(_, ..)
    | Wall(_)
    | Net(_)
    | Spun(_)
    | Cap(_) => true
    Plane(..) | Other(_) => false
  }
}

///|
fn Srf::axis(self : Srf) -> Axis? {
  match self {
    Cylinder(a, ..) | Cone(a, ..) | Sphere(a, ..) | Torus(a, ..) => Some(a)
    Spun(w) => Some(w.a)
    Cap(w) => Some(w.a)
    Plane(..) | Wall(_) | Net(_) | Other(_) => None
  }
}

///|
/// The unit vector in which the chart's angle grows at `p`; `None` on an axis.
fn Srf::turning(self : Srf, p : @values.Vec3) -> @values.Vec3? {
  match self {
    Wall(w) => Some(w.foot(p).d)
    Net(w) => unit(w.foot(p).j.u)
    _ =>
      match self.axis() {
        Some(a) => a.turn(p).map(t => t.1)
        None => None
      }
  }
}

///|
/// The radius of the turn at `p` and the unit vector along the turn; `None` on the axis.
fn Axis::turn(self : Axis, p : @values.Vec3) -> (Double, @values.Vec3)? {
  let (x, y, _) = self.in_frame(p)
  let rho = @det.hypot(x, y)
  if rho > 1.0e-12 {
    Some((rho, along(self.y.scale(x / rho), -y / rho, self.x)))
  } else {
    None
  }
}

///|
/// Whether the two surfaces are one within `eps` over a region of size `size` about `at`:
/// `Some(true)` when their gradients agree, `Some(false)` when they oppose.
fn same_surface(
  a : Srf,
  b : Srf,
  at : @values.Vec3,
  size : Double,
  eps : Double,
) -> Bool? {
  match (a, b) {
    (Plane(n=na, ..), Plane(n=nb, o=ob, ..)) => {
      if na.cross(nb).len() * size > eps {
        return None
      }
      // the gap of the planes at the region
      let q = along(at, (ob - at).dot(nb), nb)
      if a.dist(q).abs() <= eps {
        Some(na.dot(nb) > 0.0)
      } else {
        None
      }
    }
    (Cylinder(p, r~), Cylinder(q, r=s)) => {
      if (r - s).abs() > eps || p.z.cross(q.z).len() * (size + r) > eps {
        return None
      }
      let v = q.o - p.o
      let foot = along(v, (at - q.o).dot(q.z), q.z)
      if along(foot, -foot.dot(p.z), p.z).len() + (r - s).abs() <= eps {
        Some(true)
      } else {
        None
      }
    }
    (Cone(p, r0~, k~, c~), Cone(q, r0=s0, k=l, ..)) => {
      if p.z.cross(q.z).len() * (size + r0.abs()) > eps {
        return None
      }
      let up = if p.z.dot(q.z) > 0.0 { 1.0 } else { -1.0 }
      if (k - up * l).abs() * size > eps {
        return None
      }
      let v = q.o - p.o
      if along(v, -v.dot(p.z), p.z).len() > eps {
        return None
      }
      let ra = r0 + k * (at - p.o).dot(p.z)
      let rb = s0 + l * (at - q.o).dot(q.z)
      if (ra - rb).abs() * c <= eps {
        Some(true)
      } else {
        None
      }
    }
    (Sphere(p, r~), Sphere(q, r=s)) =>
      if p.o.dist(q.o) + (r - s).abs() <= eps {
        Some(true)
      } else {
        None
      }
    (Torus(p, big~, r~), Torus(q, big=c, r=s)) =>
      if p.z.cross(q.z).len() * (big + r) +
        p.o.dist(q.o) +
        (big - c).abs() +
        (r - s).abs() <=
        eps {
        Some(true)
      } else {
        None
      }
    (Wall(v), Wall(w)) => v.same(w, at, size, eps)
    (Net(v), Net(w)) => {
      let here = Box::new()
      let h = 0.5 * size
      here.add(at - @values.vec3(h, h, h))
      here.add(at + @values.vec3(h, h, h))
      v.same(w, here, eps)
    }
    (Cap(v), Cap(w)) => {
      let here = Box::new()
      let h = 0.5 * size
      here.add(at - @values.vec3(h, h, h))
      here.add(at + @values.vec3(h, h, h))
      v.same(w, here, eps)
    }
    (Spun(v), Spun(w)) => {
      let here = Box::new()
      let h = 0.5 * size
      here.add(at - @values.vec3(h, h, h))
      here.add(at + @values.vec3(h, h, h))
      v.same(w, here, eps)
    }
    _ => None
  }
}

///|
/// `same_surface` in a box, with the box's own middle and size. Beyond the finest tolerance, for
/// bodies that can't be told apart by that, two round walls are one as far as they really are
/// within it: their axes at both ends of the box, and their radii.
fn same_within(a : Srf, b : Srf, here : Box, eps : Double) -> Bool? {
  if same_surface(a, b, here.center(), here.diagonal(), eps) is Some(way) {
    return Some(way)
  }
  guard eps > FINE &&
    a is Cylinder(p, r~) &&
    b is Cylinder(q, r=s) &&
    p.z.cross(q.z).len() < 1.0e-3 else {
    return None
  }
  let (lo, hi) = here.along(p)
  if lo < hi &&
    [lo, hi].iter().all(h => q.off(along(p.o, h, p.z)) + (r - s).abs() <= eps) {
    Some(true)
  } else {
    None
  }
}

///|
/// The stretch of an axis that a box covers.
fn Box::along(self : Box, a : Axis) -> (Double, Double) {
  let mut lo = inf
  let mut hi = -inf
  for x in [self.x0, self.x1] {
    for y in [self.y0, self.y1] {
      for z in [self.z0, self.z1] {
        let h = (@values.vec3(x, y, z) - a.o).dot(a.z)
        lo = dmin(h, lo)
        hi = dmax(h, hi)
      }
    }
  }
  (lo, hi)
}

///|
/// The height of a net's end over its axis: `z`, and how it leans with the frame's x and y
/// where the end was cut aslant (as at a pipe's mitre).
priv struct Level {
  z : Double
  x : Double
  y : Double
}

///|
fn Level::at(self : Level, x : Double, y : Double) -> Double {
  self.z + (self.x * x + self.y * y)
}

///|
/// The plane through a rim's points `(x, y, z)`; `None` where they don't lie in one that
/// crosses the axis.
fn Level::through(ps : Array[(Double, Double, Double)]) -> Level? {
  let z = ps[0].2
  if ps.iter().all(p => (p.2 - z).abs() <= 1.0e-6) {
    return Some({ z, x: 0.0, y: 0.0, })
  }
  // by the two others that span the most with the first
  let o = ps[0]
  let mut best = 0.0
  let mut level = None
  for p in ps {
    for q in ps {
      let (a, b) = (p.0 - o.0, p.1 - o.1)
      let (c, d) = (q.0 - o.0, q.1 - o.1)
      let det = a * d - b * c
      if det > best {
        best = det
        let (e, f) = (p.2 - o.2, q.2 - o.2)
        let (x, y) = ((e * d - b * f) / det, (a * f - e * c) / det)
        level = Some({ z: o.2 - (x * o.0 + y * o.1), x, y, })
      }
    }
  }
  guard level is Some(l) &&
    ps.iter().all(p => (l.at(p.0, p.1) - p.2).abs() <= 1.0e-6) else {
    return None
  }
  Some(l)
}

///|
/// How a face's record parameters follow from its chart.
priv enum FaceMap {
  /// `origin + u·du + v·dv`, with the inverse's rows.
  Flat(@values.Vec3, @values.Vec3, @values.Vec3)
  /// The turn on one parameter (`first`: u), the height on the other, linear from
  /// `(v0, z0)` to `(v1, z1)`.
  Turned(
    first~ : Bool,
    spans~ : Array[ArcSpan],
    v0~ : Double,
    v1~ : Double,
    z0~ : Level,
    z1~ : Level,
  )
  /// Longitude on one parameter, on the other a sphere's latitude or the turn round a
  /// torus' tube.
  Ball(first~ : Bool, spans~ : Array[ArcSpan], lat~ : Array[ArcSpan])
  /// A swept curve's own parameter on one, and on the other the height over that curve,
  /// `v0` to `v1` for 0 to `rise`.
  Ruled(Wall, first~ : Bool, v0~ : Double, v1~ : Double, rise~ : Double)
  /// A net's own parameters.
  Direct(Net)
  /// A cap's outline on one parameter (`first`: u), its profile on the other, from `v0` on the
  /// outline to `v1` at the apex.
  Fan(Cap, first~ : Bool, v0~ : Double, v1~ : Double)
  /// The turn on one parameter (`first`: u), a spun profile's own on the other.
  Turning(first~ : Bool, spans~ : Array[ArcSpan])
  Unknown
}

///|
fn hom(p : @values.Vec3) -> @geom.HPoint {
  { x: p.x, y: p.y, z: p.z, w: 1.0, }
}

///|
/// The face's surface, its parameters' map and whether the record's natural normal is the
/// surface's gradient (1) or its opposite (-1).
fn read_surface(f : @brep.Face) -> (Srf, FaceMap, Double) {
  let other = (Srf::Other(kind_of(f.surface)), FaceMap::Unknown, 1.0)
  match f.surface {
    Plane(origin~, u_axis~, v_axis~) => flat(origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      flat(origin, u_point - origin, v_point - origin)
    Cylinder(frame~, radius~) => {
      let a = Axis::new(frame)
      match turned(f, a) {
        Some((map, sign)) => (Srf::Cylinder(a, r=radius), map, sign)
        None => other
      }
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let a = Axis::new(frame)
      let (s, c) = @det.sin_cos(half_angle)
      match turned(f, a) {
        Some((map, sign)) =>
          (Srf::Cone(a, r0=radius_at_origin, k=s / c, c~), map, sign)
        None => other
      }
    }
    Sphere(frame~, radius~) => {
      let a = Axis::new(frame)
      match ball(f, a, radius) {
        Some((map, sign)) => (Srf::Sphere(a, r=radius), map, sign)
        None => other
      }
    }
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      match tube(net_of(f), Axis::new(frame), major_radius, minor_radius) {
        Some((map, sign)) =>
          (
            Srf::Torus(Axis::new(frame), big=major_radius, r=minor_radius),
            map,
            sign,
          )
        None => other
      }
    BallPatch(center~, radius~) =>
      match ball_frame(net_of(f), center) {
        Some(a) =>
          match ball(f, a, radius) {
            Some((map, sign)) => (Srf::Sphere(a, r=radius), map, sign)
            None => other
          }
        None => other
      }
    Blend(..) | PlacedRevolution(..) =>
      ring_net(net_of(f)).unwrap_or_else(() => netted(f, other))
    Spline(..) | RationalSpline(..) =>
      match read_wall(f.parameters()) {
        Some((w, first, v, rise)) =>
          (
            Srf::Wall(w),
            Ruled(w, first~, v0=v.0, v1=v.1, rise~),
            if first {
              1.0
            } else {
              -1.0
            },
          )
        // (a round's mirror image comes as its net only)
        None => ring_net(net_data(f)).unwrap_or_else(() => netted(f, other))
      }
    // (by the net it comes with, which its definition vouches for)
    Sweep(..) => netted(f, other)
  }
}

///|
/// A net that is a piece of a ring, as the ring.
fn ring_net(net : NetData?) -> (Srf, FaceMap, Double)? {
  guard ring_of(net) is Some((a, big, r)) &&
    tube(net, a, big, r) is Some((map, sign)) else {
    return None
  }
  Some((Srf::Torus(a, big~, r~), map, sign))
}

///|
/// The net of a round whose radius is more than that of the turn it makes, as on the rim of a
/// thin post, with a strip more past each end of its arc: the same formula, run on. Such a
/// round is a part of a ring that would cut itself, so it is held as a net; but where it goes
/// over into a flat top, another one as high touches it on that very line and crosses it from
/// there, which only shows on a surface that has two sides of the line. `None` for any other
/// net. The parameters are the record's, and run on.
fn run_on(net : NetData?) -> NetData? {
  guard ring_of(net) is Some((a, big, r)) &&
    big > 1.0e-3 * r &&
    big <= r * 1.000001 &&
    arcs_both_ways(net, a, big, r) is Some((Ball(first~, lat~, ..), _)) &&
    net is Some((uk, vk, rows)) else {
    return None
  }
  // only the outer half of the arc, away from the axis
  let (from, to) = spans_range(lat)
  let mid = 0.5 * (from + to)
  let out = near_angle(0.0, mid)
  if dmax((from - out).abs(), (to - out).abs()) > FRAC_PI_2 + 1.0e-6 {
    return None
  }
  let (tk, count) = if first {
    (vk, rows[0].length())
  } else {
    (uk, rows.length())
  }
  if count < 3 || tk.length() != count + 3 {
    return None
  }
  let spans = (count - 1) / 2
  for k in 1..<spans {
    if tk[2 * k + 1] != tk[2 * k + 2] {
      return None
    }
  }
  // how far past the end, in lengths of the span there, with the axis well out of reach
  let turn = dmin(0.1, 0.5 * big / r)
  let share = (one : ArcSpan) => {
    turn / dmax(2.0 * @det.sin(one.al.abs()), 1.0e-6)
  }
  let (s, e) = (share(lat[0]), share(lat[lat.length() - 1]))
  if !(s < 1.0 && e < 1.0) {
    return None
  }
  let mix = (p : @geom.HPoint, q : @geom.HPoint, t : Double) => {
    let at = (a : Double, b : Double) => a + t * (b - a)
    (
      { x: at(p.x, q.x), y: at(p.y, q.y), z: at(p.z, q.z), w: at(p.w, q.w), } :
      @geom.HPoint)
  }
  let longer = (l : Array[@geom.HPoint]) => {
    let n = l.length()
    // the arc's form at -s, twice and once
    let past = (p : @geom.HPoint, q : @geom.HPoint, r : @geom.HPoint, s) => {
      let (one, two) = (mix(p, q, -s), mix(q, r, -s))
      (mix(one, two, -s), one)
    }
    let (a, b) = past(l[0], l[1], l[2], s)
    let (d, c) = past(l[n - 1], l[n - 2], l[n - 3], e)
    [a, b, ..l, c, d]
  }
  let (k0, k1) = (tk[0], tk[3])
  let (m0, m1) = (tk[tk.length() - 4], tk[tk.length() - 1])
  let (low, high) = (k0 - s * (k1 - k0), m1 + e * (m1 - m0))
  let inner = tk[1:tk.length() - 1].to_owned()
  let tk = [low, low, low, ..inner, high, high, high]
  if first {
    Some((uk, tk, rows.map(longer)))
  } else {
    let lines = Array::makei(rows[0].length(), j => longer(rows.map(r => r[j])))
    Some((tk, vk, Array::makei(lines[0].length(), i => lines.map(l => l[i]))))
  }
}

///|
/// The knots and rows of a face's net, if it has one.
fn net_data(f : @brep.Face) -> NetData? {
  match f.parameters() {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Some((u_knots, v_knots, homogeneous))
    Spline(u_knots~, v_knots~, points~) =>
      Some((u_knots, v_knots, points.map(row => row.map(hom))))
    _ => None
  }
}

///|
/// The face as a free-form net, if it has one that can be worked with.
fn netted(
  f : @brep.Face,
  other : (Srf, FaceMap, Double),
) -> (Srf, FaceMap, Double) {
  let data = net_data(f)
  guard data is Some((uk, vk, rows)) else { return other }
  if (read_spun(data) catch { _ => None }) is Some(found) {
    return found
  }
  if (read_cap(data) catch { _ => None }) is Some(found) {
    return found
  }
  // (a round thicker than its bend runs on a little past its ends, as a ring does)
  let more = match run_on(data) {
    Some((uk, vk, rows)) => Net::new(uk, vk, rows) catch { _ => None }
    None => None
  }
  let net = match more {
    Some(_) => more
    None => Net::new(uk, vk, rows) catch { _ => None }
  }
  match net {
    Some(n) =>
      match n.level() {
        Some(plane) => (plane, Direct(n), 1.0)
        None => (Srf::Net(n), Direct(n), 1.0)
      }
    None => other
  }
}

///|
fn kind_of(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "plane"
    Cylinder(..) => "cylinder"
    Cone(..) => "cone"
    Sphere(..) => "sphere"
    Torus(..) => "torus"
    BallPatch(..) => "ball patch"
    Spline(..) | RationalSpline(..) => "spline surface"
    PlacedRevolution(..) => "surface of revolution"
    Blend(..) => "blend"
    Sweep(..) => "swept wall"
  }
}

///|
fn flat(
  o : @values.Vec3,
  du : @values.Vec3,
  dv : @values.Vec3,
) -> (Srf, FaceMap, Double) {
  guard unit(du.cross(dv)) is Some(n) && unit(du) is Some(x) else {
    return (Other("plane without a normal"), Unknown, 1.0)
  }
  (Srf::Plane(o~, x~, y=n.cross(x), n~), Flat(o, du, dv), 1.0)
}

///|
/// The net of a ball where three rounds meet turns along u by an arc of degree 2 that is
/// multiplied by its own weight, so of degree 4. Without that factor it is the same surface
/// with the same parameters.
fn lowered(
  uk : Array[Double],
  vk : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> NetData {
  let same = (uk, vk, rows)
  guard rows is [r0, r1, r2, r3, r4] &&
    uk.length() == 10 &&
    uk[0] == uk[4] &&
    uk[5] == uk[9] &&
    uk[0] < uk[5] &&
    rows.all(row => row.length() == r0.length() && !row.is_empty()) &&
    r0[0].w > 0.0 else {
    return same
  }
  // the factor (1, k, 1) and the arc (a, b, c) of each column: the products' five parts
  let k = r1[0].w / r0[0].w
  let mix = (a : @geom.HPoint, x : Double, b : @geom.HPoint, y : Double) => {
    let h : @geom.HPoint = {
      x: a.x * x + b.x * y,
      y: a.y * x + b.y * y,
      z: a.z * x + b.z * y,
      w: a.w * x + b.w * y,
    }
    h
  }
  let close = (a : @geom.HPoint, b : @geom.HPoint) => {
    let size = 1.0 + a.x.abs() + a.y.abs() + a.z.abs()
    (a.x - b.x).abs() +
    (a.y - b.y).abs() +
    (a.z - b.z).abs() +
    (a.w - b.w).abs() <=
    1.0e-12 * size
  }
  let middle = []
  for j, a in r0 {
    let c = r4[j]
    let b = mix(r1[j], 2.0, a, -k)
    let two = mix(mix(a, 1.0 / 6.0, c, 1.0 / 6.0), 1.0, b, 4.0 * k / 6.0)
    if !close(two, r2[j]) || !close(mix(b, 0.5, c, 0.5 * k), r3[j]) {
      return same
    }
    middle.push(b)
  }
  let (lo, hi) = (uk[0], uk[9])
  ([lo, lo, lo, hi, hi, hi], vk, [r0, middle, r4])
}

///|
/// The record's net as homogeneous rows, i along u.
fn net_of(
  f : @brep.Face,
) -> (Array[Double], Array[Double], Array[Array[@geom.HPoint]])? {
  match f.nurbs {
    Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) =>
      Some(lowered(u_knots, v_knots, homogeneous))
    Some(Spline(u_knots~, v_knots~, points~)) =>
      Some((u_knots, v_knots, points.map(row => row.map(hom))))
    _ => None
  }
}

///|
/// A cylinder's or cone's map from its net: arcs about the axis one way, straight the other.
fn turned(f : @brep.Face, a : Axis) -> (FaceMap, Double)? {
  guard net_of(f) is Some((uk, vk, rows)) else { return None }
  if rows.is_empty() || rows[0].is_empty() {
    return None
  }
  let first = rows[0].length() == 2 && rows.length() > 2
  let n = if first { rows.length() } else { rows[0].length() }
  if !first && rows.length() != 2 {
    return None
  }
  let at = (i : Int32, end : Int32) => {
    if first {
      rows[i].get(end)
    } else {
      rows[end].get(i)
    }
  }
  let (tk, hk) = if first { (uk, vk) } else { (vk, uk) }
  if hk.length() != 4 || hk[1] >= hk[2] {
    return None
  }
  let levels : Array[Level] = []
  let rims : Array[Array[(Double, Double, Double)]] = [[], []]
  for end in 0..<2 {
    let points = []
    for i in 0..<n {
      guard at(i, end) is Some(h) && h.w > 0.0 else { return None }
      let (x, y, z) = a.in_frame(h.xyz().scale(1.0 / h.w))
      points.push((x, y, z))
      rims[end].push((x * h.w, y * h.w, h.w))
    }
    guard Level::through(points) is Some(l) else { return None }
    levels.push(l)
  }
  let (z0, z1) = (levels[0], levels[1])
  // the wider rim gives the angles (the other may be a cone's apex)
  let radius = (rim : Array[(Double, Double, Double)]) => {
    @det.hypot(rim[0].0, rim[0].1) / rim[0].2
  }
  let (r0, r1) = (radius(rims[0]), radius(rims[1]))
  let (rim, r) = if r0 >= r1 { (rims[0], r0) } else { (rims[1], r1) }
  if !(r > 1.0e-9) || z0.z == z1.z {
    return None
  }
  let lean = @det.hypot(z1.x - z0.x, z1.y - z0.y)
  if (z0.x != 0.0 || z0.y != 0.0 || z1.x != 0.0 || z1.y != 0.0) &&
    // (rulings of one length only: not a cone's, and none that all but vanishes)
    !((r1 - r0).abs() <= 1.0e-6 && (z1.z - z0.z).abs() > r * lean + 1.0e-3) {
    return None
  }
  guard arc_spans(tk, rim.map(p => (p.0 / r, p.1 / r, p.2))) is Some(spans) else {
    return None
  }
  let up = if z1.z > z0.z { 1.0 } else { -1.0 }
  let sign = spans[0].dir * up * (if first { 1.0 } else { -1.0 })
  Some((Turned(first~, spans~, v0=hk[1], v1=hk[2], z0~, z1~), sign))
}

///|
/// A sphere's map from its net: arcs of longitude one way, of latitude the other.
fn ball(f : @brep.Face, a : Axis, r : Double) -> (FaceMap, Double)? {
  guard net_of(f) is Some((uk, vk, rows)) else { return None }
  if rows.is_empty() || rows[0].is_empty() {
    return None
  }
  let nu = rows.length()
  let nv = rows[0].length()
  if rows.any(row => row.length() != nv) {
    return None
  }
  let hom_at = (h : @geom.HPoint) => {
    let (x, y, z) = a.in_frame(h.xyz().scale(1.0 / h.w))
    (x / r, y / r, z / r, h.w)
  }
  for row in rows {
    for h in row {
      if !(h.w > 0.0) {
        return None
      }
    }
  }
  // the way whose lines are parallels has a constant height along it
  for first in [true, false] {
    let (n, m) = if first { (nu, nv) } else { (nv, nu) }
    let at = (i : Int32, j : Int32) => {
      hom_at(if first { rows[i][j] } else { rows[j][i] })
    }
    let mut parallel = true
    for j in 0..<m {
      for i in 0..<n {
        if (at(i, j).2 - at(0, j).2).abs() > 1.0e-7 {
          parallel = false
        }
      }
    }
    if !parallel {
      continue
    }
    // the meridian of the first line, and the widest parallel
    let mut best = -1
    let mut rho = 0.0
    let meridian = []
    for j in 0..<m {
      let (x, y, z, w) = at(0, j)
      meridian.push((x, y, z, w))
      let d = @det.hypot(x, y)
      if d > rho && j % 2 == 0 {
        rho = d
        best = j
      }
    }
    if best < 0 || rho < 1.0e-6 {
      continue
    }
    let turn = Array::makei(n, i => {
      let (x, y, _, w) = at(i, best)
      (x / rho * w, y / rho * w, w)
    })
    let (dx, dy) = {
      let (x, y, _, _) = at(0, best)
      (x / rho, y / rho)
    }
    let rise = meridian.map(p => ((p.0 * dx + p.1 * dy) * p.3, p.2 * p.3, p.3))
    let (tk, lk) = if first { (uk, vk) } else { (vk, uk) }
    guard arc_spans(tk, turn) is Some(spans) && arc_spans(lk, rise) is Some(lat) else {
      continue
    }
    let sign = spans[0].dir * lat[0].dir * (if first { 1.0 } else { -1.0 })
    return Some((Ball(first~, spans~, lat~), sign))
  }
  None
}

///|
/// The angles the face's surface runs over each way, least first.
fn FaceMap::angles(self : FaceMap) -> ((Double, Double), (Double, Double)) {
  let over = (spans : Array[ArcSpan]) => {
    let (a, b) = spans_range(spans)
    if a <= b {
      (a, b)
    } else {
      (b, a)
    }
  }
  match self {
    Turned(spans~, ..) => (over(spans), (0.0, 0.0))
    Ball(spans~, lat~, ..) => (over(spans), over(lat))
    Ruled(w, ..) => ((0.0, w.turn), (0.0, 0.0))
    Direct(w) => ((0.0, w.turn.x), (0.0, w.turn.y))
    Turning(spans~, ..) => (over(spans), (0.0, 0.0))
    Fan(w, ..) => (w.range(), (0.0, 0.0))
    Flat(_, _, _) | Unknown => ((-PI, PI), (0.0, 0.0))
  }
}

///|
/// The chart angles of a record parameter point.
fn FaceMap::angle_at(self : FaceMap, uv : @values.Vec2) -> @values.Vec2 {
  match self {
    Turned(first~, spans~, ..) =>
      { x: spans_angle(spans, if first { uv.x } else { uv.y }), y: 0.0, }
    Ball(first~, spans~, lat~) => {
      let (u, v) = if first { (uv.x, uv.y) } else { (uv.y, uv.x) }
      { x: spans_angle(spans, u), y: spans_angle(lat, v), }
    }
    Ruled(w, first~, ..) =>
      { x: w.angle(if first { uv.x } else { uv.y }), y: 0.0, }
    Direct(w) => w.angles(uv.x, uv.y)
    Fan(w, first~, ..) =>
      { x: w.angle(if first { uv.x } else { uv.y }), y: 0.0, }
    Turning(first~, spans~) =>
      { x: spans_angle(spans, if first { uv.x } else { uv.y }), y: 0.0, }
    Flat(_, _, _) | Unknown => @values.vec2_zero
  }
}

///|
/// The record parameters of the point `p` whose angles are `th`, with the parameters'
/// derivative along the tangent `d`.
fn FaceMap::param(
  self : FaceMap,
  s : Srf,
  p : @values.Vec3,
  th : @values.Vec2,
  d : @values.Vec3,
) -> (@values.Vec2, @values.Vec2) {
  match self {
    Flat(o, du, dv) => {
      let solve = (v : @values.Vec3) => {
        let (a, b, c) = (du.dot(du), du.dot(dv), dv.dot(dv))
        let (e, f) = (v.dot(du), v.dot(dv))
        let det = a * c - b * b
        @values.vec2((e * c - f * b) / det, (f * a - e * b) / det)
      }
      (solve(p - o), solve(d))
    }
    Turned(first~, spans~, v0~, v1~, z0~, z1~) => {
      guard s.axis() is Some(a) else {
        return (@values.vec2_zero, @values.vec2_zero)
      }
      let (u, du) = spans_param(spans, th.x)
      let dth = match a.turn(p) {
        Some((rho, e)) => e.dot(d) / rho
        None => 0.0
      }
      let z = (p - a.o).dot(a.z)
      let (x, y, _) = a.in_frame(p)
      let (lo, hi) = (z0.at(x, y), z1.at(x, y))
      let g = (v1 - v0) / (hi - lo)
      let (dx, dy) = (d.dot(a.x), d.dot(a.y))
      let dlo = z0.x * dx + z0.y * dy
      let dhi = z1.x * dx + z1.y * dy
      order(
        first,
        u,
        v0 + (z - lo) * g,
        du * dth,
        (d.dot(a.z) - dlo - (z - lo) * ((dhi - dlo) / (hi - lo))) * g,
      )
    }
    Ball(first~, spans~, lat~) => {
      guard s is (Sphere(a, r~) | Torus(a, r~, ..)) else {
        return (@values.vec2_zero, @values.vec2_zero)
      }
      let (u, du) = spans_param(spans, th.x)
      let (x, y, z) = a.in_frame(p)
      let rho = @det.hypot(x, y)
      let phi = match s {
        Torus(_, big~, ..) => near_angle(@det.atan2(z, rho - big), th.y)
        _ => @det.atan2(z, rho)
      }
      let (v, dv) = spans_param(lat, phi)
      let (e, t) = a.spoke(th.x)
      let dth = if rho > 1.0e-9 * r { t.dot(d) / rho } else { 0.0 }
      let north = along(a.z.scale(@det.cos(phi)), -@det.sin(phi), e)
      order(first, u, v, du * dth, dv * north.dot(d) / r)
    }
    Ruled(w, first~, v0~, v1~, rise~) => {
      let u = w.at_angle(th.x)
      let (b, db, _) = w.base.at(u)
      let t = w.flat.at(u).1
      let du = d.dot(t) / t.dot(t)
      let g = (v1 - v0) / rise
      order(
        first,
        u,
        v0 + (p - b).dot(w.z) * g,
        du,
        (d.dot(w.z) - db.dot(w.z) * du) * g,
      )
    }
    Direct(w) => {
      let (at, _) = w.params(th)
      let (a, b) = w.jet(at.x, at.y).along(d)
      (at, { x: a, y: b, })
    }
    Turning(first~, spans~) => {
      guard s is Spun(w) else { return (@values.vec2_zero, @values.vec2_zero) }
      let (u, du) = spans_param(spans, th.x)
      let f = w.foot(p)
      let (e, t) = w.a.spoke(th.x)
      let dth = if f.rho > 1.0e-9 * w.r { t.dot(d) / f.rho } else { 0.0 }
      let up = along(e.scale(f.d.dot(f.out)), f.d.dot(w.a.z), w.a.z)
      order(first, u, f.v, du * dth, up.dot(d) / f.speed)
    }
    Fan(w, first~, v0~, v1~) => {
      let (t, _) = w.at_angle(th.x)
      let s = clamp(w.chart(p, th).y / w.l, 0.0, 1.0)
      let (b, b1, _) = w.b.at(t)
      let (q, m, _) = w.mer.up(s)
      let u = w.raised(b1)
      let v = along(w.raised(b).scale(m.x), m.z, w.a.z)
      let (e, f, g) = (u.dot(u), u.dot(v), v.dot(v))
      let (x, y) = (d.dot(u), d.dot(v))
      let det = e * g - f * f
      let dt = if q.x > 1.0e-9 { (x * g - y * f) / det / q.x } else { 0.0 }
      let k = v1 - v0
      order(first, t, v0 + s * k, dt, (e * y - f * x) / det * k)
    }
    Unknown => (@values.vec2_zero, @values.vec2_zero)
  }
}

///|
fn order(
  first : Bool,
  u : Double,
  v : Double,
  du : Double,
  dv : Double,
) -> (@values.Vec2, @values.Vec2) {
  if first {
    ({ x: u, y: v, }, { x: du, y: dv, })
  } else {
    ({ x: v, y: u, }, { x: dv, y: du, })
  }
}

///|
type NetData = (Array[Double], Array[Double], Array[Array[@geom.HPoint]])

///|
/// A torus' map from its net: arcs round the axis one way, round the tube the other. Only a
/// ring's: one that reaches its own axis has no such map.
fn tube(
  net : NetData?,
  a : Axis,
  big : Double,
  r : Double,
) -> (FaceMap, Double)? {
  if big > r * 1.000001 {
    arcs_both_ways(net, a, big, r)
  } else {
    None
  }
}

///|
/// The map of a net that is an arc of radius `r`, its middle `big` from the axis, turned about
/// that. (The arc may be thicker than that, and then come near the axis or past it.)
fn arcs_both_ways(
  net : NetData?,
  a : Axis,
  big : Double,
  r : Double,
) -> (FaceMap, Double)? {
  guard net is Some((uk, vk, rows)) && rows.get(0) is Some(r0) && r > 1.0e-6 else {
    return None
  }
  let (nu, nv) = (rows.length(), r0.length())
  if nu % 2 == 0 ||
    nv % 2 == 0 ||
    rows.any(row => row.length() != nv || row.iter().any(h => !(h.w > 0.0))) {
    return None
  }
  for first in [true, false] {
    let (n, m) = if first { (nu, nv) } else { (nv, nu) }
    let at = (i : Int32, j : Int32) => {
      let h = if first { rows[i][j] } else { rows[j][i] }
      let (x, y, z) = a.in_frame(h.xyz().scale(1.0 / h.w))
      (x, y, z, h.w)
    }
    // the outline over the first spoke, and the turn of its first point
    let (x0, y0, _, w0) = at(0, 0)
    let rho = @det.hypot(x0, y0)
    if !(rho > 1.0e-9) {
      continue
    }
    let (ex, ey) = (x0 / rho, y0 / rho)
    let turn = Array::makei(n, i => {
      let (x, y, _, w) = at(i, 0)
      let w = w / w0
      (x / rho * w, y / rho * w, w)
    })
    let rise = Array::makei(m, j => {
      let (x, y, z, w) = at(0, j)
      ((x * ex + y * ey - big) / r * w, z / r * w, w)
    })
    // every other point is the product of the two
    let mut whole = true
    for i in 0..<n {
      for j in 0..<m {
        let (x, y, z, w) = at(i, j)
        let (tx, ty, tw) = turn[i]
        let (qx, qz, qw) = rise[j]
        let rho = big + r * qx / qw
        let q = @values.vec3(
          rho * tx / tw - x,
          rho * ty / tw - y,
          r * qz / qw - z,
        )
        if q.len() > 1.0e-6 || (w - tw * qw).abs() > 1.0e-9 * w {
          whole = false
        }
      }
    }
    if !whole {
      continue
    }
    let (tk, lk) = if first { (uk, vk) } else { (vk, uk) }
    guard arc_spans(tk, turn) is Some(spans) && arc_spans(lk, rise) is Some(lat) else {
      continue
    }
    let sign = spans[0].dir * lat[0].dir * (if first { 1.0 } else { -1.0 })
    return Some((Ball(first~, spans~, lat~), sign))
  }
  None
}

///|
/// The middle, unit normal and radius of the circle through three points.
fn circle_of(
  p : @values.Vec3,
  q : @values.Vec3,
  s : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, Double)? {
  let (a, b) = (q - p, s - p)
  let n = a.cross(b)
  let l = n.dot(n)
  if !(l > 1.0e-14 * a.dot(a) * b.dot(b)) {
    return None
  }
  let v = along(b.cross(n).scale(a.dot(a)).scale(-1.0), b.dot(b), a.cross(n)).scale(
    -0.5 / l,
  )
  match unit(n) {
    Some(n) => Some((p + v, n, v.len()))
    None => None
  }
}

///|
/// The circle of a line of a net, from its first, middle and last points on the surface (a
/// whole turn's last is its first: then a quarter's and a half's).
fn line_circle(
  p : Array[@geom.HPoint],
) -> (@values.Vec3, @values.Vec3, Double)? {
  let n = p.length()
  if n < 3 || n % 2 == 0 {
    return None
  }
  if n == 3 {
    // one arc: its middle from the control points
    let (a, b, c) = (p[0], p[1], p[2])
    let w = a.w + 2.0 * b.w + c.w
    let m = (a.xyz() + b.xyz().scale(2.0) + c.xyz()).scale(1.0 / w)
    return circle_of(vec3_of(a), m, vec3_of(c))
  }
  let k = n / 4 * 2
  let k = if k == 0 { 2 } else { k }
  let j = if k >= 4 { k / 4 * 2 } else { k }
  let (i, j, k) = if j == k { (0, 2, 4) } else { (0, j, k) }
  match (p.get(i), p.get(j), p.get(k)) {
    (Some(a), Some(b), Some(c)) => circle_of(vec3_of(a), vec3_of(b), vec3_of(c))
    _ => None
  }
}

///|
/// The ring a net of arcs both ways lies on: its axis and its two radii.
fn ring_of(net : NetData?) -> (Axis, Double, Double)? {
  guard net is Some((_, _, rows)) && rows.get(0) is Some(r0) else {
    return None
  }
  let (nu, nv) = (rows.length(), r0.length())
  if nu < 3 || nv < 3 || rows.any(row => row.length() != nv) {
    return None
  }
  let line = (first : Bool, j : Int32) => {
    if first {
      rows.map(row => row[j])
    } else {
      rows[j]
    }
  }
  for first in [true, false] {
    let m = if first { nv } else { nu }
    // two parallels and an outline
    guard line_circle(line(first, 0)) is Some((c, z, rho)) &&
      line_circle(line(first, m - 1)) is Some((d, y, _)) &&
      line_circle(line(!first, 0)) is Some((q, n, r)) else {
      continue
    }
    if z.cross(y).len() > 1.0e-7 || n.dot(z).abs() > 1.0e-7 {
      continue
    }
    let v = d - c
    if along(v, -v.dot(z), z).len() > 1.0e-6 * (1.0 + rho) {
      continue
    }
    let w = q - c
    let o = along(c, w.dot(z), z)
    let e = q - o
    let big = e.len()
    guard unit(e) is Some(x) else { continue }
    return Some(({ o, x, y: z.cross(x), z, }, big, r))
  }
  None
}

///|
/// The frame in which a net on a ball about `o` is one of parallels and meridians.
fn ball_frame(net : NetData?, o : @values.Vec3) -> Axis? {
  guard net is Some((_, _, rows)) && rows.get(0) is Some(r0) else {
    return None
  }
  let (nu, nv) = (rows.length(), r0.length())
  if nu < 3 || nv < 3 || rows.any(row => row.length() != nv) {
    return None
  }
  for first in [true, false] {
    let (n, m) = if first { (nu, nv) } else { (nv, nu) }
    let line = (j : Int32) => {
      if first {
        rows.map(row => row[j])
      } else {
        rows[j]
      }
    }
    // the parallels are the lines whose circles lie square to one direction
    let found = []
    for j in 0..<((m + 1) / 2) {
      if line_circle(line(2 * j)) is Some(c) && c.2 > 1.0e-6 {
        found.push(c)
      }
    }
    if n < 3 || found.is_empty() {
      continue
    }
    let (c, z, _) = found.fold(init=found[0], (a, b) => {
      if b.2 > a.2 {
        b
      } else {
        a
      }
    })
    if found.any(f => {
        let v = f.0 - o
        f.1.cross(z).len() > 1.0e-6 || along(v, -v.dot(z), z).len() > 1.0e-6
      }) {
      continue
    }
    // a pole at one end, or two parallels, tell these from meridians
    let ends = [vec3_of(line(0)[0]), vec3_of(line(m - 1)[0])]
    let pole = ends.any(p => {
      let v = p - o
      along(v, -v.dot(z), z).len() < 1.0e-6
    })
    if !pole && found.length() < 2 {
      continue
    }
    let far = vec3_of(line(0)[0])
    let far = if along(far - o, -(far - o).dot(z), z).len() < 1.0e-6 {
      vec3_of(line(m - 1)[0])
    } else {
      far
    }
    let _ = c
    guard unit(along(far - o, -(far - o).dot(z), z)) is Some(x) else {
      continue
    }
    return Some({ o, x, y: z.cross(x), z, })
  }
  None
}
