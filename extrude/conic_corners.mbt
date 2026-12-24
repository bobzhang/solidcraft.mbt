// New in this port: the corners of a leaning extrusion (`extrude_tapered_between` of
// crates/kernel-solidcore/src/build.rs with `DraftCorner::PreserveCurvature`) where an arc meets
// a line or another arc. Every wall leans by the same slope, so the walls of two arcs, or of an
// arc and a line, cross in a plane: the edge between them is a conic, held exactly.

///|
fn SideWall::normal(self : SideWall, p : Vec3, slope : Double) -> Vec3 {
  let n = self.out(p)
  { x: n.x, y: n.y, z: -slope, }
}

///|
/// The radius a round wall was drawn with, about its axis.
fn drawn_radius(axis : Vec3, p : Vec3) -> Double {
  @geom.vector_length(level(p - axis))
}

///|
/// Where the walls `a` and `b`, which met at `p`, meet once each has moved out by `d`: the
/// crossing nearest `p`. `None` where they part.
fn moved_corner(a : SideWall, b : SideWall, p : Vec3, d : Double) -> Vec3? {
  if d == 0.0 {
    return Some(p)
  }
  let (na, nb) = (a.out(p), b.out(p))
  let near = (points : Array[Vec3]) => {
    let mut best : Vec3? = None
    for q in points {
      match best {
        Some(o) if distance(o, p) <= distance(q, p) => ()
        _ => best = Some(q)
      }
    }
    best
  }
  // On the line through `o` along `along`, where it is `r` from `c`.
  let cross = (o : Vec3, along : Vec3, c : Vec3, r : Double) => {
    let w = level(o - c)
    let half = along.dot(w)
    let disc = half * half - (w.dot(w) - r * r)
    if disc < 0.0 {
      []
    } else {
      let root = disc.sqrt()
      [o + along.scale(-half - root), o + along.scale(-half + root)]
    }
  }
  let found = match (a, b) {
    (Level(_), Level(_)) => {
      let k = 1.0 + na.dot(nb)
      guard k > 1.0e-6 else { return None }
      Some(p + (na + nb).scale(d / k))
    }
    (Level(n), Turned(axis~, sign~)) | (Turned(axis~, sign~), Level(n)) => {
      let r = drawn_radius(axis, p) + sign * d
      guard r > LEAST_SIDE else { return None }
      near(cross(p + n.scale(d), { x: -n.y, y: n.x, z: 0.0, }, axis, r))
    }
    (Turned(axis=c1, sign=s1), Turned(axis=c2, sign=s2)) => {
      let (r1, r2) = (
        drawn_radius(c1, p) + s1 * d,
        drawn_radius(c2, p) + s2 * d,
      )
      let apart = level(c2 - c1)
      let e = @geom.vector_length(apart)
      guard r1 > LEAST_SIDE && r2 > LEAST_SIDE && e > LEAST_SIDE else {
        return None
      }
      let along = apart.scale(1.0 / e)
      let t = (e * e + r1 * r1 - r2 * r2) / (2.0 * e)
      let foot = c1 + along.scale(t)
      let foot : Vec3 = { x: foot.x, y: foot.y, z: p.z, }
      near(cross(foot, { x: -along.y, y: along.x, z: 0.0, }, c1, r1))
    }
  }
  match found {
    Some(q) => Some(q)
    None => {
      // Walls all but running on into one another touch where rounding says they part.
      guard @geom.vector_length(na - nb) < 1.0e-4 else { return None }
      let n = match (a, b) {
        (Level(n), _) | (_, Level(n)) => n
        _ => na
      }
      let q = p + n.scale(d)
      if a.off(p, q, d).abs() < 1.0e-8 && b.off(p, q, d).abs() < 1.0e-8 {
        Some(q)
      } else {
        None
      }
    }
  }
}

///|
/// How far outside the wall through `p`, moved out by `d`, the point `q` is.
fn SideWall::off(self : SideWall, p : Vec3, q : Vec3, d : Double) -> Double {
  match self {
    Level(n) => n.dot(q - p) - d
    Turned(axis~, sign~) =>
      sign * (drawn_radius(axis, q) - drawn_radius(axis, p)) - d
  }
}

///|
/// The edge from `from` to `to` in which the walls `a` and `b` cross, both through the corner
/// drawn at `p`: a conic of one span over `span`, or a line.
fn crossing(
  a : SideWall,
  b : SideWall,
  p : Vec3,
  slope : Double,
  from : Vec3,
  to : Vec3,
  span : (Double, Double),
) -> @brep.Curve? {
  let off = (q : Vec3) => {
    fmax(a.off(p, q, slope * q.z).abs(), b.off(p, q, slope * q.z).abs())
  }
  let chord = to - from
  let size = @geom.vector_length(chord)
  guard size > LEAST_SIDE else { return None }
  let mid = (from + to).scale(0.5)
  let straight = [0.25, 0.5, 0.75].all(t => off(from + chord.scale(t)) < 1.0e-9)
  if straight {
    let step = chord.scale(1.0 / (span.1 - span.0))
    let start = from - step.scale(span.0)
    return Some(Line(start~, end=start + step))
  }
  let along = (q : Vec3) => {
    let t = a.normal(q, slope).cross(b.normal(q, slope))
    let l = @geom.vector_length(t)
    if l > 1.0e-9 {
      Some(t.scale(1.0 / l))
    } else {
      None
    }
  }
  guard along(from) is Some(t0) && along(to) is Some(t1) else { return None }
  // Where the tangents at the ends meet.
  let n = t0.cross(t1)
  let nn = n.dot(n)
  guard nn > 1.0e-18 else { return None }
  let apex = from + t0.scale(chord.cross(t1).dot(n) / nn)
  let other = to + t1.scale(chord.cross(t0).dot(n) / nn)
  guard distance(apex, other) < 1.0e-7 * fmax(1.0, size) else { return None }
  let apex = (apex + other).scale(0.5)
  // The conic's own point between the middle of its chord and the apex.
  let toward = apex - mid
  let round = match (a, b) {
    (Turned(axis~, sign~), _) | (_, Turned(axis~, sign~)) => (axis, sign)
    _ => return None
  }
  let (axis, sign) = round
  let (w, r) = (level(mid - axis), drawn_radius(axis, p) + sign * slope * mid.z)
  let rise = sign * slope * toward.z
  let flat = level(toward)
  let qa = flat.dot(flat) - rise * rise
  let qb = 2.0 * (w.dot(flat) - r * rise)
  let qc = w.dot(w) - r * r
  let disc = qb * qb - 4.0 * qa * qc
  guard disc >= 0.0 else { return None }
  let q = -0.5 * (qb + (if qb < 0.0 { -disc.sqrt() } else { disc.sqrt() }))
  // Of a parabola the second lies nowhere.
  let roots = [qc / q, q / qa]
  for k in roots {
    guard k > 1.0e-9 && k < 1.0 - 1.0e-9 else { continue }
    let weight = k / (1.0 - k)
    let points = [
      weighted(from, 1.0),
      weighted(apex, weight),
      weighted(to, 1.0),
    ]
    let knots = [span.0, span.0, span.0, span.1, span.1, span.1]
    let form : Nurb = { degree: 2, knots, points, rational: true, }
    let there = [0.1, 0.3, 0.5, 0.7, 0.9].all(t => {
      off(form.eval(span.0 + (span.1 - span.0) * t)) < 1.0e-8
    })
    if there {
      return Some(RationalSpline(knots~, homogeneous=points))
    }
  }
  None
}

///|
/// The arc about `center` from `a0` through `sweep` (radians), in even spans of at most a
/// quarter turn over `lo` to `hi`: its knots and its control points.
fn arc_net(
  center : Vec3,
  radius : Double,
  a0 : Double,
  sweep : Double,
  lo : Double,
  hi : Double,
) -> (Array[Double], Array[HPoint]) {
  let spans = Int32::max(1, (sweep.abs() / (PI / 2.0) - 1.0e-9).ceil().to_int())
  let half = sweep / spans.to_double() / 2.0
  let (_, w) = @det.sin_cos(half)
  let on = (a : Double, r : Double) => {
    let (s, c) = @det.sin_cos(a)
    ({ x: center.x + r * c, y: center.y + r * s, z: center.z, } : Vec3)
  }
  let knots = [lo, lo, lo]
  let points = [weighted(on(a0, radius), 1.0)]
  for i in 0..<spans {
    let a = a0 + (2 * i + 1).to_double() * half
    points.push(weighted(on(a, radius / w), w))
    points.push(weighted(on(a + half, radius), 1.0))
    let k = if i + 1 == spans {
      hi
    } else {
      lo + (hi - lo) * (i + 1).to_double() / spans.to_double()
    }
    knots.push(k)
    knots.push(k)
  }
  knots.push(hi)
  (knots, points)
}

///|
/// `a` moved by whole turns to within half a turn of `near`.
fn turned_near(a : Double, near : Double) -> Double {
  a + ((near - a) / (2.0 * PI)).round() * (2.0 * PI)
}

///|
fn angle_about(axis : Vec3, p : Vec3) -> Double {
  @det.atan2(p.y - axis.y, p.x - axis.x)
}

///|
/// The rim `edge` of a round wall once its ends are at `from` and `to`, `None` where it would
/// run the other way.
fn moved_rim(
  edge : @brep.Edge,
  center : Vec3,
  radius : Double,
  from : Vec3,
  to : Vec3,
) -> @brep.Edge? {
  guard edge.nurbs is Some(RationalSpline(knots~, homogeneous~)) else {
    return None
  }
  let old : Nurb = { degree: 2, knots, points: homogeneous, rational: true, }
  let span = old.span()
  let mut was = angle_about(center, old.first())
  let start = was
  for k in 1..<=16 {
    was = turned_near(
      angle_about(center, old.eval(span.at(k.to_double() / 16.0))),
      was,
    )
  }
  let sweep = was - start
  let a0 = angle_about(center, from)
  let now = turned_near(angle_about(center, to), a0 + sweep) - a0
  guard now * sweep > 0.0 && now.abs() * radius > LEAST_SIDE else {
    return None
  }
  let (s, c) = @det.sin_cos(a0)
  let x_axis : Vec3 = { x: c, y: s, z: 0.0, }
  let y_axis : Vec3 = if now > 0.0 {
    { x: -s, y: c, z: 0.0, }
  } else {
    { x: s, y: -c, z: 0.0, }
  }
  let (knots, homogeneous) = arc_net(center, radius, a0, now, span.lo, span.hi)
  Some({
    ..edge,
    curve: Circle(frame={ origin: center, x_axis, y_axis, }, radius~),
    nurbs: Some(RationalSpline(knots~, homogeneous~)),
  })
}

///|
/// A curve as the record holds it, to be asked for its points.
fn read_curve(edge : @brep.Edge) -> ((Double) -> Vec3)? {
  match (edge.curve, edge.nurbs) {
    (Line(start~, end~), _) => Some(t => start + (end - start).scale(t))
    (_, Some(RationalSpline(knots~, homogeneous~)))
    | (RationalSpline(knots~, homogeneous~), _) => {
      let form : Nurb = {
        degree: 2,
        knots,
        points: homogeneous,
        rational: true,
      }
      Some(t => form.eval(t))
    }
    _ => None
  }
}

///|
/// The (u, v) curve of `at` over `breaks`, first to last: straight where it is, else cubics
/// through its own points, fine enough. Between two breaks it is smooth.
fn traced(
  at : (Double) -> Vec2,
  breaks : Array[Double],
  size : Double,
) -> @brep.Curve2? {
  guard breaks is [t0, .., t1] else { return None }
  let (p, q) = (at(t0), at(t1))
  let far = (a : Vec2, b : Vec2) => fmax((a.x - b.x).abs(), (a.y - b.y).abs())
  let straight = [0.13, 0.31, 0.5, 0.71, 0.9].all(f => {
    let on : Vec2 = { x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f, }
    far(at(t0 + (t1 - t0) * f), on) <= 1.0e-12 * size
  })
  if straight {
    return Some(Spline(knots=[t0, t0, t1, t1], points=[p, q]))
  }
  for n = 2; n <= 256; n = n * 2 {
    let knots = [t0, t0, t0, t0]
    let points = [p]
    let mut worst = 0.0
    for i in 0..<(n * (breaks.length() - 1)) {
      let (from, to) = (breaks[i / n], breaks[i / n + 1])
      let i = i % n
      let a = from + (to - from) * i.to_double() / n.to_double()
      let b = if i + 1 == n {
        to
      } else {
        from + (to - from) * (i + 1).to_double() / n.to_double()
      }
      let on = (f : Double) => at(a + (b - a) * f)
      let (q0, q1, q2, q3) = (on(0.0), on(1.0 / 3.0), on(2.0 / 3.0), on(1.0))
      let inner = (g : (Vec2) -> Double) => {
        let (a, b, c, d) = (g(q0), g(q1), g(q2), g(q3))
        (
          (-5.0 * a + 18.0 * b - 9.0 * c + 2.0 * d) / 6.0,
          (2.0 * a - 9.0 * b + 18.0 * c - 5.0 * d) / 6.0,
        )
      }
      let (x1, x2) = inner(p => p.x)
      let (y1, y2) = inner(p => p.y)
      points.push({ x: x1, y: y1, })
      points.push({ x: x2, y: y2, })
      points.push(q3)
      for _ in 0..<3 {
        knots.push(b)
      }
      for f in [1.0 / 6.0, 0.5, 5.0 / 6.0] {
        let g = 1.0 - f
        let mix = (a : Double, b : Double, c : Double, d : Double) => {
          g * g * g * a +
          3.0 * g * g * f * b +
          3.0 * g * f * f * c +
          f * f * f * d
        }
        let made : Vec2 = {
          x: mix(q0.x, x1, x2, q3.x),
          y: mix(q0.y, y1, y2, q3.y),
        }
        worst = fmax(worst, far(made, on(f)))
      }
    }
    knots.push(t1)
    if worst <= 1.0e-10 * size {
      return Some(Spline(knots~, points~))
    }
  }
  None
}

///|
/// The round wall `face` over its edges as they now are, `radius_at` its radius at a height.
fn cone_face(
  face : @brep.Face,
  edges : Array[@brep.Edge],
  axis : Vec3,
  sign : Double,
  radius_at : (Double) -> Double,
  surface : @brep.Surface,
) -> @brep.Face? {
  // The angles and the heights its edges reach, the angles followed round.
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  let mut near : Double? = None
  let rows = []
  for item in face.loops {
    guard item is Edges(edges=uses) else { return None }
    for one in uses {
      guard edges.get(one.edge) is Some(edge) && read_curve(edge) is Some(on) else {
        return None
      }
      let (t0, t1) = edge.interval
      let (from, to) = if one.forward { (t0, t1) } else { (t1, t0) }
      for k in 0..<=32 {
        let p = on(from + (to - from) * k.to_double() / 32.0)
        let a = turned_near(
          angle_about(axis, p),
          near.unwrap_or(angle_about(axis, p)),
        )
        near = Some(a)
        lo = fmin(lo, a)
        hi = fmax(hi, a)
        low = fmin(low, p.z)
        high = fmax(high, p.z)
      }
      rows.push((one, on, t0, t1))
    }
  }
  guard hi - lo < 2.0 * PI - 1.0e-6 && high - low > LEAST_SIDE else {
    return None
  }
  guard radius_at(low) > LEAST_SIDE && radius_at(high) > LEAST_SIDE else {
    return None
  }
  let room = fmin(1.0e-6, (2.0 * PI - (hi - lo)) / 4.0)
  let (lo, hi) = (lo - room, hi + room)
  // Against the clock seen from above where the material is inside, with v up.
  let (a0, sweep) = if sign > 0.0 { (lo, hi - lo) } else { (hi, lo - hi) }
  let long = sweep.abs() * fmax(radius_at(low), radius_at(high))
  let ring = (z : Double) => {
    arc_net({ x: axis.x, y: axis.y, z, }, radius_at(z), a0, sweep, 0.0, long)
  }
  let (u_knots, below) = ring(low)
  let (_, above) = ring(high)
  let spans = (below.length() - 1) / 2
  let half = sweep.abs() / spans.to_double() / 2.0
  let tan = (x : Double) => {
    let (s, c) = @det.sin_cos(x)
    s / c
  }
  // The arc's own parameter of an angle: a Möbius map of the half angle's tangent.
  let ratio = tan(half) / tan(half / 2.0) - 1.0
  let u_of = (a : Double) => {
    let turn = (a - a0) * (if sweep > 0.0 { 1.0 } else { -1.0 }) / (2.0 * half)
    let i = Int32::max(0, Int32::min(spans - 1, turn.floor().to_int()))
    let t = tan((turn - i.to_double()) * half)
    let s = t * ratio / (tan(half) - t + t * ratio)
    long * (i.to_double() + s) / spans.to_double()
  }
  let tall = high - low
  let mut at = 0
  let loops = []
  for item in face.loops {
    guard item is Edges(edges=uses) else { return None }
    let out = []
    for _ in uses {
      guard rows.get(at) is Some((one, on, t0, t1)) else { return None }
      at += 1
      let angle = (t : Double) => {
        let mut a = turned_near(angle_about(axis, on(t)), (lo + hi) / 2.0)
        if a < lo - 1.0e-9 {
          a += 2.0 * PI
        }
        if a > hi + 1.0e-9 {
          a -= 2.0 * PI
        }
        a
      }
      let place = (t : Double) => {
        ({ x: u_of(angle(t)), y: on(t).z - low, } : Vec2)
      }
      // Where the edge or the wall goes from one span to the next.
      let breaks = [t0, t1]
      let add = (t : Double) => {
        if breaks.all(b => (b - t).abs() > 1.0e-9 * (t1 - t0)) {
          breaks.push(t)
        }
      }
      if edges.get(one.edge)
        is Some({ nurbs: Some(RationalSpline(knots~, ..)), .. }) {
        knots.each(k => if k > t0 && k < t1 { add(k) })
      }
      let (a, b) = (angle(t0), angle(t1))
      for i in 1..<spans {
        let joint = a0 + sweep * i.to_double() / spans.to_double()
        if (a - joint) * (b - joint) < 0.0 {
          let mut x = t0
          let mut y = t1
          for _ in 0..<60 {
            let m = (x + y) / 2.0
            if (angle(m) - joint) * (a - joint) > 0.0 {
              x = m
            } else {
              y = m
            }
          }
          add((x + y) / 2.0)
        }
      }
      breaks.sort()
      guard traced(place, breaks, fmax(1.0, fmax(long, tall))) is Some(pcurve) else {
        return None
      }
      out.push({ ..one, pcurve, })
    }
    loops.push(@brep.Loop::Edges(edges=out))
  }
  Some({
    surface,
    nurbs: Some(
      RationalSpline(
        u_knots~,
        v_knots=[0.0, 0.0, tall, tall],
        homogeneous=below.mapi((i, q) => [q, above[i]]),
      ),
    ),
    domain: ((0.0, long), (0.0, tall)),
    loops,
  })
}
