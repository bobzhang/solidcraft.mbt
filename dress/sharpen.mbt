// New in this port, not ported: the rounds that a wall at least as thick as they are leaves
// nothing of are taken off before the body is moved, so that the cavity has a sharp edge there,
// as SolidCraft's has. The original's engine is solidcore-ops/src/offset.rs ("collapsed" faces).

///|
/// Whether nothing is left of the face when it moves out by `delta`.
fn DFace::dies(self : DFace, delta : Double) -> Bool raise DressError {
  if self.loops.is_empty() || delta == 0.0 {
    return false
  }
  let ((u0, u1), (v0, v1)) = self.domain
  let (p, su, sv) = surface_at(
    self.nurbs.unwrap_or(self.surface),
    0.5 * (u0 + u1),
    0.5 * (v0 + v1),
  )
  let n = su.cross(sv)
  let n = if self.forward { n } else { -n }
  let (away, radius) = match self.surface {
    Plane(..) => return false
    Cylinder(frame~, radius~) => {
      let r = p - frame.origin
      let z = frame.x_axis.cross(frame.y_axis)
      (r - z.scale(r.dot(z)), radius)
    }
    _ =>
      match self.round_shape() {
        Some(Ball(radius~, ..) as s) => (s.away(p), radius)
        Some(Ring(minor~, ..) as s) => (s.away(p), minor)
        _ => return false
      }
  }
  radius + (if n.dot(away) > 0.0 { delta } else { -delta }) <= 1.0e-6
}

///|
/// The body without the rounds and flat strips that die when each face i moves out by
/// `delta[i]`: the faces beside one run on to a sharp edge. Every index is kept; what is gone has no loops and
/// no uses. The body comes back as it is where nothing dies.
fn Draft::sharpened(
  self : Draft,
  delta : Array[Double],
) -> Draft raise DressError {
  let self = self.rims_sharpened(delta)
  let dead : Array[Bool] = []
  for i, f in self.faces {
    dead.push(f.dies(at(delta, i)))
  }
  let flats : Map[Int32, (Int32, Int32)] = Map([])
  for i in 0..<self.faces.length() {
    if self.strip_dies(i, delta) is Some(edges) {
      dead[i] = true
      flats[i] = edges
    }
  }
  guard dead.contains(true) else { return self }
  self.without(dead, flats)
}

///|
/// The two parallel edges of a flat strip between two flat faces that nothing is left of when
/// each face i moves out by `delta[i]`: a bevel narrower than the wall makes room for.
fn Draft::strip_dies(
  self : Draft,
  face : Int32,
  delta : Array[Double],
) -> (Int32, Int32)? raise DressError {
  let f = at(self.faces, face)
  guard f.surface is Plane(..) && f.loops is [[p, q, r, s]] else { return None }
  let (_, n) = self.flat_face(face)
  for pair in [(p.edge, r.edge), (q.edge, s.edge)] {
    let (a, b) = pair
    let (x, y) = (at(self.edges, a), at(self.edges, b))
    guard x.curve is Line(..) && y.curve is Line(..) else { continue }
    let start = at(self.vertices, x.ends.0).point
    let along = unit_of(at(self.vertices, x.ends.1).point - start)
    let end = at(self.vertices, y.ends.0).point
    let run = at(self.vertices, y.ends.1).point - end
    guard run.cross(along).len() < 1.0e-9 * run.len() else { continue }
    // from the first edge to the second, square to them
    let to = end - start
    let to = to - along.scale(to.dot(along))
    let wide = to.len()
    guard wide > 1.0e-9 else { continue }
    let to = to.scale(1.0 / wide)
    // how far an edge moves that way: it stays on the strip's plane and on its neighbour's
    let shift = (e : Int32) => {
      let (g, h) = self.edge_faces(e)
      let other = if g == face { h } else { g }
      guard other != face && at(self.faces, other).surface is Plane(..) else {
        return None
      }
      let (_, m) = self.flat_face(other)
      let lean = m.dot(to)
      guard lean.abs() > 1.0e-6 else { return None }
      Some((at(delta, other) - at(delta, face) * m.dot(n)) / lean)
    }
    guard shift(a) is Some(from) && shift(b) is Some(until) else { continue }
    if wide + until - from <= 1.0e-6 {
      return Some((a, b))
    }
  }
  None
}

///|
/// The body without the faces marked dead, the faces beside them run on to sharp edges:
/// rounds between two smooth joins, and the flat strips of `flats`, each between two edges.
fn Draft::without(
  self : Draft,
  dead : Array[Bool],
  flats : Map[Int32, (Int32, Int32)],
) -> Draft raise DressError {
  let class_ = Array::makei(self.vertices.length(), i => i)
  let root = (v : Int32) => {
    let mut v = v
    while class_[v] != v {
      v = class_[v]
    }
    v
  }
  // the ends of every edge across a dead round come together
  let across = Array::make(self.edges.length(), false)
  let pairs : Array[(Int32, Int32)] = []
  for i, f in self.faces {
    if !at(dead, i) {
      continue
    }
    guard f.loops is [ring] else {
      raise NotCovered("a wall as thick as a round it follows")
    }
    let along : Array[Int32] = []
    for q in ring {
      let e = at(self.edges, q.edge)
      let runs = match f.surface {
        Plane(..) =>
          match flats.get(i) {
            Some((a, b)) => q.edge == a || q.edge == b
            None => false
          }
        Cylinder(..) =>
          match e.nurbs.unwrap_or(e.curve) {
            Line(..) | Spline(_) => true
            _ => false
          }
        _ =>
          match f.round_shape() {
            Some(Ring(center~, axis~, ..)) => {
              let curve = e.nurbs.unwrap_or(e.curve)
              let (a, _) = curve_at(curve, e.interval.0)
              let (m, _) = curve_at(curve, 0.5 * (e.interval.0 + e.interval.1))
              let far = (p : @values.Vec3) => {
                let r = p - center
                let up = r.dot(axis)
                (up, (r - axis.scale(up)).len())
              }
              let (h, r) = far(a)
              let (k, s) = far(m)
              (h - k).abs() < 1.0e-9 && (r - s).abs() < 1.0e-9
            }
            _ => false
          }
      }
      if runs {
        along.push(q.edge)
      } else {
        across[q.edge] = true
        class_[root(e.ends.0)] = root(e.ends.1)
      }
    }
    match (f.surface, along) {
      (_, [a, b]) if a != b => {
        for e in [a, b] {
          let (g, h) = self.edge_faces(e)
          let other = if g == i { h } else { g }
          guard other != i &&
            (
              f.surface is Plane(..) ||
              (self.normal_of(i, e) - self.normal_of(other, e)).len() < 1.0e-6
            ) else {
            raise NotCovered("a wall as thick as a round it follows")
          }
        }
        pairs.push((a, b))
      }
      (BallPatch(..), []) => ()
      _ => raise NotCovered("a wall as thick as a round it follows")
    }
  }
  // what becomes of each edge
  let into : Array[Int32?] = Array::makei(self.edges.length(), i => Some(i))
  for i in 0..<self.edges.length() {
    if at(across, i) {
      into[i] = None
    }
  }
  for p in pairs {
    let a = at(self.edges, p.0)
    let b = at(self.edges, p.1)
    for e in [(p.0, a), (p.1, b)] {
      // an edge that ran between two places which are now one is gone too
      if e.1.ends.0 != e.1.ends.1 && root(e.1.ends.0) == root(e.1.ends.1) {
        into[e.0] = None
      }
    }
    if at(into, p.0) is None || at(into, p.1) is None {
      into[p.0] = None
      into[p.1] = None
      continue
    }
    // keep the one on a cylinder, whose radius the sharp edge has
    let on_cylinder = (e : Int32) => {
      let (g, h) = self.edge_faces(e)
      let live = if at(dead, g) { h } else { g }
      at(self.faces, live).surface is Cylinder(..)
    }
    if on_cylinder(p.1) {
      into[p.0] = Some(p.1)
    } else {
      into[p.1] = Some(p.0)
    }
  }
  let out : Draft = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: [],
  }
  let touched = Array::make(self.vertices.length(), 0)
  for v in 0..<self.vertices.length() {
    touched[root(v)] = at(touched, root(v)) + 1
  }
  for v in 0..<self.vertices.length() {
    if root(v) == v && at(touched, v) > 1 {
      let p = self.sharp_vertex(dead, into, root, v)
      out.vertices[v] = { ..at(self.vertices, v), point: p, }
    }
  }
  for i, e in self.edges {
    guard at(into, i) == Some(i) else { continue }
    let ends = (root(e.ends.0), root(e.ends.1))
    if at(touched, ends.0) == 1 && at(touched, ends.1) == 1 {
      continue
    }
    let a = at(out.vertices, ends.0).point
    let b = at(out.vertices, ends.1).point
    let (t0, t1) = e.interval
    let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t0)
    match e.nurbs.unwrap_or(e.curve) {
      Line(..) | Spline(_) => {
        // the same parameters at the new ends
        let run = (b - a).scale(1.0 / (t1 - t0))
        let start = a - run.scale(t0)
        let (g, h) = self.sides_of(i)
        let curve : @brep.Curve = if g == h {
          Spline(knots=[t0, t0, t1, t1], points=[a, b])
        } else {
          Line(start~, end=start + run)
        }
        out.edges[i] = { ..e, curve, nurbs: None, ends, }
      }
      RationalSpline(knots~, homogeneous~) => {
        guard e.curve is Circle(frame~, radius~) else {
          raise NotCovered("a wall as thick as a round it follows")
        }
        // the same arc further along its axis
        let by = a - p
        let z = frame.x_axis.cross(frame.y_axis)
        let (q, _) = curve_at(e.nurbs.unwrap_or(e.curve), t1)
        guard by.cross(z).len() < 1.0e-9 * (1.0 + radius) &&
          (q + by - b).len() < 1.0e-9 * (1.0 + radius) else {
          raise NotCovered("a wall as thick as a round it follows")
        }
        out.edges[i] = {
          ..e,
          curve: Circle(frame={ ..frame, origin: frame.origin + by, }, radius~),
          nurbs: Some(
            RationalSpline(
              knots~,
              homogeneous=homogeneous.map(h => {
                x: h.x + by.x * h.w,
                y: h.y + by.y * h.w,
                z: h.z + by.z * h.w,
                w: h.w,
              }),
            ),
          ),
          ends,
        }
      }
      _ => raise NotCovered("a wall as thick as a round it follows")
    }
  }
  for i, f in self.faces {
    if at(dead, i) {
      out.faces.push({ ..f, loops: [], })
      continue
    }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      let list : Array[DUse] = []
      for q in l {
        guard at(into, q.edge) is Some(edge) else { continue }
        let forward = if edge == q.edge {
          q.forward
        } else {
          // the kept edge may run the other way
          let e = at(self.edges, q.edge)
          let g = at(self.edges, edge)
          let run = (e : DEdge) => {
            let (_, d) = curve_at(
              e.nurbs.unwrap_or(e.curve),
              0.5 * (e.interval.0 + e.interval.1),
            )
            unit_of(d)
          }
          (run(e).dot(run(g)) > 0.0) == q.forward
        }
        let pcurve = match f.surface {
          Plane(..) => plane_pcurve(f.surface, at(out.edges, edge))
          _ => {
            guard edge == q.edge else {
              raise NotCovered("a wall as thick as a round it follows")
            }
            q.pcurve
          }
        }
        list.push({ edge, forward, pcurve, })
      }
      guard !list.is_empty() else {
        raise NotCovered("a wall as thick as a round it follows")
      }
      loops.push(list)
    }
    out.faces.push({ ..f, loops, })
  }
  out
}

///|
/// Where the faces left round a class of vertices meet: three flat ones, or a flat one and the
/// straight edge that runs up to it.
fn Draft::sharp_vertex(
  self : Draft,
  dead : Array[Bool],
  into : Array[Int32?],
  root : (Int32) -> Int32,
  v : Int32,
) -> @values.Vec3 raise DressError {
  let planes : Array[(@values.Vec3, @values.Vec3)] = []
  for i, f in self.faces {
    if at(dead, i) || !(f.surface is Plane(..)) {
      continue
    }
    if f.loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(q => {
          let ends = self.edges[q.edge].ends
          root(ends.0) == v || root(ends.1) == v
        })
      }) {
      let (o, n) = self.flat_face(i)
      if !planes.iter().any(p => p.1.cross(n).len() < 1.0e-9) {
        planes.push((o, n))
      }
    }
  }
  if planes is [a, b, c] && a.1.dot(b.1.cross(c.1)).abs() > 1.0e-6 {
    let x = b.1.cross(c.1).scale(a.0.dot(a.1)) +
      c.1.cross(a.1).scale(b.0.dot(b.1)) +
      a.1.cross(b.1).scale(c.0.dot(c.1))
    return x.scale(1.0 / a.1.dot(b.1.cross(c.1)))
  }
  for i, e in self.edges {
    guard at(into, i) == Some(i) &&
      (root(e.ends.0) == v) != (root(e.ends.1) == v) &&
      e.nurbs.unwrap_or(e.curve) is (Line(..) | Spline(_)) else {
      continue
    }
    let (g, h) = self.sides_of(i)
    if at(dead, g) || at(dead, h) {
      continue
    }
    let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), e.interval.0)
    let (q, _) = curve_at(e.nurbs.unwrap_or(e.curve), e.interval.1)
    let d = q - p
    for w in planes {
      let c = d.dot(w.1)
      if c.abs() > 1.0e-6 * d.len() {
        return p + d.scale((w.0 - p).dot(w.1) / c)
      }
    }
  }
  raise NotCovered("a wall as thick as a round it follows")
}

///|
/// The two faces of an edge, twice the same for a seam.
fn Draft::sides_of(
  self : Draft,
  edge : Int32,
) -> (Int32, Int32) raise DressError {
  let found : Array[Int32] = []
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        if q.edge == edge {
          found.push(i)
        }
      }
    }
  }
  guard found is [a, b] else { raise NotCovered("an edge without two faces") }
  (a, b)
}
