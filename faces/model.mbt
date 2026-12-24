// New in this port, not ported: a body being edited, and its record in canonical order
// (docs/native-brep.md, "Canonical order"; dress/draft.mbt does the same for its results).

///|
priv struct MVertex {
  mut point : @values.Vec3
  tolerance : Double
}

///|
priv struct MEdge {
  mut path : Curved
  ends : (Int32, Int32)
  tolerance : Double
}

///|
priv struct MUse {
  edge : Int32
  forward : Bool
  /// `None`: to be made when the record is written.
  mut pcurve : @brep.Curve2?
}

///|
priv struct MFace {
  mut surface : @brep.Surface
  mut nurbs : @brep.Surface?
  mut domain : ((Double, Double), (Double, Double))
  mut sup : Sup
  /// The record's natural normal against the support's gradient.
  sign : Double
  /// Whether the natural normal points out of the material.
  out : Bool
  mut loops : Array[Array[MUse]]
  /// Vertex loops.
  points : Array[Int32]
  /// The shell it is in.
  shell : Int32
  /// The input's faces it holds a part of.
  from : Array[Int32]
  /// How the record held it, which a net written for it anew reaches as far as.
  was : @brep.Face?
}

///|
priv struct Model {
  tolerance : Double
  vertices : Array[MVertex]
  edges : Array[MEdge]
  /// `None`: taken away.
  faces : Array[MFace?]
  /// The input's regions, by shell.
  regions : Array[@brep.Region]
  /// The box of the body.
  size : Double
}

///|
fn Model::of(b : @brep.Brep) -> Model raise FacesError {
  b.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  let side : Array[(Int32, Bool)?] = Array::make(b.faces.length(), None)
  for s, shell in b.shells {
    guard shell is Faces(faces~, wires~) && wires.is_empty() else {
      raise Unsupported("a body with loose edges or points")
    }
    for f in faces {
      guard side.get(f.face) is Some(None) else {
        raise Unsupported("a face with material on both its sides")
      }
      side[f.face] = Some((s, f.forward))
    }
  }
  let vertices = b.vertices.map(v => {
    ({ point: v.point, tolerance: v.tolerance, } : MVertex)
  })
  let edges = b.edges.map(e => {
    if e.uses.length() > 2 {
      raise Unsupported("an edge where more than two faces meet")
    }
    ({ path: Curved::of(e), ends: e.vertices, tolerance: e.tolerance, } : MEdge)
  })
  let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = -lo
  for e in edges {
    for i in 0..<=4 {
      let p = e.path.at(i.to_double() / 4.0).0
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  let faces = b.faces.mapi((i, f) => {
    guard at(side, i) is Some((shell, out)) else {
      raise Broken("a face in no shell")
    }
    let sup = match Sup::of(f.surface) {
      Other(s) if f.surface is Blend(..) => Sup::rolled(f).unwrap_or(Other(s))
      sup => sup
    }
    let loops = []
    let points = []
    for l in f.loops {
      match l {
        Vertex(vertex~) => points.push(vertex)
        Edges(edges=uses) =>
          loops.push(
            uses.map(u => {
              (
                { edge: u.edge, forward: u.forward, pcurve: Some(u.pcurve), } :
                MUse)
            }),
          )
      }
    }
    let sign = match sup {
      Plane(_, _) | Other(_) => 1.0
      _ => natural_sign(f, sup)
    }
    Some(
      (
        {
          surface: f.surface,
          nurbs: f.nurbs,
          domain: f.domain,
          sup,
          sign,
          out,
          loops,
          points,
          shell,
          from: [i],
          was: Some(f),
        } : MFace),
    )
  })
  {
    tolerance: b.tolerance,
    vertices,
    edges,
    faces,
    regions: b.regions,
    size: fmax((hi - lo).len(), 1.0e-6),
  }
}

///|
/// Whether a turned face's parameters run right-handed about its outward gradient.
fn natural_sign(f : @brep.Face, sup : Sup) -> Double raise FacesError {
  let ((u0, u1), (v0, v1)) = f.domain
  let mut best = 0.0
  for w in [(0.5, 0.5), (0.3, 0.6), (0.7, 0.4)] {
    let (p, du, dv) = surface_at(
      f.parameters(),
      u0 + (u1 - u0) * w.0,
      v0 + (v1 - v0) * w.1,
    )
    let n = du.cross(dv)
    let l = n.len()
    if l > 1.0e-12 {
      let c = n.dot(sup.grad(p)) / l
      if c.abs() > best.abs() {
        best = c
      }
    }
  }
  if best.abs() < 0.9 {
    raise Broken("a face's form isn't on its own surface")
  }
  if best > 0.0 {
    1.0
  } else {
    -1.0
  }
}

///|
fn Model::face(self : Model, i : Int32) -> MFace raise FacesError {
  match self.faces.get(i) {
    Some(Some(f)) => f
    _ => raise Broken("a face that isn't there")
  }
}

///|
fn Model::edge(self : Model, i : Int32) -> MEdge raise FacesError {
  at(self.edges, i)
}

///|
fn Model::point(self : Model, i : Int32) -> @values.Vec3 raise FacesError {
  at(self.vertices, i).point
}

///|
fn Model::add_vertex(self : Model, p : @values.Vec3) -> Int32 {
  self.vertices.push({ point: p, tolerance: self.tolerance, })
  self.vertices.length() - 1
}

///|
fn Model::add_edge(self : Model, path : Curved, a : Int32, b : Int32) -> Int32 {
  self.edges.push({ path, ends: (a, b), tolerance: self.tolerance, })
  self.edges.length() - 1
}

///|
/// The outward direction's sign against the support's gradient.
fn MFace::outward(self : MFace) -> Double {
  if self.out {
    self.sign
  } else {
    -self.sign
  }
}

///|
/// The faces using each edge, a face twice where the edge is its seam.
fn Model::users(self : Model) -> Array[Array[Int32]] raise FacesError {
  let out : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    if f is Some(f) {
      for l in f.loops {
        for u in l {
          at(out, u.edge).push(i)
        }
      }
    }
  }
  out
}

///|
/// Every use of edge `e` loses its place in the faces' parameters, to be made again.
fn Model::redo_edge(self : Model, e : Int32) -> Unit {
  for f in self.faces {
    if f is Some(f) {
      for l in f.loops {
        for u in l {
          if u.edge == e {
            u.pcurve = None
          }
        }
      }
    }
  }
}

///|
/// The record of the body as it now stands, and the input's faces each of its faces is of.
fn Model::finish(
  self : Model,
) -> (@brep.Brep, Array[Array[Int32]]) raise FacesError {
  for f in self.faces {
    if f is Some(f) {
      self.settle(f)
    }
  }
  // the faces joined by edges, each such set within one old shell
  let n = self.faces.length()
  let parent = Array::makei(n, i => i)
  fn root(i : Int32) -> Int32 raise FacesError {
    let mut k = i
    while at(parent, k) != k {
      k = at(parent, k)
    }
    k
  }

  let first : Array[Int32?] = self.edges.map(_ => None)
  let count = self.edges.map(_ => 0)
  for i, f in self.faces {
    if f is Some(f) {
      for l in f.loops {
        for u in l {
          count[u.edge] = at(count, u.edge) + 1
          match at(first, u.edge) {
            None => first[u.edge] = Some(i)
            Some(j) => {
              let a = root(i)
              let b = root(j)
              if a < b {
                parent[b] = a
              } else {
                parent[a] = b
              }
            }
          }
        }
      }
    }
  }
  let parts : Array[(Int32, Array[Int32])] = []
  for i, f in self.faces {
    if f is Some(f) {
      let r = root(i)
      match place_of(parts, p => p.1[0] == r) {
        Some(k) => parts[k].1.push(i)
        None => parts.push((f.shell, [i]))
      }
    }
  }
  if parts.is_empty() {
    raise Unsupported("nothing of the body would be left")
  }
  let closed = parts.map(p => {
    let mut whole = true
    for i in p.1 {
      for l in self.face(i).loops {
        for u in l {
          if at(count, u.edge) < 2 {
            whole = false
          }
        }
      }
    }
    whole
  })
  // the regions: what bounded one before bounds one now
  let regions : Array[(Array[Int32], Bool)] = []
  let outer_of : Map[Int32, Int32] = Map([])
  for r, region in self.regions {
    if r > 0 && region.shells.get(0) is Some(s) {
      outer_of[s] = r
    }
  }
  let several = parts.length() > (parts.map(p => p.0) |> distinct_count)
  for r, region in self.regions {
    if r == 0 {
      let list = []
      for s in region.shells {
        for k, p in parts {
          if p.0 == s {
            list.push(k)
          }
        }
      }
      // open sheets lie in the space around
      for k in 0..<parts.length() {
        if !closed[k] && !list.contains(k) {
          list.push(k)
        }
      }
      regions.push((list, false))
      continue
    }
    let list = []
    let outer = at(region.shells, 0)
    for s in region.shells {
      for k, p in parts {
        if p.0 == s && closed[k] {
          list.push((k, s == outer))
        }
      }
    }
    let outers = list.filter(p => p.1).map(p => p.0)
    let inners = list.filter(p => !p.1).map(p => p.0)
    if outers.is_empty() {
      if !inners.is_empty() {
        raise Unsupported("a hollow left without a wall round it")
      }
      continue
    }
    if outers.length() > 1 && !inners.is_empty() {
      raise Unsupported("a hollow body falling into several")
    }
    for i, k in outers {
      regions.push((if i == 0 { [k, ..inners] } else { [k] }, region.void_))
    }
  }
  if several && self.regions.length() > 2 {
    raise Unsupported("a body of several shells, one of them falling apart")
  }
  let order : Array[Int32] = []
  for r in regions {
    for k in r.0 {
      if !order.contains(k) {
        order.push(k)
      }
    }
  }
  if order.length() != parts.length() {
    raise Broken("a shell in no region")
  }
  let old_faces : Array[Int32] = []
  let shells : Array[@brep.Shell] = []
  for k in order {
    let list : Array[@brep.OrientedFace] = []
    for i in at(parts, k).1 {
      list.push({ face: old_faces.length(), forward: self.face(i).out, })
      old_faces.push(i)
    }
    shells.push(Faces(faces=list, wires=[]))
  }
  let new_edge : Array[Int32?] = self.edges.map(_ => None)
  let old_edges : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let faces : Array[@brep.Face] = []
  let from = []
  for i, old in old_faces {
    let f = self.face(old)
    let loops : Array[@brep.Loop] = []
    for li, l in f.loops {
      let n = l.length()
      for k in 0..<n {
        let k = if f.out { k } else { n - 1 - k }
        let u = at(l, k)
        let e = match at(new_edge, u.edge) {
          Some(e) => e
          None => {
            let e = old_edges.length()
            new_edge[u.edge] = Some(e)
            old_edges.push(u.edge)
            uses.push([])
            e
          }
        }
        at(uses, e).push({ face: i, loop_: li, position: k, upper: !u.forward, })
      }
      loops.push(
        Edges(
          edges=l.map(u => {
            guard at(new_edge, u.edge) is Some(edge) && u.pcurve is Some(pcurve) else {
              raise Broken("an edge without a place on its face")
            }
            ({ edge, forward: u.forward, pcurve, } : @brep.OrientedEdge)
          }),
        ),
      )
    }
    faces.push({ surface: f.surface, nurbs: f.nurbs, domain: f.domain, loops, })
    from.push(f.from)
  }
  let new_vertex : Array[Int32?] = self.vertices.map(_ => None)
  let vertices : Array[@brep.Vertex] = []
  let number = (v : Int32) => {
    match at(new_vertex, v) {
      Some(n) => n
      None => {
        let n = vertices.length()
        let old = at(self.vertices, v)
        vertices.push({ point: old.point, tolerance: old.tolerance, })
        new_vertex[v] = Some(n)
        n
      }
    }
  }
  let edges : Array[@brep.Edge] = []
  for k, old in old_edges {
    let e = at(self.edges, old)
    let a = number(e.ends.0)
    let b = number(e.ends.1)
    edges.push({
      curve: e.path.curve,
      nurbs: e.path.nurbs,
      interval: e.path.interval,
      vertices: (a, b),
      tolerance: e.tolerance,
      uses: at(uses, k),
    })
  }
  for i, old in old_faces {
    for v in self.face(old).points {
      at(faces, i).loops.push(Vertex(vertex=number(v)))
    }
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: self.tolerance,
    regions: regions.map(r => {
      (
        {
          shells: r.0.map(k => {
            match place_of(order, x => x == k) {
              Some(i) => i
              None => raise Broken("a shell without a number")
            }
          }),
          void_: r.1,
        } : @brep.Region)
    }),
    shells,
    faces,
    edges,
    vertices,
  }
  body.validate_built() catch {
    e => raise Broken("the result: " + e.to_string())
  }
  (body, from)
}

///|
fn distinct_count(list : Array[Int32]) -> Int32 {
  let seen : Map[Int32, Bool] = Map([])
  for x in list {
    seen[x] = true
  }
  seen.length()
}
