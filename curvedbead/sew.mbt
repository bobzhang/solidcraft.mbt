// The bead's faces sewn into a solid. Edges that two faces give alike are one; on a plane an edge's
// trim is its image, on a strip a straight line, and on a cylinder pieces of degree 7 with the
// edge's own angle, height and first three rates at each end (as `solidcore-kernel`'s
// `eval/folded.rs` lays them), as many as keep the trim on the edge.

///|
/// Corners this near are one.
const WELD = 1.0e-6

///|
/// How close, against the bead's largest coordinate, a trim on a cylinder lifts onto its edge.
const FOLD_TOL = 1.0e-7

///|
/// The furthest (radians) a face goes round its cylinder: its surface is one rational piece.
const MOST_SWEEP = 2.9

///|
/// The most pieces of such a trim.
const FOLD_PIECES = 1024

///|
/// A Bézier piece of an edge over its stretch of the parameter.
priv struct Piece {
  from : Double
  to : Double
  ctrl : Array[@geom.HPoint]
}

///|
priv struct SewnEdge {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  pieces : Array[Piece]
  ends : (Int32, Int32)
  middle : Vec3
}

///|
priv struct Use {
  edge : Int32
  forward : Bool
  pcurve : @brep.Curve2
}

///|
priv struct SewnFace {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  domain : ((Double, Double), (Double, Double))
  uses : Array[Use]
  forward : Bool
}

///|
priv struct Net {
  vertices : Array[Vec3]
  edges : Array[SewnEdge]
  size : Double
}

///|
fn Net::vertex(self : Net, p : Vec3) -> Int32 {
  for i, q in self.vertices {
    if (p - q).len() <= WELD {
      return i
    }
  }
  self.vertices.push(p)
  self.vertices.length() - 1
}

///|
/// The Bézier pieces of a spline whose inner knots are each as many as its degree.
fn pieces_of_knots(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  degree : Int32,
) -> Array[Piece] {
  let n = (points.length() - 1) / degree
  Array::makei(n, i => {
    from: knots[degree * i + 1],
    to: knots[degree * (i + 1) + 1],
    ctrl: Array::makei(degree + 1, k => points[degree * i + k]),
  })
}

///|
/// The arc from `a` to `b` through `mid`: its frame, radius and sweep.
fn arc_frame(
  a : Vec3,
  b : Vec3,
  mid : Vec3,
) -> (Vec3, Vec3, Vec3, Double, Double)? {
  let (u, v) = (mid - a, b - a)
  let n = u.cross(v)
  let area = n.dot(n)
  guard n.normalized() is Some(axis) else { return None }
  // the middle of the circle through the three
  let centre = a +
    (n.cross(u).scale(v.dot(v)) + v.cross(n).scale(u.dot(u))).scale(0.5 / area)
  let r = (a - centre).len()
  guard (a - centre).normalized() is Some(x) else { return None }
  let y = axis.cross(x)
  let w = b - centre
  let turn = @det.atan2(w.dot(y), w.dot(x))
  let sweep = if turn > 0.0 { turn } else { turn + 2.0 * PI }
  Some((centre, x, y, r, sweep))
}

///|
/// An edge, and whether it runs the way `spec` does.
fn Net::edge(self : Net, spec : EdgeSpec) -> (Int32, Bool) raise Refusal {
  let (a, b) = spec.ends()
  let (va, vb) = (self.vertex(a), self.vertex(b))
  let middle = match spec {
    Line(a, b) => (a + b).scale(0.5)
    Arc(_, _, mid) => mid
    Chain(ctrl) => {
      let k = ctrl.length() / 6 * 3
      let other = ctrl.length() - 1 - k
      (ctrl[k] + ctrl[other]).scale(0.5)
    }
  }
  if va == vb {
    raise Sew("an edge of no length")
  }
  for i, e in self.edges {
    if (
        (e.ends.0 == va && e.ends.1 == vb) || (e.ends.0 == vb && e.ends.1 == va)
      ) &&
      (e.middle - middle).len() <= 4.0 * WELD {
      return (i, e.ends.0 == va)
    }
  }
  let edge = match spec {
    Line(_, _) => {
      let (start, end) = (self.vertices[va], self.vertices[vb])
      {
        curve: Line(start~, end~),
        nurbs: None,
        interval: (0.0, 1.0),
        pieces: [
          {
            from: 0.0,
            to: 1.0,
            ctrl: [weighted(start, 1.0), weighted(end, 1.0)],
          },
        ],
        ends: (va, vb),
        middle,
      }
    }
    Arc(a, b, mid) => {
      guard arc_frame(a, b, mid) is Some((o, x, y, r, sweep)) else {
        raise Sew("an arc through three points in line")
      }
      let n = (sweep / (0.5 * PI) - 1.0e-9).ceil().max(1.0).to_int()
      let half = sweep / (2.0 * n.to_double())
      let w = @det.cos(half)
      let at = (turn : Double, r : Double) => {
        let (sin, cos) = @det.sin_cos(turn)
        o + x.scale(r * cos) + y.scale(r * sin)
      }
      let knots = [0.0, 0.0, 0.0]
      let points = [weighted(a, 1.0)]
      for i in 0..<n {
        let from = 2.0 * half * i.to_double()
        let last = i == n - 1
        let end = if last { sweep } else { from + 2.0 * half }
        points.push(weighted(at(from + half, r / w), w))
        points.push(weighted(if last { b } else { at(end, r) }, 1.0))
        knots.append([end, end])
      }
      knots.push(sweep)
      {
        curve: Circle(frame={ origin: o, x_axis: x, y_axis: y, }, radius=r),
        nurbs: Some(RationalSpline(knots~, homogeneous=points)),
        interval: (0.0, sweep),
        pieces: pieces_of_knots(knots, points, 2),
        ends: (va, vb),
        middle,
      }
    }
    Chain(ctrl) => {
      let n = (ctrl.length() - 1) / 3
      let knots = [0.0]
      for i in 0..<=n {
        for _ in 0..<3 {
          knots.push(i.to_double())
        }
      }
      knots.push(n.to_double())
      {
        curve: Spline(knots~, points=ctrl),
        nurbs: None,
        interval: (0.0, n.to_double()),
        pieces: pieces_of_knots(knots, ctrl.map(p => weighted(p, 1.0)), 3),
        ends: (va, vb),
        middle,
      }
    }
  }
  self.edges.push(edge)
  (self.edges.length() - 1, true)
}

///|
fn minus(a : @geom.HPoint, b : @geom.HPoint) -> @geom.HPoint {
  a + b.scale(-1.0)
}

///|
/// The point of a piece and its first three rates with the parameter, at the share `f` of it.
fn Piece::rates(self : Piece, f : Double) -> (Vec3, Vec3, Vec3, Vec3) {
  let h = 1.0 / (self.to - self.from)
  // the polynomial's coefficients by powers of `f`
  let zero = @geom.hpoint_zero
  let (c0, c1, c2, c3) = match self.ctrl {
    [p, q] => (p, minus(q, p), zero, zero)
    [p, q, r] => (p, minus(q, p).scale(2.0), minus(r + p, q.scale(2.0)), zero)
    [p, q, r, s, ..] =>
      (
        p,
        minus(q, p).scale(3.0),
        minus(r + p, q.scale(2.0)).scale(3.0),
        minus(s, p) + minus(q, r).scale(3.0),
      )
    _ => (zero, zero, zero, zero)
  }
  let a0 = c0 + (c1 + (c2 + c3.scale(f)).scale(f)).scale(f)
  let a1 = (c1 + (c2.scale(2.0) + c3.scale(3.0 * f)).scale(f)).scale(h)
  let a2 = (c2.scale(2.0) + c3.scale(6.0 * f)).scale(h * h)
  let a3 = c3.scale(6.0 * h * h * h)
  let k = 1.0 / a0.w
  let p0 = a0.xyz().scale(k)
  let p1 = (a1.xyz() - p0.scale(a1.w)).scale(k)
  let p2 = (a2.xyz() - p1.scale(2.0 * a1.w) - p0.scale(a2.w)).scale(k)
  let p3 = (a3.xyz() -
  p2.scale(3.0 * a1.w) -
  p1.scale(3.0 * a2.w) -
  p0.scale(a3.w)).scale(k)
  (p0, p1, p2, p3)
}

///|
/// A cylinder's own directions: from its axis to where the face's surface starts, a quarter on,
/// along it; and half of how far the surface goes round. Its parameter goes from 0 to 1 as one
/// rational piece of degree 2 does.
priv struct Round {
  o : Vec3
  x : Vec3
  y : Vec3
  z : Vec3
  r : Double
  half : Double
}

///|
/// The angle of `p` about the axis, on the turn nearest the surface's middle.
fn Round::angle(self : Round, p : Vec3) -> Double {
  let d = p - self.o
  let a = @det.atan2(d.dot(self.y), d.dot(self.x))
  if a < self.half - PI {
    a + 2.0 * PI
  } else {
    a
  }
}

///|
/// The surface's point at a parameter.
fn Round::at(self : Round, q : Vec2) -> Vec3 {
  let turn = self.half +
    2.0 * @det.atan((2.0 * q.x - 1.0) * @det.tan(0.5 * self.half))
  let (sin, cos) = @det.sin_cos(turn)
  self.o +
  self.x.scale(self.r * cos) +
  self.y.scale(self.r * sin) +
  self.z.scale(q.y)
}

///|
/// The parameter and height of a piece's point at `f`, and their first three rates.
fn Round::rates(self : Round, piece : Piece, f : Double) -> Array[Vec2] {
  let (c0, c1, c2, c3) = piece.rates(f)
  let w0 = (c0 - self.o).dot(self.x)
  let w1 = (c0 - self.o).dot(self.y)
  let n = w0 * w0 + w1 * w1
  // divided by the point as a complex number
  let over = (d : Vec3) => {
    let (p, q) = (d.dot(self.x), d.dot(self.y))
    ((p * w0 + q * w1) / n, (q * w0 - p * w1) / n)
  }
  let times = (p : (Double, Double), q : (Double, Double)) => {
    (p.0 * q.0 - p.1 * q.1, p.0 * q.1 + p.1 * q.0)
  }
  let (r1, r2, r3) = (over(c1), over(c2), over(c3))
  // the angle is the imaginary part of the logarithm
  let a1 = r1.1
  let a2 = r2.1 - times(r1, r1).1
  let a3 = r3.1 - 3.0 * times(r2, r1).1 + 2.0 * times(times(r1, r1), r1).1
  // the surface's parameter by the angle, and its rates by the chain rule
  let g = @det.tan(0.5 * (self.angle(c0) - self.half))
  let g1 = 0.5 * (1.0 + g * g)
  let g2 = g * g1
  let g3 = g1 * g1 + g * g2
  let k = 0.5 / @det.tan(0.5 * self.half)
  [
    { x: 0.5 + k * g, y: (c0 - self.o).dot(self.z), },
    { x: k * g1 * a1, y: c1.dot(self.z), },
    { x: k * (g2 * a1 * a1 + g1 * a2), y: c2.dot(self.z), },
    {
      x: k * (g3 * a1 * a1 * a1 + 3.0 * g2 * a1 * a2 + g1 * a3),
      y: c3.dot(self.z),
    },
  ]
}

///|
/// The control points of the piece of degree 7 over a stretch `h` long with the values and first
/// three rates `p` at its start and `r` at its end.
fn hermite7(p : Array[Vec2], r : Array[Vec2], h : Double) -> Array[Vec2] {
  let (k1, k2, k3) = (h / 7.0, h * h / 42.0, h * h * h / 210.0)
  let at = (p : Array[Vec2], a : Double, b : Double, c : Double) => {
    p[0] + p[1].scale(a) + p[2].scale(b) + p[3].scale(c)
  }
  [
    p[0],
    at(p, k1, 0.0, 0.0),
    at(p, 2.0 * k1, k2, 0.0),
    at(p, 3.0 * k1, 3.0 * k2, k3),
    at(r, -3.0 * k1, 3.0 * k2, -k3),
    at(r, -2.0 * k1, k2, 0.0),
    at(r, -k1, 0.0, 0.0),
    r[0],
  ]
}

///|
/// The point of a Bézier piece at the share `f` of it.
fn bezier_at(ctrl : Array[Vec2], f : Double) -> Vec2 {
  let points = ctrl.copy()
  for k in 1..<points.length() {
    for i in 0..<(points.length() - k) {
      points[i] = points[i].scale(1.0 - f) + points[i + 1].scale(f)
    }
  }
  points[0]
}

///|
/// An edge's trim on a cylinder.
fn Round::trim(
  self : Round,
  edge : SewnEdge,
  size : Double,
) -> @brep.Curve2 raise Refusal {
  if edge.curve is Line(start~, end~) {
    // along the axis exactly
    let a = 0.5 +
      0.5 *
      @det.tan(0.5 * (self.angle(start) - self.half)) /
      @det.tan(0.5 * self.half)
    let v = (p : Vec3) => (p - self.o).dot(self.z)
    return Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
      { x: a, y: v(start), },
      { x: a, y: v(end), },
    ])
  }
  let mut parts = 1
  while parts * edge.pieces.length() <= FOLD_PIECES {
    let knots = Array::make(8, edge.interval.0)
    let points : Array[Vec2] = []
    let mut worst = 0.0
    for piece in edge.pieces {
      let long = piece.to - piece.from
      for k in 0..<parts {
        let f0 = k.to_double() / parts.to_double()
        let f1 = (k + 1).to_double() / parts.to_double()
        let start = self.rates(piece, f0)
        let end = self.rates(piece, f1)
        let ctrl = hermite7(start, end, long * (f1 - f0))
        for i in (if points.is_empty() { 0 } else { 1 })..<8 {
          points.push(ctrl[i])
        }
        let to = if k + 1 == parts { piece.to } else { piece.from + long * f1 }
        for _ in 0..<7 {
          knots.push(to)
        }
        for j in 1..<8 {
          let f = j.to_double() / 8.0
          let lifted = self.at(bezier_at(ctrl, f))
          let p = piece.rates(f0 + (f1 - f0) * f).0
          worst = worst.max((p - lifted).len())
        }
      }
    }
    knots.push(edge.interval.1)
    if worst <= FOLD_TOL * size {
      return Spline(knots~, points~)
    }
    parts *= 2
  }
  raise Sew("an edge does not lie on its cylinder")
}

///|
/// An edge's trim on the plane through `o` along the unit `x` and `y`: its image.
fn flat_trim(edge : SewnEdge, o : Vec3, x : Vec3, y : Vec3) -> @brep.Curve2 {
  let at = (p : Vec3) => {
    let d = p - o
    ({ x: d.dot(x), y: d.dot(y), } : Vec2)
  }
  match (edge.nurbs, edge.curve) {
    (Some(RationalSpline(knots~, homogeneous~)), _) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(p => {
          let q = at(p.xyz().scale(1.0 / p.w))
          vec3(q.x * p.w, q.y * p.w, p.w)
        }),
      )
    (_, Spline(knots~, points~)) => Spline(knots~, points=points.map(at))
    (_, Line(start~, end~)) =>
      Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[at(start), at(end)])
    _ => Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[])
  }
}

///|
/// A unit vector square to the unit `n`.
fn beside(n : Vec3) -> Vec3 {
  let other = if n.x.abs() < 0.6 {
    vec3(1.0, 0.0, 0.0)
  } else {
    vec3(0.0, 1.0, 0.0)
  }
  (other - n.scale(n.dot(other))).normalized().unwrap_or(other)
}

///|
/// The box of the trims' control points.
fn trims_box(uses : Array[Use]) -> ((Double, Double), (Double, Double)) {
  let mut lo = (@double.infinity, @double.infinity)
  let mut hi = (-@double.infinity, -@double.infinity)
  let take = (x : Double, y : Double) => {
    lo = (lo.0.min(x), lo.1.min(y))
    hi = (hi.0.max(x), hi.1.max(y))
  }
  for u in uses {
    match u.pcurve {
      Spline(points~, ..) => points.each(p => take(p.x, p.y))
      RationalSpline(homogeneous~, ..) =>
        homogeneous.each(h => take(h.x / h.z, h.y / h.z))
    }
  }
  ((lo.0, hi.0), (lo.1, hi.1))
}

///|
fn Net::face(self : Net, spec : FaceSpec) -> SewnFace raise Refusal {
  let edges = []
  for e in spec.edges {
    edges.push(self.edge(e))
  }
  let turned = (uses : Array[Use], forward : Bool) => {
    if forward {
      uses
    } else {
      uses.rev().map(u => { ..u, forward: !u.forward, })
    }
  }
  match spec.surface {
    Plane(origin) => {
      let x = beside(spec.outward)
      let y = spec.outward.cross(x)
      let uses = edges.map(e => {
        (
          {
            edge: e.0,
            forward: e.1,
            pcurve: flat_trim(self.edges[e.0], origin, x, y),
          } : Use)
      })
      {
        surface: Plane(origin~, u_axis=x, v_axis=y),
        nurbs: None,
        domain: trims_box(uses),
        uses,
        forward: true,
      }
    }
    Round(origin~, axis~, radius~, start~, sweep~) => {
      if sweep > MOST_SWEEP {
        raise NotCovered("a bead that reaches so far round a cylinder")
      }
      let y = axis.cross(start)
      let half = 0.5 * sweep
      let round = { o: origin, x: start, y, z: axis, r: radius, half, }
      let uses = []
      for e in edges {
        uses.push(
          (
            {
              edge: e.0,
              forward: e.1,
              pcurve: round.trim(self.edges[e.0], self.size),
            } : Use),
        )
      }
      let v = spec.probe - origin
      let forward = (v - axis.scale(v.dot(axis))).dot(spec.outward) > 0.0
      let uses = turned(uses, forward)
      let (_, (from, to)) = trims_box(uses)
      let w = @det.cos(half)
      let ruling = (turn : Double, r : Double, w : Double) => {
        let (sin, cos) = @det.sin_cos(turn)
        let foot = origin + start.scale(r * cos) + y.scale(r * sin)
        [
          weighted(foot + axis.scale(from), w),
          weighted(foot + axis.scale(to), w),
        ]
      }
      {
        surface: Cylinder(frame={ origin, x_axis: start, y_axis: y, }, radius~),
        nurbs: Some(
          RationalSpline(
            u_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
            v_knots=[from, from, to, to],
            homogeneous=[
              ruling(0.0, radius, 1.0),
              ruling(half, radius / w, w),
              ruling(sweep, radius, 1.0),
            ],
          ),
        ),
        domain: ((0.0, 1.0), (from, to)),
        uses,
        forward,
      }
    }
    Ruled(a, b) => {
      let n = (a.length() - 1) / 3
      guard a.length() == b.length() else {
        raise Layout("a strip between curves of other pieces")
      }
      let (_, last) = (0.0, n.to_double())
      let u_knots = [0.0]
      for i in 0..<=n {
        for _ in 0..<3 {
          u_knots.push(i.to_double())
        }
      }
      u_knots.push(last)
      let line = (p : (Double, Double), q : (Double, Double), t : Double) => {
        @brep.Curve2::Spline(knots=[0.0, 0.0, t, t], points=[
          { x: p.0, y: p.1, },
          { x: q.0, y: q.1, },
        ])
      }
      let uses : Array[Use] = []
      for k, e in edges {
        // which side it is: told from the loop as it was given
        let (from, _) = spec.edges[k].ends()
        let (_, to) = spec.edges[k].ends()
        let corner = (p : Vec3) => {
          let all = [
            (a[0], (0.0, 0.0)),
            (a[a.length() - 1], (last, 0.0)),
            (b[0], (0.0, 1.0)),
            (b[b.length() - 1], (last, 1.0)),
          ]
          let mut best = all[0]
          for c in all {
            if (c.0 - p).len() < (best.0 - p).len() {
              best = c
            }
          }
          best.1
        }
        let (p, q) = (corner(from), corner(to))
        let (p, q) = if e.1 { (p, q) } else { (q, p) }
        uses.push({
          edge: e.0,
          forward: e.1,
          pcurve: line(p, q, self.edges[e.0].interval.1),
        })
      }
      // the surface's own normal at the probe's place, in the middle
      let m = n / 2 * 3
      let along = (i : Int32, c : Array[Vec3]) => c[i + 1] - c[(i - 1).max(0)]
      let du = along(m, a) + along(m, b)
      let forward = du.cross(b[m] - a[m]).dot(spec.outward) > 0.0
      let uses = turned(uses, forward)
      {
        surface: Spline(
          u_knots~,
          v_knots=[0.0, 0.0, 1.0, 1.0],
          points=Array::makei(a.length(), i => [a[i], b[i]]),
        ),
        nurbs: None,
        domain: ((0.0, last), (0.0, 1.0)),
        uses,
        forward,
      }
    }
  }
}

///|
/// The solid the faces close. `size` is the bead's largest coordinate, `tolerance` how far its
/// edges may stand off their faces.
fn sewn(
  specs : Array[FaceSpec],
  size : Double,
  tolerance : Double,
) -> @brep.Brep raise Refusal {
  let net = { vertices: [], edges: [], size, }
  let faces = []
  for spec in specs {
    faces.push(net.face(spec))
  }
  let numbers : Array[Int32?] = net.edges.map(_ => None)
  let order : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let out : Array[@brep.Face] = []
  for i, f in faces {
    let n = f.uses.length()
    for k in 0..<n {
      let k = if f.forward { k } else { n - 1 - k }
      let u = f.uses[k]
      let e = match numbers[u.edge] {
        Some(e) => e
        None => {
          let e = order.length()
          numbers[u.edge] = Some(e)
          order.push(u.edge)
          uses.push([])
          e
        }
      }
      uses[e].push({ face: i, loop_: 0, position: k, upper: !u.forward, })
    }
    out.push({
      surface: f.surface,
      nurbs: f.nurbs,
      domain: f.domain,
      loops: [
        Edges(
          edges=f.uses.map(u => {
            (
              {
                edge: numbers[u.edge].unwrap_or(0),
                forward: u.forward,
                pcurve: u.pcurve,
              } : @brep.OrientedEdge)
          }),
        ),
      ],
    })
  }
  // every edge lies between two faces that run it opposite ways round the bead
  for e, all in uses {
    guard all is [a, b] else {
      raise Sew("an edge that \{all.length()} faces use, not two")
    }
    let way = (u : @brep.EdgeUseRef) => u.upper == faces[u.face].forward
    if way(a) == way(b) {
      raise Sew("two faces that run an edge the same way (\{e})")
    }
  }
  let corners : Array[Int32?] = net.vertices.map(_ => None)
  let vertices : Array[@brep.Vertex] = []
  let number = (v : Int32) => {
    match corners[v] {
      Some(n) => n
      None => {
        let n = vertices.length()
        vertices.push({ point: net.vertices[v], tolerance, })
        corners[v] = Some(n)
        n
      }
    }
  }
  let edges : Array[@brep.Edge] = []
  for k, old in order {
    let e = net.edges[old]
    let a = number(e.ends.0)
    let b = number(e.ends.1)
    edges.push({
      curve: e.curve,
      nurbs: e.nurbs,
      interval: e.interval,
      vertices: (a, b),
      tolerance,
      uses: uses[k],
    })
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: 1.0e-7,
    regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
    shells: [
      Faces(
        faces=faces.mapi((i, f) => {
          ({ face: i, forward: f.forward, } : @brep.OrientedFace)
        }),
        wires=[],
      ),
    ],
    faces: out,
    edges,
    vertices,
  }
  body.validate_built() catch {
    e => raise Sew(e.to_string())
  }
  body
}
