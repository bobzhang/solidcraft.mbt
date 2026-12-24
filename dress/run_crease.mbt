// New in this port, not ported: the round along the crease between two earlier rounds of one
// radius, which an edge's round goes on into at their end where edges that run on smoothly are
// taken along. The ball touches both cylinders all the way, from the end of the edge's round to
// where the crease closes, on the flat face the two rounds end on. With the angle `a` it has
// come round the cylinders' axes, its centre, what it touches and the crease are all
// `cos a` times one fixed vector and `sin a` times another past the point where the axes meet,
// so the surface is a rational one without any fitting.

///|
/// A ball rolling along the crease between two cylinders of radius `size` whose axes meet at
/// `o`. From there `up` leads to where the crease closes, and `out` to the cylinders where it
/// starts, all of unit length.
priv struct Crease {
  o : @values.Vec3
  size : Double
  /// The ball's radius, positive where the ball is on the axes' side of the cylinders.
  ball : Double
  up : @values.Vec3
  out : (@values.Vec3, @values.Vec3)
}

///|
/// `cos` and `sin` times these are the ball's centre.
fn Crease::center(self : Crease) -> (@values.Vec3, @values.Vec3) {
  let (a, b) = self.out
  let far = self.size - self.ball
  ((a + b).scale(far / (1.0 + a.dot(b))), self.up.scale(far))
}

///|
/// The same for what it touches on cylinder `side`.
fn Crease::contact(self : Crease, side : Int32) -> (@values.Vec3, @values.Vec3) {
  let (c, s) = self.center()
  let a = if side == 0 { self.out.0 } else { self.out.1 }
  (c + a.scale(self.ball), s + self.up.scale(self.ball))
}

///|
/// The product of two polynomials.
fn times(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let out = Array::make(a.length() + b.length() - 1, 0.0)
  for i, x in a {
    for j, y in b {
      out[i + j] += x * y
    }
  }
  out
}

///|
/// A polynomial of degree `n` or less as weights of the Bernstein polynomials of degree `n`.
fn bernstein(p : Array[Double], n : Int32) -> Array[Double] {
  let choose = (n : Int32, k : Int32) => {
    let mut c = 1.0
    for i in 0..<k {
      c = c * (n - i).to_double() / (i + 1).to_double()
    }
    c
  }
  Array::makei(n + 1, i => {
    let mut sum = 0.0
    for k, c in p {
      if k <= i {
        sum += c * choose(i, k) / choose(n, k)
      }
    }
    sum
  })
}

///|
/// cos, sin and what both are over, of twice the angle whose tangent is the parameter.
let turning : (Array[Double], Array[Double], Array[Double]) = (
  [1.0, 0.0, -1.0],
  [0.0, 2.0],
  [1.0, 0.0, 1.0],
)

///|
fn turn_of(u : Double) -> (Double, Double) {
  let w = 1.0 + u * u
  ((1.0 - u * u) / w, 2.0 * u / w)
}

///|
/// The curve of what the ball touches on cylinder `side`, over [0, 1].
fn Crease::rail(self : Crease, side : Int32) -> @brep.Curve {
  let (c, s) = self.contact(side)
  // cos: 1, 1, 0; sin: 0, 1, 2; over 1, 1, 2
  RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
    weighted(self.o + c, 1.0),
    weighted(self.o + c + s, 1.0),
    weighted(self.o + s, 2.0),
  ])
}

///|
/// The blend's surface, along the crease and from cylinder 0 to cylinder 1.
fn Crease::surface(self : Crease) -> @brep.Surface {
  let (cos, sin, over) = turning
  let (a, b) = self.out
  let two = times(over, over)
  // (1 + the cosine between the two normals) / 2, over `two`
  let lean = Array::makei(5, i => {
    0.5 *
    (
      two[i] +
      a.dot(b) * times(cos, cos)[i] +
      times([..sin, 0.0], [..sin, 0.0])[i]
    )
  })
  let row = (
    at_cos : @values.Vec3,
    at_sin : @values.Vec3,
    weight : Array[Double],
    more : (@values.Vec3, @values.Vec3),
  ) => {
    let along = (x : (@values.Vec3) -> Double) => {
      let own = Array::makei(3, i => {
        x(at_cos) * cos[i] +
        (if i < 2 { x(at_sin) * sin[i] } else { 0.0 }) +
        x(self.o) * over[i]
      })
      let extra = Array::makei(3, i => {
        x(more.0) * cos[i] + (if i < 2 { x(more.1) * sin[i] } else { 0.0 })
      })
      let own = times(own, weight)
      let extra = times(extra, two)
      bernstein(Array::makei(7, i => own[i] + extra[i]), 6)
    }
    let w = bernstein(times(weight, over), 6)
    let (x, y, z) = (along(v => v.x), along(v => v.y), along(v => v.z))
    Array::makei(7, i => {
      ({ x: x[i], y: y[i], z: z[i], w: w[i], } : @geom.HPoint)
    })
  }
  let none = (@values.vec3_zero, @values.vec3_zero)
  let (c0, s0) = self.contact(0)
  let (c1, s1) = self.contact(1)
  let (c, s) = self.center()
  let first = row(c0, s0, two, none)
  let middle = row(
    c,
    s,
    lean,
    ((a + b).scale(0.5 * self.ball), self.up.scale(self.ball)),
  )
  let last = row(c1, s1, lean, none)
  RationalSpline(
    u_knots=[
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    ],
    v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    homogeneous=Array::makei(7, i => [first[i], middle[i], last[i]]),
  )
}

///|
/// The volume between the crease and the blend: at each angle the crease's point sees the
/// ball's arc along straight lines, those to its ends on the cylinders.
fn Crease::volume(self : Crease) -> Double raise DressError {
  let (a, b) = self.out
  let ridge = (a + b).scale(self.size / (1.0 + a.dot(b)))
  let (c, s) = self.center()
  let mut sum = 0.0
  gauss(0.0, 0.5 * PI, (t, wt) => {
    let (sn, cs) = (@det.sin(t), @det.cos(t))
    let p = ridge.scale(cs) + self.up.scale(self.size * sn)
    let dp = ridge.scale(-sn) + self.up.scale(self.size * cs)
    let m = c.scale(cs) + s.scale(sn)
    let dm = c.scale(-sn) + s.scale(cs)
    let x = a.scale(cs) + self.up.scale(sn)
    let y = b.scale(cs) + self.up.scale(sn)
    let dx = a.scale(-sn) + self.up.scale(cs)
    let dy = b.scale(-sn) + self.up.scale(cs)
    gauss(0.0, 1.0, (v, wv) => {
      // the arc's direction as the unit vector of a chord point, and its changes
      let n = x.scale(1.0 - v) + y.scale(v)
      let l = n.len()
      let unit = n.scale(1.0 / l)
      let square = (d : @values.Vec3) => {
        (d - unit.scale(d.dot(unit))).scale(self.ball / l)
      }
      let q = m + unit.scale(self.ball)
      let dq = dm + square(dx.scale(1.0 - v) + dy.scale(v))
      let eq = square(y - x)
      gauss(0.0, 1.0, (h, wh) => {
        let along = dp.scale(1.0 - h) + dq.scale(h)
        sum += wt * wv * wh * along.dot(eq.scale(h).cross(q - p))
      })
    })
  })
  sum.abs()
}

///|
/// The body that a round stopped square to its edge at `v` makes, `faces` where its faces come
/// from, with the round carried on along the crease that starts there, `crease` on the body as
/// it was. `ridge`: whether the edge is one.
fn round_crease(
  body : @brep.Brep,
  faces : Array[FaceFrom],
  v : Int32,
  place : @values.Vec3,
  crease : Int32,
  pick : Int32,
  size : Double,
  ridge : Bool,
) -> Dressed raise DressError {
  let other_way = () => NotCovered(FOUR_FACES)
  let draft = Draft::of(body)
  guard place_of(faces, f => f == Corner(v)) is Some(cap) &&
    place_of(draft.vertices, o => (o.point - place).len() < 1.0e-7)
    is Some(here) &&
    at(draft.faces, cap).loops is [ring] &&
    ring.length() == 3 else {
    raise other_way()
  }
  let corners = draft.corners()
  let around = at(corners, here)
  guard around.length() == 3 else { raise other_way() }
  // the crease, and the two rounds
  let mut line : Int32? = None
  for i, e in draft.edges {
    if (e.ends.0 == here || e.ends.1 == here) &&
      !ring.iter().any(q => q.edge == i) {
      guard line is None else { raise other_way() }
      line = Some(i)
    }
  }
  guard line is Some(line) else { raise other_way() }
  let (f, g) = draft.edge_faces(line)
  let e = at(draft.edges, line).ends
  let top = if e.0 == here { e.1 } else { e.0 }
  guard top != here && at(corners, top).length() == 3 else { raise other_way() }
  guard at(draft.faces, f).surface is Cylinder(frame=p, radius=big) &&
    at(draft.faces, g).surface is Cylinder(frame=q, radius=as_big) &&
    (big - as_big).abs() < 1.0e-9 else {
    raise other_way()
  }
  let axis = (f : @brep.Frame) => f.x_axis.cross(f.y_axis)
  // from its axis to the vertex, square to it
  let out = (f : @brep.Frame, v : Int32) => {
    let r = draft.vertices[v].point - f.origin
    (r - axis(f).scale(r.dot(axis(f)))).scale(1.0 / big)
  }
  let up = out(p, top)
  let crease_ : Crease = {
    o: at(draft.vertices, top).point - up.scale(big),
    size: big,
    ball: size,
    up,
    out: (out(p, here), out(q, here)),
  }
  // the rounds' own kind: whether their axes are in the material
  let (own, convex) = draft.earlier(f)
  let (_, other) = draft.earlier(g)
  ignore(own)
  guard convex == other else { raise other_way() }
  let crease_ = if convex == ridge {
    crease_
  } else {
    { ..crease_, ball: -size, }
  }
  let (a, b) = crease_.out
  let square = (a : @values.Vec3, b : @values.Vec3) => a.dot(b).abs() < 1.0e-7
  guard (up - out(q, top)).len() < 1.0e-7 &&
    square(up, a) &&
    square(up, b) &&
    square(axis(p), up) &&
    square(axis(q), up) &&
    1.0 + a.dot(b) > 1.0e-3 &&
    (crease_.o +
    (a + b).scale(big / (1.0 + a.dot(b))) -
    at(draft.vertices, here).point).len() <
    1.0e-7 else {
    raise other_way()
  }
  // the ball fits: inside the rounds it is no larger than they are, outside it is no larger than
  // its centre's path is bent
  if crease_.ball > 0.0 {
    guard size <= big + 1.0e-9 else { raise too_large() }
  } else {
    let far = big + size
    let half = 2.0.sqrt() / (1.0 + a.dot(b)).sqrt()
    guard size < far / half else { raise too_large() }
  }
  // where the edge's round ends on each of them
  let foot = (side : Int32, face : Int32) => {
    let (c, _) = crease_.contact(side)
    for q in at(draft.faces, face).loops[0] {
      for v in [q.start(draft), q.end(draft)] {
        if (at(draft.vertices, v).point - crease_.o - c).len() < 1.0e-7 {
          return v
        }
      }
    }
    raise other_way()
  }
  let feet = (foot(0, f), foot(1, g))
  let slack = fmax(1.0e-6, at(draft.vertices, top).tolerance)
  let rails = [0, 1].map(side => {
    draft.edge({
      curve: crease_.rail(side),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (if side == 0 { feet.0 } else { feet.1 }, top),
      tolerance: slack,
    })
  })
  // on the rounds the rail takes the place of the crease and what was left of the edge before it
  for side in 0..<2 {
    let face = if side == 0 { f } else { g }
    let foot = if side == 0 { feet.0 } else { feet.1 }
    let rail = at(rails, side)
    let own = at(draft.faces, face)
    guard own.loops is [loop_] else { raise other_way() }
    let n = loop_.length()
    guard place_of(loop_, q => q.edge == line) is Some(k) else {
      raise other_way()
    }
    let forward = at(loop_, k).end(draft) == top
    // the use beside it that the cap shares
    let beside = if forward { (k + n - 1) % n } else { (k + 1) % n }
    let short = at(loop_, beside)
    guard ring.iter().any(q => q.edge == short.edge) &&
      (if forward { short.start(draft) } else { short.end(draft) }) == foot else {
      raise other_way()
    }
    let pcurve = own.laid(at(draft.edges, rail))
    let now : Array[DUse] = []
    for i, q in loop_ {
      if i == k {
        now.push({ edge: rail, forward, pcurve, })
      } else if i != beside {
        now.push(q)
      }
    }
    draft.faces[face] = { ..own, loops: [now], }
    check_loops_apart([now])
  }
  // the blend in the cap's place
  let mut arc : DUse? = None
  for q in ring {
    if q.start(draft) != here && q.end(draft) != here {
      arc = Some(q)
    }
  }
  guard arc is Some(arc) else { raise other_way() }
  let bow = at(draft.edges, arc.edge)
  let surface = crease_.surface()
  let (middle, su, sv) = surface_at(surface, 0.5, 0.5)
  let (c, s) = crease_.center()
  let (cs, sn) = turn_of(0.5)
  let out = middle - crease_.o - c.scale(cs) - s.scale(sn)
  let out = if ridge { out } else { -out }
  let turned = su.cross(sv).dot(out) < 0.0
  let surface = match surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) if turned =>
      @brep.Surface::RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous=homogeneous.map(l => l.rev()),
      )
    s => s
  }
  let (x0, x1) = if turned { (1.0, 0.0) } else { (0.0, 1.0) }
  // the arc's place on the section where the blend starts, whose weights are 1, w and w
  let (n0, n1) = crease_.out
  let whole = @det.atan2(n0.cross(n1).len(), n0.dot(n1))
  let w = (0.5 * (1.0 + n0.dot(n1))).sqrt()
  let center = crease_.o + c
  let from_a = bow.ends.0 == feet.0
  let curve = bow.nurbs.unwrap_or(bow.curve)
  let (lo, hi) = bow.interval
  let (knots, points) = fitted(t => {
    let (p, _) = curve_at(curve, lo + t * (hi - lo))
    let r = (p - center).scale(1.0 / crease_.ball)
    let turn = @det.atan2(n0.cross(r).dot(unit_of(n0.cross(n1))), n0.dot(r))
    let a = @det.sin(0.5 * turn)
    let b = @det.sin(0.5 * (whole - turn))
    // of weights 1, w, 1 it is a / (a + b)
    let v = a / (a + b * w)
    v3(0.0, x0 + v * (x1 - x0), 0.0)
  })
  let across : DUse = {
    edge: arc.edge,
    forward: from_a == turned,
    pcurve: Spline(
      knots=knots.map(k => lo + k * (hi - lo)),
      points=points.map(p => v2(p.x, p.y)),
    ),
  }
  let rail = (side : Int32, forward : Bool) => {
    let x = if side == 0 { x0 } else { x1 }
    let use_ : DUse = {
      edge: rails[side],
      forward,
      pcurve: straight2((0.0, 1.0), v2(0.0, x), v2(1.0, x)),
    }
    use_
  }
  let (low, high) = if turned { (1, 0) } else { (0, 1) }
  draft.faces[cap] = {
    surface,
    nurbs: None,
    domain: ((0.0, 1.0), (0.0, 1.0)),
    loops: [[rail(low, true), rail(high, false), across]],
    forward: true,
    from: Corner(v),
  }
  for i, f in faces {
    let old = at(draft.faces, i)
    draft.faces[i] = {
      ..old,
      from: if i == cap {
        Blend(edge=crease, pick~)
      } else {
        f
      },
    }
  }
  let (before, _) = Draft::reading(body).measure()
  let taken = crease_.volume()
  let want = if ridge { before - taken } else { before + taken }
  draft.checked(got => (got - want).abs() <= 1.0e-9 * before.abs())
}
