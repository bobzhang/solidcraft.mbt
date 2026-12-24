// The parts of solidcore-kernel's radial-edge engine a loft goes through, on plain lists, as in
// extrude/body.mbt: topology/face (`create_natural_uv_trim_curves`,
// `create_faces_with_curves`), heal/stitch/p2.rs (vertex and edge gluing, closing) and
// topology/brep/p1.rs (`select_topology_to_keep`); and the finished body as a record
// (solidcore-convert/src/brep/record.rs).

///|
/// Which part of the loft a face is.
#derive(Eq, @debug.Debug)
pub(all) enum FaceOrigin {
  /// The cap in the section given first.
  StartCap
  /// The cap in the section given last.
  EndCap
  /// A wall over loop `loop_` of the sections (0 the outer loop, then the holes as the first
  /// section lists them): the segments of each section's loop it runs over, by section.
  Side(loop_~ : Int32, segments~ : Array[Array[Int32]])
}

///|
priv enum FaceSurface {
  Flat(Flat)
  Skinned(Skin)
}

///|
/// One use of an edge in a face's loop.
priv struct Use {
  mut edge : Int32
  /// The loop runs along the edge's curve, seen from the surface's normal.
  mut along : Bool
  mut trim : @brep.Curve2?
}

///|
priv struct WorkFace {
  origin : FaceOrigin
  mut surface : FaceSurface
  loops : Array[Array[Use]]
  /// The surface's normal points out of the body.
  mut outward : Bool
}

///|
priv struct WorkEdge {
  curve : Edge
  mut start : Int32
  mut end : Int32
  uses : Array[(Int32, Int32, Int32)]
  mut alive : Bool
}

///|
priv struct WorkVertex {
  point : @values.Vec3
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
}

///|
fn Work::new() -> Work {
  { faces: [], edges: [], vertices: [], shells: [], }
}

///|
/// Adds a face whose loops are closed chains of curves, each with whether the loop runs along
/// it and its (u, v) curve; `last_first` starts the walk at the last curve. With `seam` its
/// second item is of its first one's edge.
fn Work::add_face(
  self : Work,
  origin : FaceOrigin,
  surface : FaceSurface,
  outward : Bool,
  loops : Array[Array[(Edge, Bool, @brep.Curve2)]],
  last_first : Bool,
  seam? : (Int32, Int32),
) -> Unit {
  let face = self.faces.length()
  let shell = self.shells.length()
  self.shells.push([(face, true), (face, false)])
  let made : Array[Array[Use]] = []
  for items in loops {
    let first_edge = self.edges.length()
    let first_vertex = self.vertices.length()
    let find = (p : @values.Vec3) => {
      for i in first_vertex..<self.vertices.length() {
        if distance(self.vertices[i].point, p) < BODY_TOL {
          return i
        }
      }
      self.vertices.push({
        point: p,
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
      if seam is Some((a, b)) && i == b {
        uses.push({ edge: first_edge + a, along, trim: Some(trim), })
        continue
      }
      let s = curve.span()
      let (a, b) = (curve.eval(s.lo), curve.eval(s.hi))
      let (from, to) = if along { (a, b) } else { (b, a) }
      let v0 = find(from)
      let v1 = find(to)
      let (start, end) = if along { (v0, v1) } else { (v1, v0) }
      self.edges.push({ curve, start, end, uses: [], alive: true, })
      uses.push({ edge: self.edges.length() - 1, along, trim: Some(trim), })
    }
    for i in first_edge..<self.edges.length() {
      let e = self.edges[i]
      for v in [e.start, e.end] {
        if self.vertices.get(v) is Some(vertex) && !vertex.edges.contains(i) {
          vertex.edges.push(i)
        }
      }
    }
    if last_first && uses.pop() is Some(last) {
      uses.insert(0, last)
    }
    let l = made.length()
    for i, u in uses {
      if self.edges.get(u.edge) is Some(e) {
        e.uses.push((face, l, i))
      }
    }
    made.push(uses)
  }
  self.faces.push({ origin, surface, loops: made, outward, })
}

///|
fn Work::use_at(self : Work, place : (Int32, Int32, Int32)) -> Use? {
  let (f, l, i) = place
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
  keep.append(gone)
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
  let axis = v3(along, along, along)
  let param = (i : Int32) => {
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
      let b = sorted[j]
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
fn Work::glue_edges(self : Work) -> (Int32, Bool)? raise LoftError {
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
fn Work::glue_one_at(
  self : Work,
  v : WorkVertex,
) -> (Int32, Bool)? raise LoftError {
  for j, a in v.edges {
    guard self.edges.get(a) is Some(e) && e.uses is [_] else { continue }
    for k in (j + 1)..<v.edges.length() {
      let b = v.edges[k]
      guard self.edges.get(b) is Some(f) && f.uses is [_] else { continue }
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
/// Glues two edges on one curve into one, the first one or, between a flat wall's and a curved
/// wall's, the latter. The original keeps the second where it lies closer to the first's face
/// than the first to the second's; on a loft's own seams both lie on both but for rounding, and
/// this is what that comes to on the bodies its app saved. Only the order of the faces hangs on
/// it.
fn Work::glue_edge(
  self : Work,
  a : Int32,
  b : Int32,
  same : Bool,
) -> (Int32, Bool)? raise LoftError {
  let e = at(self.edges, a)
  let f = at(self.edges, b)
  guard e.uses is [at_e, ..] && f.uses is [at_f, ..] else { return None }
  let (keep, gone, kept, dropped, moved, stays) = if at(self.faces, at_e.0).surface.is_flat_wall() &&
    at(self.faces, at_f.0).surface is Skinned(s) &&
    s.flat() is None {
    (b, a, f, e, at_e, at_f)
  } else {
    (a, b, e, f, at_f, at_e)
  }
  guard self.use_at(moved) is Some(u) && self.use_at(stays) is Some(own) else {
    return None
  }
  if !(same && same_geometry(kept.curve, dropped.curve)) {
    match at(self.faces, moved.0).surface {
      Flat(plane) => u.trim = Some(plane.image(kept.curve))
      Skinned(_) => {
        // one curve at one pace over another interval, or the other way round
        let (from, to) = (dropped.curve.span(), kept.curve.span())
        for i in 0..<=16 {
          let t = i.to_double() / 16.0
          let r = if same { t } else { 1.0 - t }
          guard distance(
              dropped.curve.eval(from.at(r)),
              kept.curve.eval(to.at(t)),
            ) <=
            BODY_TOL else {
            raise Failed("two walls of the loft meet along different curves")
          }
        }
        if u.trim is Some(trim) {
          u.trim = Some(repaced(trim, (from.lo, from.hi), (to.lo, to.hi), same))
        }
      }
    }
  }
  u.edge = keep
  if !same {
    u.along = !u.along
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
fn same_geometry(a : Edge, b : Edge) -> Bool {
  let (s, t) = (a.span(), b.span())
  if (s.lo - t.lo).abs() > EFF_ZERO * (1.0 + s.lo.abs()) ||
    (s.hi - t.hi).abs() > EFF_ZERO * (1.0 + s.hi.abs()) {
    return false
  }
  let p = a.eval(s.at(0.45678))
  let q = b.eval(t.at(0.45678))
  distance(p, q) <= EFF_ZERO * (1.0 + fmax(largest(p), largest(q)))
}

///|
fn FaceSurface::is_flat_wall(self : FaceSurface) -> Bool raise LoftError {
  self is Skinned(s) && s.flat() is Some(_)
}

///|
/// The uses of a loop as the walk round it goes from the other side.
fn walked_back(items : Array[Use]) -> Array[Use] {
  let n = items.length()
  Array::makei(n, i => items[(n - i) % n])
}

///|
/// The faces in the order the body lists them: the sides out of the body in the order of the
/// closed shell, searched depth first from `start` when that is one of them.
fn Work::face_order(self : Work, start : (Int32, Bool)) -> Array[Int32] {
  let out : Array[Int32] = []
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

///|
/// Makes each wall that is flat a plane, its (u, v) curves made again from its edges.
fn Work::flatten(self : Work) -> Unit raise LoftError {
  for f in self.faces {
    guard f.surface is Skinned(skin) && skin.flat() is Some(plane) else {
      continue
    }
    f.surface = Flat(plane)
    for items in f.loops {
      for u in items {
        u.trim = Some(plane.image(at(self.edges, u.edge).curve))
      }
    }
  }
}

///|
/// A line in (u, v) over `knots`.
fn uv_line(
  p : (Double, Double),
  q : (Double, Double),
  knots : Span,
) -> @brep.Curve2 {
  Spline(knots=[knots.lo, knots.lo, knots.hi, knots.hi], points=[
    v2(p.0, p.1),
    v2(q.0, q.1),
  ])
}

///|
/// A wall of the skin with its natural edges: at its first u, at its first v, at its last u, at
/// its last v; one all at one point is left out. A closed wall has one edge across, used twice.
fn Work::add_wall(
  self : Work,
  skin : Skin,
  origin : FaceOrigin,
) -> Unit raise LoftError {
  let u : Span = {
    lo: at(skin.u_knots, 0),
    hi: at(skin.u_knots, skin.u_knots.length() - 1),
  }
  let v : Span = {
    lo: at(skin.v_knots, 0),
    hi: at(skin.v_knots, skin.v_knots.length() - 1),
  }
  let across = skin.transposed()
  let sides = [
    (skin.iso_u(u.lo), false, uv_line((u.lo, v.lo), (u.lo, v.hi), v)),
    (across.iso_u(v.lo), true, uv_line((u.lo, v.lo), (u.hi, v.lo), u)),
    (skin.iso_u(u.hi), true, uv_line((u.hi, v.lo), (u.hi, v.hi), v)),
    (across.iso_u(v.hi), false, uv_line((u.lo, v.hi), (u.hi, v.hi), u)),
  ]
  let same = (a : SectionCurve, b : SectionCurve) => {
    a.points.length() == b.points.length() &&
    a.points
    .iter()
    .zip(b.points.iter())
    .all(p => distance(h_point(p.0), h_point(p.1)) < BODY_TOL)
  }
  let pole = (c : SectionCurve) => {
    let p = h_point(c.points[0])
    c.points.iter().all(q => distance(h_point(q), p) <= EFF_ZERO)
  }
  let items : Array[(Edge, Bool, @brep.Curve2)] = []
  let place : Array[Int32] = []
  for s in sides {
    place.push(items.length())
    if !pole(s.0) {
      items.push((Bent(s.0), s.1, s.2))
    }
  }
  let seam = if !pole(sides[1].0) && same(sides[1].0, sides[3].0) {
    Some((place[1], place[3]))
  } else if !pole(sides[0].0) && same(sides[0].0, sides[2].0) {
    Some((place[0], place[2]))
  } else {
    None
  }
  self.add_face(origin, Skinned(skin), true, [items], false, seam?)
}

///|
/// A flat face within closed chains of curves; `out` points out of the body there.
fn Work::add_flat(
  self : Work,
  loops : Array[Array[Edge]],
  out : @values.Vec3,
  origin : FaceOrigin,
) -> Unit raise LoftError {
  guard cap_plane(loops) is Some(plane) else {
    raise Failed("a section of the loft has no plane")
  }
  let items : Array[Array[(Edge, Bool, @brep.Curve2)]] = []
  for l in loops {
    let row : Array[(Edge, Bool, @brep.Curve2)] = []
    for c in l {
      let s = c.span()
      for i in 0..<=8 {
        guard plane.height(c.eval(s.at(i.to_double() / 8.0))) <= 2.0 * BODY_TOL else {
          raise Failed("a section of the loft isn't flat")
        }
      }
      row.push((c, true, plane.image(c)))
    }
    items.push(row)
  }
  self.add_face(origin, Flat(plane), plane.normal().dot(out) > 0.0, items, true)
}

///|
/// Turns every face the way the first cap faces: across an edge two faces of a solid run
/// opposite ways.
fn Work::orient(self : Work) -> Unit raise LoftError {
  let known = Array::make(self.faces.length(), false)
  let stack : Array[Int32] = []
  for i, f in self.faces {
    if f.origin is StartCap && stack.is_empty() {
      stack.push(i)
      known[i] = true
    }
  }
  // without caps any side will do: the volume's sign tells
  if stack.is_empty() && !self.faces.is_empty() {
    stack.push(0)
    known[0] = true
  }
  while stack.pop() is Some(i) {
    let face = at(self.faces, i)
    for items in face.loops {
      for u in items {
        guard at(self.edges, u.edge).uses is [p, q] &&
          self.use_at(p) is Some(a) &&
          self.use_at(q) is Some(b) else {
          raise Failed("the result is not a closed solid")
        }
        let (own, other, place) = if p.0 == i { (a, b, q) } else { (b, a, p) }
        let g = at(self.faces, place.0)
        let outward = (own.along != other.along) == face.outward
        if !at(known, place.0) {
          g.outward = outward
          known[place.0] = true
          stack.push(place.0)
        } else if g.outward != outward {
          raise Failed("the loft's faces have no one outside")
        }
      }
    }
  }
}

///|
/// The glued body as a record, once every edge has its two faces.
fn Work::closed(self : Work) -> Solid raise LoftError {
  self.glue_vertices()
  let start = self.glue_edges()
  guard start is Some(start) &&
    self.edges.iter().all(e => !e.alive || e.uses.length() == 2) else {
    raise Failed("the result is not a closed solid")
  }
  self.flatten()
  self.orient()
  let made = () => {
    let order = self.face_order(start)
    guard order.length() == self.faces.length() else {
      raise Failed("the result is not one solid")
    }
    let solid = self.record(order)
    let m = @tess.measure(solid.brep) catch {
      e => raise Failed("the result can't be measured: \{e}")
    }
    (solid, m.volume)
  }
  let (solid, volume) = made()
  if volume > 0.0 {
    return solid
  }
  for f in self.faces {
    f.outward = !f.outward
  }
  let (solid, volume) = made()
  guard volume > 0.0 else { raise Failed("the loft encloses no volume") }
  solid
}

///|
/// The curve's record and its interval.
fn Edge::record(self : Edge) -> (@brep.Curve, (Double, Double)) {
  match self {
    Straight(a, b) => (Line(start=a, end=b), (0.0, 1.0))
    Bent(c) => {
      let s = self.span()
      (
        if c.is_rational() {
          RationalSpline(knots=c.knots.copy(), homogeneous=c.points.copy())
        } else {
          Spline(knots=c.knots.copy(), points=c.points.map(h_point))
        },
        (s.lo, s.hi),
      )
    }
  }
}

///|
fn FaceSurface::record(
  self : FaceSurface,
) -> (@brep.Surface, ((Double, Double), (Double, Double))) {
  match self {
    Flat(s) =>
      (
        Plane(origin=s.origin, u_axis=s.x, v_axis=square_plane_axis(s.x, s.y)),
        (
          (s.u.lo * s.scale_u, s.u.hi * s.scale_u),
          (s.v.lo * s.scale_v, s.v.hi * s.scale_v),
        ),
      )
    Skinned(s) => {
      let ends = (k : Array[Double]) => {
        (k.get(0).unwrap_or(0.0), k.get(k.length() - 1).unwrap_or(1.0))
      }
      let plain = s.rows.iter().all(r => r.iter().all(h => h.w == 1.0))
      (
        if plain {
          Spline(
            u_knots=s.u_knots.copy(),
            v_knots=s.v_knots.copy(),
            points=s.rows.map(r => r.map(h_point)),
          )
        } else {
          RationalSpline(
            u_knots=s.u_knots.copy(),
            v_knots=s.v_knots.copy(),
            homogeneous=s.rows.map(r => r.copy()),
          )
        },
        (ends(s.u_knots), ends(s.v_knots)),
      )
    }
  }
}

///|
/// The body's record, its faces in `order`; edges and vertices are numbered as the walk round
/// the faces meets them, backwards on a face whose normal points in.
/// A `sheet` has edges with one face and nothing inside.
fn Work::record(
  self : Work,
  order : Array[Int32],
  sheet? : Bool = false,
) -> Solid raise LoftError {
  let edge_number = Array::make(self.edges.length(), -1)
  let old_edges : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let faces : Array[@brep.Face] = []
  let origins : Array[FaceOrigin] = []
  let oriented : Array[@brep.OrientedFace] = []
  for number, i in order {
    let face = at(self.faces, i)
    for l in face.loops {
      for k in 0..<l.length() {
        let u = at(l, if face.outward { k } else { l.length() - 1 - k })
        if at(edge_number, u.edge) < 0 {
          edge_number[u.edge] = old_edges.length()
          old_edges.push(u.edge)
          uses.push([])
        }
      }
    }
    let loops : Array[@brep.Loop] = []
    for li, l in face.loops {
      let edges : Array[@brep.OrientedEdge] = []
      for position, u in l {
        guard u.trim is Some(pcurve) else {
          raise Failed("a face has an edge off its surface")
        }
        let edge = at(edge_number, u.edge)
        at(uses, edge).push({
          face: number,
          loop_: li,
          position,
          upper: !u.along,
        })
        edges.push({ edge, forward: u.along, pcurve, })
      }
      loops.push(Edges(edges~))
    }
    let (surface, domain) = face.surface.record()
    faces.push({ surface, nurbs: None, domain, loops, })
    origins.push(face.origin)
    oriented.push({ face: number, forward: face.outward, })
  }
  let vertex_number = Array::make(self.vertices.length(), -1)
  let vertices : Array[@brep.Vertex] = []
  let edges : Array[@brep.Edge] = []
  for k, old in old_edges {
    let e = at(self.edges, old)
    let number = (v : Int32) => {
      if at(vertex_number, v) < 0 {
        vertex_number[v] = vertices.length()
        let w = at(self.vertices, v)
        vertices.push({ point: w.point, tolerance: 2.0 * w.tolerance, })
      }
      at(vertex_number, v)
    }
    let a = number(e.start)
    let b = number(e.end)
    let list = at(uses, k)
    if list is [p, q] &&
      p.face == q.face &&
      p.loop_ == q.loop_ &&
      !at(oriented, p.face).forward {
      // a seam of a reversed face: its walk met the later position first
      list.rev_in_place()
    }
    let (curve, interval) = e.curve.record()
    edges.push({
      curve,
      nurbs: None,
      interval,
      vertices: (a, b),
      tolerance: 2.0 * BODY_TOL,
      uses: list,
    })
  }
  let brep : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: 2.0 * BODY_TOL,
    regions: Array::make(if sheet { 1 } else { 2 }, {
      shells: [0],
      void_: false,
    }),
    shells: [Faces(faces=oriented, wires=[])],
    faces,
    edges,
    vertices,
  }
  brep.validate_built() catch {
    e => raise Failed("the result is no valid body: \{e}")
  }
  { brep, origins, }
}
