// Not a port (see error.mbt): what the walls of bodies measure, kept from one operation to the
// next. A shaft gets its teeth one by one, and each cut leaves all the others as they were.

///|
/// What a loop on a spline surface was found to measure, with all that this rests on.
priv struct Known {
  uk : Array[Double]
  vk : Array[Double]
  rows : Array[Array[@geom.HPoint]]
  own : Array[@values.Vec3]
  sign : Double
  middle : @values.Vec2
  exact : Bool
  arcs : Array[(Crv, Double, Double, Bool, @values.Vec2)]
  /// Seen from a point of the surface's own, whoever asks, so that an answer doesn't depend
  /// on what was asked before.
  flux : Double
  area : Double
  n : @values.Vec3
}

///|
/// How many points of surfaces and curves may be held on to for this: as many for the latest,
/// and again for those before them.
const KEPT : Int32 = 100000

///|
/// What is kept, and the points it holds on to.
priv struct Shelf {
  mut now : Map[UInt64, Known]
  mut before : Map[UInt64, Known]
  mut held : Int32
}

///|
let shelf : Shelf = { now: {}, before: {}, held: 0, }

///|
fn Known::size(self : Known) -> Int32 {
  // (some for the numbers themselves)
  let mut n = 8
  for r in self.rows {
    n += r.length()
  }
  for a in self.arcs {
    n += if a.0 is Spline(c) { 2 + c.ctrl.length() } else { 2 }
  }
  n
}

///|
fn recall(key : UInt64) -> Known? {
  if shelf.now.get(key) is Some(k) {
    return Some(k)
  }
  guard shelf.before.get(key) is Some(k) else { return None }
  keep_known(key, k)
  Some(k)
}

///|
fn keep_known(key : UInt64, k : Known) -> Unit {
  let n = k.size()
  if shelf.held + n > KEPT {
    shelf.before = shelf.now
    shelf.now = {}
    shelf.held = 0
  }
  if n <= KEPT {
    shelf.now[key] = k
    shelf.held += n
  }
}

///|
fn same_points(a : Array[@geom.HPoint], b : Array[@geom.HPoint]) -> Bool {
  physical_equal(a, b) ||
  (
    a.length() == b.length() &&
    (0)
    .until(a.length())
    .all(i => {
      let (p, q) = (a[i], b[i])
      p.x == q.x && p.y == q.y && p.z == q.z && p.w == q.w
    })
  )
}

///|
/// (An angle not known is no number.)
fn same_angle(a : @values.Vec2, b : @values.Vec2) -> Bool {
  a == b || (a.x.is_nan() && b.x.is_nan())
}

///|
fn Crv::same_as(self : Crv, o : Crv) -> Bool {
  match (self, o) {
    (Line(p, d), Line(q, e)) => p == q && d == e
    (Conic(c), Conic(e)) =>
      c.o == e.o && c.x == e.x && c.y == e.y && c.a == e.a && c.b == e.b
    (Spline(c), Spline(e)) =>
      c.p == e.p &&
      c.rational == e.rational &&
      c.knots == e.knots &&
      same_points(c.ctrl, e.ctrl)
    _ => false
  }
}

///|
/// What a loop of a face measures as seen from `o`: the flux and the area of `loop_measure`.
fn Work::measure_loop(
  self : Work,
  f : Fac,
  l : Array[Half],
  o : @values.Vec3,
  exact~ : Bool = false,
) -> (Double, Double) {
  let plain = () => loop_measure(f.srf, self.loop_chart(f, l), o, exact~)
  let none = @values.vec3_zero
  let (uk, vk, rows, own) = match f.srf {
    Net(w) => (w.uk, w.vk, w.rows, [none])
    Wall(w) => (w.base.knots, [], [w.base.ctrl], [w.z])
    Plane(o~, x~, y~, n~) => ([], [], [], [o, x, y, n])
    Cylinder(a, r~) => ([1.0, r], [], [], [a.o, a.x, a.y, a.z])
    Cone(a, r0~, k~, c~) => ([2.0, r0, k, c], [], [], [a.o, a.x, a.y, a.z])
    Sphere(a, r~) => ([3.0, r], [], [], [a.o, a.x, a.y, a.z])
    Torus(a, big~, r~) => ([4.0, big, r], [], [], [a.o, a.x, a.y, a.z])
    _ => return plain()
  }
  // (few straight edges are measured as soon as looked up)
  if l.is_empty() ||
    (
      f.srf is Plane(..) &&
      l.length() < 20 &&
      l.iter().all(h => self.arcs[h.arc].crv is Line(_, _))
    ) {
    return plain()
  }
  let arcs = l.map(h => {
    let a = self.arcs[h.arc]
    (a.crv, a.t0, a.t1, h.forward, h.angle)
  })
  let mut key = if exact { 1UL } else { 2UL }
  let mix = (x : Double) => {
    key = (key ^ (key >> 29)) * 0x9E3779B97F4A7C15UL + x.reinterpret_as_uint64()
  }
  let mix_point = (p : @values.Vec3) => {
    mix(p.x)
    mix(p.y)
    mix(p.z)
  }
  for row in rows {
    mix_point(vec3_of(row[row.length() / 2]))
  }
  for p in own {
    mix_point(p)
  }
  mix(f.middle.x)
  mix(f.middle.y)
  for a in arcs {
    mix(a.1)
    mix(a.2)
    match a.0 {
      Line(p, d) => {
        mix_point(p)
        mix_point(d)
      }
      Conic(c) => {
        mix_point(c.o)
        mix(c.a)
        mix(c.b)
      }
      Spline(c) => {
        mix_point(vec3_of(c.ctrl[0]))
        mix_point(vec3_of(c.ctrl[c.ctrl.length() / 2]))
      }
    }
  }
  let at = if rows is [r, ..] { vec3_of(r[0]) } else { own[0] }
  let seen = (k : Known) => (k.flux + (at - o).dot(k.n), k.area)
  if recall(key) is Some(k) &&
    k.exact == exact &&
    k.sign == f.sign &&
    k.middle == f.middle &&
    k.own == own &&
    k.uk == uk &&
    k.vk == vk &&
    k.rows.length() == rows.length() &&
    (0).until(rows.length()).all(i => same_points(k.rows[i], rows[i])) &&
    k.arcs.length() == arcs.length() &&
    (0)
    .until(arcs.length())
    .all(i => {
      let (a, b) = (k.arcs[i], arcs[i])
      a.1 == b.1 &&
      a.2 == b.2 &&
      a.3 == b.3 &&
      same_angle(a.4, b.4) &&
      a.0.same_as(b.0)
    }) {
    return seen(k)
  }
  let n : Ref[@values.Vec3] = { val: @values.vec3_zero, }
  let (flux, area) = loop_measure(
    f.srf,
    self.loop_chart(f, l),
    at,
    exact~,
    flow=n,
  )
  let k : Known = {
    uk,
    vk,
    rows,
    own,
    sign: f.sign,
    middle: f.middle,
    exact,
    arcs,
    flux,
    area,
    n: n.val,
  }
  keep_known(key, k)
  seen(k)
}
