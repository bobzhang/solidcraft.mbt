// Ported from solidcore/crates/solidcore-sweep/src/sweep/screw.rs (the motion, stations, spans,
// walls, `span_width`, `axial_radius`, `cylinder_piece`), crates/kernel-solidcore/src/helix.rs
// (`helix_profile`, `check_turns_clear`), the Coil arm of crates/doc/src/eval.rs, and the bound
// of solidcore-kernel/src/surface/procedural_sweep.rs. New here: the topology is written down
// directly instead of stitched, and the bound is computed without intervals. Not here: a
// section whose own turns meet (the original unites them), radial laws, joined walls.

///|
const MAX_HELIX_TURNS : Double = 1500.0

///|
const MIN_HELIX_TURNS : Double = 1.0e-3

///|
const MIN_HELIX_PITCH : Double = 1.0e-6

///|
const MAX_SPANS : Double = 12000.0

///|
/// The section of a coil made without a sketch.
#derive(Eq, @debug.Debug)
pub(all) enum CoilShape {
  Circular
  Square
  Triangle
}

///|
/// A coil as its feature has it, its values in mm, turns and radians.
#derive(Eq, @debug.Debug)
pub(all) struct CoilSpec {
  base : @values.Vec3
  axis : @values.Vec3
  reversed : Bool
  diameter : Double
  pitch : Double
  turns : Double
  section_size : Double
  section : CoilShape
  /// Where the section lies on the diameter: -1 inside, 0 on it, 1 outside.
  position : Int32
  start_angle : Double
  clockwise : Bool
  /// The ends square to the helix instead of along the axis.
  square_ends : Bool
}

///|
priv struct Screw {
  o : @values.Vec3
  k : @values.Vec3
  pitch : Double
  total : Double
}

///|
fn Screw::turn(self : Screw, v : @values.Vec3, a : Double) -> @values.Vec3 {
  v.scale(@det.cos(a)) +
  self.k.cross(v).scale(@det.sin(a)) +
  self.k.scale(self.k.dot(v) * (1.0 - @det.cos(a)))
}

///|
fn Screw::lift(self : Screw, a : Double) -> Double {
  self.pitch * a / (2.0 * PI)
}

///|
/// Where `p` goes at angle `a`: at the end exactly where the cap's placement puts it.
fn Screw::at(
  self : Screw,
  p : @values.Vec3,
  a : Double,
) -> @values.Vec3 raise DressError {
  if a == 0.0 {
    return p
  }
  if a == self.total {
    let origin = self.o - self.turn(self.o, a) + self.k.scale(self.lift(a))
    let x = self.turn(v3(1.0, 0.0, 0.0), a)
    let y = self.turn(v3(0.0, 1.0, 0.0), a)
    let z = unit_of(x.cross(y))
    return v3(
      origin.x + p.x * x.x + p.y * y.x + p.z * z.x,
      origin.y + p.x * x.y + p.y * y.y + p.z * z.y,
      origin.z + p.x * x.z + p.y * y.z + p.z * z.z,
    )
  }
  self.o + self.turn(p - self.o, a) + self.k.scale(self.lift(a))
}

///|
/// The stations of a piece of the turns, each span an exact rational arc for every point.
priv struct Stations {
  t : Array[Double]
  half : Double
}

///|
fn Stations::new(from : Double, to : Double, n : Int32) -> Stations {
  {
    t: Array::makei(n + 1, i => {
      if i == n {
        to
      } else {
        from + (to - from) * i.to_double() / n.to_double()
      }
    }),
    half: 0.5 * (to - from) / n.to_double(),
  }
}

///|
fn Stations::weight(self : Stations, j : Int32) -> Double {
  if j % 2 == 0 {
    1.0
  } else {
    @det.cos(self.half)
  }
}

///|
/// The knots across the stations: double inside, triple at the ends.
fn Stations::knots(self : Stations) -> Array[Double] {
  let out : Array[Double] = []
  let n = self.t.length()
  for i, t in self.t {
    for _ in 0..<(if i == 0 || i + 1 == n { 3 } else { 2 }) {
      out.push(t)
    }
  }
  out
}

///|
/// The control points of `p`'s path over the stations.
fn Screw::path(
  self : Screw,
  p : @values.Vec3,
  st : Stations,
) -> Array[@values.Vec3] raise DressError {
  let w = p - self.o
  let axial = w.dot(self.k)
  let radial = w - self.k.scale(axial)
  let out : Array[@values.Vec3] = []
  for i in 1..<st.t.length() {
    let t0 = at(st.t, i - 1)
    let t1 = at(st.t, i)
    out.push(self.at(p, t0))
    let mid = 0.5 * (t0 + t1)
    out.push(
      self.o +
      self.turn(radial, mid).scale(1.0 / @det.cos(st.half)) +
      self.k.scale(axial + self.lift(mid)),
    )
  }
  out.push(self.at(p, at(st.t, st.t.length() - 1)))
  out
}

///|
/// How far the rational lift of a span of half-angle `half` strays from the true one, radians.
fn lift_error(half : Double) -> Double {
  let mut worst = 0.0
  for i in 0..<=2048 {
    let s = i.to_double() / 2048.0
    let lift = half * s / (1.0 - (1.0 - s * s) * (1.0 - @det.cos(half)) / 2.0)
    let e = (lift - 2.0 * @det.atan(@det.tan(half / 2.0) * s)).abs()
    if worst < e {
      worst = e
    }
  }
  worst
}

///|
/// The widest span whose lift keeps within `tolerance`.
fn span_width(rise : Double, tolerance : Double) -> Double raise DressError {
  let cube = @det.cbrt(tolerance / (0.008 * rise))
  let eighth = 2.0 * PI / 8.0
  let mut h = if cube < eighth { cube } else { eighth }
  let mut shrink = 0
  while rise * lift_error(0.5 * h) > tolerance {
    h *= 0.99
    shrink += 1
    guard shrink <= 20000 else {
      raise Refused("no span width meets the tolerance")
    }
  }
  h
}

///|
/// A profile line along the axis turns on a cylinder: its radius, or 0.
fn Screw::axial_radius(
  self : Screw,
  side : Side,
  tolerance : Double,
) -> Double raise DressError {
  guard side.straight else { return 0.0 }
  let flat = (v : @values.Vec3) => v - self.k.scale(v.dot(self.k))
  let wp = flat(side.first() - self.o)
  let dp = flat(side.last() - side.first())
  let t = if dp.dot(dp) > 0.0 {
    fmax(0.0, fmin(1.0, -wp.dot(dp) / dp.dot(dp)))
  } else {
    0.0
  }
  let ra = wp.len()
  let rb = flat(side.last() - self.o).len()
  let near = fmin((wp + dp.scale(t)).len(), fmin(ra, rb))
  if near >= 1.0e-6 && fmax(ra, rb) - near <= 1.0e-3 * tolerance {
    0.5 * (ra + rb)
  } else {
    0.0
  }
}

///|
/// The bound a wall's definition holds: how far its net may be from the true screw surface.
fn Screw::wall_bound(self : Screw, side : Side, st : Stations) -> Double {
  let tau = @det.tan(0.5 * st.half)
  // the largest lift error, from its series: it is far smaller than its terms
  let alternating = (p0 : Double, r : Double, c : (Double) -> Double) => {
    let mut power = p0
    let mut sum = 0.0
    for n in 0..<64 {
      let term = c(n.to_double()) * power
      sum = if n % 2 == 0 { sum + term } else { sum - term }
      power = power * r
      if power < 1.0e-30 {
        break
      }
    }
    sum
  }
  let t2 = tau * tau
  let kappa = 4.0 *
    alternating(t2, t2, n => 1.0 / ((2.0 * n + 1.0) * (2.0 * n + 3.0)))
  let x2 = kappa / (4.0 + kappa)
  let x = x2.sqrt()
  let series = alternating(x * x2, x2, n => (2.0 * n + 2.0) / (2.0 * n + 3.0))
  let lift = (kappa * x / (1.0 + x2) - 2.0 * series).abs()
  let lam = self.pitch.abs() / (2.0 * PI)
  let mut w_lo = @double.infinity
  let mut w_hi = 0.0
  let mut dist = 0.0
  let mut reach = 0.0
  for h in side.net {
    w_lo = fmin(w_lo, h.w)
    w_hi = fmax(w_hi, h.w)
    let w = point_of(h) - self.o
    dist = fmax(dist, w.len())
    reach = fmax(reach, (w - self.k.scale(w.dot(self.k))).len())
  }
  let cos_h = @det.cos(st.half)
  let theta = st.t.last().unwrap_or(0.0)
  let a = self.o.len() + dist / cos_h + lam * theta
  let degree = side.knots.length() - side.net.length() - 1
  let steps = (2 * (degree + 3) + 24).to_double() * 1.1102230246251565e-16
  let gamma = steps / (1.0 - steps)
  let floor = w_hi / w_lo / cos_h * gamma * (a + (reach + lam) * theta + reach)
  (lam * lift + floor) * (1.0 + 4.0e-16)
}

///|
fn numbers(a : Array[Double]) -> Json {
  Json::array(a.map(x => Json::number(x)))
}

///|
fn numbers3(p : @values.Vec3) -> Json {
  numbers([p.x, p.y, p.z])
}

///|
/// The wall's definition as the record keeps it.
fn Screw::definition(
  self : Screw,
  side : Side,
  st : Stations,
  swapped : Bool,
) -> Json {
  let profile : Json = if side.net.iter().all(h => h.w == 1.0) {
    {
      "kind": "spline",
      "knots": numbers(side.knots),
      "points": Json::array(side.net.map(h => numbers3(point_of(h)))),
    }
  } else {
    {
      "kind": "rational_spline",
      "knots": numbers(side.knots),
      "homogeneous": Json::array(
        side.net.map(h => numbers([h.x, h.y, h.z, h.w])),
      ),
    }
  }
  {
    "bound": Json::number(self.wall_bound(side, st)),
    "half_angles": numbers(Array::make(st.t.length() - 1, st.half)),
    "map": {
      "a": numbers([0.0, 0.0]),
      "b": numbers([1.0, 1.0]),
      "swapped": Json::boolean(swapped),
    },
    "motion": {
      "axis": numbers3(self.k),
      "kind": "screw",
      "origin": numbers3(self.o),
      "pitch": Json::number(self.pitch),
    },
    "profile": profile,
    "stations": numbers(st.t),
  }
}

///|
/// The product of two quadratics in Bernstein form.
fn product4(
  a : (Double, Double, Double),
  b : (Double, Double, Double),
) -> Array[Double] {
  [
    a.0 * b.0,
    0.5 * (a.0 * b.1 + a.1 * b.0),
    (a.0 * b.2 + 4.0 * a.1 * b.1 + a.2 * b.0) / 6.0,
    0.5 * (a.1 * b.2 + a.2 * b.1),
    a.2 * b.2,
  ]
}

///|
/// A cylinder's place in its own spline form, four rational quarters round and straight along:
/// the exact image there of a path of rational quadratic arcs about its axis, of degree 4.
fn cylinder_pcurve(
  frame : @brep.Frame,
  radius : Double,
  knots : Array[Double],
  path : Array[@geom.HPoint],
  start_angle : Double,
) -> @brep.Curve2 raise DressError {
  let z = frame.x_axis.cross(frame.y_axis)
  let quarter = 0.5 * PI * radius
  let k8 = @det.tan(PI / 8.0)
  let out : Array[@values.Vec3] = []
  let new_knots : Array[Double] = []
  let ts = distinct(knots)
  let mut angle = start_angle
  let in_frame = (h : @geom.HPoint) => {
    let r = v3(
      h.x - frame.origin.x * h.w,
      h.y - frame.origin.y * h.w,
      h.z - frame.origin.z * h.w,
    )
    weighted_raw(
      r.dot(frame.x_axis) / radius,
      r.dot(frame.y_axis) / radius,
      r.dot(z),
      h.w,
    )
  }
  for i in 1..<ts.length() {
    let mut p0 = in_frame(at(path, 2 * i - 2))
    let mut p1 = in_frame(at(path, 2 * i - 1))
    let p2 = in_frame(at(path, 2 * i))
    let half = @det.acos(p1.w)
    let mut from = at(ts, i - 1)
    let to = at(ts, i)
    // cut where a quarter ends inside the span
    let cuts : Array[Double] = []
    let next = ((angle + 1.0e-9) / (0.5 * PI)).floor() * (0.5 * PI) + 0.5 * PI
    if next < angle + 2.0 * half - 1.0e-9 {
      let at_mid = next - (angle + half)
      cuts.push(0.5 * (1.0 + @det.tan(0.5 * at_mid) / @det.tan(0.5 * half)))
    }
    cuts.push(1.0)
    let mut done = 0.0
    let mut a0 = angle
    for c in cuts {
      let s = (c - done) / (1.0 - done)
      let mix = (a : @geom.HPoint, b : @geom.HPoint) => {
        weighted_raw(
          a.x + (b.x - a.x) * s,
          a.y + (b.y - a.y) * s,
          a.z + (b.z - a.z) * s,
          a.w + (b.w - a.w) * s,
        )
      }
      let (q0, q1, q2) = if s >= 1.0 {
        (p0, p1, p2)
      } else {
        let l = mix(p0, p1)
        let r = mix(p1, p2)
        let m = mix(l, r)
        let first = p0
        p0 = m
        p1 = r
        (first, l, m)
      }
      let a1 = if c < 1.0 { next } else { angle + 2.0 * half }
      let index = (0.5 * (a0 + a1) / (0.5 * PI)).floor()
      let middle = (index + 0.5) * (0.5 * PI)
      let cm = @det.cos(middle)
      let sm = @det.sin(middle)
      // seen from the point across the axis from the quarter's middle
      let base = (q : @geom.HPoint) => 0.5 * (q.w + (q.x * cm + q.y * sm))
      let place = (q : @geom.HPoint) => {
        (index + 0.5) * quarter * base(q) +
        quarter * (q.y * cm - q.x * sm) / (4.0 * k8)
      }
      let bases = (base(q0), base(q1), base(q2))
      let weights = (q0.w, q1.w, q2.w)
      let us = product4((place(q0), place(q1), place(q2)), weights)
      let vs = product4((q0.z, q1.z, q2.z), bases)
      let ws = product4(bases, weights)
      let t1 = if c < 1.0 {
        from + (to - at(ts, i - 1)) * (c - done)
      } else {
        to
      }
      let skip = if out.is_empty() { 0 } else { 1 }
      for _ in 0..<(5 - skip) {
        new_knots.push(from)
      }
      for j in skip..<5 {
        out.push(v3(at(us, j), at(vs, j), at(ws, j)))
      }
      from = t1
      a0 = a1
      done = c
    }
    angle += 2.0 * half
  }
  for _ in 0..<5 {
    new_knots.push(at(ts, ts.length() - 1))
  }
  RationalSpline(knots=new_knots, homogeneous=out)
}

///|
fn weighted_raw(x : Double, y : Double, z : Double, w : Double) -> @geom.HPoint {
  { x, y, z, w, }
}

///|
/// The coil of a feature without a sketch: the Coil arm of the original's evaluator.
pub fn coil(spec : CoilSpec) -> Dressed raise DressError {
  let bad = m => Refused(m)
  guard spec.base.is_finite() &&
    spec.axis.is_finite() &&
    spec.axis.len() > 1.0e-12 else {
    raise bad("coil axis")
  }
  let k = unit_of(spec.axis)
  let k = if spec.reversed { -k } else { k }
  let d = spec.diameter
  let s = spec.section_size
  guard d > 0.0 && s > 0.0 && spec.turns > 0.0 && d < 1.0e9 && s < 1.0e9 else {
    raise bad(
      "the coil diameter, section size and revolutions must be positive",
    )
  }
  guard spec.start_angle.is_finite() &&
    spec.position >= -1 &&
    spec.position <= 1 else {
    raise bad("a coil's start angle or section position is out of range")
  }
  let depth = match spec.section {
    Triangle => s * 3.0.sqrt() / 2.0
    Circular | Square => s
  }
  let r = d / 2.0 + spec.position.to_double() * depth / 2.0
  guard r > depth / 2.0 else {
    raise bad("the section reaches the coil's axis")
  }
  let world_x = v3(1.0, 0.0, 0.0)
  let x0 = if k.cross(world_x).len() > 1.0e-6 {
    unit_of(world_x - k.scale(k.dot(world_x)))
  } else {
    // `any_perp`: across the axis from the coordinate axis furthest from it
    unit_of(k.cross(v3(0.0, 1.0, 0.0)))
  }
  let x = x0.scale(@det.cos(spec.start_angle)) +
    k.cross(x0).scale(@det.sin(spec.start_angle))
  let axis = if spec.clockwise { k.scale(-1.0) } else { k }
  let pitch = if spec.clockwise { -spec.pitch } else { spec.pitch }
  let y = if spec.square_ends {
    let t = unit_of(axis.cross(x).scale(2.0 * PI * r) + axis.scale(pitch))
    unit_of(k - t.scale(k.dot(t)))
  } else {
    k
  }
  let plane : @values.Plane = { origin: spec.base, x, y, }
  let h = s / 2.0
  let outline = match spec.section {
    Circular => @values.Loop2::circle(v2(r, 0.0), h)
    Square =>
      @values.Loop2::polygon([
        v2(r - h, -h),
        v2(r + h, -h),
        v2(r + h, h),
        v2(r - h, h),
      ])
    Triangle => {
      let across = depth / 2.0
      @values.Loop2::polygon([
        v2(r - across, 0.0),
        v2(r + across, -h),
        v2(r + across, h),
      ])
    }
  }
  helix(plane, outline, spec.base, axis, pitch, spec.turns)
}

///|
/// Three decimals or more of a length or a coordinate, for the messages.
fn decimals(x : Double, places : Int32) -> String {
  let mut scale = 1.0
  for _ in 0..<places {
    scale *= 10.0
  }
  guard (x * scale).abs() < 9.0e15 else { return x.to_string() }
  // (without its sign: the remainder of a negative number is negative)
  let n = (x * scale).abs().round().to_int64()
  let one = scale.to_int64()
  let part = (n % one).to_string()
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{n / one}.\{"0".repeat(places - part.length())}\{part}"
}

///|
/// A closed outline on `plane` carried `turns` turns about an axis, right-handed, climbing
/// `pitch` a turn: `sweep_helix` of the original, for the coil of a sketch's profile too.
pub fn helix(
  plane : @values.Plane,
  outline : @values.Loop2,
  origin : @values.Vec3,
  axis : @values.Vec3,
  pitch : Double,
  turns : Double,
) -> Dressed raise DressError {
  let bad = m => Refused(m)
  guard axis.is_finite() && axis.len() > 1.0e-12 else {
    raise bad("helix axis")
  }
  let k = unit_of(axis)
  guard pitch.is_finite() &&
    turns.is_finite() &&
    turns > 0.0 &&
    turns <= MAX_HELIX_TURNS &&
    pitch.abs() < 1.0e7 &&
    origin.is_finite() else {
    raise bad("helix: turns must be in (0, 1500] and the pitch finite")
  }
  guard turns >= MIN_HELIX_TURNS else {
    raise bad("a coil makes at least 0.001 turns (it was given \{turns})")
  }
  guard pitch.abs() > MIN_HELIX_PITCH else {
    raise bad(
      "a coil's pitch must be more than 0.000001 mm (it was given \{pitch} mm): at a pitch of zero every turn lies on the first",
    )
  }
  guard origin.len() < 1.0e9 else {
    raise bad("origin, pitch, turns or tolerance out of range")
  }
  check_plane(plane)
  let sides = sides_of(plane, outline)
  let (area, centroid) = area_of(plane, sides)
  // counter-clockwise about the plane's normal
  let (sides, area) = if area < 0.0 {
    (
      sides
      .rev()
      .map(s => {
        let end = s.knots.last().unwrap_or(1.0)
        { ..s, knots: s.knots.rev().map(t => end - t), net: s.net.rev(), }
      }),
      -area,
    )
  } else {
    (sides, area)
  }
  let normal = plane.x.cross(plane.y)
  let m : Screw = { o: origin, k, pitch, total: 2.0 * PI * turns, }
  let lam = pitch / (2.0 * PI)
  let flat = (p : @values.Vec3) => {
    let w = p - origin
    (w - k.scale(w.dot(k)), w.dot(k))
  }
  // the section's place about the axis
  let mut reach = 0.0
  let mut farthest = v3(0.0, 0.0, 0.0)
  for s in sides {
    for h in s.net {
      let (v, _) = flat(point_of(h))
      if v.len() > reach {
        reach = v.len()
        farthest = v
      }
    }
  }
  guard reach > 1.0e-6 else { raise bad("the profile lies on the axis") }
  let e = farthest.scale(1.0 / reach)
  let mut half_plane = true
  let mut across = false
  let mut nearest = reach
  let slack = 1.0e-9 * (1.0 + reach)
  let speeds : Array[Double] = []
  for s in sides {
    for h in s.net {
      let p = point_of(h)
      let (v, _) = flat(p)
      let along = v.dot(e)
      if (v - e.scale(along)).len() > slack {
        half_plane = false
      } else if along < -slack {
        across = true
      }
      nearest = fmin(nearest, along)
      speeds.push((k.cross(p - origin) + k.scale(lam)).dot(normal))
    }
  }
  guard !(half_plane && across) else {
    raise NotCovered("a section across the coil's axis")
  }
  guard nearest > 1.0e-6 else {
    raise NotCovered("a section that reaches the coil's axis")
  }
  // the sweep passes its section one way only
  let speed = area * (k.cross(centroid - origin) + k.scale(lam)).dot(normal)
  guard speeds.iter().all(s => s * speed > 0.0 && s.abs() > 1.0e-6) else {
    raise NotCovered("a section the coil doesn't cross one way")
  }
  // turns apart
  let (e0, _) = flat(at(sides, 0).first())
  let e0 = unit_of(e0)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for s in sides {
    let c = s.curve()
    for i in 0..<8 {
      let (p, _) = curve_at(c, i.to_double() / 8.0)
      let (v, h) = flat(p)
      let z = h - pitch * @det.atan2(v.dot(k.cross(e0)), v.dot(e0)) / (2.0 * PI)
      lo = fmin(lo, z)
      hi = fmax(hi, z)
    }
  }
  let extent = hi - lo
  if turns > 1.0 && pitch.abs() <= extent {
    if half_plane {
      raise NotCovered("a coil whose turns meet")
    }
    if (pitch.abs() - extent).abs() <= 1.0e-6 * extent {
      let places = fmax(3.0, fmin(12.0, 3.0 - @det.log10(extent).floor())).to_int()
      raise bad(
        "the coil runs into itself: neighbouring turns touch because the pitch equals the section (\{decimals(extent, places)} mm); make the section slightly smaller than the pitch, for example \{decimals(extent * 0.99, places)} mm",
      )
    }
    raise bad(
      "the coil runs into itself: the pitch must exceed the section's extent along the axis (\{decimals(extent, 3)} mm)",
    )
  }
  guard turns <= 1.0 || pitch.abs() - extent > 8.0e-5 else {
    raise NotCovered("a coil whose turns all but touch")
  }
  let tolerance = fmax(1.0e-6, fmin(1.0e-2, pitch.abs() * 1.0e-4))
  let made = m.build(plane, sides, speed < 0.0, tolerance)
  let expected = (2.0 * PI * turns * speed).abs()
  made.checked(v => (v - expected).abs() <= 1.0e-9 * expected)
}

///|
/// The coil's faces: each side's wall over each piece of the turns, and the caps. `swapped`:
/// the walls face out with the turns along u.
fn Screw::build(
  self : Screw,
  plane : @values.Plane,
  sides : Array[Side],
  swapped : Bool,
  tolerance : Double,
) -> Draft raise DressError {
  let radii : Array[Double] = []
  for s in sides {
    radii.push(self.axial_radius(s, tolerance))
  }
  let breaks = [0.0]
  if radii.iter().any(r => r > 0.0) {
    let mut half = PI
    while half < self.total - 2.0 * PI / 16.0 {
      breaks.push(half)
      half += PI
    }
  }
  breaks.push(self.total)
  let h = span_width(self.pitch.abs() / (2.0 * PI), tolerance)
  let pieces : Array[Stations] = []
  let mut spans = 0.0
  for i in 1..<breaks.length() {
    let b0 = at(breaks, i - 1)
    let b1 = at(breaks, i)
    let n = ((b1 - b0) / h).ceil()
    spans += n
    guard spans <= MAX_SPANS else {
      raise Refused(
        "too many turns for the tolerance: more spans than a screw sweep takes",
      )
    }
    pieces.push(Stations::new(b0, b1, n.to_int()))
  }
  let count = sides.length()
  let out = Draft::new(2.0e-5)
  let place = 2.0e-5
  // corner j at break b: vertex b * count + j
  for b in breaks {
    for s in sides {
      ignore(out.vertex(self.at(s.first(), b), place))
    }
  }
  let corner = (b : Int32, j : Int32) => b * count + j % count
  // section edges: side j at break b, edge b * count + j
  let sections : Array[Array[Side]] = []
  for bi, b in breaks {
    let row : Array[Side] = []
    for j, s in sides {
      let net : Array[@geom.HPoint] = []
      for h in s.net {
        net.push(weighted(self.at(point_of(h), b), h.w))
      }
      let moved = { ..s, net, }
      row.push(moved)
      ignore(
        out.edge({
          curve: if at(radii, j) > 0.0 {
            Line(start=moved.first(), end=moved.last())
          } else {
            moved.curve()
          },
          nurbs: None,
          interval: (0.0, 1.0),
          ends: (corner(bi, j), corner(bi, j + 1)),
          tolerance: place,
        }),
      )
    }
    sections.push(row)
  }
  // path edges: corner j over piece p
  let first_path = out.edges.length()
  let paths : Array[Array[@geom.HPoint]] = []
  for pi, st in pieces {
    for j, s in sides {
      let net = self
        .path(s.first(), st)
        .mapi((i, p) => weighted(p, st.weight(i)))
      paths.push(net)
      ignore(
        out.edge({
          curve: RationalSpline(knots=st.knots(), homogeneous=net),
          nurbs: None,
          interval: (at(breaks, pi), at(breaks, pi + 1)),
          ends: (corner(pi, j), corner(pi + 1, j)),
          tolerance: place,
        }),
      )
    }
  }
  let walls : Array[Array[DFace]] = []
  for pi, st in pieces {
    let row : Array[DFace] = []
    let (a0, a1) = (at(breaks, pi), at(breaks, pi + 1))
    for j, s in sides {
      let next = (j + 1) % count
      let from = Side(segment=j, piece=pi)
      let low = first_path + pi * count + j
      let high = first_path + pi * count + next
      let start = pi * count + j
      let end = (pi + 1) * count + j
      let r = at(radii, j)
      let v1 = s.knots.last().unwrap_or(1.0)
      let (surface, nurbs, domain, turn_first, pcurves) = if r > 0.0 {
        // the cylinder starts a quarter turn before the piece and runs past it
        let a = s.first()
        let b = s.last()
        let w = a - self.o
        let radial = w - self.k.scale(w.dot(self.k))
        let e = radial.scale(1.0 / radial.len())
        let x = self.turn(e, a0 - 0.25 * (2.0 * PI))
        let y = self.k.cross(x)
        let ha = (a - self.o).dot(self.k)
        let hb = (b - self.o).dot(self.k)
        let z0 = fmin(ha, hb) + fmin(self.lift(a0), self.lift(a1))
        let z1 = fmax(ha, hb) + fmax(self.lift(a0), self.lift(a1))
        let margin = 0.25 * (z1 - z0) + 1.0e-3
        let base = self.o + self.k.scale(z0 - margin)
        let tall = z1 - z0 + 2.0 * margin
        let frame : @brep.Frame = { origin: base, x_axis: x, y_axis: y, }
        let around = 2.0 * PI * r
        let rows : Array[Array[@geom.HPoint]] = []
        let foot = circle_net(base, x, y, r)
        let head = circle_net(base + self.k.scale(tall), x, y, r)
        for i in 0..<9 {
          rows.push([at(foot, i), at(head, i)])
        }
        let edge_at = (edge : Int32, angle : Double) => {
          let e = at(out.edges, edge)
          let height = (v : Int32) => {
            (at(out.vertices, v).point - base).dot(self.k)
          }
          // round the spline form, the angle's own place in its quarter
          let quarter = 0.5 * PI
          let i = ((angle + 1.0e-12) / quarter).floor()
          let off = angle - (i + 0.5) * quarter
          let u = r *
            quarter *
            (i + 0.5 + @det.tan(0.5 * off) / (2.0 * @det.tan(PI / 8.0)))
          straight2(
            (0.0, 1.0),
            v2(u, height(e.ends.0)),
            v2(u, height(e.ends.1)),
          )
        }
        let over = (edge : Int32) => {
          let e = at(out.edges, edge)
          guard e.curve is RationalSpline(knots~, homogeneous~) else {
            raise Broken("a path without its spline")
          }
          cylinder_pcurve(frame, r, knots, homogeneous, 0.5 * PI)
        }
        let quarter = 0.5 * PI
        (
          @brep.Surface::Cylinder(frame~, radius=r),
          @brep.Surface::RationalSpline(
            u_knots=quarter_knots(around),
            v_knots=[0.0, 0.0, tall, tall],
            homogeneous=rows,
          ),
          ((0.0, around), (0.0, tall)),
          // u goes round; does it face out so?
          (hb > ha) == swapped,
          (
            over(low),
            edge_at(end, quarter + (a1 - a0)),
            over(high),
            edge_at(start, quarter),
          ),
        )
      } else {
        let by_turn : Array[Array[@geom.HPoint]] = Array::makei(
          2 * (st.t.length() - 1) + 1,
          _ => [],
        )
        for h in s.net {
          for i, p in self.path(point_of(h), st) {
            at(by_turn, i).push(weighted(p, h.w * st.weight(i)))
          }
        }
        (
          @brep.Surface::Sweep(definition=self.definition(s, st, swapped)),
          @brep.Surface::RationalSpline(
            u_knots=st.knots(),
            v_knots=s.knots,
            homogeneous=by_turn,
          ),
          ((a0, a1), (0.0, v1)),
          swapped,
          (
            straight2((a0, a1), v2(a0, 0.0), v2(a1, 0.0)),
            straight2((0.0, v1), v2(a1, 0.0), v2(a1, v1)),
            straight2((a0, a1), v2(a0, v1), v2(a1, v1)),
            straight2((0.0, v1), v2(a0, 0.0), v2(a0, v1)),
          ),
        )
      }
      // along the first corner's path, across, and back, when that is the way round
      let uses : Array[DUse] = [
        { edge: low, forward: true, pcurve: pcurves.0, },
        { edge: end, forward: true, pcurve: pcurves.1, },
        { edge: high, forward: false, pcurve: pcurves.2, },
        { edge: start, forward: false, pcurve: pcurves.3, },
      ]
      let uses = if swapped {
        uses
      } else {
        uses.rev().map(q => { ..q, forward: !q.forward, })
      }
      let face : DFace = {
        surface,
        nurbs: Some(nurbs),
        domain,
        loops: [uses],
        forward: true,
        from,
      }
      row.push(
        if turn_first {
          face
        } else {
          // u and v exchanged: the loop stays, seen from the other side
          let t = {
            ..face,
            forward: false,
            loops: [uses.rev().map(q => { ..q, forward: !q.forward, })],
          }.facing_out()
          t
        },
      )
    }
    walls.push(row)
  }
  let last = breaks.length() - 1
  let normal = plane.x.cross(plane.y)
  let start_out = if swapped { normal } else { -normal }
  let end_out = self.turn(-start_out, self.total)
  let ring = Array::makei(count, j => (j + count - 1) % count)
  let start_uses = if swapped {
    ring.map(j => (j, true))
  } else {
    ring.rev().map(j => (j, false))
  }
  let end_uses = if swapped {
    ring.map(j => (last * count + j, false))
  } else {
    ring.rev().map(j => (last * count + j, true))
  }
  // a cap's uses run head to tail
  let end_uses = chained(end_uses)
  let end_cap = cap_face(
    out.edges,
    end_uses,
    at(out.vertices, corner(last, 0)).point,
    end_out,
    true,
    Cap(end=true),
  )
  let start_cap = cap_face(
    out.edges,
    start_uses,
    at(out.vertices, 0).point,
    start_out,
    false,
    Cap(end=false),
  )
  let kinds = self.kinds(sides, radii)
  if pieces.length() == 1 {
    let row = at(walls, 0)
    match kinds {
      None => {
        out.faces.append(row)
        out.faces.push(end_cap)
        out.faces.push(start_cap)
      }
      Some((outer, upper, inner, lower)) => {
        // (-1 and -2 for the caps at the start and the end)
        let order = if !swapped {
          [-1, -2, outer, lower, inner, upper]
        } else if inner >= 0 {
          [upper, -1, outer, -2, lower, inner]
        } else {
          [outer, -1, lower, -2, upper]
        }
        for j in order {
          match j {
            -1 => out.faces.push(start_cap)
            -2 => out.faces.push(end_cap)
            -3 => ()
            _ => out.faces.push(at(row, j))
          }
        }
      }
    }
  } else {
    // (as the app has them for most lengths of such coils: from the end back, the start cap before
    // the second row)
    out.faces.push(end_cap)
    for back in 0..<pieces.length() {
      let i = pieces.length() - 1 - back
      if i == 1 {
        out.faces.push(start_cap)
      }
      let row = at(walls, i)
      let order = match kinds {
        None => Array::makei(count, j => j)
        Some((outer, upper, inner, lower)) => {
          let late = i > 1 && !swapped
          let turned = match (i % 2 == 0, late) {
            (true, false) => [outer, lower, inner, upper]
            (false, false) => [upper, inner, outer, lower]
            (true, true) => [outer, lower, upper, inner]
            (false, true) => [inner, upper, outer, lower]
          }
          turned.filter(j => j >= 0)
        }
      }
      for j in order {
        out.faces.push(at(row, j))
      }
    }
  }
  out
}

///|
/// The outer, upper, inner and lower side of a section of three or four sides, up being the way
/// the coil goes (-3 for one it
/// hasn't); `None` for any other section.
fn Screw::kinds(
  self : Screw,
  sides : Array[Side],
  radii : Array[Double],
) -> (Int32, Int32, Int32, Int32)? raise DressError {
  let up = if self.lift(self.total) < 0.0 { -1.0 } else { 1.0 }
  let height = (s : Side) => {
    let middle = s.first().scale(0.5) + s.last().scale(0.5)
    up * (middle - self.o).dot(self.k)
  }
  let mut most = 0.0
  for r in radii {
    most = fmax(most, r)
  }
  let axial : Array[Int32] = []
  let slant : Array[Int32] = []
  for j in 0..<sides.length() {
    if at(radii, j) > 0.0 {
      axial.push(j)
    } else {
      slant.push(j)
    }
  }
  guard slant is [a, b] else { return None }
  let (upper, lower) = if height(at(sides, a)) > height(at(sides, b)) {
    (a, b)
  } else {
    (b, a)
  }
  match axial {
    [only] => Some((only, upper, -3, lower))
    [c, d] =>
      if at(radii, c) == most {
        Some((c, upper, d, lower))
      } else {
        Some((d, upper, c, lower))
      }
    _ => None
  }
}

///|
/// Uses given one after another round a ring, turned about where they are walked backwards.
fn chained(uses : Array[(Int32, Bool)]) -> Array[(Int32, Bool)] {
  match uses {
    [first, .. rest] => [first, ..rest.to_owned().rev()]
    [] => []
  }
}
