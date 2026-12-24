// The parts of solidcore-kernel's radial-edge engine an extrusion goes through, on plain
// lists: topology/face (`create_natural_uv_trim_curves`, `create_faces_with_curves`),
// heal/stitch/p2.rs (vertex and edge gluing, closing) and
// topology/brep/p1.rs (`select_topology_to_keep`).

///|
/// Which part of the extrusion a face is.
#derive(Eq, @debug.Debug)
pub(all) enum FaceOrigin {
  /// The cap at the lower offset.
  StartCap
  /// The cap at the higher offset.
  EndCap
  /// The wall under the segments `segments` of loop `loop_` of the region (0 the outer
  /// loop, then the holes), numbered as the region lists them.
  Side(loop_~ : Int32, segments~ : Array[Int32])
}

///|
priv enum FaceSurface {
  Flat(Flat)
  Curved(Cylinder)
  Swept(Ruled)
}

///|
/// One use of an edge in a face's loop.
priv struct Use {
  mut edge : Int32
  /// The loop runs along the edge's curve, seen from the surface's normal.
  mut along : Bool
  mut trim : Nurb?
}

///|
priv struct WorkFace {
  origin : FaceOrigin
  surface : FaceSurface
  /// The loops as the walk round them goes seen from the surface's normal; from the other
  /// side the walk starts at the same use and goes back.
  loops : Array[Array[Use]]
  /// The surface's normal points out of the body.
  outward : Bool
}

///|
priv struct WorkEdge {
  curve : EdgeCurve
  mut start : Int32
  mut end : Int32
  uses : Array[(Int32, Int32, Int32)]
  mut alive : Bool
}

///|
priv struct WorkVertex {
  mut point : Vec3
  /// Only walls that close a sheet's chain have put it there.
  mut closing : Bool
  mut tolerance : Double
  /// The edges at the vertex, in the order its uses were made.
  mut edges : Array[Int32]
  mut alive : Bool
  mut shell : Int32
}

///|
priv struct Work {
  faces : Array[WorkFace]
  edges : Array[WorkEdge]
  vertices : Array[WorkVertex]
  /// Each shell's sides of faces: the face, and whether it is the side its normal is on.
  shells : Array[Array[(Int32, Bool)]]
  /// Of a sheet swept as the walls of a solid: how many segments of the outer loop are the
  /// sheet's own. The rest close the loop, and their rounding must not reach the sheet: an
  /// edge or a vertex they share with it is the sheet's.
  sheet : Int32?
}

///|
/// Whether a face only closes a sheet's chain.
fn Work::closes(self : Work, origin : FaceOrigin) -> Bool {
  match (self.sheet, origin) {
    (Some(n), Side(loop_=0, segments~)) => segments.iter().any(k => k >= n)
    _ => false
  }
}

///|
fn Work::new(sheet? : Int32) -> Work {
  { faces: [], edges: [], vertices: [], shells: [], sheet, }
}

///|
/// Adds a face whose loops are closed chains of curves, each with whether the loop runs
/// along it and its (u, v) curve. The first vertex of a loop is where its first curve
/// starts, the others where each ends; `last_first` starts the walk at the last curve. With
/// `seam` the third use is of the first one's edge.
fn Work::add_face(
  self : Work,
  origin : FaceOrigin,
  surface : FaceSurface,
  outward : Bool,
  loops : Array[Array[(EdgeCurve, Bool, Nurb?)]],
  last_first : Bool,
  seam~ : Bool = false,
) -> Unit {
  let face = self.faces.length()
  let shell = self.shells.length()
  let closing = self.closes(origin)
  self.shells.push([(face, true), (face, false)])
  let made : Array[Array[Use]] = []
  for items in loops {
    let first_edge = self.edges.length()
    let first_vertex = self.vertices.length()
    let find = (p : Vec3) => {
      for i in first_vertex..<self.vertices.length() {
        if self.vertices.get(i) is Some(v) && distance(v.point, p) < BODY_TOL {
          return i
        }
      }
      self.vertices.push({
        point: p,
        closing,
        tolerance: BODY_TOL,
        edges: [],
        alive: true,
        shell,
      })
      self.vertices.length() - 1
    }
    let uses : Array[Use] = []
    for i, item in items {
      let (curve, along, trim) = item
      if seam && i == 2 {
        uses.push({ edge: first_edge, along, trim, })
        continue
      }
      let (a, b) = curve.ends()
      let (from, to) = if along { (a, b) } else { (b, a) }
      let v0 = find(from)
      let v1 = find(to)
      let (start, end) = if along { (v0, v1) } else { (v1, v0) }
      self.edges.push({ curve, start, end, uses: [], alive: true, })
      uses.push({ edge: self.edges.length() - 1, along, trim, })
    }
    for i in first_edge..<self.edges.length() {
      guard self.edges.get(i) is Some(e) else { continue }
      // the first vertex lists its loop's first edge before its last
      for v in [e.start, e.end] {
        if self.vertices.get(v) is Some(vertex) && !vertex.edges.contains(i) {
          vertex.edges.push(i)
        }
      }
    }
    if last_first && uses.pop() is Some(last) {
      uses.insert(0, last)
    }
    let at = made.length()
    for i, u in uses {
      if self.edges.get(u.edge) is Some(e) {
        e.uses.push((face, at, i))
      }
    }
    made.push(uses)
  }
  self.faces.push({ origin, surface, loops: made, outward, })
}

///|
fn Work::use_at(self : Work, at : (Int32, Int32, Int32)) -> Use? {
  let (f, l, i) = at
  guard self.faces.get(f) is Some(face) && face.loops.get(l) is Some(items) else {
    return None
  }
  items.get(i)
}

///|
/// `into`'s shell takes over the sides of `from`'s.
fn Work::join_shells(self : Work, into : Int32, from : Int32) -> Unit {
  if into == from {
    return
  }
  guard self.shells.get(into) is Some(keep) &&
    self.shells.get(from) is Some(gone) else {
    return
  }
  for side in gone {
    keep.push(side)
  }
  gone.clear()
  for v in self.vertices {
    if v.shell == from {
      v.shell = into
    }
  }
}

///|
/// Glues each vertex to the later ones at its place, in order along (1, 1, 1); the one with
/// more edges stays, the first of two with as many.
fn Work::glue_vertices(self : Work) -> Unit {
  let along = 1.0 / 3.0.sqrt()
  let axis : Vec3 = { x: along, y: along, z: along, }
  let param = i => {
    match self.vertices.get(i) {
      Some(v) => v.point.dot(axis)
      None => 0.0
    }
  }
  let sorted : Array[Int32] = []
  for i in 0..<self.vertices.length() {
    let t = param(i)
    let n = sorted.length()
    guard sorted.get(0) is Some(first) && sorted.last() is Some(last) else {
      sorted.push(i)
      continue
    }
    if t >= param(last) {
      sorted.push(i)
    } else if t <= param(first) {
      sorted.insert(0, i)
    } else {
      let mut lo = 0
      let mut hi = n - 1
      while lo != hi - 1 && lo != hi {
        let mid = (lo + hi) / 2
        if t > param(sorted.get(mid).unwrap_or(0)) {
          lo = mid
        } else {
          hi = mid
        }
      }
      sorted.insert(hi, i)
    }
  }
  for i, a in sorted {
    let mut kept = a
    guard self.vertices.get(a) is Some(v) && v.alive else { continue }
    let t = param(a)
    for j in (i + 1)..<sorted.length() {
      guard sorted.get(j) is Some(b) else { break }
      if param(b) - t > BODY_TOL {
        break
      }
      guard self.vertices.get(kept) is Some(p) &&
        self.vertices.get(b) is Some(q) else {
        continue
      }
      if !q.alive || !(distance(p.point, q.point) < BODY_TOL) {
        continue
      }
      if q.edges.length() > p.edges.length() {
        self.glue_vertex(b, kept)
        kept = b
      } else {
        self.glue_vertex(kept, b)
      }
    }
  }
}

///|
fn Work::glue_vertex(self : Work, keep : Int32, gone : Int32) -> Unit {
  guard self.vertices.get(keep) is Some(k) && self.vertices.get(gone) is Some(g) else {
    return
  }
  let need = distance(k.point, g.point) + g.tolerance
  if need > k.tolerance {
    k.tolerance = need
  }
  if k.closing && !g.closing {
    k.point = g.point
    k.closing = false
  }
  for e in g.edges {
    if !k.edges.contains(e) {
      k.edges.push(e)
    }
    if self.edges.get(e) is Some(edge) {
      if edge.start == gone {
        edge.start = keep
      }
      if edge.end == gone {
        edge.end = keep
      }
    }
  }
  g.edges = []
  g.alive = false
  self.join_shells(k.shell, g.shell)
}

///|
/// Glues the edges, and gives the side of a face the closed shell starts from.
fn Work::glue_edges(self : Work) -> (Int32, Bool)? {
  let mut last : (Int32, Bool)? = None
  for v in self.vertices {
    if !v.alive {
      continue
    }
    while self.glue_one_at(v) is Some(start) {
      last = Some(start)
    }
  }
  last
}

///|
fn Work::glue_one_at(self : Work, v : WorkVertex) -> (Int32, Bool)? {
  for j, a in v.edges {
    guard self.edges.get(a) is Some(e) && e.uses is [_] else { continue }
    for k in (j + 1)..<v.edges.length() {
      guard v.edges.get(k) is Some(b) &&
        self.edges.get(b) is Some(f) &&
        f.uses is [_] else {
        continue
      }
      let same = e.start == f.start && e.end == f.end
      let back = e.start == f.end && e.end == f.start
      if !(same || back) {
        continue
      }
      let (s, t) = (e.curve.span(), f.curve.span())
      if distance(e.curve.eval(s.at(0.5)), f.curve.eval(t.at(0.5))) >= BODY_TOL {
        continue
      }
      let along = if same && back {
        let p = e.curve.eval(s.at(0.25))
        distance(p, f.curve.eval(t.at(0.25))) <=
        distance(p, f.curve.eval(t.at(0.75)))
      } else {
        same
      }
      return self.glue_edge(a, b, along)
    }
  }
  None
}

///|
/// Glues two edges on one curve into one: the first, unless the second lies closer to the
/// first's face than the first to the second's, or only the first is of a wall that closes a
/// sheet's chain.
fn Work::glue_edge(
  self : Work,
  a : Int32,
  b : Int32,
  same : Bool,
) -> (Int32, Bool)? {
  guard self.edges.get(a) is Some(e) &&
    self.edges.get(b) is Some(f) &&
    e.uses is [at_e, ..] &&
    f.uses is [at_f, ..] else {
    return None
  }
  guard self.faces.get(at_e.0) is Some(face_e) &&
    self.faces.get(at_f.0) is Some(face_f) else {
    return None
  }
  let (closes_e, closes_f) = (
    self.closes(face_e.origin),
    self.closes(face_f.origin),
  )
  let second = if closes_e != closes_f {
    closes_e
  } else {
    let d12 = face_f.surface.farthest(e.curve, None)
    face_e.surface.farthest(f.curve, Some(d12)) < d12
  }
  let (keep, gone, kept, dropped, moved, stays) = if second {
    (b, a, f, e, at_e, at_f)
  } else {
    (a, b, e, f, at_f, at_e)
  }
  guard self.use_at(moved) is Some(u) &&
    self.use_at(stays) is Some(own) &&
    self.faces.get(moved.0) is Some(face) else {
    return None
  }
  if !(same && same_geometry(kept.curve, dropped.curve)) {
    u.trim = None
  }
  u.edge = keep
  if !same {
    u.along = !u.along
  }
  if u.trim is None {
    u.trim = face.surface.drop_curve(kept.curve)
  }
  kept.uses.push(moved)
  dropped.uses.clear()
  dropped.alive = false
  for v in self.vertices {
    if v.edges.contains(gone) {
      v.edges = v.edges.filter(x => x != gone)
    }
  }
  Some((stays.0, own.along))
}

///|
/// Two curves with one parameter: the same interval and the same point inside it.
fn same_geometry(a : EdgeCurve, b : EdgeCurve) -> Bool {
  let (s, t) = (a.span(), b.span())
  if !s.same(t) {
    return false
  }
  let p = a.eval(s.at(0.45678))
  let q = b.eval(t.at(0.45678))
  distance(p, q) <= EFF_ZERO * (1.0 + fmax(max_dimension(p), max_dimension(q)))
}

///|
/// The farthest a curve's samples lie from the surface (`surface_max_distance_between`),
/// found out no further than past `enough`.
fn FaceSurface::farthest(
  self : FaceSurface,
  c : EdgeCurve,
  enough : Double?,
) -> Double {
  let n = match (self, c) {
    (Flat(_), Straight(_)) => 2
    (Flat(_), Free({ degree: 1, .. })) => 2
    _ => 22 + c.knot_count() + self.distinct_knots()
  }
  let span = c.span()
  let mut out = 0.0
  let mut guess : (Double, Double)? = None
  for i in 0..<n {
    let p = c.eval(span.at(i.to_double() / (n - 1).to_double()))
    let d = match self {
      Flat(s) => s.drop(p)
      Swept(s) => s.foot(p).2
      Curved(s) => {
        // of two places as near, the one beside the last
        let feet = s.feet(p, BODY_TOL)
        let mut best = @double.infinity
        let mut found = (0.0, 0.0, 0.0)
        for f in feet {
          let far = match guess {
            Some((u, v)) => (u - f.0) * (u - f.0) + (v - f.1) * (v - f.1)
            None => f.2
          }
          if far < best {
            best = far
            found = f
          }
        }
        guess = Some((found.0, found.1))
        found.2
      }
    }
    if d > out {
      out = d
    }
    if enough is Some(e) && out > e {
      break
    }
  }
  out
}

///|
fn FaceSurface::distinct_knots(self : FaceSurface) -> Int32 {
  match self {
    Flat(_) => 4
    Curved(s) => distinct(s.u_knots) + 2
    Swept(s) => distinct(s.curve.knots) + 2
  }
}

///|
/// The curve in the surface's (u, v), on its own knots.
fn FaceSurface::drop_curve(self : FaceSurface, c : EdgeCurve) -> Nurb? {
  match (self, c) {
    (Flat(s), Straight(l)) =>
      s.drop_line(l.eval(l.knots.lo), l.eval(l.knots.hi), l.knots, BODY_TOL)
    (Flat(s), Free(n)) if n.is_line(5, EFF_ZERO) =>
      s.drop_line(n.first(), n.last(), n.span(), BODY_TOL)
    (Flat(s), Free(n) | Circular({ nurb: n, .. })) => Some(s.drop_nurb(n))
    (Curved(s), _) => s.drop_curve(c)
    (Swept(s), _) => s.drop_curve(c)
  }
}

///|
fn FaceSurface::swapped(self : FaceSurface) -> FaceSurface {
  match self {
    Flat(s) => Flat(s.swapped())
    Curved(s) => Curved({ ..s, swapped: !s.swapped, })
    Swept(s) => Swept({ ..s, swapped: !s.swapped, })
  }
}

///|
/// The uses of a loop as the walk round it goes from the other side.
fn walked_back(items : Array[Use]) -> Array[Use] {
  let n = items.length()
  Array::makei(n, i => items[(n - i) % n])
}

///|
/// The faces in the order the body lists them: the sides out of the body in the order of
/// the closed shell, searched depth first from `start` when that is one of them.
fn Work::face_order(self : Work, start : (Int32, Bool)) -> Array[Int32] {
  let out = []
  let seen = Array::make(self.faces.length(), false)
  let outside = (side : (Int32, Bool)) => {
    match self.faces.get(side.0) {
      Some(f) => f.outward == side.1
      None => false
    }
  }
  if outside(start) {
    let stack = [start.0]
    while stack.pop() is Some(i) {
      guard self.faces.get(i) is Some(face) && seen.get(i) is Some(false) else {
        continue
      }
      seen[i] = true
      out.push(i)
      for items in face.loops {
        let walk = if face.outward { items } else { walked_back(items) }
        for u in walk {
          guard self.edges.get(u.edge) is Some(e) else { continue }
          for at in e.uses {
            if at.0 != i && seen.get(at.0) is Some(false) {
              stack.push(at.0)
            }
          }
        }
      }
    }
  } else {
    for shell in self.shells {
      for side in shell {
        if outside(side) && seen.get(side.0) is Some(false) {
          seen[side.0] = true
          out.push(side.0)
        }
      }
    }
  }
  out
}
