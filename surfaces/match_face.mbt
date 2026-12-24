// One face of a sheet rebuilt to meet a body's edges: `match_surface` of
// crates/kernel-solidcore/src/matchsurf.rs with the frames of
// crates/kernel-solidcore/src/bridge.rs. Left out: holes and notches of the face, which the
// original cuts again in the rebuilt one (`keep_holes`, `keep_side_trims`; `NotCovered`), and
// `seam_continuity`, which only its tests and reports use.

///|
/// Stations read along the seam and along the boundary kept.
const MATCH_STATIONS : Int32 = 33

///|
/// Samples each way of the grid the rebuilt surface is compared with the original on.
const MATCH_GRID : Int32 = 7

///|
/// How much faster than plain the cross-sections may leave each end.
let match_crowns : FixedArray[Double] = [-0.5, 0.0, 0.5, 1.0, 2.0]

///|
const MAX_FACE_PICKS : Int32 = 64

///|
/// How closely two faces of the target agree at the picked edges to count as one surface there:
/// normals in degrees, curvature, and its change.
const SUPPLY_DEG : Double = 0.05

///|
const SUPPLY_REL : Double = 2.0e-2

///|
const SUPPLY_CHANGE_REL : Double = 1.0e-1

///|
/// A side of a face's parameter rectangle: which parameter it pins (0: u), and at which end.
#derive(Eq)
priv struct BoxSide {
  pins : Int32
  high : Bool
}

///|
/// In the original's order.
let box_sides : FixedArray[BoxSide] = [
  { pins: 0, high: false, },
  { pins: 0, high: true, },
  { pins: 1, high: false, },
  { pins: 1, high: true, },
]

///|
fn BoxSide::opposite(self : BoxSide) -> BoxSide {
  { ..self, high: !self.high, }
}

///|
/// A face as its surface over its parameter box.
priv struct Tensor {
  surface : @brep.Surface
  finder : Finder
  box : ((Double, Double), (Double, Double))
}

///|
fn Tensor::of(face : @brep.Face) -> Tensor raise SurfacesError {
  let surface = face.nurbs.unwrap_or(face.surface)
  { surface, finder: Finder::of(surface), box: face.domain, }
}

///|
/// The parameter a side pins, and the range it runs over.
fn Tensor::pinned(self : Tensor, side : BoxSide) -> (Double, (Double, Double)) {
  let (own, along) = if side.pins == 0 {
    self.box
  } else {
    (self.box.1, self.box.0)
  }
  (if side.high { own.1 } else { own.0 }, along)
}

///|
/// The point at the share `t` of a side.
fn Tensor::on_side(
  self : Tensor,
  side : BoxSide,
  t : Double,
) -> @values.Vec3 raise SurfacesError {
  let (fixed, along) = self.pinned(side)
  let x = along.0 + (along.1 - along.0) * t
  let uv = if side.pins == 0 { v2(fixed, x) } else { v2(x, fixed) }
  surface_at(self.surface, uv.x, uv.y).0
}

///|
/// The surface's unit normal at its point nearest `p`, and how far that is.
fn Tensor::normal_near(
  self : Tensor,
  p : @values.Vec3,
) -> (@values.Vec3, Double)? raise SurfacesError {
  guard self.finder.nearest(p) is Some((uv, _)) else { return None }
  let (q, su, sv) = surface_at(self.surface, uv.x, uv.y)
  let n = su.cross(sv)
  let size = n.len()
  if size > 0.0 && size.is_finite() {
    Some((n.scale(1.0 / size), q.dist(p)))
  } else {
    None
  }
}

///|
/// The face the picks are on.
fn picked_face(
  body : @brep.Brep,
  tensors : Array[Tensor],
  picks : Array[@values.Vec3],
) -> Int32 raise SurfacesError {
  if picks.is_empty() ||
    picks.length() > MAX_FACE_PICKS ||
    picks.any(p => !is_whole(p)) {
    raise Refused("pick 1 to 64 points on the face to match")
  }
  let reach = placed_size(body) * 0.05 + 1.0e-6
  let mut found = -1
  for p in picks {
    let mut best = @double.infinity
    let mut hit = -1
    for i, t in tensors {
      if t.normal_near(p) is Some((_, d)) && d < best {
        best = d
        hit = i
      }
    }
    if hit < 0 || !(best <= reach) {
      raise Refused("no face of the body passes through \{say_point(p)}")
    }
    if found >= 0 && found != hit {
      raise Refused("the picks are on different faces: match one face")
    }
    found = hit
  }
  found
}

///|
/// The chain as the points at even parameters of each edge, both its ends included.
fn chain_points(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  per_edge : Int32,
) -> Array[(@values.Vec3, Int32, Double)] raise SurfacesError {
  let out = []
  for i, c in chain {
    let edge = at(body.edges, c.0)
    let (a, z) = if c.1 {
      edge.interval
    } else {
      (edge.interval.1, edge.interval.0)
    }
    for k in 0..<=per_edge {
      let t = a + (z - a) * k.to_double() / per_edge.to_double()
      out.push((curve_at(edge.parameters(), t).0, i, t))
    }
  }
  out
}

///|
/// The first of the ascending `lengths` that isn't below `s`, never the first of all.
fn length_at(lengths : Array[Double], s : Double) -> Int32 {
  let mut i = 1
  while i + 1 < lengths.length() && lengths[i] < s {
    i = i + 1
  }
  i
}

///|
fn lengths_of(line : Array[@values.Vec3]) -> Array[Double] {
  let out = [0.0]
  for i in 1..<line.length() {
    out.push(out[i - 1] + line[i - 1].dist(line[i]))
  }
  out
}

///|
/// The point halfway along a polyline.
fn halfway(line : Array[@values.Vec3]) -> @values.Vec3 raise SurfacesError {
  let lengths = lengths_of(line)
  let total = at(lengths, lengths.length() - 1)
  if !(total > 1.0e-9 && total.is_finite()) {
    raise Refused("the picked chain has no length")
  }
  let half = total * 0.5
  let i = length_at(lengths, half)
  let span = lengths[i] - lengths[i - 1]
  let t = if span > 1.0e-12 { (half - lengths[i - 1]) / span } else { 0.0 }
  line[i - 1] + (line[i] - line[i - 1]).scale(t)
}

///|
/// `MATCH_STATIONS` points evenly along the chain by the length of a fine polyline on it, each
/// on its edge's own curve.
fn seam_stations(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
) -> Array[(@values.Vec3, Int32, Double)] raise SurfacesError {
  let line = chain_points(body, chain, 64)
  let ends = (c : (Int32, Bool)) => {
    let (a, z) = at(body.edges, c.0).vertices
    if c.1 {
      (a, z)
    } else {
      (z, a)
    }
  }
  let closed = ends(at(chain, 0)).0 == ends(at(chain, chain.length() - 1)).1
  let lengths = lengths_of(line.map(s => s.0))
  let total = at(lengths, lengths.length() - 1)
  if !(total > 1.0e-9 && total.is_finite()) {
    raise Refused("the edge chain has no length")
  }
  Array::makei(MATCH_STATIONS, k => {
    total * k.to_double() / (MATCH_STATIONS - 1).to_double()
  }).map(s => {
    // a closed chain ends back on its first point
    let s = if closed && s >= total { 0.0 } else { fmin(s, total) }
    let i = length_at(lengths, s)
    let (lo, hi) = (line[i - 1], line[i])
    let span = lengths[i] - lengths[i - 1]
    let t = if span > 1.0e-12 && lo.1 == hi.1 {
      lo.2 + (hi.2 - lo.2) * fmin(fmax((s - lengths[i - 1]) / span, 0.0), 1.0)
    } else {
      lo.2
    }
    let edge = at(body.edges, at(chain, lo.1).0)
    (curve_at(edge.parameters(), t).0, lo.1, t)
  })
}

///|
/// The frames along a chain of `body`'s edges, leaving the face `t` along `leave`.
fn seam_frames(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  t : Tensor,
  leave : @values.Vec3,
  curved : Bool,
) -> Array[BlendFrame] raise SurfacesError {
  let stations = seam_stations(body, chain)
  let mut length = 0.0
  for i in 1..<stations.length() {
    length = length + stations[i - 1].0.dist(stations[i].0)
  }
  let close = fmax(length * 1.0e-4, 1.0e-6)
  stations.map(s => {
    guard t.finder.nearest(s.0) is Some((uv, d)) && d <= close else {
      raise Refused("a picked edge is not on the support surface")
    }
    frame_on(t.surface, uv, s.0, leave, curved)
  })
}

///|
/// How far `p` is from a polyline.
fn line_distance(line : Array[@values.Vec3], p : @values.Vec3) -> Double {
  let mut best = @double.infinity
  for i in 1..<line.length() {
    let (a, b) = (line[i - 1], line[i])
    let d = b.dist(a)
    let t = if d > 1.0e-12 {
      fmin(fmax((p - a).dot(b - a) / (d * d), 0.0), 1.0)
    } else {
      0.0
    }
    best = fmin(best, p.dist(a + (b - a).scale(t)))
  }
  best
}

///|
/// The side of the face nearest the chain: the one that moves.
fn Tensor::nearest_side(
  self : Tensor,
  line : Array[@values.Vec3],
) -> BoxSide raise SurfacesError {
  let mut best = @double.infinity
  let mut found = box_sides[0]
  for side in box_sides {
    let mut total = 0.0
    for k in 0..<17 {
      total = total +
        line_distance(line, self.on_side(side, k.to_double() / 16.0))
    }
    if total / 17.0 < best {
      best = total / 17.0
      found = side
    }
  }
  found
}

///|
fn middle_of(edge : @brep.Edge) -> @values.Vec3 raise SurfacesError {
  let (a, b) = edge.interval
  curve_at(edge.parameters(), 0.5 * (a + b)).0
}

///|
/// The face's own edges along a side of its box, end to end.
fn side_edges(
  body : @brep.Brep,
  face : @brep.Face,
  t : Tensor,
  side : BoxSide,
  tol : Double,
) -> Array[(Int32, Bool)] raise SurfacesError {
  let (fixed, along) = t.pinned(side)
  let band = fmax((along.1 - along.0).abs(), 1.0e-12) * 1.0e-3
  let pool : Array[Int32] = []
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      guard t.finder.nearest(middle_of(at(body.edges, u.edge))) is Some((uv, d)) &&
        d <= tol else {
        continue
      }
      let x = if side.pins == 0 { uv.x } else { uv.y }
      if (x - fixed).abs() <= band && !pool.contains(u.edge) {
        pool.push(u.edge)
      }
    }
  }
  if pool.is_empty() {
    raise Refused("the face has no edges along the boundary a match would keep")
  }
  let ends = (e : Int32) => at(body.edges, e).vertices
  let touching = (v : Int32) => {
    pool.search_by(e => {
      match body.edges.get(e) {
        Some(x) => x.vertices.0 == v || x.vertices.1 == v
        None => false
      }
    })
  }
  let first = pool.remove(0)
  let chain = [(first, true)]
  let mut end = ends(first).1
  let mut start = ends(first).0
  while touching(end) is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = a == end
    end = if forward { z } else { a }
    chain.push((e, forward))
  }
  while touching(start) is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = z == start
    start = if forward { a } else { z }
    chain.insert(0, (e, forward))
  }
  if !pool.is_empty() {
    raise Refused(
      "the face's edges along that boundary do not run on from one another",
    )
  }
  chain
}

///|
/// The sides of the box that the point of the surface nearest `p` is on, within `reach`.
fn Tensor::sides_at(
  self : Tensor,
  p : @values.Vec3,
  reach : Double,
) -> Array[BoxSide] raise SurfacesError {
  guard self.finder.nearest(p) is Some((uv, _)) else { return [] }
  let q = surface_at(self.surface, uv.x, uv.y).0
  let out = []
  for side in box_sides {
    let (fixed, _) = self.pinned(side)
    let on = if side.pins == 0 { v2(fixed, uv.y) } else { v2(uv.x, fixed) }
    if surface_at(self.surface, on.x, on.y).0.dist(q) <= reach {
      out.push(side)
    }
  }
  out
}

///|
/// Refuses what the original cuts again in the rebuilt face: holes, and notches cut into a side
/// between the one that moves and the one kept (`side_trims`).
fn refuse_cuts(
  body : @brep.Brep,
  face : @brep.Face,
  t : Tensor,
  near : BoxSide,
  far : Array[(Int32, Bool)],
  tol : Double,
) -> Unit raise SurfacesError {
  let mut outer : Array[@brep.OrientedEdge]? = None
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    if !edges.any(u => far.any(c => c.0 == u.edge)) {
      raise NotCovered("the holes of a matched face")
    }
    if outer is None {
      outer = Some(edges)
    }
  }
  guard outer is Some(outer) else { return }
  let reach = (e : @brep.Edge) => 2.0 * fmax(e.tolerance, tol)
  let along = outer.map(u => {
    let e = at(body.edges, u.edge)
    !t.sides_at(middle_of(e), reach(e)).is_empty()
  })
  guard along.search_by(a => a) is Some(first) else { return }
  let count = outer.length()
  // The one side between its corners that an end of a run is on.
  let inside = (u : @brep.OrientedEdge, head : Bool) => {
    let e = at(body.edges, u.edge)
    let (a, b) = e.interval
    let p = curve_at(e.parameters(), if u.forward == head { a } else { b }).0
    let sides = t.sides_at(p, reach(e))
    if sides.any(s => s.pins == near.pins) {
      []
    } else {
      sides
    }
  }
  let mut run : (@brep.OrientedEdge, @brep.OrientedEdge)? = None
  for k in 1..<=count {
    let i = (first + k) % count
    let u = at(outer, i)
    if !at(along, i) {
      run = match run {
        None => Some((u, u))
        Some((head, _)) => Some((head, u))
      }
      continue
    }
    if run is Some((head, tail)) {
      let z = inside(tail, false)
      if inside(head, true).any(s => z.contains(s)) {
        raise NotCovered("a notch in a side of a matched face")
      }
    }
    run = None
  }
}

///|
/// The angle between two planes of unit normals, in degrees.
fn planes_apart(a : @values.Vec3, b : @values.Vec3) -> Double {
  @det.acos(fmin(a.dot(b).abs() / (a.len() * b.len()), 1.0)) *
  (180.0 / @det.acos(-1.0))
}

///|
/// How the target's faces beside the picked edges agree there: the highest order it holds.
fn supplied(
  target : @brep.Brep,
  chain : Array[(Int32, Bool)],
  sides : Array[(Tensor, Double)],
  leave : @values.Vec3,
) -> Int32 raise SurfacesError {
  let (first, best) = at(sides, 0)
  let others = sides.iter().drop(1).filter(s => s.1 >= 0.5 * best).collect()
  if others.is_empty() {
    return 3
  }
  let size = placed_size(target)
  let own = seam_frames(target, chain, first, leave, true)
  let mut order = 3
  for other in others {
    // A face that can't be read along the whole chain says nothing.
    let theirs = seam_frames(target, chain, other.0, leave, true) catch {
      Refused(_) => continue
      e => raise e
    }
    let mut deg = 0.0
    let mut bend = 0.0
    let mut change = 0.0
    for i, a in own {
      let b = theirs[i]
      if first.normal_near(a.p) is Some((m, _)) &&
        other.0.normal_near(b.p) is Some((n, _)) {
        deg = fmax(deg, planes_apart(m, n))
      }
      let scale = fmax(fmax(a.bend.len(), b.bend.len()), 1.0 / size)
      bend = fmax(bend, (a.bend - b.bend).len() / scale)
      let scale3 = fmax(fmax(a.change.len(), b.change.len()), scale / size)
      change = fmax(change, (a.change - b.change).len() / scale3)
    }
    if deg > SUPPLY_DEG {
      order = 0
    }
    if bend > SUPPLY_REL && order > 0 {
      order = 1
    }
    if change > SUPPLY_CHANGE_REL && order > 1 {
      order = 2
    }
  }
  order
}

///|
/// The mean square distance of a net's surface from the original.
fn strays(
  u : Array[Double],
  v : Array[Double],
  net : Array[Array[@values.Vec3]],
  original : Tensor,
) -> Double raise SurfacesError {
  let mut sum = 0.0
  let mut n = 0
  let share = (i : Int32) => i.to_double() / (MATCH_GRID - 1).to_double()
  for i in 0..<MATCH_GRID {
    for j in 0..<MATCH_GRID {
      let (q, _, _) = net_at(u, v, net, h_of_point, share(j), share(i))
      if original.normal_near(q) is Some((_, d)) && d.is_finite() {
        sum = sum + d * d
        n = n + 1
      }
    }
  }
  if n == 0 {
    raise Broken("the original surface cannot be sampled")
  }
  (sum / n.to_double()).sqrt()
}

///|
/// The face of the sheet `body` picked by `faces`, rebuilt so that its side nearest the chain of
/// `target`'s edges picked by `edges` lies on that chain and holds the continuity `order` (0 … 3
/// for G0 … G3) to the target there; the side opposite stays. The sheet returned is that face.
pub fn match_surface(
  body : @brep.Brep,
  faces : Array[@values.Vec3],
  target : @brep.Brep,
  edges : Array[@values.Vec3],
  order : Int32,
) -> Made raise SurfacesError {
  let tensors = body.faces.map(f => Tensor::of(f))
  let index = picked_face(body, tensors, faces)
  let face = at(body.faces, index)
  let original = tensors[index]
  let chain = open_chain(target, edges)
  let line = chain_points(target, chain, 32).map(s => s.0)
  let near = original.nearest_side(line)
  let far = near.opposite()
  let tol = placed_size(body) * 1.0e-6 + 1.0e-9
  let far_edges = side_edges(body, face, original, far, tol)
  let seam = halfway(line)
  let leave = original.on_side(far, 0.5) - seam
  guard leave.len() > 0.0 && leave.len().is_finite() else {
    raise Refused(
      "the far boundary sits on the picked chain: there is nothing to match",
    )
  }
  let leave = leave.scale(1.0 / leave.len())
  // The target's faces that bound the whole chain and hold the way the match leaves, the one
  // that holds it best first.
  let sides : Array[(Tensor, Double)] = []
  let on_target = placed_size(target) * 1.0e-6 + 1.0e-9
  for i, f in target.faces {
    if !chain
      .iter()
      .all(c => target.edges.get(c.0) is Some(e) && e.uses.any(u => u.face == i)) {
      continue
    }
    let t = Tensor::of(f)
    guard t.normal_near(seam) is Some((n, d)) && d <= on_target else {
      continue
    }
    let keeps = (leave - n.scale(leave.dot(n))).len()
    if keeps >= MIN_IN_PLANE {
      let mut k = sides.length()
      while k > 0 && sides[k - 1].1 < keeps {
        k = k - 1
      }
      sides.insert(k, (t, keeps))
    }
  }
  if sides.is_empty() {
    raise Refused(
      "no face of the target holds the picked edges in the direction the match leaves in: pick the chain of a face the surface can continue",
    )
  }
  let holds = supplied(target, chain, sides, leave)
  if order > holds {
    raise Refused(
      "the target's own surfaces part company at the picked edges: they hold only g\{holds} there, so a seam cannot hold g\{order}",
    )
  }
  let support = sides[0].0
  let mut from = seam_frames(target, chain, support, leave, order > 1)
  let to = seam_frames(body, far_edges, original, -leave, false)
  let apart = (turned : Bool) => {
    let mut sum = 0.0
    for i, f in from {
      sum = sum + f.p.dist(to[if turned { to.length() - 1 - i } else { i }].p)
    }
    sum
  }
  if apart(true) < apart(false) {
    from = from.rev()
  }
  for i, f in from {
    if !(f.p.dist(to[i].p) > 1.0e-9) {
      raise Refused("the two boundaries meet: there is no room for a bridge")
    }
  }
  refuse_cuts(body, face, original, near, far_edges, tol)
  let mut best = @double.infinity
  let mut made = None
  for a in match_crowns {
    for b in match_crowns {
      let (u, v, net) = blend_net([from, to], (order, 1), (a, b))
      let stray = strays(u, v, net, original)
      if made is None || stray < best {
        best = stray
        made = Some((u, v, net))
      }
    }
  }
  guard made is Some((u, v, net)) else {
    raise Broken("no crown built a surface")
  }
  // The face takes the target's own side at the seam.
  let surface : @brep.Surface = Spline(u_knots=u, v_knots=v, points=net)
  let whole : Tensor = {
    surface,
    finder: Finder::of(surface),
    box: ((0.0, 1.0), (0.0, 1.0)),
  }
  let forward = !(whole.normal_near(seam) is Some((m, _)) &&
    support.normal_near(seam) is Some((n, _)) &&
    m.dot(n) < 0.0)
  net_sheet(u, v, net, forward~, from={
    origins: [Face(operand=0, face=index)],
    change: Modified,
  })
}
