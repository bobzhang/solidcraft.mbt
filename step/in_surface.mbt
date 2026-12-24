// New in this port: a file's surfaces to find points on, and as the record's surfaces over the
// part a face takes. The original gets these from its kernel.

///|
/// A surface in "native" parameters (a, b): for a surface of revolution the angle `a` about the
/// axis and, along the profile, a height or an angle `b`, as STEP's own; for a B-spline its (u,
/// v).
priv struct Locus {
  kind : LocusKind
  /// The turn after which a or b comes back to the same point, 0 for none.
  period : (Double, Double)
  /// The values of b where every a is one point.
  low_pole : Double?
  high_pole : Double?
  /// The same for a.
  left_pole : Double?
  right_pole : Double?
  /// Within this of a pole a point is at it.
  near : Double
}

///|
priv enum LocusKind {
  Flat(Placement)
  Cylinder(Placement, Double)
  /// The radius at height 0 and what it grows by to a unit of height.
  Cone(Placement, Double, Double)
  Sphere(Placement, Double)
  Torus(Placement, Double, Double)
  Net(Net, Seeds)
}

///|
/// Points of a net to start searches from.
priv struct Seeds {
  us : Array[Double]
  vs : Array[Double]
  points : Array[Array[Vec3]]
  work : Work
}

///|
/// A point of a surface: its parameters, whether each means anything there, and how far the
/// point asked for is from it.
priv struct Spot {
  a : Double
  b : Double
  at_pole : (Bool, Bool)
  off : Double
}

///|
let no_pole : Double? = None

///|
fn Locus::of(kind : LocusKind, tolerance : Double) -> Locus {
  let near = (size : Double) => fmin(tolerance, 1.0e-4 * size)
  let made = (
    period : (Double, Double),
    low : Double?,
    high : Double?,
    near : Double,
  ) => {
    kind,
    period,
    low_pole: low,
    high_pole: high,
    left_pole: no_pole,
    right_pole: no_pole,
    near,
  }
  match kind {
    Flat(_) => made((0.0, 0.0), None, None, 0.0)
    Cylinder(_, r) => made((TAU, 0.0), None, None, near(r))
    Cone(_, r, k) => {
      let apex = -r / k
      made(
        (TAU, 0.0),
        if k > 0.0 {
          Some(apex)
        } else {
          None
        },
        if k < 0.0 {
          Some(apex)
        } else {
          None
        },
        tolerance,
      )
    }
    Sphere(_, r) => made((TAU, 0.0), Some(-FRAC_PI_2), Some(FRAC_PI_2), near(r))
    Torus(_, big, small) => made((TAU, TAU), None, None, near(fmin(big, small)))
    Net(net, _) => {
      let ((u0, u1), (v0, v1)) = net.domain()
      let rows = net.rows
      let (nu, nv) = (rows.length(), rows[0].length())
      let at = (h : HPoint) => h.xyz().scale(1.0 / h.w)
      let gap = (n : Int32, a : (Int32) -> HPoint, b : (Int32) -> HPoint) => {
        let mut most = 0.0
        for i in 0..<n {
          most = fmax(most, at(a(i)).dist(at(b(i))))
        }
        most
      }
      let (_, size) = extent(rows.map(r => at(r[0])))
      let (_, size) = (0, fmax(size, extent(rows[0].map(at)).1))
      let near = fmin(tolerance, 1.0e-4 * size)
      let pole = (at : Double, gap : Double) => {
        if gap <= near {
          Some(at)
        } else {
          None
        }
      }
      let low = pole(v0, gap(nu, i => rows[i][0], _ => rows[0][0]))
      let high = pole(v1, gap(nu, i => rows[i][nv - 1], _ => rows[0][nv - 1]))
      let left = pole(u0, gap(nv, j => rows[0][j], _ => rows[0][0]))
      let right = pole(u1, gap(nv, j => rows[nu - 1][j], _ => rows[nu - 1][0]))
      let round_u = left is None &&
        gap(nv, j => rows[0][j], j => rows[nu - 1][j]) <= near
      let round_v = low is None &&
        gap(nu, i => rows[i][0], i => rows[i][nv - 1]) <= near
      {
        kind,
        period: (
          if round_u {
            u1 - u0
          } else {
            0.0
          },
          if round_v {
            v1 - v0
          } else {
            0.0
          },
        ),
        low_pole: low,
        high_pole: high,
        left_pole: left,
        right_pole: right,
        near,
      }
    }
  }
}

///|
fn seeds_of(net : Net, work : Work) -> Seeds raise StepError {
  let (u, v) = net.domain()
  let per = (n : Int32, p : Int32) => {
    if n > 200 {
      1
    } else if p == 1 {
      2
    } else {
      4
    }
  }
  let us = samples_of(net.u_knots, u, per(net.rows.length(), net.degree.0))
  let vs = samples_of(net.v_knots, v, per(net.rows[0].length(), net.degree.1))
  work.spend(us.length() * vs.length())
  let points = us.map(a => {
    vs.map(b => {
      match net.point(a, b) {
        Some(p) => p
        None => raise Refused("a B-spline surface without a point somewhere")
      }
    })
  })
  { us, vs, points, work, }
}

///|
fn Locus::point(self : Locus, a : Double, b : Double) -> Vec3? {
  match self.derivs(a, b) {
    Some((p, _, _)) => Some(p)
    None => None
  }
}

///|
/// The point at (a, b) and the two partial derivatives, whose cross product is the natural
/// normal.
fn Locus::derivs(self : Locus, a : Double, b : Double) -> (Vec3, Vec3, Vec3)? {
  let turned = (
    at : Placement,
    r : Double,
    h : Double,
    dr : Double,
    dh : Double,
  ) => {
    let (s, c) = @det.sin_cos(a)
    let y = at.y()
    let out = at.x.scale(c) + y.scale(s)
    Some(
      (
        at.origin + out.scale(r) + at.axis.scale(h),
        (y.scale(c) - at.x.scale(s)).scale(r),
        out.scale(dr) + at.axis.scale(dh),
      ),
    )
  }
  match self.kind {
    Flat(at) =>
      Some((at.origin + at.x.scale(a) + at.y().scale(b), at.x, at.y()))
    Cylinder(at, r) => turned(at, r, b, 0.0, 1.0)
    Cone(at, r, k) => turned(at, r + b * k, b, k, 1.0)
    Sphere(at, r) => {
      let (s, c) = @det.sin_cos(b)
      turned(at, r * c, r * s, -r * s, r * c)
    }
    Torus(at, big, r) => {
      let (s, c) = @det.sin_cos(b)
      turned(at, big + r * c, r * s, -r * s, r * c)
    }
    Net(net, _) => {
      let ((u0, u1), (v0, v1)) = net.domain()
      net.derivs(
        within(a, u0, u1, self.period.0),
        within(b, v0, v1, self.period.1),
      )
    }
  }
}

///|
/// `x` in [lo, hi]: by whole periods, or else the nearer end.
fn within(x : Double, lo : Double, hi : Double, period : Double) -> Double {
  let x = if period > 0.0 && (x < lo || x > hi) {
    x - period * ((x - lo) / period).floor()
  } else {
    x
  }
  fmax(lo, fmin(hi, x))
}

///|
/// The value of `x` by whole periods nearest to `near`.
fn towards(x : Double, near : Double, period : Double) -> Double {
  if period > 0.0 {
    x + period * nearest_whole((near - x) / period)
  } else {
    x
  }
}

///|
/// The point of the surface nearest to `p`, from (a, b) near the one it is wanted close to.
fn Locus::locate(
  self : Locus,
  p : Vec3,
  hint : (Double, Double)?,
) -> Spot? raise StepError {
  let flat = (at : Placement) => {
    let d = p - at.origin
    let h = d.dot(at.axis)
    let r = d - at.axis.scale(h)
    (r.len(), h, @det.atan2(r.dot(at.y()), r.dot(at.x)))
  }
  let spot = (a : Double, b : Double, at_pole : Bool, off : Double) => {
    match hint {
      Some((x, y)) =>
        Some({
          a: if at_pole {
            x
          } else {
            towards(a, x, self.period.0)
          },
          b: towards(b, y, self.period.1),
          at_pole: (at_pole, false),
          off,
        })
      None => Some({ a, b, at_pole: (at_pole, false), off, })
    }
  }
  match self.kind {
    Flat(at) => {
      let d = p - at.origin
      Some({
        a: d.dot(at.x),
        b: d.dot(at.y()),
        at_pole: (false, false),
        off: d.dot(at.axis).abs(),
      })
    }
    Cylinder(at, r) => {
      let (d, h, a) = flat(at)
      spot(a, h, false, (d - r).abs())
    }
    Cone(at, r, k) => {
      let (d, h, a) = flat(at)
      let c = 1.0 / @det.sqrt(1.0 + k * k)
      // The nearer of the two lines the plane through the point cuts: past the apex the
      // surface goes on, on the other side of the axis.
      let one = (d - (r + h * k)) * c
      let two = (-d - (r + h * k)) * c
      let (off, a) = if two.abs() < one.abs() {
        (two, a + PI)
      } else {
        (one, a)
      }
      let b = h + off * c * k
      let apex = -r / k
      if (b - apex).abs() * @det.sqrt(1.0 + k * k) <= self.near {
        spot(a, apex, true, p.dist(at.origin + at.axis.scale(apex)))
      } else {
        spot(a, b, false, off.abs())
      }
    }
    Sphere(at, r) => {
      let (d, h, a) = flat(at)
      let off = (@det.hypot(d, h) - r).abs()
      if d <= self.near {
        spot(a, if h > 0.0 { FRAC_PI_2 } else { -FRAC_PI_2 }, true, off)
      } else {
        spot(a, @det.atan2(h, d), false, off)
      }
    }
    Torus(at, big, r) => {
      let (d, h, a) = flat(at)
      spot(a, @det.atan2(h, d - big), false, (@det.hypot(d - big, h) - r).abs())
    }
    Net(net, seeds) => self.on_net(net, seeds, p, hint)
  }
}

///|
fn Locus::on_net(
  self : Locus,
  net : Net,
  seeds : Seeds,
  p : Vec3,
  hint : (Double, Double)?,
) -> Spot? raise StepError {
  let ((u0, u1), (v0, v1)) = net.domain()
  let mut best : (Double, Double, Double)? = None
  let try_from = (u : Double, v : Double) => {
    guard newton(net, self.period, p, u, v) is Some(found) else { return }
    if best is Some(b) && b.2 <= found.2 {
      return
    }
    best = Some(found)
  }
  if hint is Some((a, b)) {
    try_from(within(a, u0, u1, self.period.0), within(b, v0, v1, self.period.1))
  }
  let good = best is Some(b) && b.2 <= fmax(self.near, 1.0e-9)
  seeds.work.spend(8)
  if !good {
    seeds.work.spend(seeds.us.length() * seeds.vs.length())
    // The seeds nearest to the point, apart from each other.
    let near : Array[(Double, Int32, Int32)] = []
    for i, row in seeds.points {
      for j, q in row {
        let d = q.dist(p)
        if near.length() < 6 || d < near[near.length() - 1].0 {
          if near
            .iter()
            .all(n => (n.1 - i).abs() > 1 || (n.2 - j).abs() > 1 || d < n.0) {
            near.push((d, i, j))
            near.sort_by((a, b) => a.0.compare(b.0))
            if near.length() > 6 {
              near.pop() |> ignore
            }
          }
        }
      }
    }
    for n in near {
      try_from(seeds.us[n.1], seeds.vs[n.2])
      if best is Some(b) && b.2 <= 1.0e-10 {
        break
      }
    }
  }
  guard best is Some((u, v, off)) else { return None }
  // At a pole one of the two says nothing.
  let at = (pole : Double?, x : Double, y : Double, along_u : Bool) => {
    guard pole is Some(c) else { return false }
    if (x - c).abs() > 0.1 * (if along_u { u1 - u0 } else { v1 - v0 }) {
      return false
    }
    let q = if along_u { net.point(c, y) } else { net.point(y, c) }
    q is Some(q) && q.dist(p) <= fmax(self.near, 1.0e-9)
  }
  let mut u = u
  let mut v = v
  let mut at_pole = (false, false)
  for pole in [self.low_pole, self.high_pole] {
    if at(pole, v, u, false) {
      v = pole.unwrap_or(v)
      at_pole = (true, false)
    }
  }
  for pole in [self.left_pole, self.right_pole] {
    if at(pole, u, v, true) {
      u = pole.unwrap_or(u)
      at_pole = (at_pole.0, true)
    }
  }
  match hint {
    Some((x, y)) =>
      Some({
        a: if at_pole.0 {
          x
        } else {
          towards(u, x, self.period.0)
        },
        b: if at_pole.1 {
          y
        } else {
          towards(v, y, self.period.1)
        },
        at_pole,
        off,
      })
    None => Some({ a: u, b: v, at_pole, off, })
  }
}

///|
/// From (u, v) down to the nearest point: Gauss and Newton's steps, halved where they don't
/// come nearer, and along the boundary once they press on it.
fn newton(
  net : Net,
  period : (Double, Double),
  p : Vec3,
  u : Double,
  v : Double,
) -> (Double, Double, Double)? {
  let ((u0, u1), (v0, v1)) = net.domain()
  let mut u = u
  let mut v = v
  guard net.derivs(u, v) is Some(first) else { return None }
  let mut at = first
  let mut d = at.0.dist(p)
  let slack = 1.0e-15 * (p.len() + 1.0)
  for _ in 0..<50 {
    if d <= slack {
      break
    }
    let (q, su, sv) = at
    let r = p - q
    let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
    let (f, g) = (r.dot(su), r.dot(sv))
    let stuck_u = period.0 == 0.0 &&
      ((u <= u0 && f < 0.0) || (u >= u1 && f > 0.0))
    let stuck_v = period.1 == 0.0 &&
      ((v <= v0 && g < 0.0) || (v >= v1 && g > 0.0))
    let det = a * c - b * b
    let (du, dv) = if stuck_u && stuck_v {
      break
    } else if stuck_u || !(a > 0.0) {
      (0.0, if c > 0.0 { g / c } else { 0.0 })
    } else if stuck_v || !(c > 0.0) {
      (f / a, 0.0)
    } else if det > 1.0e-12 * a * c {
      ((f * c - g * b) / det, (g * a - f * b) / det)
    } else {
      (0.5 * f / a, 0.5 * g / c)
    }
    // (at most a quarter of the domain at once)
    let limit = (x : Double, w : Double) => fmax(-0.25 * w, fmin(0.25 * w, x))
    let mut du = limit(du, u1 - u0)
    let mut dv = limit(dv, v1 - v0)
    let mut moved = false
    for _ in 0..<40 {
      let x = within(u + du, u0, u1, period.0)
      let y = within(v + dv, v0, v1, period.1)
      if x == u && y == v {
        break
      }
      if net.derivs(x, y) is Some(next) && next.0.dist(p) < d {
        u = x
        v = y
        d = next.0.dist(p)
        at = next
        moved = true
        break
      }
      du = 0.5 * du
      dv = 0.5 * dv
    }
    if !moved {
      break
    }
  }
  Some((u, v, d))
}

///|
/// The arcs of a profile turned about an axis: `profile` in (distance from the axis, height)
/// with weights.
fn turned_net(
  at : Placement,
  arcs : Arcs,
  v_knots : Array[Double],
  profile : Array[(Double, Double, Double)],
) -> @brep.Surface {
  let c = @det.cos(0.5 * arcs.step)
  let y = at.y()
  let rows = Array::makei(2 * arcs.count + 1, k => {
    let (sin, cos) = @det.sin_cos(arcs.lo + 0.5 * arcs.step * k.to_double())
    let out = at.x.scale(cos) + y.scale(sin)
    // Between two arcs' ends the control points are 1/c out, with weight c.
    let k = if k % 2 == 0 { 1.0 } else { c }
    profile.map(p => {
      let (r, h, w) = p
      let q = (at.origin + at.axis.scale(h)).scale(k * w) + out.scale(r * w)
      ({ x: q.x, y: q.y, z: q.z, w: k * w, } : HPoint)
    })
  })
  RationalSpline(
    u_knots=arcs.knots().map(k => k - arcs.lo),
    v_knots~,
    homogeneous=rows,
  )
}

///|
/// How a face's native parameters become those of its record's surface.
priv enum Along {
  Same
  /// Quarter arcs, whose parameter is 0 where they start.
  Round(Arcs)
}

///|
fn Along::param(self : Along, x : Double) -> Double {
  match self {
    Same => x
    Round(arcs) => arcs.param(x) - arcs.lo
  }
}

///|
/// Where the parameters pass from one piece of the surface to the next.
fn Along::joints(self : Along) -> Array[Double] {
  match self {
    Same => []
    Round(arcs) => Array::makei(arcs.count + 1, k => arcs.joint(k))
  }
}

///|
/// A face's surface in the record.
priv struct Chart {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  u : Along
  v : Along
  domain : ((Double, Double), (Double, Double))
}

///|
/// The record's surface over a box of native parameters.
fn Locus::chart(
  self : Locus,
  a : (Double, Double),
  b : (Double, Double),
  tolerance : Double,
) -> Chart raise StepError {
  // The label's x axis points at where the face starts, as in the project's own bodies.
  let (sin, cos) = @det.sin_cos(a.0)
  let frame = (at : Placement) => {
    let y = at.y()
    (
      {
        origin: at.origin,
        x_axis: at.x.scale(cos) + y.scale(sin),
        y_axis: y.scale(cos) - at.x.scale(sin),
      } : @brep.Frame)
  }
  let turned = (
    surface : @brep.Surface,
    at : Placement,
    v : Along,
    v_knots : Array[Double],
    profile : Array[(Double, Double, Double)],
  ) => {
    let arcs = Arcs::over(a.0, a.1)
    let base = if v is Round(v) { v.lo } else { 0.0 }
    let form = turned_net(at, arcs, v_knots, profile)
    // A face that goes round more than once is only its net in the record: a point of the
    // surface would be several of the face's.
    let winds = a.1 - a.0 > TAU * (1.0 + 1.0e-9)
    {
      surface: if winds {
        form
      } else {
        surface
      },
      nurbs: if winds {
        None
      } else {
        Some(form)
      },
      u: Round(arcs),
      v,
      domain: ((0.0, a.1 - a.0), (b.0 - base, b.1 - base)),
    }
  }
  let round = (center : Double, r : Double) => {
    // A circle in the half plane of the profile.
    let (knots, points) = conic_arcs(
      @values.vec3(center, 0.0, 0.0),
      @values.vec3(r, 0.0, 0.0),
      @values.vec3(0.0, r, 0.0),
      b.0,
      b.1,
    )
    (knots.map(k => k - b.0), points.map(p => (p.x / p.w, p.y / p.w, p.w)))
  }
  let straight = [b.0, b.0, b.1, b.1]
  match self.kind {
    Flat(at) =>
      {
        surface: Plane(origin=at.origin, u_axis=at.x, v_axis=at.y()),
        nurbs: None,
        u: Same,
        v: Same,
        domain: (a, b),
      }
    Cylinder(at, radius) =>
      turned(Cylinder(frame=frame(at), radius~), at, Same, straight, [
        (radius, b.0, 1.0),
        (radius, b.1, 1.0),
      ])
    Cone(at, r, k) =>
      turned(
        Cone(frame=frame(at), radius_at_origin=r, half_angle=@det.atan(k)),
        at,
        Same,
        straight,
        [(fmax(0.0, r + b.0 * k), b.0, 1.0), (fmax(0.0, r + b.1 * k), b.1, 1.0)],
      )
    Sphere(at, radius) => {
      let (knots, profile) = round(0.0, radius)
      // (on the axis at a pole, not beside it)
      let n = profile.length()
      if b.0 <= -FRAC_PI_2 {
        profile[0] = (0.0, -radius, 1.0)
      }
      if b.1 >= FRAC_PI_2 {
        profile[n - 1] = (0.0, radius, 1.0)
      }
      turned(
        Sphere(frame=frame(at), radius~),
        at,
        Round(Arcs::over(b.0, b.1)),
        knots,
        profile,
      )
    }
    Torus(at, big, small) => {
      let (knots, profile) = round(big, small)
      let chart = turned(
        Torus(
          frame=frame(at),
          major_radius=big,
          minor_radius=small,
          tube_start=b.0 - TAU * nearest_whole(b.0 / TAU),
        ),
        at,
        Round(Arcs::over(b.0, b.1)),
        knots,
        profile,
      )
      if big - small > tolerance {
        chart
      } else {
        // A tube that reaches its axis is only its net in the record.
        guard chart.nurbs is Some(form) else { return chart }
        { ..chart, surface: form, nurbs: None, }
      }
    }
    Net(net, _) => {
      let (u, v) = net.domain()
      let inside = (x : (Double, Double), of : (Double, Double)) => {
        let slack = 1.0e-9 * (of.1 - of.0)
        x.0 >= of.0 - slack && x.1 <= of.1 + slack
      }
      let net = if inside(a, u) {
        net
      } else {
        if self.period.0 == 0.0 {
          raise Refused("an edge past the end of its B-spline surface")
        }
        net.unrolled(a)
      }
      let net = if inside(b, v) {
        net
      } else {
        if self.period.1 == 0.0 {
          raise Refused("an edge past the end of its B-spline surface")
        }
        net.transposed().unrolled(b).transposed()
      }
      {
        surface: net.surface(),
        nurbs: None,
        u: Same,
        v: Same,
        domain: net.domain(),
      }
    }
  }
}

///|
fn Net::transposed(self : Net) -> Net {
  {
    u_knots: self.v_knots,
    v_knots: self.u_knots,
    rows: @nurbs.transposed(self.rows),
    degree: (self.degree.1, self.degree.0),
  }
}

///|
/// A net's surface: a rational one only where its weights differ from 1.
fn Net::surface(self : Net) -> @brep.Surface {
  if self.rows.iter().all(r => r.iter().all(p => p.w == 1.0)) {
    Spline(
      u_knots=self.u_knots,
      v_knots=self.v_knots,
      points=self.rows.map(r => r.map(p => p.xyz())),
    )
  } else {
    RationalSpline(
      u_knots=self.u_knots,
      v_knots=self.v_knots,
      homogeneous=self.rows,
    )
  }
}

///|
/// The part of a net closed round u over `range`, which may start anywhere and go round more
/// than once.
fn Net::unrolled(self : Net, range : (Double, Double)) -> Net raise StepError {
  let ((lo, hi), _) = self.domain()
  let period = hi - lo
  if (range.1 - range.0) / period > 1000.0 {
    raise Refused("a face that goes round its surface more than 1000 times")
  }
  let p = self.degree.0
  let columns = self.transposed().rows
  let mut knots : Array[Double] = []
  let mut at = range.0
  let made : Array[Array[HPoint]] = columns.map(_ => [])
  while at < range.1 - 1.0e-12 * period {
    let turn = ((at - lo) / period + 1.0e-12).floor()
    let shift = turn * period
    let from = fmax(lo, at - shift)
    let to = fmin(hi, range.1 - shift)
    let mut cut_knots = []
    for j, column in columns {
      let (k, points) = if from == lo && to == hi {
        (self.u_knots, column)
      } else {
        @nurbs.segment(p, self.u_knots, column, from, to) catch {
          e =>
            raise Refused("a closed surface that can't be cut: \{e.message()}")
        }
      }
      if made[j].is_empty() {
        made[j] = points.copy()
        cut_knots = k.map(x => x + shift)
      } else {
        // The columns keep their weights only where all meet at one factor.
        let last = made[j][made[j].length() - 1]
        if (last.w / points[0].w - 1.0).abs() > 1.0e-9 {
          raise NotCovered(
            "not supported yet: a rational surface whose weights differ where it closes",
          )
        }
        for i in 1..<points.length() {
          made[j].push(points[i])
        }
        cut_knots = k.map(x => x + shift)
      }
    }
    if knots.is_empty() {
      knots = cut_knots
    } else {
      let end = knots[knots.length() - 1]
      knots = knots[:knots.length() - 1].to_owned()
      for i in (p + 1)..<cut_knots.length() {
        knots.push(fmax(end, cut_knots[i]))
      }
    }
    at = to + shift
  }
  if knots.is_empty() {
    raise Refused("a face of no width")
  }
  {
    u_knots: knots,
    v_knots: self.v_knots,
    rows: @nurbs.transposed(made),
    degree: self.degree,
  }
}

///|
/// A file's surface as one to find points on, for a face near `points`, and whether its
/// natural normal is the file's.
fn locus_of(
  s : StepSurface,
  points : Array[Vec3],
  tolerance : Double,
  work : Work,
) -> (Locus, Bool) raise StepError {
  let on = (kind : LocusKind) => Locus::of(kind, tolerance)
  let of_net = (net : Net) => {
    guard net.rows.iter().all(r => r.iter().all(p => p.w > 0.0)) else {
      raise Refused("a B-spline surface with a weight that isn't positive")
    }
    let net = net.clamped()
    // Closed round, or with poles, only along v: turned over, so that u goes round.
    let l = on(Net(net, seeds_of(net, work)))
    let along_v = l.period.1 > 0.0 && l.period.0 == 0.0
    let points_u = l.low_pole is None &&
      l.high_pole is None &&
      (l.left_pole is Some(_) || l.right_pole is Some(_))
    if along_v || points_u {
      let net = net.transposed()
      (on(Net(net, seeds_of(net, work))), false)
    } else {
      (l, true)
    }
  }
  match s {
    Plane(at~) => (on(Flat(at)), true)
    Cylinder(at~, radius~) => (on(Cylinder(at, radius)), true)
    Cone(at~, radius~, angle~) => {
      let k = @det.tan(angle)
      // Within the tolerance of a cylinder, or of a plane, over all of the face.
      let (c, size) = extent(points)
      let h = (c - at.origin).dot(at.axis)
      if (k * size).abs() * 2.0 <= 0.1 * fmin(tolerance, 1.0e-3) &&
        radius + h * k > 0.0 {
        return (on(Cylinder(at, radius + h * k)), true)
      }
      // The same of a plane, for an angle of all but 90 degrees.
      if size > 0.0 && (size / k).abs() * 2.0 <= 0.1 * fmin(tolerance, 1.0e-3) {
        let d = c - at.origin
        let r = (d - at.axis.scale(h)).len()
        let r = if r > 0.0 { r } else { 0.5 * size }
        let origin = at.origin + at.axis.scale((r - radius) / k)
        return (on(Flat({ ..at, origin, })), k < 0.0)
      }
      (on(Cone(at, radius, k)), true)
    }
    Sphere(at~, radius~) => (on(Sphere(at, radius)), true)
    Torus(at~, major~, minor~) =>
      if major > 0.0 {
        (on(Torus(at, major, minor)), true)
      } else {
        raise NotCovered("not supported yet: a torus of no major radius")
      }
    Spline(s) => {
      let rows = s.points.mapi((i, r) => {
        r.mapi((j, p) => {
          hpoint(
            p,
            match s.weights {
              Some(w) => w[i][j]
              None => 1.0
            },
          )
        })
      })
      guard Net::new(s.u_knots, s.v_knots, rows) is Some(net) else {
        raise Refused("a B-spline whose knots do not fit its points")
      }
      of_net(net)
    }
    Revolution(profile~, origin~, axis~) => {
      if profile is Line(origin=p, direction=d, ..) {
        return revolved_line(p, d, origin, axis, tolerance)
      }
      guard whole_spline(profile) is Some((v_knots, points)) else {
        raise NotCovered(
          "not supported yet: a surface of revolution of an open conic",
        )
      }
      let arcs = Arcs::over(0.0, TAU)
      let c = @det.cos(0.5 * arcs.step)
      let rows = Array::makei(2 * arcs.count + 1, k => {
        let (sin, cos) = @det.sin_cos(0.5 * arcs.step * k.to_double())
        let k = if k % 2 == 0 { 1.0 } else { c }
        points.map(p => {
          let q = p.xyz().scale(1.0 / p.w) - origin
          let up = axis.scale(q.dot(axis))
          let out = q - up
          let r = out.scale(cos) + axis.cross(out).scale(sin)
          let q = (origin + up).scale(k * p.w) + r.scale(p.w)
          ({ x: q.x, y: q.y, z: q.z, w: k * p.w, } : HPoint)
        })
      })
      guard Net::new(arcs.knots(), v_knots, rows) is Some(net) else {
        raise Refused("a profile whose knots do not fit its points")
      }
      known_or(net, tolerance, of_net)
    }
    Extrusion(profile~, direction~) => {
      if profile is Line(origin~, direction=d, ..) {
        guard unit_or(d.cross(direction)) is Some(axis) else {
          raise Refused("a line extruded along itself")
        }
        return (on(Flat({ origin, axis, x: d, })), true)
      }
      guard whole_spline(profile) is Some((u_knots, ctrl)) else {
        raise NotCovered("not supported yet: an extruded open conic")
      }
      // As far along the direction as the face's points can be.
      let l = direction.dot(direction)
      let along = (p : Vec3) => p.dot(direction) / l
      let mut p0 = inf
      let mut p1 = -inf
      for p in ctrl {
        let x = along(p.xyz().scale(1.0 / p.w))
        p0 = fmin(p0, x)
        p1 = fmax(p1, x)
      }
      let mut f0 = inf
      let mut f1 = -inf
      for p in points {
        let x = along(p)
        f0 = fmin(f0, x)
        f1 = fmax(f1, x)
      }
      let (v0, v1) = (f0 - p1, f1 - p0)
      let slack = 1.0e-3 * (v1 - v0)
      let (v0, v1) = (v0 - slack, v1 + slack)
      if !(v1 > v0) {
        raise Refused("an extruded face of no height")
      }
      let rows = ctrl.map(p => {
        let q = p.xyz().scale(1.0 / p.w)
        [
          hpoint(q + direction.scale(v0), p.w),
          hpoint(q + direction.scale(v1), p.w),
        ]
      })
      guard Net::new(u_knots, [v0, v0, v1, v1], rows) is Some(net) else {
        raise Refused("a profile whose knots do not fit its points")
      }
      known_or(net, tolerance, of_net)
    }
  }
}

///|
/// A net with `degree + 1` equal knots at each of its ends.
fn Net::clamped(self : Net) -> Net raise StepError {
  let once = (net : Net) => {
    let p = net.degree.0
    if clamped_exactly(net.u_knots, p) {
      return net
    }
    let mut knots = net.u_knots
    let columns = net.transposed().rows.map(c => {
      guard clamped_spline(net.u_knots, c) is Some((k, c)) else {
        raise Refused("a B-spline surface that can't be clamped")
      }
      knots = k
      c
    })
    { ..net, u_knots: knots, rows: @nurbs.transposed(columns), }
  }
  once(once(self).transposed()).transposed()
}

///|
/// The cylinder, cone, sphere or torus a swept net is, or the net.
fn known_or(
  net : Net,
  tolerance : Double,
  of_net : (Net) -> (Locus, Bool) raise StepError,
) -> (Locus, Bool) raise StepError {
  guard net.recognised(0.0) is Some(s) else { return of_net(net) }
  let at = (f : @brep.Frame) => {
    origin: f.origin,
    axis: f.x_axis.cross(f.y_axis),
    x: f.x_axis,
  }
  let kind : LocusKind = match s {
    Cylinder(frame~, radius~) => Cylinder(at(frame), radius)
    Cone(frame~, radius_at_origin~, half_angle~) =>
      Cone(at(frame), radius_at_origin, @det.tan(half_angle))
    Sphere(frame~, radius~) => Sphere(at(frame), radius)
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      Torus(at(frame), major_radius, minor_radius)
    _ => return of_net(net)
  }
  let l = Locus::of(kind, tolerance)
  let ((u0, u1), (v0, v1)) = net.domain()
  guard net.derivs(0.45 * u0 + 0.55 * u1, 0.45 * v0 + 0.55 * v1)
    is Some((p, su, sv)) &&
    l.locate(p, None) is Some(spot) &&
    l.derivs(spot.a, spot.b) is Some((_, sa, sb)) else {
    return of_net(net)
  }
  (l, su.cross(sv).dot(sa.cross(sb)) > 0.0)
}

///|
/// A line turned about an axis.
fn revolved_line(
  p : Vec3,
  d : Vec3,
  origin : Vec3,
  axis : Vec3,
  tolerance : Double,
) -> (Locus, Bool) raise StepError {
  let on = (kind : LocusKind) => Locus::of(kind, tolerance)
  let square = (q : Vec3) => q - axis.scale(q.dot(axis))
  let up = d.dot(axis)
  let r0 = square(p - origin)
  let out = square(d)
  let h0 = (p - origin).dot(axis)
  // STEP's normal is the turn's direction by the line's.
  if out.len() <= 1.0e-12 {
    guard unit_or(r0) is Some(x) else {
      raise Refused("a line turned about itself")
    }
    return (on(Cylinder({ origin, axis, x, }, r0.len())), up > 0.0)
  }
  // How far the line passes from the axis.
  guard unit_or(out) is Some(x) else {
    raise Refused("a line turned about itself")
  }
  let gap = r0 - x.scale(r0.dot(x))
  if gap.len() > 1.0e-9 * (1.0 + r0.len()) {
    raise NotCovered(
      "not supported yet: a surface of revolution of a line that doesn't meet its axis",
    )
  }
  let r = r0.dot(x)
  if up.abs() <= 1.0e-12 {
    // A plane: its normal is y by x, down the axis, where the line is on x's side.
    let at = { origin: origin + axis.scale(h0), axis, x, }
    return (on(Flat(at)), r < 0.0)
  }
  // The radius at the height of the axis' origin, and its growth.
  let k = out.len() / up
  let r = r - h0 * k
  let (x, r, k) = if r < 0.0 { (-x, -r, -k) } else { (x, r, k) }
  (on(Cone({ origin, axis, x, }, r, k)), up > 0.0)
}
