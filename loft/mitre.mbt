// New in this port, for what the original gets by cutting each straight run of a sweep with
// its corners' mitre planes and joining the runs (crates/kernel-solidcore/src/smlib_sweeps.rs,
// `cornered` and `mitre_cutter`): the walls along a line are built to end in those planes, each
// point of the profile going straight on to them.

///|
/// The affine map that moves a point along the unit direction `d` onto the joint's plane.
priv struct Onto {
  d : @values.Vec3
  joint : Passing
}

///|
fn Onto::point(self : Onto, p : @values.Vec3) -> @values.Vec3 {
  p + self.d.scale(ahead(Some(self.joint), p, self.d))
}

///|
fn Onto::weighted(self : Onto, h : @geom.HPoint) -> @geom.HPoint {
  let p = self.point(v3(h.x / h.w, h.y / h.w, h.z / h.w))
  h_at(p, h.w)
}

///|
/// A circle square to `d`, moved onto the plane: an ellipse, or a circle where the plane is
/// square to `d` to rounding.
fn Onto::circle(
  self : Onto,
  frame : @brep.Frame,
  radius : Double,
) -> @brep.Curve raise LoftError {
  let n = self.joint.normal
  let origin = self.point(frame.origin)
  // on the plane, the way `x_axis` and `y_axis` go
  let flat = (v : @values.Vec3) => v - self.d.scale(v.dot(n) / self.d.dot(n))
  let (x, y) = (flat(frame.x_axis), flat(frame.y_axis))
  let up = if x.cross(y).dot(n) >= 0.0 { n } else { -n }
  let cosine = self.d.dot(n).abs()
  if 1.0 - cosine <= 1.0e-12 {
    guard unit3(x) is Some(x) else { raise Failed("a rim without a radius") }
    return Circle(frame={ origin, x_axis: x, y_axis: up.cross(x), }, radius~)
  }
  guard unit3(self.d.cross(n)) is Some(narrow) else {
    raise Failed("a rim without a radius")
  }
  let wide = narrow.cross(up)
  Ellipse(
    frame={ origin, x_axis: wide, y_axis: up.cross(wide), },
    radii=(radius / cosine, radius),
  )
}

///|
/// The curve moved onto the plane, at the pace it had.
fn Onto::curve(self : Onto, c : @brep.Curve) -> @brep.Curve raise LoftError {
  match c {
    Line(start~, end~) => Line(start=self.point(start), end=self.point(end))
    Circle(frame~, radius~) => self.circle(frame, radius)
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => self.point(p)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(knots~, homogeneous=homogeneous.map(h => self.weighted(h)))
    _ => raise Failed("a rim of an unexpected kind")
  }
}

///|
/// An edge's (u, v) curve on the plane through `origin` with the axes `x` and `y`.
fn dropped(
  e : @brep.Edge,
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @brep.Curve2 raise LoftError {
  let c = edge_curve(e)
  // the edge's own stretch of its curve
  let (knots, points) = if c.degree >= 0 &&
    c.knots.get(c.degree) == Some(e.interval.0) &&
    c.knots.get(c.points.length()) == Some(e.interval.1) {
    (c.knots, c.points)
  } else {
    @nurbs.segment(c.degree, c.knots, c.points, e.interval.0, e.interval.1) catch {
      e => raise Failed("an edge's stretch of its curve: \{e}")
    }
  }
  let (xx, yy) = (x.dot(x), y.dot(y))
  let foot = (h : @geom.HPoint) => {
    let p = v3(h.x / h.w, h.y / h.w, h.z / h.w) - origin
    v2(p.dot(x) / xx, p.dot(y) / yy)
  }
  if points.iter().all(h => h.w == 1.0) {
    Spline(knots~, points=points.map(foot))
  } else {
    RationalSpline(
      knots~,
      homogeneous=points.map(h => {
        let p = foot(h)
        v3(p.x * h.w, p.y * h.w, h.w)
      }),
    )
  }
}

///|
/// The box of (u, v) curves' control points.
fn covered(
  curves : Array[@brep.Curve2],
) -> ((Double, Double), (Double, Double)) {
  let mut u = (@double.infinity, @double.neg_infinity)
  let mut v = u
  let add = (x : Double, y : Double) => {
    u = (fmin(u.0, x), fmax(u.1, x))
    v = (fmin(v.0, y), fmax(v.1, y))
  }
  for c in curves {
    match c {
      Spline(points~, ..) =>
        for p in points {
          add(p.x, p.y)
        }
      RationalSpline(homogeneous~, ..) =>
        for p in homogeneous {
          add(p.x / p.z, p.y / p.z)
        }
    }
  }
  (u, v)
}

///|
/// Whether the joint's plane is square to `d` to rounding.
fn is_square(joint : Passing?, d : @values.Vec3) -> Bool {
  match joint {
    None => true
    Some(j) => j.normal.cross(d).len() <= 1.0e-13
  }
}

///|
/// The walls along the line `g`, a right prism, made to end in the planes of the joints before
/// and after it. The caps there are left as they were: such ends are open.
fn Part::mitred(
  self : Part,
  g : Leg,
  before : Passing?,
  after : Passing?,
) -> Part raise LoftError {
  let d = g.leaving
  if is_square(before, d) && is_square(after, d) {
    return self
  }
  let onto = (j : Passing?) => {
    match j {
      Some(joint) if !is_square(j, d) => {
        let m : Onto = { d, joint, }
        Some(m)
      }
      _ => None
    }
  }
  let (low, high) = (onto(before), onto(after))
  let map_at = (p : @values.Vec3) => {
    if (p - g.start).dot(d) < 0.5 * g.length {
      low
    } else {
      high
    }
  }
  let b = self.brep
  let vertices = b.vertices.map(v => {
    match map_at(v.point) {
      Some(m) => { ..v, point: m.point(v.point), }
      None => v
    }
  })
  // an edge along the line has an end on either side of its middle
  let far = (v : Int32) => {
    (at(b.vertices, v).point - g.start).dot(d) >= 0.5 * g.length
  }
  let rim = b.edges.map(e => far(e.vertices.0) == far(e.vertices.1))
  let edges : Array[@brep.Edge] = []
  for i, e in b.edges {
    if rim[i] {
      let on = at(b.vertices, e.vertices.0).point
      edges.push(
        match map_at(on) {
          Some(m) => {
            let nurbs = match e.nurbs {
              Some(c) => Some(m.curve(c))
              None => None
            }
            { ..e, curve: m.curve(e.curve), nurbs, }
          }
          None => e
        },
      )
    } else {
      guard e.curve is (Line(..) | Spline(points=[_, _], ..)) else {
        raise Failed("a straight stretch with a bent edge along it")
      }
      let (v, w) = e.vertices
      edges.push({
        ..e,
        curve: Line(start=at(vertices, v).point, end=at(vertices, w).point),
        nurbs: None,
        interval: (0.0, 1.0),
      })
    }
  }
  let net = (s : @brep.Surface) => {
    match s {
      Spline(u_knots~, v_knots~, points~) =>
        @brep.Surface::Spline(
          u_knots~,
          v_knots~,
          points=points.map(row => {
            row.map(p => {
              match map_at(p) {
                Some(m) => m.point(p)
                None => p
              }
            })
          }),
        )
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        @brep.Surface::RationalSpline(
          u_knots~,
          v_knots~,
          homogeneous=homogeneous.map(row => {
            row.map(h => {
              match map_at(v3(h.x / h.w, h.y / h.w, h.z / h.w)) {
                Some(m) => m.weighted(h)
                None => h
              }
            })
          }),
        )
      _ => raise Failed("a straight wall of an unexpected kind")
    }
  }
  let faces : Array[@brep.Face] = []
  for k, f in b.faces {
    if self.origins.get(k) is Some(StartCap | EndCap) {
      faces.push(f)
      continue
    }
    if f.surface is Plane(origin~, u_axis~, v_axis~) {
      let curves = []
      let loops : Array[@brep.Loop] = []
      for l in f.loops {
        guard l is Edges(edges=items) else {
          raise Failed("a sweep's stretch closes in a point")
        }
        let row : Array[@brep.OrientedEdge] = []
        for u in items {
          let pcurve = dropped(at(edges, u.edge), origin, u_axis, v_axis)
          curves.push(pcurve)
          row.push({ ..u, pcurve, })
        }
        loops.push(Edges(edges=row))
      }
      faces.push({ ..f, domain: covered(curves), loops, })
      continue
    }
    let loops : Array[@brep.Loop] = []
    for l in f.loops {
      guard l is Edges(edges=items) else {
        raise Failed("a sweep's stretch closes in a point")
      }
      let row : Array[@brep.OrientedEdge] = []
      for u in items {
        let (was, now) = (at(b.edges, u.edge), at(edges, u.edge))
        row.push({
          ..u,
          pcurve: repaced(u.pcurve, was.interval, now.interval, true),
        })
      }
      loops.push(Edges(edges=row))
    }
    faces.push(
      match f.nurbs {
        Some(s) => { ..f, nurbs: Some(net(s)), loops, }
        None => { ..f, surface: net(f.surface), loops, }
      },
    )
  }
  { brep: { ..b, vertices, edges, faces, }, origins: self.origins, }
}

///|
/// The frame of a plane's record.
fn flat_frame(
  f : @brep.Face,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)? {
  guard f.surface is Plane(origin~, u_axis~, v_axis~) &&
    unit3(u_axis.cross(v_axis)) is Some(n) else {
    return None
  }
  Some((origin, u_axis, v_axis, n))
}

///|
/// A flat face with its plane as a net of four points over the same (u, v): the same surface,
/// but one of its own to whoever counts the faces on one plane as one.
fn as_net(f : @brep.Face) -> @brep.Face {
  guard f.surface is Plane(origin~, u_axis~, v_axis~) else { return f }
  let (u, v) = f.domain
  guard u.0 < u.1 && v.0 < v.1 else { return f }
  let point = (s : Double, t : Double) => {
    origin + u_axis.scale(s) + v_axis.scale(t)
  }
  {
    ..f,
    surface: Spline(
      u_knots=[u.0, u.0, u.1, u.1],
      v_knots=[v.0, v.0, v.1, v.1],
      points=[
        [point(u.0, v.0), point(u.0, v.1)],
        [point(u.1, v.0), point(u.1, v.1)],
      ],
    ),
  }
}

///|
/// The walls with those that lie in one plane on both sides of a corner made one, as the
/// original's union makes them: `folds` are the edges in the corners' mitres. An edge of `beside` goes where the
/// walls on both sides of it have become one over a mitre.
fn flattened(
  edges : Array[@brep.Edge],
  walls : Array[(@brep.Face, Bool, FaceOrigin)],
  folds : Array[Int32],
  own : Array[Bool],
  beside~ : Array[Int32] = [],
) -> Array[(@brep.Face, Bool, FaceOrigin)] raise LoftError {
  let alone = (i : Int32) => {
    let w = walls[i]
    if at(own, i) {
      (as_net(w.0), w.1, w.2)
    } else {
      w
    }
  }
  if folds.is_empty() {
    return walls.mapi((i, _) => alone(i))
  }
  let on : Array[Array[Int32]] = edges.map(_ => [])
  for i, w in walls {
    for l in w.0.loops {
      if l is Edges(edges=items) {
        for u in items {
          at(on, u.edge).push(i)
        }
      }
    }
  }
  let up = Array::makei(walls.length(), i => i)
  let root = (i : Int32) => {
    let mut i = i
    while up[i] != i {
      i = up[i]
    }
    i
  }
  let gone = Array::make(edges.length(), false)
  for e in folds {
    guard at(on, e) is [i, j] &&
      i != j &&
      flat_frame(walls[i].0) is Some((o, _, _, n)) &&
      flat_frame(walls[j].0) is Some((p, _, _, m)) else {
      continue
    }
    if n.cross(m).len() > 1.0e-9 || (p - o).dot(n).abs() > 1.0e-7 {
      continue
    }
    gone[e] = true
    let (x, y) = (root(i), root(j))
    if x < y {
      up[y] = x
    } else {
      up[x] = y
    }
  }
  for e in beside {
    if at(on, e) is [i, j] && root(i) == root(j) {
      gone[e] = true
    }
  }
  let out = []
  for i, w in walls {
    if root(i) != i {
      continue
    }
    let group = []
    for j in i..<walls.length() {
      if root(j) == i {
        group.push(walls[j])
      }
    }
    if group.length() == 1 {
      out.push(alone(i))
      continue
    }
    // of the sides of the profile the one that stands for the most of them is known to be
    let mut origin = w.2
    let mut most = 0
    for g in group {
      if g.2 is Side(segments~, ..) {
        let n = segments.fold(init=0, (n, s) => n + s.length())
        if n > most {
          most = n
          origin = g.2
        }
      } else if most == 0 {
        most = 1
        origin = g.2
      }
    }
    out.push((flat_face(edges, group, gone), w.1, origin))
  }
  out
}

///|
/// The faces of `group`, all in one plane, as one on the first's, without the edges `gone`.
fn flat_face(
  edges : Array[@brep.Edge],
  group : Array[(@brep.Face, Bool, FaceOrigin)],
  gone : Array[Bool],
) -> @brep.Face raise LoftError {
  let first = at(group, 0)
  guard flat_frame(first.0) is Some((origin, x, y, n)) else {
    raise Failed("a flat wall without a plane")
  }
  let left : Array[(Int32, Bool)] = []
  for w in group {
    guard flat_frame(w.0) is Some((_, _, _, m)) else {
      raise Failed("a flat wall without a plane")
    }
    let same = n.dot(m) > 0.0
    // out of the material on one side for all
    if (w.1 == first.1) != same {
      raise Unsupported("a sweep that folds flat onto itself at a corner")
    }
    for l in w.0.loops {
      guard l is Edges(edges=items) else {
        raise Failed("a sweep's stretch closes in a point")
      }
      for u in items {
        if !gone[u.edge] {
          left.push((u.edge, u.forward == same))
        }
      }
    }
  }
  let ends = (u : (Int32, Bool)) => {
    let (a, b) = at(edges, u.0).vertices
    if u.1 {
      (a, b)
    } else {
      (b, a)
    }
  }
  let loops : Array[(Double, @brep.Loop)] = []
  let curves = []
  while !left.is_empty() {
    let start = left.remove(0)
    let row = [start]
    let (from, to) = ends(start)
    let mut to = to
    while to != from {
      let mut next = -1
      for k, u in left {
        if ends(u).0 == to {
          if next >= 0 {
            raise Unsupported("a flat wall that touches itself at a corner")
          }
          next = k
        }
      }
      guard next >= 0 else { raise Failed("a flat wall that isn't closed") }
      let u = left.remove(next)
      row.push(u)
      to = ends(u).1
    }
    // the area on the plane, counter-clockwise about its normal, by chords
    let mut area = 0.0
    let items : Array[@brep.OrientedEdge] = []
    for u in row {
      let e = at(edges, u.0)
      let pcurve = dropped(e, origin, x, y)
      curves.push(pcurve)
      items.push({ edge: u.0, forward: u.1, pcurve, })
      let c = edge_curve(e)
      let point = (t : Double) => {
        let t = if u.1 { t } else { 1.0 - t }
        c.eval(e.interval.0 + (e.interval.1 - e.interval.0) * t) - origin
      }
      for k in 0..<16 {
        let (p, q) = (
          point(k.to_double() / 16.0),
          point((k + 1).to_double() / 16.0),
        )
        area = area + p.cross(q).dot(n)
      }
    }
    loops.push((area, Edges(edges=items)))
  }
  let outer = loops.iter().filter(l => l.0 > 0.0).to_array()
  guard outer is [(_, rim)] else {
    raise Unsupported("a flat wall in several parts")
  }
  let holes = loops.iter().filter(l => !(l.0 > 0.0)).map(l => l.1).to_array()
  {
    surface: first.0.surface,
    nurbs: None,
    domain: covered(curves),
    loops: [rim, ..holes],
  }
}
