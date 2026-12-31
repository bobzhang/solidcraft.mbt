// New in this port, not ported: an edge a boolean left in two pieces, made whole before it is
// blended, so that it gets one blend as in the original.

///|
/// A curve's knots and control points over its interval, by the other way round where `back`.
fn stretch(
  knots : Array[Double],
  net : Array[@geom.HPoint],
  interval : (Double, Double),
  back : Bool,
) -> (Array[Double], Array[@geom.HPoint]) raise DressError {
  let (knots, net) = clipped_net(knots, net, interval.0, interval.1)
  if back {
    (knots.rev().map(k => -k), net.rev())
  } else {
    (knots, net)
  }
}

///|
/// The second curve after the first, its parameter running on; none where they don't meet or are
/// of other degrees.
fn appended(
  a : (Array[Double], Array[@geom.HPoint]),
  b : (Array[Double], Array[@geom.HPoint]),
) -> (Array[Double], Array[@geom.HPoint])? raise DressError {
  let degree = a.0.length() - a.1.length() - 1
  guard degree >= 1 && b.0.length() - b.1.length() - 1 == degree else {
    return None
  }
  let p = at(a.1, a.1.length() - 1)
  let q = at(b.1, 0)
  guard p.w > 0.0 && q.w > 0.0 else { return None }
  let gap = v3(
    p.x / p.w - q.x / q.w,
    p.y / p.w - q.y / q.w,
    p.z / p.w - q.z / q.w,
  )
  guard gap.len() < 1.0e-7 else { return None }
  let end = at(a.0, a.0.length() - 1)
  let on = end - at(b.0, 0)
  let scale = p.w / q.w
  let knots = a.0[:a.0.length() - 1].to_owned()
  for i in (degree + 1)..<b.0.length() {
    knots.push(at(b.0, i) + on)
  }
  let net = a.1.copy()
  for i in 1..<b.1.length() {
    let h = at(b.1, i)
    net.push({ x: h.x * scale, y: h.y * scale, z: h.z * scale, w: h.w * scale, })
  }
  Some((knots, net))
}

///|
fn curve_net(curve : @brep.Curve) -> (Array[Double], Array[@geom.HPoint])? {
  match curve {
    RationalSpline(knots~, homogeneous~) => Some((knots, homogeneous))
    Spline(knots~, points~) => Some((knots, points.map(p => weighted(p, 1.0))))
    _ => None
  }
}

///|
fn curve2_net(curve : @brep.Curve2) -> (Array[Double], Array[@geom.HPoint]) {
  match curve {
    RationalSpline(knots~, homogeneous~) =>
      (knots, homogeneous.map(h => { x: h.x, y: h.y, z: 0.0, w: h.z, }))
    Spline(knots~, points~) =>
      (knots, points.map(p => { x: p.x, y: p.y, z: 0.0, w: 1.0, }))
  }
}

///|
/// The run with its edges that are pieces of one curve, between the same two faces and nothing else at
/// the vertex between them, made one each. Those of another make stay as they are.
fn Draft::made_whole(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
) -> Array[(Int32, Int32, Cut)] raise DressError {
  let left = run.copy()
  let mut i = 0
  while left.get(i) is Some(c) {
    let mut found : Int32? = None
    for j in (i + 1)..<left.length() {
      if same_cut(c.2, at(left, j).2) && self.append_edge(c.1, at(left, j).1) {
        found = Some(j)
        break
      }
    }
    match found {
      Some(j) => ignore(left.remove(j))
      None => i += 1
    }
  }
  left
}

///|
/// Makes the edge `a` go on over the edge `b`, which is then in no loop; false, and nothing
/// changed, where it can't. With `about` two arcs of one circle that meet at that vertex, though
/// each may be written from another start; they may be the whole of it.
fn Draft::append_edge(
  self : Draft,
  a : Int32,
  b : Int32,
  about? : Int32,
) -> Bool raise DressError {
  let e = at(self.edges, a)
  let f = at(self.edges, b)
  guard a != b && e.ends.0 != e.ends.1 && f.ends.0 != f.ends.1 else {
    return false
  }
  let faces = self.edge_faces(a)
  let its = self.edge_faces(b)
  guard faces.0 != faces.1 && (faces == its || faces == (its.1, its.0)) else {
    return false
  }
  // the vertex they share, one alone
  let v = match (e.ends, f.ends) {
    ((p, q), (r, s)) if about is Some(v) => {
      guard (p == v || q == v) && (r == v || s == v) else { return false }
      v
    }
    ((p, q), (r, s)) if (p == r && q == s) || (p == s && q == r) => return false
    ((_, q), (r, s)) if q == r || q == s => q
    ((p, _), (r, s)) if p == r || p == s => p
    _ => return false
  }
  for g in [faces.0, faces.1] {
    for l in at(self.faces, g).loops {
      for q in l {
        let ends = at(self.edges, q.edge).ends
        if (ends.0 == v || ends.1 == v) && q.edge != a && q.edge != b {
          return false
        }
      }
    }
  }
  guard self.turn_at(a, b, v) < 1.0e-6 else { return false }
  // the first by the way that ends at the vertex, the second by the one that starts there
  let back = (e.ends.0 == v, f.ends.1 == v)
  guard curve_net(e.nurbs.unwrap_or(e.curve)) is Some(one) &&
    curve_net(f.nurbs.unwrap_or(f.curve)) is Some(two) else {
    return false
  }
  // one curve that runs over its own seam; two curves that only meet stay two, as beside a sliver
  guard e.curve == f.curve || (about is Some(_) && one_circle(e.curve, f.curve)) else {
    return false
  }
  let joined = (
    one : (Array[Double], Array[@geom.HPoint]),
    two : (Array[Double], Array[@geom.HPoint]),
  ) => {
    let (one, two) = if about is Some(_) {
      (as_high_as(one, two), as_high_as(two, one))
    } else {
      (one, two)
    }
    appended(
      stretch(one.0, one.1, e.interval, back.0),
      stretch(two.0, two.1, f.interval, back.1),
    )
  }
  guard joined(one, two) is Some((knots, net)) else { return false }
  let changed : Array[(Int32, DFace)] = []
  for g in [faces.0, faces.1] {
    let face = at(self.faces, g)
    let mut same : (DUse, DUse)? = None
    let uses = []
    for l in face.loops {
      for q in l {
        if q.edge == a || q.edge == b {
          uses.push(q)
        }
      }
    }
    if uses is [p, q] {
      same = Some(if p.edge == a { (p, q) } else { (q, p) })
    }
    guard same is Some((p, q)) && p.edge == a && q.edge == b else {
      return false
    }
    guard joined(curve2_net(p.pcurve), curve2_net(q.pcurve))
      is Some((knots, net)) else {
      return false
    }
    let pcurve : @brep.Curve2 = RationalSpline(
      knots~,
      homogeneous=net.map(h => v3(h.x, h.y, h.w)),
    )
    let loops = face.loops.map(l => {
      let out = []
      for u in l {
        if u.edge == a {
          out.push({ edge: a, forward: u.forward != back.0, pcurve, })
        } else if u.edge != b {
          out.push(u)
        }
      }
      out
    })
    changed.push((g, { ..face, loops, }))
  }
  let start = if back.0 { e.ends.1 } else { e.ends.0 }
  let end = if back.1 { f.ends.0 } else { f.ends.1 }
  let joined : @brep.Curve = RationalSpline(knots~, homogeneous=net)
  let mut curve = joined
  let mut nurbs = None
  if about is Some(_) && e.curve is Circle(frame~, radius~) {
    let z = unit_of(frame.x_axis.cross(frame.y_axis))
    let out = at(self.vertices, start).point - frame.origin
    // (in the circle's own plane, which the vertex is in to its tolerance)
    let x = unit_of(out - z.scale(out.dot(z)))
    let ahead = curve_at(joined, at(knots, 0)).1
    let across = z.cross(x)
    let y = if across.dot(ahead) < 0.0 { -across } else { across }
    curve = Circle(
      frame={ origin: frame.origin, x_axis: x, y_axis: y, },
      radius~,
    )
    nurbs = Some(joined)
  }
  self.edges[a] = {
    curve,
    nurbs,
    interval: (at(knots, 0), at(knots, knots.length() - 1)),
    ends: (start, end),
    tolerance: fmax(e.tolerance, f.tolerance),
  }
  for c in changed {
    self.faces[c.0] = c.1
  }
  true
}

///|
/// Whether two circles are one, by whatever start and way round.
fn one_circle(a : @brep.Curve, b : @brep.Curve) -> Bool {
  guard a is Circle(frame=f, radius=r) && b is Circle(frame=g, radius=s) else {
    return false
  }
  let near = 1.0e-9 * (1.0 + r.abs())
  let axis = f.x_axis.cross(f.y_axis)
  (r - s).abs() < near &&
  (f.origin - g.origin).len() < near &&
  axis.cross(g.x_axis.cross(g.y_axis)).len() < 1.0e-9
}

///|
/// A straight piece of degree one written in the degree of `other`, the same at every parameter;
/// any other curve as it is.
fn as_high_as(
  line : (Array[Double], Array[@geom.HPoint]),
  other : (Array[Double], Array[@geom.HPoint]),
) -> (Array[Double], Array[@geom.HPoint]) {
  let degree = other.0.length() - other.1.length() - 1
  guard line is ([a, b, c, d], [p, q]) &&
    a == b &&
    c == d &&
    p.w == q.w &&
    degree > 1 else {
    return line
  }
  let net = Array::makei(degree + 1, i => {
    let t = i.to_double() / degree.to_double()
    let on = (x : Double, y : Double) => x + (y - x) * t
    let h : @geom.HPoint = {
      x: on(p.x, q.x),
      y: on(p.y, q.y),
      z: on(p.z, q.z),
      w: p.w,
    }
    h
  })
  (Array::makei(2 * (degree + 1), i => if i <= degree { a } else { c }), net)
}
