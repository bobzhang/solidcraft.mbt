// The middle of a flat face and the box of a body, exactly: what a scale grows its bodies
// about. New in this port, not ported: the original asks its kernel (`FaceInfo::centroid` and
// `exact_bounds` of `crates/kernel-solidcore/src/body.rs`).

///|
/// Abscissae and weights of the 8-point Gauss rule on -1..1, one half of it.
let gauss_8 : Array[(Double, Double)] = [
  (0.1834346424956498, 0.362683783378362),
  (0.525532409916329, 0.3137066458778873),
  (0.7966664774136267, 0.2223810344533745),
  (0.9602898564975363, 0.1012285362903763),
]

///|
/// Where a curve may be less smooth than elsewhere, and its ends, in order: between two of
/// them it is taken in so many steps.
fn smooth_spans(edge : @brep.Edge) -> (Array[Double], Int32) {
  let (t0, t1) = edge.interval
  let out = [t0]
  let inside = (t : Double) => {
    if t > fmin(t0, t1) && t < fmax(t0, t1) && out.last() != Some(t) {
      out.push(t)
    }
  }
  let steps = match edge.parameters() {
    Line(..) => 1
    Polyline(points~) => {
      for k in 0..<points.length() {
        inside(k.to_double())
      }
      1
    }
    Spline(knots~, ..) | RationalSpline(knots~, ..) => {
      for k in knots {
        inside(k)
      }
      4
    }
    _ => 16
  }
  out.push(t1)
  (out, steps)
}

///|
/// The point of an edge's curve at `t` and how it goes on there.
fn curve_motion(
  edge : @brep.Edge,
  t : Double,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let on = (f : @brep.Frame, a : Double, b : Double) => {
    let (c, s) = (@det.cos(t), @det.sin(t))
    (
      f.origin + (f.x_axis.scale(a * c) + f.y_axis.scale(b * s)),
      f.y_axis.scale(b * c) - f.x_axis.scale(a * s),
    )
  }
  match edge.parameters() {
    Line(start~, end~) => (start + (end - start).scale(t), end - start)
    Circle(frame~, radius~) => on(frame, radius, radius)
    Ellipse(frame~, radii~) => on(frame, radii.0, radii.1)
    Polyline(points~) => {
      let k = t.floor().to_int().max(0).min(points.length() - 2)
      guard points.get(k) is Some(a) && points.get(k + 1) is Some(b) else {
        raise NotCovered("measuring a face with an edge of one point")
      }
      (a + (b - a).scale(t - k.to_double()), b - a)
    }
    Spline(knots~, points~) =>
      spline_motion(knots, points.map(p => (p, 1.0)), t)
    RationalSpline(knots~, homogeneous~) =>
      spline_motion(
        knots,
        homogeneous.map(h => (@values.vec3(h.x, h.y, h.z), h.w)),
        t,
      )
    SurfaceIntersection(..) =>
      raise NotCovered("measuring a face beside a curve like this")
  }
}

///|
/// `spline_point` and its derivative.
fn spline_motion(
  knots : Array[Double],
  points : Array[(@values.Vec3, Double)],
  t : Double,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let n = points.length()
  let degree = knots.length() - n - 1
  guard degree >= 1 && n > degree else {
    raise NotCovered("measuring a face beside a damaged curve")
  }
  // The derivative's points, from those before each is divided by its weight.
  let plain = points.map(p => (p.0, 1.0))
  let weights = points.map(p => (@values.vec3(p.1, 0.0, 0.0), 1.0))
  let steps = (from : Array[(@values.Vec3, Double)]) => {
    Array::makei(n - 1, i => {
      let width = knots[i + degree + 1] - knots[i + 1]
      let k = if width > 0.0 { degree.to_double() / width } else { 0.0 }
      ((from[i + 1].0 - from[i].0).scale(k), 1.0)
    })
  }
  let inner = knots[1:knots.length() - 1].to_owned()
  let slope = (from : Array[(@values.Vec3, Double)]) => {
    if degree == 1 {
      let mut span = 0
      while span + 1 < n - 1 && inner[span + 1] <= t {
        span += 1
      }
      steps(from)[span].0
    } else {
      spline_point(inner, steps(from), t)
    }
  }
  let p = spline_point(knots, plain, t)
  let w = spline_point(knots, weights, t).x
  if !(w > 0.0) {
    raise NotCovered("measuring a face beside a damaged curve")
  }
  let at = p.scale(1.0 / w)
  (at, (slope(plain) - at.scale(slope(weights).x)).scale(1.0 / w))
}

///|
/// The middle of a flat face: that of its area.
fn flat_middle(
  brep : @brep.Brep,
  faces : Array[Int32],
) -> @values.Vec3 raise Failure {
  guard brep.faces.get(faces[0]) is Some(first) &&
    flat_side(first.surface) is Some((origin, normal)) else {
    raise NotCovered("the middle of a face that is not flat")
  }
  let x = @geom.Vec3Geom::any_perp(normal)
  let y = normal.cross(x)
  let mut area = 0.0
  let mut mx = 0.0
  let mut my = 0.0
  for f in faces {
    guard brep.faces.get(f) is Some(face) else { continue }
    for l in face.loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        guard brep.edges.get(u.edge) is Some(edge) else { continue }
        let sign = if u.forward { 1.0 } else { -1.0 }
        let (spans, steps) = smooth_spans(edge)
        for k in 1..<spans.length() {
          let width = (spans[k] - spans[k - 1]) / steps.to_double()
          for s in 0..<steps {
            let from = spans[k - 1] + width * s.to_double()
            for g in gauss_8 {
              for half in [-1.0, 1.0] {
                let t = from + width * 0.5 * (1.0 + half * g.0)
                let (p, d) = curve_motion(edge, t)
                let (a, b) = ((p - origin).dot(x), (p - origin).dot(y))
                let w = sign * width * 0.5 * g.1
                let (da, db) = (d.dot(x), d.dot(y))
                area += w * (a * db - b * da) * 0.5
                mx += w * a * a * db * 0.5
                my -= w * b * b * da * 0.5
              }
            }
          }
        }
      }
    }
  }
  if !(area.abs() > 0.0) {
    raise Invalid(
      "this face has no centre to scale about: pick a flat or round face, a vertex or a point",
    )
  }
  origin + (x.scale(mx / area) + y.scale(my / area))
}

///|
/// Adds to `spots` where an edge is farthest along `d` and `-d`: its ends and where it turns
/// back.
fn turning_points(
  edge : @brep.Edge,
  d : @values.Vec3,
  add : (@values.Vec3) -> Unit,
) -> Unit raise Failure {
  let (spans, steps) = smooth_spans(edge)
  let steps = if edge.curve is Line(..) { 1 } else { steps * 4 }
  for k in 1..<spans.length() {
    let width = (spans[k] - spans[k - 1]) / steps.to_double()
    let mut before = None
    for s in 0..<=steps {
      let t = spans[k - 1] + width * s.to_double()
      let (p, v) = curve_motion(edge, t)
      add(p)
      let v = v.dot(d)
      if before is Some((from, was)) && was * v < 0.0 {
        let mut lo = from
        let mut hi = t
        for _ in 0..<60 {
          let mid = (lo + hi) * 0.5
          if curve_motion(edge, mid).1.dot(d) * was > 0.0 {
            lo = mid
          } else {
            hi = mid
          }
        }
        add(curve_motion(edge, (lo + hi) * 0.5).0)
      }
      before = Some((t, v))
    }
  }
}

///|
/// The control points of an edge that is a spline: it lies within their hull.
fn edge_hull(e : @brep.Edge) -> Array[@values.Vec3]? {
  match e.nurbs.unwrap_or(e.curve) {
    Spline(points~, ..) => Some(points)
    RationalSpline(homogeneous~, ..) if homogeneous.all(h => h.w > 0.0) =>
      Some(homogeneous.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)))
    _ => None
  }
}

///|
/// A face with straight lines from side to side of its surface, as the flanks of a thread: each
/// ends on the face's edges, so the face reaches no farther than they do.
fn is_straight_across(f : @brep.Face) -> Bool {
  match f.nurbs.unwrap_or(f.surface) {
    Spline(points~, ..) =>
      points.length() == 2 || points.all(row => row.length() == 2)
    RationalSpline(homogeneous~, ..) =>
      (homogeneous.length() == 2 || homogeneous.all(row => row.length() == 2)) &&
      homogeneous.all(row => row.all(h => h.w > 0.0))
    _ => false
  }
}

///|
/// The torus of a blend rolled round an axis, by its definition: its centre, its axis and its two
/// radii (`torus_of` of the dress package).
fn blend_torus(
  definition : Json,
) -> (@values.Vec3, @values.Vec3, Double, Double)? {
  let vec = (json : Json?) => {
    guard json is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
      return None
    }
    Some(@values.vec3(x, y, z))
  }
  guard definition is Object(whole) &&
    whole.get("exact_round") is Some(Object(d)) &&
    d.get("net_kind") is Some(String("Torus")) &&
    d.get("radius") is Some(Number(minor, ..)) &&
    d.get("inputs") is Some(Object(inputs)) &&
    vec(inputs.get("centre")) is Some(ball) &&
    d.get("supports") is Some(Array(supports)) else {
    return None
  }
  for s in supports {
    if s is Object(s) &&
      s.get("Nurbs") is Some(Object(s)) &&
      s.get("revolution") is Some(Object(r)) {
      guard vec(r.get("x_axis")) is Some(x) &&
        vec(r.get("y_axis")) is Some(y) &&
        vec(r.get("origin")) is Some(origin) &&
        x.cross(y).normalized() is Some(axis) else {
        return None
      }
      let centre = origin + axis.scale((ball - origin).dot(axis))
      return Some((centre, axis, (ball - centre).len(), minor))
    }
  }
  None
}

///|
/// The points of a ring that reach farthest along each axis, `x` one of its radial directions.
fn ring_spots(
  centre : @values.Vec3,
  z : @values.Vec3,
  x : @values.Vec3,
  major : Double,
  minor : Double,
) -> Array[@values.Vec3] {
  let spots = []
  for d in [@values.vec3_x, @values.vec3_y, @values.vec3_z] {
    let flat = d - z.scale(d.dot(z))
    let out = if flat.len() < 1.0e-9 {
      // As far all the way round: no edge getting there, all of that ring is on the face or none.
      [x]
    } else {
      let out = flat.scale(1.0 / flat.len())
      [out, -out]
    }
    for o in out {
      let ring = centre + o.scale(major)
      spots.push(ring + d.scale(minor))
      spots.push(ring - d.scale(minor))
    }
  }
  spots
}

///|
fn perpendicular(z : @values.Vec3) -> @values.Vec3? {
  z
  .cross(if z.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y })
  .normalized()
}

///|
/// A piece of a free surface without knots inside: its lines of control points, and where it is.
priv struct NetPiece {
  net : Array[Array[@geom.HPoint]]
  u : (Double, Double)
  v : (Double, Double)
}

///|
/// Lines of control points at the knots `knots`, cut at every knot inside: the pieces along the
/// lines with their ranges, `None` for knots that don't fit.
fn cut_at_knots(
  knots : Array[Double],
  net : Array[Array[@geom.HPoint]],
) -> Array[(Array[Array[@geom.HPoint]], (Double, Double))]? {
  let n = net.get(0).map_or(0, row => row.length())
  let p = knots.length() - n - 1
  guard p >= 1 && p <= 32 && n > p && net.all(row => row.length() == n) else {
    return None
  }
  let (from, to) = (knots[p], knots[n])
  let mut knots = knots
  let mut net = net
  let inside : Array[Double] = []
  for k in knots {
    if k > from && k < to && inside.last() != Some(k) {
      inside.push(k)
    }
  }
  for x in [from, ..inside, to] {
    let had = knots.iter().filter(k => k == x).count()
    for _ in had..<p {
      let mut wider = knots
      let rows = []
      for row in net {
        let (k, r) = @nurbs.insert_knot(p, knots, row, x) catch {
          _ => return None
        }
        wider = k
        rows.push(r)
      }
      knots = wider
      net = rows
    }
  }
  let out = []
  let mut low = from
  for high in [..inside, to] {
    let at = knots.iter().filter(k => k <= low).count() - 1 - p
    guard net.all(row => at >= 0 && at + p < row.length()) else { return None }
    out.push((net.map(row => row[at:at + p + 1].to_owned()), (low, high)))
    low = high
  }
  Some(out)
}

///|
fn[T] transposed(rows : Array[Array[T]]) -> Array[Array[T]] {
  Array::makei(rows.get(0).map_or(0, row => row.length()), j => {
    rows.filter_map(row => row.get(j))
  })
}

///|
/// Whether a free face lies in a box: a piece of its surface that has control points outside it
/// is halved until it has none, or is too small to tell.
fn net_within(f : @brep.Face, box : Box) -> Bool {
  let (u_knots, v_knots, net) = match f.surface {
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(row => {
          row.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint))
        }),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    _ => return false
  }
  let slack = 1.0e-8 * (1.0 + (box.hi - box.lo).len())
  let inside = (h : @geom.HPoint) => {
    h.w > 0.0 &&
    h.x / h.w >= box.lo.x - slack &&
    h.y / h.w >= box.lo.y - slack &&
    h.z / h.w >= box.lo.z - slack &&
    h.x / h.w <= box.hi.x + slack &&
    h.y / h.w <= box.hi.y + slack &&
    h.z / h.w <= box.hi.z + slack
  }
  if net.all(row => row.all(inside)) {
    return true
  }
  let todo : Array[NetPiece] = []
  guard cut_at_knots(v_knots, net) is Some(strips) else { return false }
  for strip in strips {
    let (net, v) = strip
    guard cut_at_knots(u_knots, transposed(net)) is Some(pieces) else {
      return false
    }
    for piece in pieces {
      todo.push({ net: transposed(piece.0), u: piece.1, v, })
    }
  }
  // Only the part of the surface the face may be on counts.
  let ((u0, u1), (v0, v1)) = f.domain
  let mut left = 20000
  while todo.pop() is Some(piece) {
    if piece.u.1 < u0 ||
      piece.u.0 > u1 ||
      piece.v.1 < v0 ||
      piece.v.0 > v1 ||
      piece.net.all(row => row.all(inside)) {
      continue
    }
    left -= 1
    if left == 0 {
      return false
    }
    let halves = (net : Array[Array[@geom.HPoint]]) => {
      let (a, b) = ([], [])
      for row in net {
        let (l, r) = @geom.bezier_split(row, 0.5)
        a.push(l)
        b.push(r)
      }
      (a, b)
    }
    let mu = 0.5 * (piece.u.0 + piece.u.1)
    let mv = 0.5 * (piece.v.0 + piece.v.1)
    let (low, high) = halves(piece.net)
    for side in [(low, (piece.v.0, mv)), (high, (mv, piece.v.1))] {
      let (a, b) = halves(transposed(side.0))
      todo.push({ net: transposed(a), u: (piece.u.0, mu), v: side.1, })
      todo.push({ net: transposed(b), u: (mu, piece.u.1), v: side.1, })
    }
  }
  true
}

///|
/// The box of a body, as tight as it is.
fn exact_box(brep : @brep.Brep) -> Box raise Failure {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let add = (p : @values.Vec3) => {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let axes = [
    @values.vec3(1.0, 0.0, 0.0),
    @values.vec3(0.0, 1.0, 0.0),
    @values.vec3(0.0, 0.0, 1.0),
  ]
  for v in brep.vertices {
    add(v.point)
  }
  // The splines last: one whose points lie within the box along an axis is no search along it.
  let splines = []
  for e in brep.edges {
    match edge_hull(e) {
      Some(hull) => splines.push((e, hull))
      None =>
        for d in axes {
          turning_points(e, d, add)
        }
    }
  }
  for pair in splines {
    let (e, hull) = pair
    for d in axes {
      let (from, to) = (lo.dot(d), hi.dot(d))
      if !hull.all(p => p.dot(d) >= from && p.dot(d) <= to) {
        turning_points(e, d, add)
      }
    }
  }
  // Flat, round and pointed faces reach no farther than their edges. Where the others face
  // along an axis they may.
  let reached = (box : Box, p : @values.Vec3) => {
    p.x >= box.lo.x &&
    p.y >= box.lo.y &&
    p.z >= box.lo.z &&
    p.x <= box.hi.x &&
    p.y <= box.hi.y &&
    p.z <= box.hi.z
  }
  let free = (f : @brep.Face) => {
    f.surface is (Spline(..) | RationalSpline(..)) &&
    flat_side(f.surface) is None
  }
  let order = Array::makei(brep.faces.length(), i => i)
  let order = [
    ..order.filter(i => !free(brep.faces[i])),
    ..order.filter(i => free(brep.faces[i])),
  ]
  for i in order {
    let f = brep.faces[i]
    let spots = []
    if flat_side(f.surface) is Some(_) || is_straight_across(f) {
      continue
    }
    match f.surface {
      Cylinder(..) | Cone(..) => ()
      Sphere(frame={ origin: center, .. }, radius~)
      | BallPatch(center~, radius~) =>
        for d in axes {
          spots.push(center + d.scale(radius))
          spots.push(center - d.scale(radius))
        }
      Torus(frame~, major_radius~, minor_radius~, ..) => {
        guard @geom.directed_unit(frame.x_axis.cross(frame.y_axis)) is Some(z) else {
          raise NotCovered("the box of a damaged torus")
        }
        spots.append(
          ring_spots(frame.origin, z, frame.x_axis, major_radius, minor_radius),
        )
      }
      Blend(definition~) => {
        guard blend_torus(definition) is Some((centre, z, major, minor)) &&
          perpendicular(z) is Some(x) else {
          raise NotCovered("the box of a body with a face like this")
        }
        spots.append(ring_spots(centre, z, x, major, minor))
      }
      Spline(..) | RationalSpline(..) =>
        if !net_within(f, { lo, hi, }) {
          raise NotCovered("the box of a body with a face like this")
        }
      _ => raise NotCovered("the box of a body with a face like this")
    }
    for p in spots {
      if !reached({ lo, hi, }, p) &&
        face_distances(brep, p).get(i) is Some(far) &&
        far <= 1.0e-7 * (1.0 + p.len()) {
        add(p)
      }
    }
  }
  { lo, hi, }
}
