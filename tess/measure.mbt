// A body's volume, area, centre of mass and box, from its exact faces. New for this port: the
// original asks its kernel's integrator (relative tolerance 1e-8), which isn't in the mesher.
//
// By the divergence theorem the volume is a third of the integral of x·n over the faces, and
// the first moments a quarter of that of x (x·n). Over a flat face those are integrals round
// its boundary (Green's theorem). Over a curved face they are double integrals in (u, v) over
// the region its pcurves bound, taken the same way: along one parameter from a fixed line to
// the boundary, then along the boundary. Every integral is by Gauss-Legendre rules between
// the knots, halved until two rules agree, so the result is as good as the record's own
// curves to about 1e-12, not to a chord tolerance.
//
// An edge where two curved faces cross is a spline near both, not on them, and each face
// ends at its own image of it. The slits left between (of a millionth of a millimetre or so)
// are counted in the volume as strips from the face to the edge, so that the whole is
// closed: its error is then of the order of the slit's width squared. So is the gap at any
// edge that lies off its face, as in an imported body whose file leaves out the low walls
// between them.

///|
/// What a body measures.
#derive(Eq, @debug.Debug)
pub(all) struct Measures {
  /// Zero for a body that isn't closed.
  volume : Double
  area : Double
  /// The centre of mass at uniform density; of the area for a body that isn't closed.
  centre : @values.Vec3
  /// The corners of the smallest box round the body along the axes.
  min : @values.Vec3
  max : @values.Vec3
}

///|
/// A pcurve run one way round a face's loop, moved by whole periods to follow the one
/// before it.
priv struct Piece {
  curve : EvalSpline
  map : Params
  from : Double
  to : Double
  mut shift : @values.Vec2
  /// The edge's own curve, and whether it may be only near the face wherever it is looked at.
  edge : (CurveEval, Bool)?
}

///|
/// The evaluator's parameters at `t`, and their derivative.
fn Piece::derivs(
  self : Piece,
  t : Double,
) -> (@values.Vec2, @values.Vec2) raise TessError {
  guard self.curve.derivs(t) is Some((p, d)) else {
    raise Failed("a pcurve does not evaluate at t = \{t}")
  }
  (
    self.map.to_eval({ x: p.x, y: p.y, }) + self.shift,
    self.map.to_eval({ x: d.x, y: d.y, }),
  )
}

///|
fn Piece::at(self : Piece, t : Double) -> @values.Vec2 raise TessError {
  self.derivs(t).0
}

///|
/// A straight piece from `a` to `b`.
fn Piece::straight(a : @values.Vec2, b : @values.Vec2) -> Piece {
  {
    curve: {
      degree: 1,
      knots: [0.0, 0.0, 1.0, 1.0],
      ctrl: [
        { x: a.x, y: a.y, z: 0.0, w: 1.0, },
        { x: b.x, y: b.y, z: 0.0, w: 1.0, },
      ],
    },
    map: Same,
    from: 0.0,
    to: 1.0,
    shift: { x: 0.0, y: 0.0, },
    edge: None,
  }
}

///|
/// The body's volume, area, centre of mass and box.
pub fn measure(b : @brep.Brep) -> Measures raise TessError {
  measure_moments(b, MOMENTS).0
}

///|
/// A body's measures with its tensor of inertia at unit density, row by row: about its centre
/// of mass, along the design's axes, a product of inertia with its minus. For a closed body.
pub fn measure_inertia(
  b : @brep.Brep,
) -> (Measures, Array[Array[Double]]) raise TessError {
  let (found, m) = measure_moments(b, WITH_SECOND)
  if !(found.volume > 0.0) {
    raise Invalid("it encloses no volume")
  }
  let c = m.about.scale(-1.0) + found.centre
  let at = (i : Int32, x : Double) => {
    m.total.sum[8 + i] / 5.0 - found.volume * x
  }
  let (xx, yy, zz) = (at(0, c.x * c.x), at(1, c.y * c.y), at(2, c.z * c.z))
  let (xy, yz, zx) = (at(3, c.x * c.y), at(4, c.y * c.z), at(5, c.z * c.x))
  (found, [[yy + zz, -xy, -zx], [-xy, zz + xx, -yz], [-zx, -yz, xx + yy]])
}

///|
/// The integrals over a body's faces, about a place in its middle.
priv struct Whole {
  total : Moments
  about : @values.Vec3
}

///|
fn measure_moments(
  b : @brep.Brep,
  count : Int32,
) -> (Measures, Whole) raise TessError {
  check_indices(b)
  let forward = forward_faces(b)
  let bounds = Bounds::new()
  for ei, e in b.edges {
    edge_box(ei, e, bounds)
  }
  if b.edges.is_empty() {
    for v in b.vertices {
      bounds.add(v.point)
    }
  }
  if !(bounds.diagonal() < inf) {
    raise Invalid("a body with no edges to measure")
  }
  // Everything about the middle of the body, so a body far from the origin loses no
  // digits.
  let about = (bounds.lo + bounds.hi).scale(0.5)
  let slack = SLACK * bounds.diagonal()
  let total = Moments::new(count)
  let area = Moments::new(count)
  for fi, face in b.faces {
    let (s, map) = eval_face(fi, face)
    let named = "face \{fi} (\{kind(face.surface)})"
    let m = match s {
      Plane(origin, du, dv) =>
        flat_moments(b, named, face, origin, du, dv, about, slack, count)
      _ => {
        let region = Region::of(b, named, face, s, map)
        region.box(bounds)
        region.moments(about, slack, count)
      }
    }
    if !(m.sum[0] > 0.0) || !m.sum.iter().all(x => x.is_finite()) {
      raise Failed("\{named}: its loops enclose no area")
    }
    total.add(m, if forward[fi] { 1.0 } else { -1.0 })
    area.add(m, 1.0)
  }
  let closed = !b.faces.is_empty() &&
    b.edges.iter().all(e => e.uses.length() == 2)
  let volume = if closed { total.sum[4] / 3.0 } else { 0.0 }
  let first = if closed && volume != 0.0 {
    @values.vec3(total.sum[5], total.sum[6], total.sum[7]).scale(0.25 / volume)
  } else if area.sum[0] > 0.0 {
    @values.vec3(area.sum[1], area.sum[2], area.sum[3]).scale(1.0 / area.sum[0])
  } else {
    @values.vec3_zero
  }
  (
    {
      volume,
      area: area.sum[0],
      centre: about + first,
      min: bounds.lo,
      max: bounds.hi,
    },
    { total, about, },
  )
}

///|
/// The area of one face.
pub fn face_area(b : @brep.Brep, face : Int32) -> Double raise TessError {
  face_centre(b, face).0
}

///|
/// The area of one face and the middle of it.
pub fn face_centre(
  b : @brep.Brep,
  face : Int32,
) -> (Double, @values.Vec3) raise TessError {
  check_indices(b)
  let bounds = Bounds::new()
  for ei, e in b.edges {
    if e.uses.iter().any(used => used.face == face) {
      edge_box(ei, e, bounds)
    }
  }
  let own = b.faces[face]
  let (s, map) = eval_face(face, own)
  let named = "face \{face} (\{kind(own.surface)})"
  let size = body_size(b)
  let about = if bounds.diagonal() < inf {
    (bounds.lo + bounds.hi).scale(0.5)
  } else {
    @values.vec3_zero
  }
  let m = match s {
    Plane(origin, du, dv) =>
      flat_moments(b, named, own, origin, du, dv, about, SLACK * size, MOMENTS)
    _ => Region::of(b, named, own, s, map).moments(about, SLACK * size, MOMENTS)
  }
  if !(m.sum[0] > 0.0) || !m.sum[0].is_finite() {
    raise Failed("\{named}: its loops enclose no area")
  }
  (
    m.sum[0],
    about + @values.vec3(m.sum[1], m.sum[2], m.sum[3]).scale(1.0 / m.sum[0]),
  )
}

///|
/// The parameters a curve is smooth between: its ends, its knots, and a conic's quarters.
fn smooth_spans(curve : CurveEval, t0 : Double, t1 : Double) -> Array[Double] {
  let out = [t0]
  match curve {
    Line(_, _) => ()
    Conic(_, _, _, _, _) => {
      let n = ((t1 - t0).abs() / FRAC_PI_2 - 1.0e-9).ceil().fmax(1.0).fmin(64.0)
      for i in 1..<n.to_int() {
        out.push(t0 + (t1 - t0) * i.to_double() / n)
      }
    }
    Spline(s) =>
      for k in s.knots {
        if k > out[out.length() - 1] && k < t1 {
          out.push(k)
        }
      }
  }
  out.push(t1)
  out
}

///|
/// A flat face's integrals, round its edges' own curves.
fn flat_moments(
  b : @brep.Brep,
  named : String,
  face : @brep.Face,
  origin : @values.Vec3,
  du : @values.Vec3,
  dv : @values.Vec3,
  about : @values.Vec3,
  slack : Double,
  count : Int32,
) -> Moments raise TessError {
  guard du.normalized() is Some(e1) && du.cross(dv).normalized() is Some(n) else {
    raise Invalid("\{named}: its two axes are parallel")
  }
  let e2 = n.cross(e1)
  let height = (origin - about).dot(n)
  // The boundary integrals of 1, ξ and η, in the first three places, and of ξξ, ηη and ξη in
  // the next.
  let sum = Moments::new(count)
  let slits = Moments::new(count)
  // The same along the straight ways from where one edge ends to where the next starts.
  let ways = Moments::new(count)
  let across = (p : @values.Vec3, q : @values.Vec3) => {
    let (p, q) = (p - about, q - about)
    let (x0, y0, x1, y1) = (p.dot(e1), p.dot(e2), q.dot(e1), q.dot(e2))
    let (dx, dy) = (x1 - x0, y1 - y0)
    ways.sum[0] += 0.5 * (x0 * dy - y0 * dx)
    ways.sum[1] += (x0 * x0 + x0 * x1 + x1 * x1) * dy / 6.0
    ways.sum[2] -= (y0 * y0 + y0 * y1 + y1 * y1) * dx / 6.0
    if count > MOMENTS {
      let cubes = (a : Double, b : Double) => (a + b) * (a * a + b * b)
      ways.sum[3] += cubes(x0, x1) * dy / 12.0
      ways.sum[4] -= cubes(y0, y1) * dx / 12.0
      ways.sum[5] += (
          x0 * x0 * (3.0 * y0 + y1) +
          2.0 * x0 * x1 * (y0 + y1) +
          x1 * x1 * (y0 + 3.0 * y1)
        ) *
        dy /
        24.0
    }
  }
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    let mut first : @values.Vec3? = None
    let mut last : @values.Vec3? = None
    for oe in edges {
      let edge = edge_of(b, oe.edge)
      let curve = edge_curve(oe.edge, edge)
      let (t0, t1) = edge.interval
      let (from, to) = if oe.forward { (t0, t1) } else { (t1, t0) }
      if (curve.point(from), curve.point(to)) is (Some(p), Some(q)) {
        match last {
          Some(l) => if l.dist(p) > slack { across(l, p) }
          None => first = Some(p)
        }
        last = Some(q)
      }
    }
    if (first, last) is (Some(p), Some(q)) && q.dist(p) > slack {
      across(q, p)
    }
  }
  each_use(face, oe => {
    let edge = edge_of(b, oe.edge)
    let curve = edge_curve(oe.edge, edge)
    let (t0, t1) = edge.interval
    let sign = if oe.forward { 1.0 } else { -1.0 }
    let f = (t : Double, w : Double, out : Moments) => {
      guard curve.derivs(t) is Some((p, d)) else {
        raise edge_failed(oe.edge, "its curve does not evaluate at t = \{t}")
      }
      flat_term(p - about, d, e1, e2, w, out)
    }
    let part = Moments::new(count)
    if curve is Line(_, _) {
      // (a polynomial of degree 3)
      let half = 0.5 * (t1 - t0)
      for i, x in gauss4.x {
        f(0.5 * (t0 + t1) + half * x, half * gauss4.w[i], part)
      }
    } else {
      let spans = smooth_spans(curve, t0, t1)
      let scale = edge_scale(curve, spans, about, count)
      for i in 1..<spans.length() {
        integrate(f, spans[i - 1], spans[i], scale, AGREE, part, 0) |> ignore
      }
    }
    sum.add(part, sign)
    // (a line or a conic is off a plane by most at one of these, or nearly)
    let off = near_only(edge.curve) ||
      looks
      .iter()
      .any(f => {
        curve.point(t0 + (t1 - t0) * f) is Some(p) &&
        (p - origin).dot(n).abs() > slack
      })
    if off {
      let foot = fn(t : Double) -> (@values.Vec3, @values.Vec3)? {
        match curve.derivs(t) {
          Some((p, d)) =>
            Some((p - n.scale((p - origin).dot(n)), d - n.scale(d.dot(n))))
          None => None
        }
      }
      strip(
        t => foot(t),
        curve,
        smooth_spans(curve, t0, t1),
        about,
        sign,
        slits,
      )
    }
  })
  let out = Moments::new(count)
  let area = sum.sum[0]
  let first = e1.scale(sum.sum[1]) +
    e2.scale(sum.sum[2]) +
    n.scale(height * area)
  out.sum[0] = area
  out.sum[1] = first.x
  out.sum[2] = first.y
  out.sum[3] = first.z
  for i in 0..<4 {
    out.sum[4 + i] = height * out.sum[i]
  }
  // The area is what the edges say alone, as in SolidCraft; the volume needs the face closed.
  let first = e1.scale(ways.sum[1]) +
    e2.scale(ways.sum[2]) +
    n.scale(height * ways.sum[0])
  out.sum[4] += height * ways.sum[0]
  out.sum[5] += height * first.x
  out.sum[6] += height * first.y
  out.sum[7] += height * first.z
  if count > MOMENTS {
    // The same of the two parts together: each integral of r r, times the height.
    let of = (i : Int32) => sum.sum[i] + ways.sum[i]
    let square = (a : @values.Vec3, b : @values.Vec3, k : Double) => {
      let k = 0.5 * k * height
      out.sum[8] += k * 2.0 * a.x * b.x
      out.sum[9] += k * 2.0 * a.y * b.y
      out.sum[10] += k * 2.0 * a.z * b.z
      out.sum[11] += k * (a.x * b.y + a.y * b.x)
      out.sum[12] += k * (a.y * b.z + a.z * b.y)
      out.sum[13] += k * (a.z * b.x + a.x * b.z)
    }
    square(e1, e1, of(3))
    square(e2, e2, of(4))
    square(e1, e2, 2.0 * of(5))
    square(e1, n, 2.0 * height * of(1))
    square(e2, n, 2.0 * height * of(2))
    square(n, n, height * height * of(0))
  }
  out.add(slits, 1.0)
  out
}

///|
/// How far off its face an edge may be before the gap is counted, as a part of the body's
/// size: more than rounding makes of one that lies on it.
const SLACK : Double = 1.0e-10

///|
/// Where an edge is looked at to see whether it lies on its face.
let looks : Array[Double] = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]

///|
/// Whether an edge's curve is a spline: one that two faces' crossing was fitted with
/// is near them only.
fn near_only(c : @brep.Curve) -> Bool {
  c is (Spline(..) | RationalSpline(..))
}

///|
/// Adds the flux through the strip between a face's image of an edge (`foot`: its point
/// and derivative) and the edge's own `curve`, seen from the side the face is seen
/// from. `sign`: 1 where the face's loop runs along the curve.
fn strip(
  foot : (Double) -> (@values.Vec3, @values.Vec3)? raise TessError,
  curve : CurveEval,
  spans : Array[Double],
  about : @values.Vec3,
  sign : Double,
  out : Moments,
) -> Unit raise TessError {
  for i in 1..<spans.length() {
    let half = 0.5 * (spans[i] - spans[i - 1])
    let mid = 0.5 * (spans[i] + spans[i - 1])
    for k, x in gauss8.x {
      let t = mid + half * x
      guard foot(t) is Some((a, da)) && curve.derivs(t) is Some((c, dc)) else {
        continue
      }
      let across = c - a
      // (straight across: two points of a rule are enough for a slit)
      for s in [0.21132486540518713, 0.7886751345948129] {
        let r = a + across.scale(s) - about
        let along = da + (dc - da).scale(s)
        let h = 0.5 * half * gauss8.w[k] * sign * r.dot(across.cross(along))
        out.sum[4] += h
        out.sum[5] += h * r.x
        out.sum[6] += h * r.y
        out.sum[7] += h * r.z
        out.second(r, h)
      }
    }
  }
}

///|
/// Adds the products of `r`'s coordinates times `h`, where they are asked for.
fn Moments::second(self : Moments, r : @values.Vec3, h : Double) -> Unit {
  let sum = self.sum
  if sum.length() > MOMENTS {
    sum[8] += h * r.x * r.x
    sum[9] += h * r.y * r.y
    sum[10] += h * r.z * r.z
    sum[11] += h * r.x * r.y
    sum[12] += h * r.y * r.z
    sum[13] += h * r.z * r.x
  }
}

///|
/// The size of a curve, from its points at `spans` and between them.
fn edge_span(curve : CurveEval, spans : Array[Double]) -> Double {
  let bounds = Bounds::new()
  for i, t in spans {
    if curve.point(t) is Some(p) {
      bounds.add(p)
    }
    if i > 0 && curve.point(0.5 * (t + spans[i - 1])) is Some(p) {
      bounds.add(p)
    }
  }
  bounds.diagonal()
}

///|
/// One place `r` of a flat face's edge, run along `d`, in the integrals round it.
fn flat_term(
  r : @values.Vec3,
  d : @values.Vec3,
  e1 : @values.Vec3,
  e2 : @values.Vec3,
  w : Double,
  out : Moments,
) -> Unit {
  let x = r.dot(e1)
  let y = r.dot(e2)
  let dx = d.dot(e1)
  let dy = d.dot(e2)
  out.sum[0] += w * 0.5 * (x * dy - y * dx)
  out.sum[1] += w * 0.5 * x * x * dy
  out.sum[2] -= w * 0.5 * y * y * dx
  if out.sum.length() > MOMENTS {
    out.sum[3] += w * x * x * x * dy / 3.0
    out.sum[4] -= w * y * y * y * dx / 3.0
    out.sum[5] += w * 0.5 * x * x * y * dy
  }
}

///|
/// What the two rules' difference over a curved edge of a flat face is measured against: the
/// edge's own size, and for one far shorter than it is far from `about` what rounding leaves of
/// the integrals there. (Without that a short arc never agrees, and is halved to the end.)
fn edge_scale(
  curve : CurveEval,
  spans : Array[Double],
  about : @values.Vec3,
  count : Int32,
) -> Moments {
  let size = edge_span(curve, spans).fmax(1.0e-300)
  let far = match curve.point(spans[0]) {
    Some(p) => p.dist(about) + size
    None => size
  }
  let out = Moments::new(count)
  // (the derivative of a short rational arc is a difference of terms as large as `far`)
  out.sum[0] = size * size + ROUNDING * far * far
  out.sum[1] = size * size * size + ROUNDING * far * far * far
  out.sum[2] = out.sum[1]
  if count > MOMENTS {
    for i in 3..<6 {
      out.sum[i] = size * size * size * size + ROUNDING * far * far * far * far
    }
  }
  out
}

///|
/// A few of the last digit's worth, over `AGREE`.
const ROUNDING : Double = 1.0e-4

///|
/// The part of a curved surface's parameters a face covers.
priv struct Region {
  named : String
  s : EvalSurface
  /// The boundary's pieces, all loops together, each loop closed.
  pieces : Array[Piece]
  /// The parameter integrated along first, and where from.
  inner : Int32
  anchor : Double
}

///|
/// The boundary of a curved face in its evaluator's parameters.
fn Region::of(
  b : @brep.Brep,
  named : String,
  face : @brep.Face,
  s : EvalSurface,
  map : Params,
) -> Region raise TessError {
  let dom = s.domain()
  let pieces : Array[Piece] = []
  let winds = [0.0, 0.0]
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    if edges.is_empty() {
      continue
    }
    let run : Array[Piece] = []
    // How near a pole each piece's start is one: its vertex's tolerance.
    let reach = []
    for oe in edges {
      let edge = edge_of(b, oe.edge)
      guard pcurve_of(oe.pcurve) is Some(curve) else {
        raise Failed("\{named}: edge \{oe.edge}: a malformed pcurve")
      }
      let (p0, p1) = curve.interval()
      let (from, to, v) = if oe.forward {
        (p0, p1, edge.vertices.0)
      } else {
        (p1, p0, edge.vertices.1)
      }
      run.push({
        curve,
        map,
        from,
        to,
        shift: { x: 0.0, y: 0.0, },
        edge: Some((edge_curve(oe.edge, edge), near_only(edge.curve))),
      })
      let tol = b.vertices[v].tolerance
      reach.push(
        if face.surface is Cylinder(..) || !(tol > 0.0 && tol < 0.01) {
          0.0
        } else {
          tol
        },
      )
    }
    let n = run.length()
    let start = (i : Int32) => run[i].at(run[i].from)
    let end = (i : Int32) => run[i].at(run[i].to)
    let pole = Array::makei(n, _ => [false, false])
    let poles = []
    for i in 0..<n {
      if s.may_have_pole(reach[i]) {
        let q = start(i)
        pole[i] = [s.pole(q, 0, reach[i]), s.pole(q, 1, reach[i])]
        if pole[i][0] || pole[i][1] {
          poles.push(i)
        }
      }
    }
    // From a pole on, if there is one: there the parameter may jump.
    let first = poles.get(0).unwrap_or(0)
    for k in 1..<n {
      let i = (first + k) % n
      let before = end((i + n - 1) % n)
      let q = start(i)
      let shift = [0.0, 0.0]
      for d in 0..<2 {
        if dom.period_of(d) is Some(per) && !pole[i][d] {
          shift[d] = per * round((comp(before, d) - comp(q, d)) / per)
        }
      }
      run[i].shift = { x: shift[0], y: shift[1], }
    }
    // A loop from one pole to the other and straight back along one seam runs it a
    // period apart.
    if poles is [p0, p1] {
      for d in 0..<2 {
        guard dom.period_of(d) is Some(per) else { continue }
        let turns = (i : Int32) => {
          pole[i][d] &&
          (comp(end((i + n - 1) % n), d) - comp(start(i), d)).abs() <=
          1.0e-9 * per
        }
        if turns(p0) || turns(p1) {
          let area = run.fold(init=0.0, (a, p) => a + p.across(d))
          let moved = run[p1:].fold(init=0.0, (a, p) => a + p.rise(1 - d))
          // (the integral of the parameter along `d` against the other)
          let sign = if d == 0 { 1.0 } else { -1.0 }
          if (sign * area).abs() < 1.0e-9 * (per * moved).abs() {
            let way = if sign * moved > 0.0 { per } else { -per }
            for i in p1..<n {
              run[i].shift = with_comp(
                run[i].shift,
                d,
                comp(run[i].shift, d) + way,
              )
            }
          }
        }
      }
    }
    // Closed: along a pole's collapsed side, or over a rounding.
    for k in 0..<n {
      let i = (first + k) % n
      let q = end(i)
      let j = (i + 1) % n
      let mut next = start(j)
      if k == n - 1 {
        for d in 0..<2 {
          if dom.period_of(d) is Some(per) && !pole[j][d] {
            let turns = round((comp(q, d) - comp(next, d)) / per)
            winds[d] += turns
            next = with_comp(next, d, comp(next, d) + turns * per)
          }
        }
      }
      pieces.push(run[i])
      if q != next {
        pieces.push(Piece::straight(q, next))
      }
    }
    if winds[0].is_nan() || winds[1].is_nan() {
      raise Failed("\{named}: its pcurves are not finite")
    }
  }
  if pieces.is_empty() {
    raise Unsupported(
      kind=kind(face.surface),
      what="\{named}: a face with no edges",
    )
  }
  // Along the parameter no loop winds; where neither is wound, the one with less to
  // evaluate.
  let cost = (d : Int32) => surface_breaks(s, d).length() * surface_degree(s, d)
  let any_wind = [false, false]
  for d in 0..<2 {
    any_wind[d] = winds_any(dom, pieces, d)
  }
  let inner = match (any_wind[0], any_wind[1]) {
    (true, true) =>
      raise Failed("\{named}: boundary winds around the surface both ways")
    (true, false) => 1
    (false, true) => 0
    _ => if cost(1) < cost(0) { 1 } else { 0 }
  }
  let anchor = match dom.range_of(inner) {
    // The end of the surface a loop that winds alone runs round.
    Some((lo, hi)) => {
      let net = winds[1 - inner] * (if inner == 1 { 1.0 } else { -1.0 })
      if net > 0.0 {
        hi
      } else {
        lo
      }
    }
    None => 0.0
  }
  { named, s, pieces, inner, anchor, }
}

///|
/// Whether any of the loops winds round direction `d`: `pieces` are whole loops, each
/// ending where the next piece starts except at a loop's last.
fn winds_any(
  dom : Domain,
  pieces : Array[Piece],
  d : Int32,
) -> Bool raise TessError {
  guard dom.period_of(d) is Some(per) else { return false }
  let mut start = comp(pieces[0].at(pieces[0].from), d)
  for i, p in pieces {
    let end = p.at(p.to)
    let next = if i + 1 < pieces.length() {
      Some(pieces[i + 1].at(pieces[i + 1].from))
    } else {
      None
    }
    if next == Some(end) {
      continue
    }
    if (comp(end, d) - start).abs() > 0.5 * per {
      return true
    }
    if next is Some(q) {
      start = comp(q, d)
    }
  }
  false
}

///|
/// How far the piece goes along `d`.
fn Piece::rise(self : Piece, d : Int32) -> Double raise TessError {
  comp(self.at(self.to), d) - comp(self.at(self.from), d)
}

///|
/// The integral of the parameter along `d` against the other one, over the piece.
fn Piece::across(self : Piece, d : Int32) -> Double raise TessError {
  let (t0, t1) = self.curve.interval()
  let spans = smooth_spans(Spline(self.curve), t0, t1)
  let mut sum = 0.0
  for i in 1..<spans.length() {
    let half = 0.5 * (spans[i] - spans[i - 1])
    let mid = 0.5 * (spans[i] + spans[i - 1])
    for k, x in gauss8.x {
      let (q, dq) = self.derivs(mid + half * x)
      sum += half * gauss8.w[k] * comp(q, d) * comp(dq, 1 - d)
    }
  }
  if self.from <= self.to {
    sum
  } else {
    -sum
  }
}

///|
/// The parameters along `d` the surface is smooth between.
fn surface_breaks(s : EvalSurface, d : Int32) -> Array[Double] {
  match s {
    Nurbs(n) => {
      let (lo, hi) = n.interval(d)
      let out = [lo]
      for k in (if d == 0 { n.knots.0 } else { n.knots.1 }) {
        if k > out[out.length() - 1] && k <= hi {
          out.push(k)
        }
      }
      out
    }
    Revolved(top~, bottom~, ..) =>
      if d == 0 {
        [-top, -bottom]
      } else {
        [0.0, FRAC_PI_2, PI, 3.0 * FRAC_PI_2, TAU]
      }
    Plane(_, _, _) => [0.0, 1.0]
  }
}

///|
fn surface_degree(s : EvalSurface, d : Int32) -> Int32 {
  match s {
    Nurbs(n) => if d == 0 { n.degree.0 } else { n.degree.1 }
    _ => 1
  }
}

///|
/// The breaks strictly between `a` and `b`, in order from the lower one, repeated by
/// whole periods where the surface closes.
fn breaks_between(
  breaks : Array[Double],
  period : Double?,
  a : Double,
  b : Double,
) -> Array[Double] {
  let lo = a.fmin(b)
  let hi = a.fmax(b)
  let out = [lo]
  let add = (x : Double) => {
    if x > out[out.length() - 1] && x < hi {
      out.push(x)
    }
  }
  match period {
    Some(per) if per > 0.0 && (lo < breaks[0] || hi > breaks[0] + per) => {
      let from = ((lo - breaks[0]) / per).floor()
      let to = ((hi - breaks[0]) / per).ceil().fmin(from + 8.0)
      let mut k = from
      while k <= to {
        for x in breaks {
          add(x + k * per)
        }
        k += 1.0
      }
    }
    _ =>
      for x in breaks {
        add(x)
      }
  }
  if hi > lo {
    out.push(hi)
  }
  out
}

///|
/// The integrands at (u, v), times the weight, added to `out`.
fn Region::add_at(
  self : Region,
  q : @values.Vec2,
  about : @values.Vec3,
  w : Double,
  out : Moments,
) -> Unit raise TessError {
  guard self.s.derivs(q.x, q.y) is Some((p, su, sv)) else {
    raise Failed(
      "\{self.named}: the surface does not evaluate at (\{q.x}, \{q.y})",
    )
  }
  let n = su.cross(sv)
  let r = p - about
  let da = w * n.len()
  let h = w * r.dot(n)
  let sum = out.sum
  sum[0] += da
  sum[1] += da * r.x
  sum[2] += da * r.y
  sum[3] += da * r.z
  sum[4] += h
  sum[5] += h * r.x
  sum[6] += h * r.y
  sum[7] += h * r.z
  out.second(r, h)
}

///|
/// The rule the inner integral takes between two breaks, and the parts each is cut in:
/// the first that agrees with twice as many parts at a few places across the surface.
/// `None` where the surface folds over (a pipe bent tighter than its radius): its area then
/// has a crease anywhere, and each line is halved until it agrees.
fn Region::inner_rule(
  self : Region,
  about : @values.Vec3,
  breaks : Array[Double],
  count : Int32,
) -> (Rule, Int32)? raise TessError {
  let across = surface_breaks(self.s, 1 - self.inner)
  if self.folds(breaks, across) {
    return None
  }
  let lo = across[0]
  let hi = across[across.length() - 1]
  let line = (f : Double, rule : Rule, parts : Int32) => {
    let out = Moments::new(count)
    self.along(lo + f * (hi - lo), breaks, rule, parts, about, 1.0, out)
    out
  }
  let tries = [(gauss4, 1), (gauss8, 1), (gauss12, 1), (gauss12, 2)]
  for choice in tries {
    let mut ok = true
    for f in [0.137, 0.471, 0.823] {
      let fine = line(f, gauss12, choice.1 * 2)
      if line(f, choice.0, choice.1).off(fine, scale_of(fine)) > 1.0e-14 * 50.0 {
        ok = false
        break
      }
    }
    if ok {
      return Some(choice)
    }
  }
  None
}

///|
/// Where the surface turns over along an inner line from `a` to `b`, no knot between: the
/// places where its normal turns against the one before, looked for at the ends and at the
/// points of a rule. Its area has a crease there, and one beyond a rule's last point is
/// seen by no rule.
fn Region::creases(
  self : Region,
  x : Double,
  a : Double,
  b : Double,
) -> Array[Double] {
  let normal = (y : Double) => {
    let (u, v) = if self.inner == 0 { (y, x) } else { (x, y) }
    match self.s.derivs(u, v) {
      Some((_, su, sv)) => su.cross(sv)
      None => @values.vec3_zero
    }
  }
  let mid = 0.5 * (a + b)
  let half = 0.5 * (b - a)
  let at = [a, ..gauss12.x.map(g => mid + half * g), b]
  let normals = at.map(normal)
  let mut most = 0.0
  for n in normals {
    most = most.fmax(n.len())
  }
  let out = []
  let mut last = -1
  for i, n in normals {
    // (at a pole, or where a side has shrunk to a point, there is no normal)
    if !(n.len() > 1.0e-9 * most) {
      continue
    }
    if last >= 0 && n.dot(normals[last]) < 0.0 {
      let mut lo = at[last]
      let mut hi = at[i]
      for _ in 0..<60 {
        let y = 0.5 * (lo + hi)
        if y == lo || y == hi {
          break
        }
        if normal(y).dot(normals[last]) < 0.0 {
          hi = y
        } else {
          lo = y
        }
      }
      out.push(0.5 * (lo + hi))
    }
    last = i
  }
  out
}

///|
/// Whether the surface turns over along an inner line, looked for on lines through the
/// points of a rule and on the knots.
fn Region::folds(
  self : Region,
  breaks : Array[Double],
  across : Array[Double],
) -> Bool {
  let lines = across.copy()
  for i in 1..<across.length() {
    for x in gauss4.x {
      lines.push(
        0.5 * (across[i] + across[i - 1] + x * (across[i] - across[i - 1])),
      )
    }
  }
  for x in lines {
    for j in 1..<breaks.length() {
      if !self.creases(x, breaks[j - 1], breaks[j]).is_empty() {
        return true
      }
    }
  }
  false
}

///|
/// What each integral is judged against: the face's area and its size.
fn scale_of(m : Moments) -> Moments {
  let area = m.sum[0].abs()
  let reach = [m.sum[1], m.sum[2], m.sum[3], m.sum[4]].fold(init=0.0, (a, x) => {
      a.fmax(x.abs())
    }) /
    area.fmax(1.0e-300)
  let size = reach.fmax(area.sqrt()).fmax(1.0e-300)
  let out = Moments::new(m.sum.length())
  out.sum[0] = area
  for i in 1..<5 {
    out.sum[i] = area * size
  }
  for i in 5..<8 {
    out.sum[i] = area * size * size
  }
  for i in MOMENTS..<out.sum.length() {
    out.sum[i] = area * size * size * size
  }
  out
}

///|
/// The integrands summed along the inner parameter between consecutive `breaks`, at
/// `x` of the other.
fn Region::along(
  self : Region,
  x : Double,
  breaks : Array[Double],
  rule : Rule,
  parts : Int32,
  about : @values.Vec3,
  w : Double,
  out : Moments,
) -> Unit raise TessError {
  let count = parts.to_double()
  for i in 1..<breaks.length() {
    let width = (breaks[i] - breaks[i - 1]) / count
    for part in 0..<parts {
      let mid = breaks[i - 1] + (part.to_double() + 0.5) * width
      for k, g in rule.x {
        let y = mid + 0.5 * width * g
        let q : @values.Vec2 = if self.inner == 0 {
          { x: y, y: x, }
        } else {
          { x, y, }
        }
        self.add_at(q, about, w * 0.5 * width * rule.w[k], out)
      }
    }
  }
}

///|
/// The face's integrals, by Green's theorem in its parameters.
fn Region::moments(
  self : Region,
  about : @values.Vec3,
  slack : Double,
  count : Int32,
) -> Moments raise TessError {
  let d = self.inner
  let dom = self.s.domain()
  let breaks = surface_breaks(self.s, d)
  let across = surface_breaks(self.s, 1 - d)
  let choice = self.inner_rule(about, breaks, count)
  // The size of what is integrated: the whole surface, coarsely.
  let whole = Moments::new(count)
  for i in 1..<across.length() {
    let half = 0.5 * (across[i] - across[i - 1])
    for k, x in gauss4.x {
      self.along(
        across[i - 1] + half * (1.0 + x),
        breaks,
        gauss8,
        1,
        about,
        half * gauss4.w[k],
        whole,
      )
    }
  }
  let scale = scale_of(whole)
  let sum = Moments::new(count)
  let slits = Moments::new(count)
  let span = across[across.length() - 1] - across[0]
  let per_line = Moments::new(count)
  per_line.add(scale, 1.0 / span)
  let agree = if choice is None { FOLDED_AGREE } else { AGREE }
  for p in self.pieces {
    let cuts = self.cuts(p, breaks, across)
    let part = Moments::new(count)
    let f = (t : Double, w : Double, out : Moments) => {
      let (q, dq) = p.derivs(t)
      let rate = comp(dq, 1 - d)
      if (rate * (p.to - p.from)).abs() <= 1.0e-15 * span {
        return
      }
      let to = comp(q, d)
      let line = breaks_between(breaks, dom.period_of(d), self.anchor, to)
      let sign = if to >= self.anchor { 1.0 } else { -1.0 }
      let x = comp(q, 1 - d)
      match choice {
        Some((rule, parts)) =>
          self.along(x, line, rule, parts, about, w * rate * sign, out)
        None => {
          let g = (y : Double, w : Double, out : Moments) => {
            self.add_at(
              if d == 0 {
                { x: y, y: x, }
              } else {
                { x, y, }
              },
              about,
              w,
              out,
            )
          }
          let part = Moments::new(count)
          for i in 1..<line.length() {
            let ends = [
              line[i - 1],
              ..self.creases(x, line[i - 1], line[i]),
              line[i],
            ]
            for j in 1..<ends.length() {
              integrate(g, ends[j - 1], ends[j], per_line, AGREE, part, 0)
              |> ignore
            }
          }
          out.add(part, w * rate * sign)
        }
      }
    }
    for i in 1..<cuts.length() {
      integrate(f, cuts[i - 1], cuts[i], scale, agree, part, 0) |> ignore
    }
    let way = if p.from <= p.to { 1.0 } else { -1.0 }
    sum.add(part, way)
    if p.edge is Some((curve, near)) {
      let foot = (t : Double) => {
        let (q, dq) = p.derivs(t)
        match self.s.derivs(q.x, q.y) {
          Some((a, su, sv)) => Some((a, su.scale(dq.x) + sv.scale(dq.y)))
          None => None
        }
      }
      let mut off = near
      for f in looks {
        if off {
          break
        }
        let t = p.from + (p.to - p.from) * f
        if (foot(t), curve.point(t)) is (Some((a, _)), Some(c)) &&
          a.dist(c) > slack {
          off = true
        }
      }
      if !off {
        continue
      }
      strip(t => foot(t), curve, cuts, about, way, slits)
    }
  }
  // (counter-clockwise: the inner parameter grows along u, or against v)
  let out = Moments::new(count)
  out.add(sum, if d == 0 { 1.0 } else { -1.0 })
  out.add(slits, 1.0)
  out
}

///|
/// Where a piece's integrand isn't smooth: its own knots, and where it crosses a knot
/// line of the surface.
fn Region::cuts(
  self : Region,
  p : Piece,
  inner : Array[Double],
  outer : Array[Double],
) -> Array[Double] raise TessError {
  let (t0, t1) = p.curve.interval()
  let spans = smooth_spans(Spline(p.curve), t0, t1)
  if inner.length() <= 2 && outer.length() <= 2 {
    return spans
  }
  let dom = self.s.domain()
  let found = spans.copy()
  let pieces = if p.curve.degree == 1 { 1 } else { 4 * p.curve.degree }
  for i in 1..<spans.length() {
    let mut a = spans[i - 1]
    let mut qa = p.at(a)
    for k in 1..<(pieces + 1) {
      let b = if k == pieces {
        spans[i]
      } else {
        spans[i - 1] +
        (spans[i] - spans[i - 1]) * k.to_double() / pieces.to_double()
      }
      let qb = p.at(b)
      for d in 0..<2 {
        let breaks = if d == self.inner { inner } else { outer }
        let lines = breaks_between(
          breaks,
          dom.period_of(d),
          comp(qa, d),
          comp(qb, d),
        )
        for j in 1..<(lines.length() - 1) {
          let x = lines[j]
          let rising = comp(qb, d) > comp(qa, d)
          let mut lo = a
          let mut hi = b
          for _ in 0..<60 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi {
              break
            }
            if (comp(p.at(mid), d) < x) == rising {
              lo = mid
            } else {
              hi = mid
            }
          }
          found.push(0.5 * (lo + hi))
        }
      }
      a = b
      qa = qb
    }
  }
  found.sort_by((x, y) => total_cmp(x, y))
  // (a sliver between two cuts a rounding apart integrates to nothing)
  let out = [t0]
  for t in found {
    if t > out[out.length() - 1] && t <= t1 {
      out.push(t)
    }
  }
  out
}
