// A patch on a closed loop of a body's edges: `patch_edges_across`, `picked_loop`,
// `closed_chain`, `iso_edge`, `Beside`, `general_fill`, `quilt_body`, `refuse_flat_corners` of
// crates/kernel-solidcore/src/fill.rs, and `FlatLoop` of
// solidcore/crates/cad-geom/src/flat_loop.rs. The height field of a plain patch is in
// height_fill.mbt. Left out: loops whose edges lie on several bodies, and what fill_fit.mbt
// leaves out.

///|
/// How far (degrees) a patch's normal may turn from its neighbour's along the loop.
const PATCH_ANGLE_TOL_DEG : Double = 0.05

///|
/// How far (degrees) the loop may turn at a vertex for it not to be a corner.
const CORNER_TURN_DEG : Double = 1.0

///|
/// What a patch on a loop of edges is asked for: the continuity (0 … 4 for G0 … G4) with the
/// face beside each edge, and that of edges picked on their own; points it passes through; and
/// how full its middle is.
pub(all) struct PatchSpec {
  continuity : Int32
  edges : Array[(@values.Vec3, Int32)]
  points : Array[@values.Vec3]
  crown : Double
}

///|
/// The edge nearest `p` by points along each, within `reach`.
fn record_edge_near(
  body : @brep.Brep,
  p : @values.Vec3,
  reach : Double,
) -> Int32? raise SurfacesError {
  let mut best = @double.infinity
  let mut found = -1
  for i, e in body.edges {
    let (a, b) = e.interval
    let c = e.parameters()
    for k in 0..<=32 {
      let (q, _) = curve_at(c, a + (b - a) * k.to_double() / 32.0)
      let d = q.dist(p)
      if d < best {
        best = d
        found = i
      }
    }
  }
  if found >= 0 && best <= reach {
    Some(found)
  } else {
    None
  }
}

///|
/// The closed loop the picked edges form, each with whether the loop runs along it: from the
/// last one picked, run its own way.
fn closed_chain(
  body : @brep.Brep,
  picked : Array[Int32],
) -> Array[(Int32, Bool)] raise SurfacesError {
  let ends = (e : Int32) => at(body.edges, e).vertices
  let uses = Array::make(body.vertices.length(), 0)
  for e in picked {
    let (a, z) = ends(e)
    put(uses, a, at(uses, a) + 1)
    put(uses, z, at(uses, z) + 1)
  }
  if uses.any(n => n > 2) {
    raise Refused("the edges branch: pick one chain")
  }
  if uses.any(n => n == 1) {
    raise Refused("the edges do not form a closed loop")
  }
  let left = picked.copy()
  guard left.pop() is Some(first) else {
    raise Refused("the edges do not form a closed loop")
  }
  let (start, end) = ends(first)
  let mut here = end
  let chain = [(first, true)]
  while here != start {
    let mut next = None
    for i, e in left {
      let (a, z) = ends(e)
      if a == here || z == here {
        next = Some(i)
        break
      }
    }
    guard next is Some(i) else {
      raise Refused("the edges do not form a closed loop")
    }
    let e = left.remove(i)
    let (a, z) = ends(e)
    let forward = a == here
    here = if forward { z } else { a }
    chain.push((e, forward))
  }
  if !left.is_empty() {
    raise Refused("the edges do not form a closed loop")
  }
  chain
}

///|
/// An edge of the loop as a B-spline on its interval, run the loop's way, its ends on the edge's
/// vertices.
fn iso_edge(
  body : @brep.Brep,
  e : Int32,
  forward : Bool,
) -> Form raise SurfacesError {
  let edge = at(body.edges, e)
  let form = form_of(edge.parameters(), edge.interval)
  let form = if forward { form } else { form.back() }
  let points = form.points.copy()
  guard points.length() >= 2 && points.all(h => h.w > 0.0) else {
    raise Refused(
      "not supported yet: a general patch on edge \{e}, whose weights are not all positive",
    )
  }
  let (a, z) = if forward {
    edge.vertices
  } else {
    (edge.vertices.1, edge.vertices.0)
  }
  let last = points.length() - 1
  points[0] = hp(at(body.vertices, a).point, points[0].w)
  points[last] = hp(at(body.vertices, z).point, points[last].w)
  { ..form, points, }
}

///|
/// The face beside an edge of the loop, read at points of the edge.
priv struct Beside {
  edge : @brep.Edge
  surface : @brep.Surface
  pcurve : @brep.Curve2
  /// Which side of the surface is outward.
  side : Double
  /// Whether the face's boundary runs the edge the loop's way.
  along : Bool
  forward : Bool
  order : Int32
  reach : Double
}

///|
fn Beside::new(
  body : @brep.Brep,
  e : Int32,
  forward : Bool,
  order : Int32,
  size : Double,
) -> Beside raise SurfacesError {
  let edge = at(body.edges, e)
  guard edge.uses is [used] else {
    raise Refused(
      "an edge of the loop lies between two faces: g1 and up need the one face beside it",
    )
  }
  let face = at(body.faces, used.face)
  let mut outward = true
  for s in body.shells {
    if s is Faces(faces~, ..) &&
      faces.search_by(f => f.face == used.face) is Some(k) {
      outward = faces[k].forward
      break
    }
  }
  guard at(face.loops, used.loop_) is Edges(edges~) else {
    raise Broken("a face's loop")
  }
  let own = at(edges, used.position)
  // A face's boundary runs counter-clockwise about its outward normal: the record's loops run so
  // about the natural normal, reversed where the outward side is the other.
  {
    edge,
    surface: match face.nurbs {
      Some(s) => s
      None => face.surface
    },
    pcurve: own.pcurve,
    side: if outward {
      1.0
    } else {
      -1.0
    },
    along: (own.forward == outward) == forward,
    forward,
    order,
    reach: fmax(size * 1.0e-4, 1.0e-6),
  }
}

///|
/// The face's conditions at parameter `t` of the loop's edge. `None` where the edge has no
/// tangent.
fn Beside::across(self : Beside, t : Double) -> Across? raise SurfacesError {
  let (a, z) = self.edge.interval
  let tau = if self.forward { t } else { a + z - t }
  let (p, d) = curve_at(self.edge.parameters(), tau)
  let l = d.len()
  guard l > 0.0 && l.is_finite() else { return None }
  let tangent = d.scale((if self.forward { 1.0 } else { -1.0 }) / l)
  // The edge's own point on the face, from its trim, brought onto the edge.
  let (start, _) = pcurve_at(self.pcurve, tau)
  let mut uv = start
  let mut best = @double.infinity
  let mut here = start
  for _ in 0..<12 {
    let (q, su, sv) = surface_at(self.surface, here.x, here.y)
    let r = p - q
    let far = r.len()
    if !(far < best) {
      break
    }
    best = far
    uv = here
    let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
    let det = e * g - f * f
    if !(det > 0.0) {
      break
    }
    let (bu, bv) = (r.dot(su), r.dot(sv))
    here = v2(
      here.x + (g * bu - f * bv) / det,
      here.y + (e * bv - f * bu) / det,
    )
  }
  if !(best <= self.reach) {
    raise Refused("a picked edge is not on the face beside it")
  }
  let (_, su, sv) = surface_at(self.surface, uv.x, uv.y)
  let normal = unit_of(su.cross(sv)).scale(self.side)
  let boundary = if self.along { tangent } else { tangent.scale(-1.0) }
  let leave = unit_of(boundary.cross(normal))
  if self.order < 2 {
    return Some({ normal, leave, jet: None, })
  }
  let partials = fill_partials(self.surface, uv, self.order)
  guard jet_of(partials, normal, leave, self.order) is Some(jet) else {
    raise Refused(
      "not supported yet: g\{self.order} to a face whose surface has no derivatives of order \{self.order} there",
    )
  }
  Some({ normal, leave, jet: Some(jet), })
}

///|
/// The plane of the loop, its normal the one the loop runs counter-clockwise about, when every
/// control point of its edges is within `tol` of it.
fn loop_plane(
  edges : Array[Form],
  tol : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? raise SurfacesError {
  let points = []
  for e in edges {
    let c = e.curve()
    let (a, b) = e.domain()
    for k in 0..<16 {
      points.push(curve_at(c, a + (b - a) * k.to_double() / 16.0).0)
    }
  }
  let mut mean = v3(0.0, 0.0, 0.0)
  for p in points {
    mean = mean + p
  }
  mean = mean.scale(1.0 / points.length().to_double())
  let mut n = v3(0.0, 0.0, 0.0)
  for i, p in points {
    n = n + (p - mean).cross(points[(i + 1) % points.length()] - mean)
  }
  let l = n.len()
  guard l > 1.0e-12 && l.is_finite() else { return None }
  n = n.scale(1.0 / l)
  for e in edges {
    for h in e.points {
      if !((plain(h) - mean).dot(n).abs() <= tol) {
        return None
      }
    }
  }
  let t = if n.x.abs() < 0.9 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) }
  let u = unit_of(t - n.scale(t.dot(n)))
  Some((mean, u, n.cross(u)))
}

///|
/// The diameter of a ball holding the body's vertices, near the smallest (Ritter's): what the
/// tolerances are taken from. The original's is the smallest.
fn placed_size(body : @brep.Brep) -> Double {
  let points = body.vertices.map(v => v.point)
  guard points.get(0) is Some(first) else { return @tess.body_size(body) }
  let farthest = (from : @values.Vec3) => {
    let mut best = from
    for p in points {
      if p.dist(from) > best.dist(from) {
        best = p
      }
    }
    best
  }
  let a = farthest(first)
  let b = farthest(a)
  let mut center = (a + b).scale(0.5)
  let mut radius = a.dist(b) * 0.5
  for p in points {
    let d = p.dist(center)
    if d > radius {
      radius = (radius + d) * 0.5
      center = p + (center - p).scale(radius / d)
    }
  }
  2.0 * radius
}

///|
/// The patch on the closed loop of `body`'s edges picked by `picks`, one face bounded by the
/// body's own edges: the loop's plane when it is flat and only G0 is asked, else a surface
/// fitted to meet the faces beside it. The face has no origins.
pub fn patch_edges(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  spec : PatchSpec,
) -> Made raise SurfacesError {
  if picks.is_empty() || picks.length() > 10_000 {
    raise Refused("pick the edges of a closed loop")
  }
  if !(spec.crown >= -0.9 && spec.crown <= 3.0) {
    raise Refused("a patch's crown must be between -0.9 and 3")
  }
  if spec.edges.length() > 10_000 || !spec.edges.all(e => e.0.is_finite()) {
    raise Refused(
      "pick at most 10000 edges, each by a finite point, for their continuity",
    )
  }
  if spec.points.length() > 64 || !spec.points.all(p => p.is_finite()) {
    raise Refused("a patch passes through at most 64 finite points")
  }
  let in_order = (g : Int32) => g >= 0 && g <= MAX_CONTINUITY
  guard in_order(spec.continuity) && spec.edges.all(e => in_order(e.1)) else {
    raise NotCovered("a patch of this continuity")
  }
  body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  let size = @tess.body_size(body)
  let reach = size * 0.05 + 1.0e-6
  let picked = []
  for p in picks {
    guard record_edge_near(body, p, reach) is Some(e) else {
      raise Refused("no edge at \{say_point(p)}")
    }
    if !picked.contains(e) {
      picked.push(e)
    }
  }
  let chain = closed_chain(body, picked)
  let orders = chain.map(_ => spec.continuity)
  for item in spec.edges {
    guard record_edge_near(body, item.0, reach) is Some(e) else {
      raise Refused("no edge at \{say_point(item.0)}")
    }
    guard chain.search_by(c => c.0 == e) is Some(k) else {
      raise Refused("a continuity pick is not on an edge of the loop")
    }
    orders[k] = item.1
  }
  let edges = chain.map(c => iso_edge(body, c.0, c.1))
  let placed = placed_size(body)
  let tol = fmax(placed * 1.0e-6, 1.0e-5)
  if spec.continuity == 0 && spec.points.is_empty() && spec.edges.is_empty() {
    if loop_plane(edges, fmax(placed * 1.0e-7, 1.0e-6)) is Some((o, x, y)) {
      let trims = edges.map(e => e.on_plane(o, x, y))
      return one_face(
        body,
        chain,
        Plane(origin=o, u_axis=x, v_axis=y),
        trims,
        tol,
      )
    }
    // The height field over the loop's plane; a loop that has none and asks for no crown takes
    // the general fill below.
    if height_patch(body, chain, spec.crown, tol, None) is Some(made) {
      return made
    }
  }
  if spec.crown != 0.0 && orders.all(g => g == 0) {
    raise Refused(
      "not supported yet: a crown on a patch through points with no g1 or higher edge",
    )
  }
  if chain.length() > 16 {
    raise Refused(
      "not supported yet: a general patch on a loop of \{chain.length()} edges (one to 16)",
    )
  }
  let whole = fmax(size, 1.0e-6)
  let beside : Array[Beside?] = chain.mapi((k, c) => {
    if orders[k] == 0 {
      None
    } else {
      Some(Beside::new(body, c.0, c.1, orders[k], whole))
    }
  })
  let fill = iso_fill(
    edges,
    (k, t) => {
      match at(beside, k) {
        Some(b) => b.across(t)
        None => None
      }
    },
    {
      tol,
      angle_tol: PATCH_ANGLE_TOL_DEG * PI / 180.0,
      crown: spec.crown,
      corner_turn: CORNER_TURN_DEG * PI / 180.0,
      points: spec.points,
    },
  )
  fill.patch.refuse_flat_corners()
  // Each edge runs straight along its side of the patch.
  let turned = []
  let trims = []
  for s, side in fill.sides {
    let (a, b) = side_uv(s)
    let on = (x : Double) => v2(a.x + (b.x - a.x) * x, a.y + (b.y - a.y) * x)
    for sp in side {
      turned.push(at(chain, sp.edge))
      trims.push(uv_line(on(sp.at.0), on(sp.at.1), sp.range))
    }
  }
  one_face(body, turned, fill.patch.surface(), trims, tol)
}

///|
/// Refuses a patch with a corner where its two directions run parallel.
fn FillPatch::refuse_flat_corners(self : FillPatch) -> Unit raise SurfacesError {
  for uv in [v2(0.0, 0.0), v2(1.0, 0.0), v2(1.0, 1.0), v2(0.0, 1.0)] {
    if self.pole && uv.x == 0.0 {
      continue
    }
    let a = self.eval(uv, 1, 0)
    let b = self.eval(uv, 0, 1)
    if !(a.cross(b).len() > 1.0e-3 * a.len() * b.len()) {
      let p = self.eval(uv, 0, 0)
      raise Refused(
        "patch: the patch's two directions run parallel at its corner at \{say_point(p)}, which the kernel's check (and so Stitch) refuses. A patch gets such a corner where two edges of the loop meet tangent to each other and the loop turns back there: fill a loop whose edges meet at an angle at every corner",
      )
    }
  }
}

///|
/// The sheet of one face on `surface` bounded by the chain of `body`'s own edges, `trims` each
/// edge's in the face's parameters, run the loop's way over the edge's interval.
fn one_face(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  surface : @brep.Surface,
  trims : Array[@brep.Curve2],
  gap : Double,
) -> Made raise SurfacesError {
  let net = Net::new(gap)
  let vertex : Map[Int32, Int32] = Map([])
  let vertex_of = (v : Int32) => {
    match vertex.get(v) {
      Some(n) => n
      None => {
        let n = net.vertices.length()
        let own = at(body.vertices, v)
        // What holds a surface `gap` from it.
        net.vertices.push({ ..own, tolerance: fmax(own.tolerance, 4.0 * gap), })
        vertex[v] = n
        n
      }
    }
  }
  let uses = []
  for i, c in chain {
    let (e, forward) = c
    let own = at(body.edges, e)
    let trim = at(trims, i)
    let pcurve = if forward { trim } else { form2(trim).back().flat() }
    let ends = (vertex_of(own.vertices.0), vertex_of(own.vertices.1))
    uses.push({ edge: net.edges.length(), forward, pcurve, })
    net.edges.push({
      curve: own.curve,
      nurbs: own.nurbs,
      interval: own.interval,
      ends,
      tolerance: fmax(own.tolerance, 2.0 * gap),
    })
  }
  let loops = [uses]
  let domain = if surface is Plane(..) {
    guard uv_box(loops) is Some(domain) else {
      raise Refused("the loop has no area")
    }
    domain
  } else {
    ((0.0, 1.0), (0.0, 1.0))
  }
  net.faces.push({
    surface,
    nurbs: None,
    domain,
    loops,
    forward: true,
    from: { origins: [], change: Generated, },
  })
  net.made()
}
