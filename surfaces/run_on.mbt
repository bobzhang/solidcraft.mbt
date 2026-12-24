// Spline walls carried on past an end of their curve in their own surface, or keeping its
// curvature: `natural` and `mirrored` of solidcore-kernel/src/surface/extend.rs, a row of the net
// at a time, by as much as makes the length asked for (`solve`), where that length is met all
// along the side (`distance_is_uniform` of extend/uniform.rs). Left out: rational rows kept to
// their curvature, sides along which one parameter doesn't mean one distance, and the bounds on
// rounding. New in this port: how the length is found, and the check that the wall doesn't come
// back on itself, which the original makes by cutting (`crosses_the_face`).

///|
/// The curve's last span carried on by `e` of its parameter, as the same polynomial.
fn Form::same_on(self : Form, e : Double) -> Form raise SurfacesError {
  let (b, c) = self.last_span()
  let t = 1.0 + e / (b - c)
  let mut level = self.part(c, b).points
  let points = [at(level, level.length() - 1)]
  while level.length() > 1 {
    level = Array::makei(level.length() - 1, i => {
      blend_points(1.0 - t, at(level, i), t, at(level, i + 1))
    })
    points.push(at(level, level.length() - 1))
  }
  { knots: end_knots(self.degree(), e), points, }
}

///|
/// The curve carried on by `e` with the curvature it ends with: its last piece mirrored in the
/// plane square to its end, the second point put where the second derivatives agree; again from
/// there where the piece is too short.
fn Form::bent_on(self : Form, e : Double) -> Form raise SurfacesError {
  let p = self.degree()
  guard p >= 2 && self.is_plain() else {
    raise NotCovered("an extension that keeps the curvature")
  }
  let mut whole = self
  let mut more : Form? = None
  let mut left = e
  for _ in 0..<MAX_MIRRORS {
    let (b, c) = whole.last_span()
    let step = if left < b - c { left } else { b - c }
    let piece = whole.part(b - step, b).points.rev()
    let m = whole.points.length()
    let (pn, pn1, pn2) = (
      at(whole.points, m - 1),
      at(whole.points, m - 2),
      at(whole.points, m - 3),
    )
    let normal = unit_of(plain(pn) - plain(pn1))
    let points = [pn]
    for i in 1..<piece.length() {
      let x = plain(at(piece, i))
      points.push(hp(x + normal.scale(2.0 * (plain(pn) - x).dot(normal)), 1.0))
    }
    let h1 = b - c
    let h2 = b - at(whole.knots, whole.knots.length() - 3 - p)
    let bend = (plain(pn) - plain(pn1)).scale(1.0 / h1) -
      (plain(pn1) - plain(pn2)).scale(1.0 / h2)
    let q1 = plain(at(points, 1))
    let second = q1 +
      (bend.scale(step / h1) + (q1 - plain(pn)).scale(1.0 / step)).scale(step)
    put(points, 2, hp(second, 1.0))
    let next : Form = { knots: end_knots(p, step), points, }
    more = Some(
      match more {
        None => next
        Some(m) => m.then(next)
      },
    )
    whole = whole.then(next)
    left -= step
    if left <= 1.0e-12 * e {
      guard more is Some(more) else { break }
      return more
    }
  }
  raise NotCovered("an extension many times as long as its wall")
}

///|
const MAX_MIRRORS : Int32 = 12

///|
/// The end of the domain and the knot before it.
fn Form::last_span(self : Form) -> (Double, Double) raise SurfacesError {
  let n = self.knots.length()
  let b = at(self.knots, n - 1)
  let c = at(self.knots, n - 2 - self.degree())
  guard b > c else { raise Broken("a curve without a last span") }
  (b, c)
}

///|
fn end_knots(p : Int32, e : Double) -> Array[Double] {
  Array::makei(2 * p + 2, i => if i <= p { 0.0 } else { e })
}

///|
fn blend_points(
  a : Double,
  x : @geom.HPoint,
  b : Double,
  y : @geom.HPoint,
) -> @geom.HPoint {
  {
    x: a * x.x + b * y.x,
    y: a * x.y + b * y.y,
    z: a * x.z + b * y.z,
    w: a * x.w + b * y.w,
  }
}

///|
/// The curve's length, each span between its knots in eight parts by five points of Gauss.
fn Form::long(self : Form) -> Double raise SurfacesError {
  let c = self.curve()
  let mut sum = 0.0
  for i in 1..<self.knots.length() {
    let (a, b) = (at(self.knots, i - 1), at(self.knots, i))
    if b <= a {
      continue
    }
    let half = (b - a) / 16.0
    for k in 0..<8 {
      let middle = a + half * (2 * k + 1).to_double()
      for g in gauss_points {
        sum += g.1 * half * curve_at(c, middle + half * g.0).1.len()
      }
    }
  }
  sum
}

///|
let gauss_far : Double = 0.906179845938664

///|
let gauss_near : Double = 0.5384693101056831

///|
let gauss_points : Array[(Double, Double)] = [
  (-gauss_far, 0.23692688505618908),
  (-gauss_near, 0.47862867049936647),
  (0.0, 0.5688888888888889),
  (gauss_near, 0.47862867049936647),
  (gauss_far, 0.23692688505618908),
]

///|
/// How far on in the curve's own parameter it must go, carried on by `on`, to be `d` longer.
fn Form::length_on(
  self : Form,
  d : Double,
  on : (Double) -> Form raise SurfacesError,
) -> Double raise SurfacesError {
  let (b, _) = self.last_span()
  let speed = curve_at(self.curve(), b).1.len()
  guard speed > 0.0 else { raise NotCovered("extending a wall from a point") }
  let mut low = 0.0
  let mut high = d / speed
  let mut tries = 0
  while on(high).long() < d {
    low = high
    high = high * 2.0
    tries += 1
    if tries > 40 {
      raise NotCovered("an extension whose length isn't found")
    }
  }
  let mut e = high
  for _ in 0..<100 {
    let more = on(e)
    let miss = more.long() - d
    if miss.abs() <= 1.0e-11 * d {
      return e
    }
    if miss > 0.0 {
      high = e
    } else {
      low = e
    }
    let end = at(more.knots, more.knots.length() - 1)
    let next = e - miss / curve_at(more.curve(), end).1.len()
    e = if next > low && next < high { next } else { (low + high) / 2.0 }
  }
  if high - low <= 1.0e-12 * high {
    return e
  }
  raise NotCovered("an extension whose length isn't found")
}

///|
/// Refuses `more`, which carries `old` on in the plane square to `up`, where it runs back
/// through it, comes near it or itself, or turns on the spot.
fn runs_clear(
  old : Form,
  more : Form,
  up : @values.Vec3,
) -> Unit raise SurfacesError {
  let line = (f : Form) => {
    let c = f.curve()
    let (a, b) = f.domain()
    let points = Array::makei(RUN_SAMPLES + 1, i => {
      curve_at(c, a + (b - a) * (i.to_double() / RUN_SAMPLES.to_double())).0
    })
    let gone = [0.0]
    for i in 1..<=RUN_SAMPLES {
      gone.push(at(gone, i - 1) + at(points, i).dist(at(points, i - 1)))
    }
    (points, gone)
  }
  let (p, s) = line(old)
  let (q, r) = line(more)
  let whole = at(s, RUN_SAMPLES)
  let side = (a : @values.Vec3, b : @values.Vec3, c : @values.Vec3) => {
    (b - a).cross(c - a).dot(up)
  }
  let mut near = false
  for i in 1..<=RUN_SAMPLES {
    for j in 0..<RUN_SAMPLES {
      // the wall's own first stretch lies along the extension's as far as it is straight
      let way = at(r, i) + whole - at(s, j)
      if at(q, i).dist(at(p, j)) < RUN_NEAR * way {
        near = true
      }
      let (a, b) = (at(q, i - 1), at(q, i))
      let (c, d) = (at(p, j), at(p, j + 1))
      if (i > 1 || j < RUN_SAMPLES - 1) &&
        side(a, b, c) * side(a, b, d) < 0.0 &&
        side(c, d, a) * side(c, d, b) < 0.0 {
        raise Refused(RUNS_BACK)
      }
    }
    for j in 0..<i {
      if at(q, i).dist(at(q, j)) < RUN_NEAR * (at(r, i) - at(r, j)) {
        near = true
      }
    }
  }
  if near {
    raise NotCovered("an extension that comes back near its wall")
  }
}

///|
const RUN_SAMPLES : Int32 = 128

///|
/// The least share of the way along between two of its points that they must lie apart.
const RUN_NEAR : Double = 0.05

///|
/// A sheet of one turned face, whole on its net, carried on in its own surface by `d` past the
/// circle `edge`: its profile's own curve goes on.
fn Net::run_turned(
  self : Net,
  edge : Int32,
  d : Double,
) -> Unit raise SurfacesError {
  guard self.faces is [f] else {
    raise NotCovered("extending one of several turned faces")
  }
  guard f.whole_loop() is Some(uses) else {
    raise NotCovered("extending a trimmed spline surface")
  }
  let sides = uses.map(u => u.side(f))
  guard self.skins() is [skin] && skin.turned() is Some(turned) else {
    raise NotCovered(
      "extending a spline surface past a side it isn't even along",
    )
  }
  let k = match uses.search_by(u => u.edge == edge) {
    Some(k) => k
    None => raise Broken("an edge no face uses")
  }
  if uses.iter().filter(u => u.edge == edge).count() != 1 {
    raise NotCovered("extending a turned wall past its seam")
  }
  let (from, to) = at(sides, k)
  let ((u0, u1), (v0, v1)) = f.domain
  // whether the net's rows across the side run along u
  let rows_u = (from.x - to.x).abs() * (v1 - v0) <
    (from.y - to.y).abs() * (u1 - u0)
  if rows_u != turned.swapped {
    raise NotCovered("extending a turned wall round its axis")
  }
  let last = if rows_u {
    from.x - u0 > u1 - from.x
  } else {
    from.y - v0 > v1 - from.y
  }
  let (knots, other, net) = match f.surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      if rows_u {
        (
          u_knots,
          v_knots,
          Array::makei(at(homogeneous, 0).length(), j => {
            homogeneous.map(r => at(r, j))
          }),
        )
      } else {
        (v_knots, u_knots, homogeneous)
      }
    _ => raise Broken("a turned wall that isn't on a net")
  }
  let out_of = (points : Array[@geom.HPoint]) => {
    let row : Form = { knots, points, }
    if last {
      row
    } else {
      row.back()
    }
  }
  let first = out_of(at(net, 0))
  let e = first.length_on(d, e => first.same_on(e))
  let more = first.same_on(e)
  // the profile's plane, and its distance from the axis
  let start = curve_at(first.curve(), first.domain().0).0
  let foot = (p : @values.Vec3) => {
    let r = p - turned.origin
    r - turned.axis.scale(r.dot(turned.axis))
  }
  let out = unit_of(foot(start))
  runs_clear(first, more, turned.axis.cross(out))
  let c = more.curve()
  let (a, b) = more.domain()
  for i in 0..<=RUN_SAMPLES {
    let p = curve_at(c, a + (b - a) * (i.to_double() / RUN_SAMPLES.to_double())).0
    if foot(p).dot(out) < 1.0e-3 {
      raise NotCovered("extending a turned wall to its axis")
    }
  }
  let mut long = knots
  let rows = net.map(points => {
    let row = out_of(points)
    let grown = row.then(row.same_on(e))
    let grown = if last { grown } else { grown.back() }
    if !last {
      // the old end keeps its parameter
      let shift = at(knots, knots.length() - 1) -
        at(grown.knots, grown.knots.length() - 1)
      long = grown.knots.map(t => t + shift)
    } else {
      long = grown.knots
    }
    grown.points
  })
  let (lo, hi) = (at(long, 0), at(long, long.length() - 1))
  let (surface, domain) : (@brep.Surface, _) = if rows_u {
    (
      RationalSpline(
        u_knots=long,
        v_knots=other,
        homogeneous=Array::makei(at(rows, 0).length(), j => {
          rows.map(r => at(r, j))
        }),
      ),
      ((lo, hi), (v0, v1)),
    )
  } else {
    (
      RationalSpline(u_knots=other, v_knots=long, homogeneous=rows),
      ((u0, u1), (lo, hi)),
    )
  }
  let onto = (p : @values.Vec2) => {
    // this side's place in the longer box
    let move_ = (x : Double) => {
      if last {
        if x - at(knots, 0) > at(knots, knots.length() - 1) - x {
          hi
        } else {
          x
        }
      } else if x - at(knots, 0) < at(knots, knots.length() - 1) - x {
        lo
      } else {
        x
      }
    }
    if rows_u {
      v2(move_(p.x), p.y)
    } else {
      v2(p.x, move_(p.y))
    }
  }
  let grown : Skin = { surface, sign: 1.0, u: domain.0, v: domain.1, }
  let loops = [
    uses.mapi((j, u) => {
      let (p, q) = at(sides, j)
      let (p, q) = (onto(p), onto(q))
      let e = at(self.edges, u.edge)
      let across = (p.x == q.x) != rows_u
      let interval = if across { (0.0, hi - lo) } else { e.interval }
      let row = side_row(surface, domain, p, q, interval)
      put(self.edges, u.edge, {
        ..e,
        curve: row.curve(),
        nurbs: None,
        interval,
      })
      for end in [(e.ends.0, p), (e.ends.1, q)] {
        let v = at(self.vertices, end.0)
        put(self.vertices, end.0, { ..v, point: grown.at(end.1.x, end.1.y).0, })
      }
      { ..u, pcurve: uv_line(p, q, interval), }
    }),
  ]
  let from = if f.from.change is Split {
    f.from
  } else {
    { ..f.from, change: Modified, }
  }
  put(self.faces, 0, { ..f, surface, nurbs: None, domain, loops, from, })
}
