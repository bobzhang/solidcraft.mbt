// New in this port, not ported: whether two bodies touch. The original asks its kernel for the
// least distance of the exact faces (`touches_within` of crates/kernel-solidcore/src/distance.rs,
// `meets_exact` of body.rs); here the corners, the edges and the turning points of round faces
// are looked at, on the exact surfaces, with a mesh to tell where a face ends.
// `part_touching` is `separate_touching` of crates/doc/src/eval.rs.

///|
/// The triangles `from` up to `to` of a mesh, in a box, or two such.
priv struct Branch {
  box : Box
  from : Int32
  to : Int32
  parts : (Int32, Int32)?
}

///|
/// A tree over a face's triangles; `work` counts the points looked at and the boxes and
/// triangles they are held against.
priv struct Tree {
  corners : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
  branches : Array[Branch]
  work : Ref[Int32]
}

///|
fn Tree::of(
  corners : Array[(@values.Vec3, @values.Vec3, @values.Vec3)],
  work : Ref[Int32],
) -> Tree {
  let branches : Array[Branch] = []
  let corners = corners.copy()
  let middle = (t : (@values.Vec3, @values.Vec3, @values.Vec3)) => {
    t.0 + t.1 + t.2
  }
  letrec grow = (from : Int32, to : Int32) => {
    let points = []
    for k in from..<to {
      let (a, b, c) = corners[k]
      points.append([a, b, c])
    }
    let box = box_of(points.iter())
    let at = branches.length()
    branches.push({ box, from, to, parts: None, })
    if to - from > 4 {
      let size = box.hi - box.lo
      let along = if size.x >= size.y && size.x >= size.z {
        (p : @values.Vec3) => p.x
      } else if size.y >= size.z {
        (p : @values.Vec3) => p.y
      } else {
        (p : @values.Vec3) => p.z
      }
      let row = corners[from:to].to_owned()
      row.sort_by((a, b) => along(middle(a)).compare(along(middle(b))))
      for k, t in row {
        corners[from + k] = t
      }
      let half = (from + to) / 2
      let left = grow(from, half)
      let right = grow(half, to)
      branches[at] = { ..branches[at], parts: Some((left, right)), }
    }
    at
  }
  if !corners.is_empty() {
    ignore(grow(0, corners.length()))
  }
  { corners, branches, work, }
}

///|
/// Whether the point lies within `reach` of a triangle.
fn Tree::holds(self : Tree, p : @values.Vec3, reach : Double) -> Bool {
  let stack = if self.branches.is_empty() { [] } else { [0] }
  let point : Box = { lo: p, hi: p, }
  while stack.pop() is Some(at) {
    let branch = self.branches[at]
    self.work.val += 1
    if branch.box.grown(reach).apart(point) {
      continue
    }
    if branch.parts is Some((a, b)) {
      stack.push(b)
      stack.push(a)
      continue
    }
    for k in branch.from..<branch.to {
      let (a, b, c) = self.corners[k]
      self.work.val += 1
      if from_triangle(p, a, b, c) <= reach {
        return true
      }
    }
  }
  false
}

///|
/// Whether a corner or the middle of one of its triangles lies within `reach` of the other's.
fn Tree::comes_to(self : Tree, other : Tree, reach : Double) -> Bool {
  if self.branches.is_empty() || other.branches.is_empty() {
    return false
  }
  let stack = [(0, 0)]
  while stack.pop() is Some((i, j)) {
    let (one, two) = (self.branches[i], other.branches[j])
    self.work.val += 1
    if one.box.grown(reach).apart(two.box) {
      continue
    }
    match (one.parts, two.parts) {
      (Some((a, b)), _) if two.parts is None || one.box.size() >= two.box.size() => {
        stack.push((b, j))
        stack.push((a, j))
      }
      (_, Some((a, b))) => {
        stack.push((i, b))
        stack.push((i, a))
      }
      _ =>
        for k in one.from..<one.to {
          let t = self.corners[k]
          for p in [t.0, t.1, t.2, (t.0 + t.1 + t.2).scale(1.0 / 3.0)] {
            for m in two.from..<two.to {
              let (a, b, c) = other.corners[m]
              self.work.val += 1
              if from_triangle(p, a, b, c) <= reach {
                return true
              }
            }
          }
        }
    }
  }
  false
}

///|
/// A face as `come_within` looks at it.
priv struct NearFace {
  surface : Analytic?
  mesh : Tree
  box : Box
  edges : Array[Int32]
  /// The curves of `edges`.
  rim : Array[@brep.Edge]
}

///|
priv struct NearBody {
  brep : @brep.Brep
  faces : Array[NearFace]
  /// How far the mesh may be from the body.
  slack : Double
}

///|
fn box_of(points : Iter[@values.Vec3]) -> Box {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = @values.vec3(-inf, -inf, -inf)
  for p in points {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  { lo, hi, }
}

///|
fn NearBody::of(brep : @brep.Brep, work : Ref[Int32]) -> NearBody raise Failure {
  let mesh = @tess.tessellate(brep, Display(Fine)) catch {
    e => raise NotCovered("telling whether bodies touch (\{e.message()})")
  }
  let corners : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]] = Array::makei(
    brep.faces.length(),
    _ => [],
  )
  for k, t in mesh.triangles {
    guard mesh.face_of_triangle.get(k) is Some(i) &&
      corners.get(i) is Some(list) &&
      mesh.positions.get(t.0) is Some(a) &&
      mesh.positions.get(t.1) is Some(b) &&
      mesh.positions.get(t.2) is Some(c) else {
      continue
    }
    list.push((a, b, c))
  }
  let edges : Array[Array[Int32]] = Array::makei(brep.faces.length(), _ => [])
  for e, edge in brep.edges {
    for u in edge.uses {
      if edges.get(u.face) is Some(list) && !list.contains(e) {
        list.push(e)
      }
    }
  }
  let slack = box_of(mesh.positions.iter()).size() * 4.0e-4 + 1.0e-7
  let faces = brep.faces.mapi((i, face) => {
    let points = []
    for t in corners[i] {
      points.push(t.0)
      points.push(t.1)
      points.push(t.2)
    }
    {
      surface: analytic_of(face.surface),
      mesh: Tree::of(corners[i], work),
      box: box_of(points.iter()).grown(slack),
      edges: edges[i],
      rim: edges[i].filter_map(e => brep.edges.get(e)),
    }
  })
  { brep, faces, slack, }
}

///|
fn from_triangle(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Double {
  let ab = b - a
  let ac = c - a
  let n = ab.cross(ac)
  let nn = n.dot(n)
  if nn > 0.0 {
    let ap = p - a
    let v = ap.cross(ac).dot(n) / nn
    let w = ab.cross(ap).dot(n) / nn
    if v >= 0.0 && w >= 0.0 && v + w <= 1.0 {
      return (ap.dot(n) / nn.sqrt()).abs()
    }
  }
  fmin(
    from_segment(p, a, b),
    fmin(from_segment(p, b, c), from_segment(p, c, a)),
  )
}

///|
/// Whether the point is on the face, as well as its mesh tells.
fn NearFace::holds(self : NearFace, p : @values.Vec3, slack : Double) -> Bool {
  self.mesh.holds(p, slack)
}

///|
/// Whether a point of the face's surface is on the face or within `reach` of it. Beside a
/// curved edge the mesh doesn't tell: there it is asked further off, straight away from the
/// edge.
fn NearFace::covers(
  self : NearFace,
  p : @values.Vec3,
  slack : Double,
  reach : Double,
) -> Bool {
  if !self.holds(p, slack + reach) {
    return false
  }
  guard self.surface is Some(surface) else { return true }
  let reach = reach + slack * 1.0e-4
  let mut off = @double.infinity
  let mut at = p
  for edge in self.rim {
    if edge_reach(edge.curve, p) < off {
      let q = nearest_on_edge(edge, p)
      let d = (q - p).len()
      if d < off {
        off = d
        at = q
      }
    }
  }
  if off <= reach || off > 4.0 * (slack + reach) {
    return true
  }
  for times in [4.0, 8.0, 16.0] {
    let step = times * (slack + reach)
    if surface.nearest(at + (p - at).scale(step / off)) is Some((q, _)) &&
      self.rim.all(edge => edge_distance(edge, q) > 2.0 * slack) {
      return self.holds(q, slack)
    }
  }
  true
}

///|
/// The surface's point nearest `p` and how far that is.
fn Analytic::nearest(
  self : Analytic,
  p : @values.Vec3,
) -> (@values.Vec3, Double)? {
  let foot = self.foot(p) catch { _ => return None }
  let d = (foot.origin - p).len()
  if d < @double.infinity {
    Some((foot.origin, d))
  } else {
    None
  }
}

///|
/// Where `f` is least between two places, taken to fall and then rise.
fn least_between(f : (Double) -> Double, from : Double, to : Double) -> Double {
  let ratio = 0.6180339887498949
  let mut a = from
  let mut b = to
  let mut c = b - (b - a) * ratio
  let mut d = a + (b - a) * ratio
  let mut fc = f(c)
  let mut fd = f(d)
  for _ in 0..<70 {
    if fc < fd {
      b = d
      d = c
      fd = fc
      c = b - (b - a) * ratio
      fc = f(c)
    } else {
      a = c
      c = d
      fc = fd
      d = a + (b - a) * ratio
      fd = f(d)
    }
  }
  0.5 * (a + b)
}

///|
/// Whether an edge comes within `reach` of a face.
fn edge_reaches(
  edge : @brep.Edge,
  surface : Analytic,
  face : NearFace,
  slack : Double,
  reach : Double,
) -> Bool {
  let (t0, t1) = edge.interval
  let n = if edge.curve is Line(..) { 8 } else { 64 }
  let at = (k : Int32) => t0 + (t1 - t0) * (k.to_double() / n.to_double())
  let gap = (t : Double) => {
    match surface.nearest(curve_point(edge, t)) {
      Some((_, d)) => d
      None => @double.infinity
    }
  }
  let near = (t : Double) => {
    surface.nearest(curve_point(edge, t)) is Some((q, d)) &&
    d <= reach &&
    face.covers(q, slack, reach)
  }
  let gaps = Array::makei(n + 1, k => gap(at(k)))
  for k, g in gaps {
    if g <= reach && near(at(k)) {
      return true
    }
    let before = if k > 0 { gaps[k - 1] } else { @double.infinity }
    let after = if k < n { gaps[k + 1] } else { @double.infinity }
    if g <= before && g <= after {
      let from = if k > 0 { at(k - 1) } else { at(k) }
      let to = if k < n { at(k + 1) } else { at(k) }
      if near(least_between(gap, from, to)) {
        return true
      }
    }
  }
  false
}

///|
/// Whether a round face comes within `reach` of another away from the edges of both: the
/// least gap is looked for from the places on it nearest the other.
fn bulge_reaches(
  round : NearFace,
  other : NearFace,
  slack : Double,
  reach : Double,
) -> Bool {
  guard (round.surface, other.surface) is (Some(own), Some(far)) else {
    return false
  }
  let gap = (p : @values.Vec3) => {
    match own.nearest(p) {
      Some((q, _)) =>
        match far.nearest(q) {
          Some((_, d)) => d
          None => @double.infinity
        }
      None => @double.infinity
    }
  }
  let ranked = []
  for t in round.mesh.corners {
    for p in [t.0, t.1, t.2, (t.0 + t.1 + t.2).scale(1.0 / 3.0)] {
      ranked.push((gap(p), p))
    }
  }
  let size = round.box.size()
  let seeds : Array[@values.Vec3] = []
  while seeds.length() < 5 {
    let mut best : (Double, @values.Vec3)? = None
    for one in ranked {
      if !(best is Some(b) && b.0 <= one.0) &&
        one.0 < @double.infinity &&
        seeds.all(s => (s - one.1).len() > 0.1 * size) {
        best = Some(one)
      }
    }
    guard best is Some((_, p)) else { break }
    seeds.push(p)
  }
  for seed in seeds {
    let foot = own.foot(seed) catch { _ => continue }
    guard foot.dir.normalized() is Some(n) &&
      plane_from_normal(foot.origin, n) is Some(plane) else {
      continue
    }
    let at = (x : Double, y : Double) => {
      foot.origin + plane.x.scale(x) + plane.y.scale(y)
    }
    let valued = (x : Double, y : Double) => (gap(at(x, y)), x, y)
    let step = size * 0.03
    // The simplex of Nelder and Mead, its corners from the least up.
    let s = [valued(0.0, 0.0), valued(step, 0.0), valued(0.0, step)]
    let sort = () => {
      for k in [(0, 1), (1, 2), (0, 1)] {
        if s[k.1].0 < s[k.0].0 {
          let held = s[k.0]
          s[k.0] = s[k.1]
          s[k.1] = held
        }
      }
    }
    sort()
    for _ in 0..<160 {
      let (mx, my) = (0.5 * (s[0].1 + s[1].1), 0.5 * (s[0].2 + s[1].2))
      let (_, wx, wy) = s[2]
      let on = (k : Double) => valued(mx + (wx - mx) * k, my + (wy - my) * k)
      let over = on(-1.0)
      if over.0 < s[0].0 {
        let farther = on(-2.0)
        s[2] = if farther.0 < over.0 { farther } else { over }
      } else if over.0 < s[1].0 {
        s[2] = over
      } else {
        let inner = if over.0 < s[2].0 { on(-0.5) } else { on(0.5) }
        if inner.0 < fmin(s[2].0, over.0) {
          s[2] = inner
        } else {
          for k in 1..<3 {
            s[k] = valued(0.5 * (s[0].1 + s[k].1), 0.5 * (s[0].2 + s[k].2))
          }
        }
      }
      sort()
    }
    if s[0].0 <= reach &&
      own.nearest(at(s[0].1, s[0].2)) is Some((q, _)) &&
      far.nearest(q) is Some((r, _)) &&
      round.covers(q, slack, reach) &&
      other.covers(r, slack, reach) {
      return true
    }
  }
  false
}

///|
/// Whether two bodies that share no material come within `reach` of each other.
fn come_within(
  a : @brep.Brep,
  b : @brep.Brep,
  reach : Double,
  work~ : Ref[Int32] = Ref(0),
) -> Bool raise Failure {
  if outer_box(a).grown(reach).apart(outer_box(b)) {
    return false
  }
  reaches(NearBody::of(a, work), NearBody::of(b, work), reach)
}

///|
/// `come_within` of bodies made ready for it.
fn reaches(a : NearBody, b : NearBody, reach : Double) -> Bool raise Failure {
  let slack = fmax(a.slack, b.slack)
  let mut unsure = false
  let corners_reach = (of : NearBody, face : NearFace, surface : Analytic) => {
    of.brep.vertices.any(v => {
      surface.nearest(v.point) is Some((q, d)) &&
      d <= reach &&
      face.covers(q, slack, reach)
    })
  }
  let edges_reach = (
    of : NearBody,
    own : NearFace,
    face : NearFace,
    surface : Analytic,
  ) => {
    own.edges.any(e => {
      of.brep.edges.get(e) is Some(edge) &&
      edge_reaches(edge, surface, face, slack, reach)
    })
  }
  let close = (f : NearFace, g : NearFace) => {
    f.mesh.comes_to(g.mesh, 3.0 * slack + reach)
  }
  for i, f in a.faces {
    for j, g in b.faces {
      if f.box.grown(reach).apart(g.box) {
        continue
      }
      match (f.surface, g.surface) {
        (Some(s), Some(t)) => {
          if corners_reach(a, g, t) ||
            corners_reach(b, f, s) ||
            edges_reach(a, f, g, t) ||
            edges_reach(b, g, f, s) {
            return true
          }
          let bulges = match (s, t) {
            (Flat(_, _), Flat(_, _)) => false
            (Flat(_, _), _) => bulge_reaches(g, f, slack, reach)
            _ => bulge_reaches(f, g, slack, reach)
          }
          if bulges {
            return true
          }
        }
        // Of free-form faces only the meshes tell, but where a corner or an edge (as the
        // point a turned curve ends in) comes to a plain face.
        (s, t) => {
          if t is Some(t) && (corners_reach(a, g, t) || edges_reach(a, f, g, t)) {
            return true
          }
          if s is Some(s) && (corners_reach(b, f, s) || edges_reach(b, g, f, s)) {
            return true
          }
          if close(f, g) || close(g, f) {
            guard (a.brep.faces.get(i), b.brep.faces.get(j))
              is (Some(x), Some(y)) else {
              unsure = true
              continue
            }
            match free_faces_reach((x, f), (y, g), slack, reach) {
              Some(true) => return true
              Some(false) => ()
              None => unsure = true
            }
          }
        }
      }
    }
  }
  if unsure {
    raise NotCovered("telling whether bodies with free-form faces touch")
  }
  false
}

///|
/// Whether a tool meets a body it shares no material with: they touch, or nearly (`meets`).
fn meets(a : @brep.Brep, b : @brep.Brep) -> Bool raise Failure {
  let size_of = (brep : @brep.Brep) => {
    let size = outer_box(brep).size()
    if size < @double.infinity {
      return size
    }
    // A free-form face leaves the box without end.
    let mesh = @tess.tessellate(brep, Display(Fine)) catch {
      e =>
        raise Failure::NotCovered(
          "telling whether bodies touch (\{e.message()})",
        )
    }
    box_of(mesh.positions.iter()).size()
  }
  let size = fmax(size_of(a), size_of(b))
  let reach = 2.0 * fmax(size * 1.0e-4, 1.0e-6)
  if outer_box(a).grown(reach).apart(outer_box(b)) {
    return false
  }
  let work = Ref(0)
  let (a, b) = (NearBody::of(a, work), NearBody::of(b, work))
  if reaches(a, b, reach) {
    return true
  }
  let whole = (body : NearBody) => {
    box_of(body.faces.iter().flat_map(f => [f.box.lo, f.box.hi].iter()))
  }
  if whole(a).grown(reach).apart(whole(b)) {
    return false
  }
  // Bodies apart whose boxes meet: the original asks whether one holds the other at the middle
  // of a face of each, and where it finds no such point it takes them to meet
  // (`meets_for_modelling`).
  match (a.has_middles(), b.has_middles()) {
    (Some(true), Some(true)) => false
    (Some(false), _) | (_, Some(false)) => true
    _ => raise NotCovered("telling whether bodies touch")
  }
}

///|
/// Whether every shell of the body has a face that holds the middle of a patch of its surface
/// (`point_in` of solidcore-kernel's `query/contact.rs`): a face keeps the extent it was made
/// with when a cut takes most of it away. `None` where this can't be told.
fn NearBody::has_middles(self : NearBody) -> Bool? {
  let mut sure = true
  for shell in self.brep.shells {
    guard shell is Faces(faces~, ..) else { continue }
    let mut found = false
    let mut told = true
    for f in faces {
      guard self.faces.get(f.face) is Some(near) &&
        self.brep.faces.get(f.face) is Some(face) else {
        told = false
        continue
      }
      match middles(face) {
        None => told = false
        Some(points) =>
          for p in points {
            // Of a flat face the mesh is exact but along curved edges; of a round one it lies
            // inside the surface, so there the edges must be further off than that.
            if near.surface is Some(Flat(_, _)) {
              if near.holds(p, 1.0e-6) {
                found = true
                break
              }
              if near.holds(p, self.slack) {
                told = false
              }
            } else if near.holds(p, self.slack * 25.0) {
              if near.edges.all(e => {
                  self.brep.edges.get(e) is Some(edge) &&
                  edge_distance(edge, p) > self.slack * 50.0
                }) {
                found = true
                break
              }
              told = false
            }
          }
      }
      if found {
        break
      }
    }
    if !found {
      if told {
        return Some(false)
      }
      sure = false
    }
  }
  if sure {
    Some(true)
  } else {
    None
  }
}

///|
/// The middles of the patches a face's surface is made of, within the face's extent.
fn middles(face : @brep.Face) -> Array[@values.Vec3]? {
  let ((u0, u1), (v0, v1)) = face.domain
  match face.surface {
    Plane(origin~, u_axis~, v_axis~) =>
      return Some([
        origin + u_axis.scale(0.5 * (u0 + u1)) + v_axis.scale(0.5 * (v0 + v1)),
      ])
    PlaneThrough(origin~, u_point~, v_point~) =>
      return Some([
        origin +
        (u_point - origin).scale(0.5 * (u0 + u1)) +
        (v_point - origin).scale(0.5 * (v0 + v1)),
      ])
    _ => ()
  }
  let (us, vs, net) = match face.nurbs.unwrap_or(face.surface) {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(row => row.map(p => @geom.HPoint::weighted(p, 1.0))),
      )
    _ => return None
  }
  guard net.get(0) is Some(row) else { return None }
  let form = @nurbs.NurbsSurface::from_homogeneous(
    (us.length() - net.length() - 1, vs.length() - row.length() - 1),
    (us, vs),
    // along the first parameter fastest
    Array::makei(row.length(), j => net.filter_map(line => line.get(j))).flatten(),
  ) catch {
    _ => return None
  }
  let halves = (knots : Array[Double], lo : Double, hi : Double) => {
    let at = [lo, ..knots.filter(k => k > lo && k < hi), hi]
    let out = []
    for i in 1..<at.length() {
      if at[i] > at[i - 1] {
        out.push(0.5 * (at[i - 1] + at[i]))
      }
    }
    out
  }
  let points = []
  for u in halves(us, u0, u1) {
    for v in halves(vs, v0, v1) {
      points.push(form.eval(u, v) catch { _ => return None })
    }
  }
  Some(points)
}

///|
/// Body `i` as a join left it (`separate_touching`): pieces that touch others only along an
/// edge or at a point become bodies of their own, all but those that hold the material the
/// body had. `own` tells of each face whether it is of that. With `apart`, pieces of the tool
/// that touch nothing do as well.
fn Run::part_touching(
  self : Run,
  f : Feature,
  i : Int32,
  shape : Shape,
  own : Array[Bool],
  apart : Bool,
) -> Unit raise Failure {
  let doing = "a join of bodies that only touch"
  let owner = self.bodies[i].feature
  self.change(i, shape)
  guard shape.brep is Some(brep) && f.text("touching", "separate") != "one_body" else {
    return
  }
  let regions = @boolean.material_regions(brep)
  let n = regions.length()
  if n < 2 {
    return
  }
  let lumps = regions.map(r => {
    @boolean.part(brep, [r]) catch {
      _ => raise Failure::NotCovered(doing)
    }
  })
  let touches : Array[Array[Int32]] = Array::makei(n, _ => [])
  let mut any = false
  for a in 0..<n {
    for b in (a + 1)..<n {
      let (one, two) = (lumps[a].brep, lumps[b].brep)
      if come_within(one, two, fmax(one.tolerance, two.tolerance)) {
        touches[a].push(b)
        touches[b].push(a)
        any = true
      }
    }
  }
  if !any && !apart {
    return
  }
  let held = lumps.map(l => l.faces.any(k => own.get(k) == Some(true)))
  let anchor = if held.contains(true) {
    held
  } else {
    Array::makei(n, k => k == 0)
  }
  let stays = touches.mapi((g, t) => t.is_empty() && (!apart || anchor[g]))
  for g in 0..<n {
    if anchor[g] && !touches[g].any(h => stays[h]) {
      stays[g] = true
    }
  }
  let kept = []
  let parts = []
  let touching = []
  for g, r in regions {
    if stays[g] {
      kept.push(r)
    } else {
      touching.push(!touches[g].is_empty())
      parts.push([r])
    }
  }
  if parts.is_empty() || kept.is_empty() {
    return
  }
  self.divide(
    i,
    [kept, ..parts],
    owner,
    f.names("split_names"),
    cut=false,
    doing,
    touching=(f.id, touching),
  )
}
