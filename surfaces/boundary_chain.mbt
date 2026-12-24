// The chain of a body's edges a curve of a boundary surface follows. Ported from
// `picked_chain`, `picked_whole_chain`, `picked_edges`, `chained` and `edge_near` of
// crates/kernel-solidcore/src/surfaces.rs, `edge_chain` of
// crates/kernel-solidcore/src/boundary_network.rs, and `whole_edge`, `whole_rim`, `walk`,
// `is_seam`, `is_piece`, `is_rim_piece`, `runs_on` and `same_pair` of
// crates/kernel-solidcore/src/topo.rs. Left out: the lines a face was split along on purpose,
// which this port's records don't keep, and two spline surfaces of one surface of revolution
// written differently, which count as two surfaces here.

///|
/// The most pieces an edge is gathered from (`MAX_PIECES`).
const BNET_PIECES : Int32 = 4096

///|
/// Within which two pieces run on into one another, and two faces touch (`smooth_edges::ANGLE`).
const BNET_RUN_ANGLE : Double = 0.5 * PI / 180.0

///|
/// The edges of a body as the user sees them.
priv struct BnetEdges {
  body : @brep.Brep
  tolerance : Double
}

///|
fn BnetEdges::of(body : @brep.Brep) -> BnetEdges {
  { body, tolerance: fmax(@tess.body_size(body) * 1.0e-4, 1.0e-6) * 10.0, }
}

///|
/// The faces beside edge `e`, each once.
fn BnetEdges::faces(
  self : BnetEdges,
  e : Int32,
) -> Array[Int32] raise SurfacesError {
  let out = []
  for u in at(self.body.edges, e).uses {
    if !out.contains(u.face) {
      out.push(u.face)
    }
  }
  out
}

///|
fn BnetEdges::planar(self : BnetEdges, f : Int32) -> Bool raise SurfacesError {
  at(self.body.faces, f).surface is (Plane(..) | PlaneThrough(..))
}

///|
/// Whether two faces lie on one surface.
fn BnetEdges::same(
  self : BnetEdges,
  a : Int32,
  b : Int32,
) -> Bool raise SurfacesError {
  let (x, y) = (at(self.body.faces, a).surface, at(self.body.faces, b).surface)
  if x == y {
    return true
  }
  let on_axis = (f : @brep.Frame, g : @brep.Frame) => {
    let z = f.x_axis.cross(f.y_axis)
    let d = g.origin - f.origin
    let off = (d - z.scale(d.dot(z))).len()
    let w = g.x_axis.cross(g.y_axis)
    z.cross(w).len() <= 1.0e-6 && off <= self.tolerance
  }
  match (x, y) {
    (Cylinder(frame=f, radius=r), Cylinder(frame=g, radius=s)) =>
      (r - s).abs() <= self.tolerance && on_axis(f, g)
    (
      Cone(frame=f, radius_at_origin=r, half_angle=h),
      Cone(frame=g, radius_at_origin=s, half_angle=k),
    ) => {
      let z = f.x_axis.cross(f.y_axis)
      let along = (g.origin - f.origin).dot(z)
      let turned = z.dot(g.x_axis.cross(g.y_axis)) < 0.0
      let k = if turned { -k } else { k }
      on_axis(f, g) &&
      (h - k).abs() <= 1.0e-6 &&
      (r + along * @det.tan(h) - s).abs() <= self.tolerance
    }
    (Sphere(frame=f, radius=r), Sphere(frame=g, radius=s)) =>
      (r - s).abs() <= self.tolerance &&
      f.origin.dist(g.origin) <= self.tolerance
    (
      Torus(frame=f, major_radius=a, minor_radius=b, ..),
      Torus(frame=g, major_radius=c, minor_radius=d, ..),
    ) =>
      (a - c).abs() <= self.tolerance &&
      (b - d).abs() <= self.tolerance &&
      on_axis(f, g) &&
      f.origin.dist(g.origin) <= self.tolerance
    _ => false
  }
}

///|
/// Whether edge `e` is a seam of a curved surface.
fn BnetEdges::is_seam(self : BnetEdges, e : Int32) -> Bool raise SurfacesError {
  match self.faces(e) {
    [x, y] => !self.planar(x) && self.same(x, y)
    [x] => at(self.body.edges, e).uses.length() == 2 && !self.planar(x)
    _ => false
  }
}

///|
/// Whether edge `e` can be a piece of a longer one: between two faces, or free where `rim`.
fn BnetEdges::is_piece(
  self : BnetEdges,
  e : Int32,
  rim : Bool,
) -> Bool raise SurfacesError {
  let edge = at(self.body.edges, e)
  if edge.vertices.0 == edge.vertices.1 {
    return false
  }
  if rim {
    edge.uses.length() == 1
  } else {
    self.faces(e).length() == 2 && !self.is_seam(e)
  }
}

///|
/// The way edge `e` leaves its end `v`.
fn BnetEdges::leaving(
  self : BnetEdges,
  e : Int32,
  v : Int32,
) -> @values.Vec3? raise SurfacesError {
  let edge = at(self.body.edges, e)
  let (a, b) = edge.interval
  let c = edge.parameters()
  if edge.vertices.0 == v {
    bnet_unit(curve_at(c, a).1)
  } else {
    bnet_unit(-curve_at(c, b).1)
  }
}

///|
/// Whether edge `a`'s two faces touch at its end `v` though they cross along it.
fn BnetEdges::closes(
  self : BnetEdges,
  a : Int32,
  v : Int32,
) -> Bool raise SurfacesError {
  let edge = at(self.body.edges, a)
  let crossing = (t : Double) => {
    let normals = []
    for u in edge.uses {
      let face = at(self.body.faces, u.face)
      guard at(face.loops, u.loop_) is Edges(edges~) else { continue }
      let (uv, _) = pcurve_at(at(edges, u.position).pcurve, t)
      let (_, su, sv) = surface_at(
        face.nurbs.unwrap_or(face.surface),
        uv.x,
        uv.y,
      )
      match bnet_unit(su.cross(sv)) {
        Some(n) => normals.push(n)
        None => ()
      }
    }
    match normals {
      [m, n] => m.cross(n).len()
      _ => 0.0
    }
  }
  let (s, t) = edge.interval
  let near = @det.sin(BNET_RUN_ANGLE)
  crossing(if edge.vertices.0 == v { s } else { t }) <= near &&
  crossing((s + t) / 2.0) > near
}

///|
/// The edge that `a` runs on into through its end `v`: `runs_on`.
fn BnetEdges::runs_on(
  self : BnetEdges,
  a : Int32,
  v : Int32,
  rim : Bool,
) -> Int32? raise SurfacesError {
  let mut next = -1
  let mut seams = 0
  for i, e in self.body.edges {
    if i == a || (e.vertices.0 != v && e.vertices.1 != v) {
      continue
    }
    if self.is_seam(i) {
      seams += 1
      continue
    }
    // a second edge that is no seam: a corner, or a branch
    if next >= 0 || !self.is_piece(i, rim) {
      return None
    }
    next = i
  }
  if next < 0 || (rim && seams == 0) {
    return None
  }
  let (fa, fb) = (self.faces(a), self.faces(next))
  let one = (x : Int32, y : Int32) => {
    x == y || (!self.planar(x) && self.same(x, y))
  }
  let paired = match (fa, fb) {
    ([a0, a1], [b0, b1]) =>
      (one(a0, b0) && one(a1, b1)) || (one(a0, b1) && one(a1, b0))
    ([a0], [b0]) => !self.planar(a0) && one(a0, b0)
    _ => false
  }
  if !paired {
    return None
  }
  guard (self.leaving(a, v), self.leaving(next, v)) is (Some(da), Some(db)) else {
    return None
  }
  if da.dot(db) > -@det.cos(BNET_RUN_ANGLE) {
    return None
  }
  if !rim {
    let mut curved = true
    for f in fa {
      if self.planar(f) {
        curved = false
      }
    }
    if curved && self.closes(a, v) {
      return None
    }
  }
  Some(next)
}

///|
/// The pieces that are one edge to the user with `edge`, sorted: `whole_edge`, or `whole_rim`
/// where `rim`.
fn BnetEdges::whole(
  self : BnetEdges,
  edge : Int32,
  rim : Bool,
) -> Array[Int32] raise SurfacesError {
  if !self.is_piece(edge, rim) {
    return [edge]
  }
  let out = [edge]
  let mut k = 0
  while k < out.length() {
    let a = out[k]
    k += 1
    let (s, t) = at(self.body.edges, a).vertices
    for v in [s, t] {
      if out.length() >= BNET_PIECES {
        break
      }
      if self.runs_on(a, v, rim) is Some(next) && !out.contains(next) {
        out.push(next)
      }
    }
  }
  out.sort()
  out
}

///|
/// The edges nearest the points `picks`, each once, in pick order; with `whole`, each with the
/// other pieces of the edge the user sees after it.
fn bnet_picked(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  whole : Bool,
) -> Array[Int32] raise SurfacesError {
  let edges = []
  let seen = BnetEdges::of(body)
  let reach = @tess.body_size(body) * 0.05 + 1.0e-6
  for p in picks {
    guard record_edge_near(body, p, reach) is Some(e) else {
      raise Refused("no edge at \{say_point(p)}")
    }
    let pieces = if whole {
      match seen.whole(e, false) {
        [_] => seen.whole(e, true)
        pieces => pieces
      }
    } else {
      []
    }
    let pieces = if pieces.length() < BNET_PIECES { pieces } else { [] }
    for e in [e, ..pieces] {
      if !edges.contains(e) {
        edges.push(e)
      }
    }
  }
  edges
}

///|
/// The edges chained end to end, each with whether the chain runs along it, and whether the
/// chain closes: `chained`.
fn bnet_chained(
  body : @brep.Brep,
  edges : Array[Int32],
) -> (Array[(Int32, Bool)], Bool) raise SurfacesError {
  let uses : Map[Int32, Int32] = Map([])
  for e in edges {
    let (a, b) = at(body.edges, e).vertices
    for v in [a, b] {
      uses[v] = uses.get(v).unwrap_or(0) + 1
    }
  }
  for _, n in uses {
    if n > 2 {
      raise Refused("the edges branch: pick one chain")
    }
  }
  let mut open : Int32? = None
  for e in edges {
    let (a, b) = at(body.edges, e).vertices
    if uses.get(a) == Some(1) {
      open = Some(a)
      break
    }
    if uses.get(b) == Some(1) {
      open = Some(b)
      break
    }
  }
  let pool = edges.copy()
  // the first edge of the pool that ends at `v`, taken out of it
  let take = (v : Int32) => {
    for k, e in pool {
      let (a, b) = at(body.edges, e).vertices
      if a == v || b == v {
        pool.remove(k) |> ignore
        return Some((e, a == v))
      }
    }
    None
  }
  let closed = open is None
  let first = match open {
    Some(v) => take(v)
    None => pool.pop().map(e => (e, true))
  }
  guard first is Some(first) else { raise Refused("no edges") }
  let ends = (link : (Int32, Bool)) => {
    let (a, b) = at(body.edges, link.0).vertices
    if link.1 {
      (a, b)
    } else {
      (b, a)
    }
  }
  let (start, end) = ends(first)
  let mut here = end
  let chain = [first]
  while !(closed && here == start) {
    guard take(here) is Some(link) else { break }
    here = ends(link).1
    chain.push(link)
  }
  if !pool.is_empty() {
    raise Refused(
      if closed {
        "the edges form more than one loop"
      } else {
        "the edges form more than one chain"
      },
    )
  }
  (chain, closed)
}

///|
/// The chain of the edges picked: of the whole edges the user sees, or where those close on
/// themselves or don't chain, of the pieces as picked. `edge_chain`.
fn bnet_edge_chain(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
) -> Array[(Int32, Bool)] raise SurfacesError {
  let whole = try bnet_chained(body, bnet_picked(body, picks, true)) catch {
    Refused(_) => None
    e => raise e
  } noraise {
    (chain, closed) => if closed { None } else { Some(chain) }
  }
  match whole {
    Some(chain) => chain
    None => bnet_chained(body, bnet_picked(body, picks, false)).0
  }
}
