// New in this port, not ported: a body being put together, and its record in canonical order
// (docs/native-brep.md, "Canonical order"). The original does this inside its runtime kernel.

///|
/// Where a face of a result comes from.
#derive(Eq, @debug.Debug)
pub(all) enum FaceFrom {
  /// Face `i` of the operand, trimmed or whole.
  Operand(Int32)
  /// The round or chamfer of the operand's edge `edge`, picked by pick `pick`.
  Blend(edge~ : Int32, pick~ : Int32)
  /// The patch at the operand's vertex `i`, where rounds meet.
  Corner(Int32)
  /// The inner wall over the operand's face `i`: that face, offset.
  Inner(Int32)
  /// The outer wall over the operand's face `i`: that face, moved out.
  Outer(Int32)
  /// The wall swept by segment `i` of the profile, along piece `piece` of the path.
  Side(segment~ : Int32, piece~ : Int32)
  /// A sweep's cap: at its end, or at its start.
  Cap(end~ : Bool)
  /// A hole's side or floor; `part` counts from the opening.
  Hole(part~ : Int32)
}

///|
/// A body and where each of its faces comes from.
#derive(Eq, @debug.Debug)
pub(all) struct Dressed {
  body : @brep.Brep
  /// One per face of `body`, in its order.
  faces : Array[FaceFrom]
  /// What the original says in a feature's warning, or empty.
  warning : String
}

///|
priv struct DVertex {
  point : @values.Vec3
  tolerance : Double
}

///|
priv struct DEdge {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  ends : (Int32, Int32)
  tolerance : Double
}

///|
priv struct DUse {
  edge : Int32
  forward : Bool
  pcurve : @brep.Curve2
}

///|
priv struct DFace {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  domain : ((Double, Double), (Double, Double))
  loops : Array[Array[DUse]]
  forward : Bool
  from : FaceFrom
}

///|
/// A body being put together: faces in the order the result has them.
priv struct Draft {
  tolerance : Double
  vertices : Array[DVertex]
  edges : Array[DEdge]
  faces : Array[DFace]
}

///|
fn Draft::new(tolerance : Double) -> Draft {
  { tolerance, vertices: [], edges: [], faces: [], }
}

///|
fn Draft::vertex(
  self : Draft,
  point : @values.Vec3,
  tolerance : Double,
) -> Int32 {
  self.vertices.push({ point, tolerance, })
  self.vertices.length() - 1
}

///|
fn Draft::edge(self : Draft, edge : DEdge) -> Int32 {
  self.edges.push(edge)
  self.edges.length() - 1
}

///|
/// The body as a draft with its faces, edges and vertices at the same indexes. Only a body
/// whose boundary is faces without wires or point loops, each face in one shell.
fn Draft::of(body : @brep.Brep) -> Draft raise DressError {
  guard body.shells.length() == 1 else {
    raise NotCovered("a body of several shells")
  }
  Draft::reading(body)
}

///|
/// `Draft::of`, or one lump of material with cavities, as `finish` writes it: the outer shell
/// first and each other shell a void.
fn Draft::hollow(body : @brep.Brep) -> Draft raise DressError {
  let n = body.shells.length()
  if n > 1 {
    guard body.regions.length() == n + 1 &&
      at(body.regions, 1) is { shells: [0, .. rest], void_: false, } &&
      rest.length() == n - 1 else {
      raise NotCovered("a body of several shells")
    }
    for i in 1..<n {
      guard at(body.regions, i + 1) is { shells: [s], void_: true, } && s == i else {
        raise NotCovered("a body of several shells")
      }
    }
  }
  Draft::reading(body)
}

///|
/// `Draft::of` whatever the number of shells, for measuring.
fn Draft::reading(body : @brep.Brep) -> Draft raise DressError {
  let draft = Draft::new(body.tolerance)
  let sides : Array[Bool?] = Array::make(body.faces.length(), None)
  for shell in body.shells {
    guard shell is Faces(faces~, wires~) && wires.is_empty() else {
      raise NotCovered("a body with wires or lone vertices")
    }
    for f in faces {
      guard sides.get(f.face) is Some(None) else {
        raise NotCovered("a face used twice")
      }
      sides[f.face] = Some(f.forward)
    }
  }
  for v in body.vertices {
    ignore(draft.vertex(v.point, v.tolerance))
  }
  for e in body.edges {
    guard e.uses.length() == 2 else {
      raise NotCovered("an edge with other than two faces")
    }
    ignore(
      draft.edge({
        curve: e.curve,
        nurbs: e.nurbs,
        interval: e.interval,
        ends: e.vertices,
        tolerance: e.tolerance,
      }),
    )
  }
  for i, f in body.faces {
    guard at(sides, i) is Some(forward) else {
      raise NotCovered("a face of no shell")
    }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      guard l is Edges(edges~) && !edges.is_empty() else {
        raise NotCovered("a face with a point loop")
      }
      loops.push(
        edges.map(q => { edge: q.edge, forward: q.forward, pcurve: q.pcurve, }),
      )
    }
    draft.faces.push({
      surface: f.surface,
      nurbs: f.nurbs,
      domain: f.domain,
      loops,
      forward,
      from: Operand(i),
    })
  }
  draft
}

///|
fn DUse::start(self : DUse, draft : Draft) -> Int32 raise DressError {
  let e = at(draft.edges, self.edge)
  if self.forward {
    e.ends.0
  } else {
    e.ends.1
  }
}

///|
fn DUse::end(self : DUse, draft : Draft) -> Int32 raise DressError {
  let e = at(draft.edges, self.edge)
  if self.forward {
    e.ends.1
  } else {
    e.ends.0
  }
}

///|
/// The faces in the order a depth-first walk from `start` meets them: each face's neighbours
/// pushed in loop order, the last pushed walked first. The order the original's runtime gives
/// the faces of a body it has made anew.
fn Draft::walk_order(
  self : Draft,
  start : Int32,
) -> Array[Int32] raise DressError {
  let on_edge : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        at(on_edge, q.edge).push(i)
      }
    }
  }
  let seen = Array::make(self.faces.length(), false)
  let order : Array[Int32] = []
  let stack = [start]
  while stack.pop() is Some(i) {
    if seen.get(i) != Some(false) {
      continue
    }
    seen[i] = true
    order.push(i)
    for l in at(self.faces, i).loops {
      for q in l {
        for other in at(on_edge, q.edge) {
          if other != i && seen.get(other) == Some(false) {
            stack.push(other)
          }
        }
      }
    }
  }
  order
}

///|
/// The faces taken in `order`.
fn Draft::reordered(
  self : Draft,
  order : Array[Int32],
) -> Draft raise DressError {
  guard order.length() == self.faces.length() else {
    raise NotCovered("a body in several pieces")
  }
  let faces : Array[DFace] = []
  for i in order {
    faces.push(at(self.faces, i))
  }
  { ..self, faces, }
}

///|
/// The shells of the draft: faces joined by edges, each list and the lists by lowest face.
fn Draft::shells(self : Draft) -> Array[Array[Int32]] raise DressError {
  let first : Array[Int32?] = self.edges.map(_ => None)
  let parent = Array::makei(self.faces.length(), i => i)
  fn root(i : Int32) -> Int32 raise DressError {
    let mut k = i
    while at(parent, k) != k {
      k = at(parent, k)
    }
    k
  }

  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        match at(first, q.edge) {
          None => first[q.edge] = Some(i)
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
  let shells : Array[Array[Int32]] = []
  let at_root : Map[Int32, Int32] = Map([])
  for i in 0..<self.faces.length() {
    let r = root(i)
    match at_root.get(r) {
      Some(k) => at(shells, k).push(i)
      None => {
        at_root[r] = shells.length()
        shells.push([i])
      }
    }
  }
  shells
}

///|
/// The draft as a record in canonical order: one bounded region whose outer shell comes first.
/// `voids`: the further shells bound empty regions, as a closed hollow body's do.
fn Draft::finish(
  self : Draft,
  warning~ : String = "",
) -> Dressed raise DressError {
  let shells = self.shells()
  let old_faces : Array[Int32] = []
  for s in shells {
    old_faces.append(s)
  }
  let new_edge : Array[Int32?] = self.edges.map(_ => None)
  let old_edges : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let faces : Array[@brep.Face] = []
  let from : Array[FaceFrom] = []
  for i, old in old_faces {
    let f = at(self.faces, old)
    // the walk runs along each loop as the shell sees it: backwards on a reversed face
    for l in f.loops {
      for k in 0..<l.length() {
        let q = at(l, if f.forward { k } else { l.length() - 1 - k })
        if at(new_edge, q.edge) is None {
          new_edge[q.edge] = Some(old_edges.length())
          old_edges.push(q.edge)
          uses.push([])
        }
      }
    }
    let loops : Array[@brep.Loop] = []
    for li, l in f.loops {
      let edges : Array[@brep.OrientedEdge] = []
      for p, q in l {
        guard at(new_edge, q.edge) is Some(edge) else {
          raise Broken("an edge without a number")
        }
        at(uses, edge).push({
          face: i,
          loop_: li,
          position: p,
          upper: !q.forward,
        })
        edges.push({ edge, forward: q.forward, pcurve: q.pcurve, })
      }
      loops.push(Edges(edges~))
    }
    faces.push({ surface: f.surface, nurbs: f.nurbs, domain: f.domain, loops, })
    from.push(f.from)
  }
  let new_vertex : Array[Int32?] = self.vertices.map(_ => None)
  let vertices : Array[@brep.Vertex] = []
  let edges : Array[@brep.Edge] = []
  for k, old in old_edges {
    let e = at(self.edges, old)
    let number = v => {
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
    let a = number(e.ends.0)
    let b = number(e.ends.1)
    let list = at(uses, k)
    if list.length() == 2 &&
      at(self.faces, at(old_faces, list[0].face)).forward == false &&
      list[0].face == list[1].face &&
      list[0].loop_ == list[1].loop_ {
      // a seam of a reversed face: its walk met the later position first
      list.rev_in_place()
    }
    edges.push({
      curve: e.curve,
      nurbs: e.nurbs,
      interval: e.interval,
      vertices: (a, b),
      tolerance: e.tolerance,
      uses: list,
    })
  }
  // the material's outer shell is written first, then its cavities
  if shells.length() > 1 {
    for i, s in shells {
      let part = { ..self, faces: s.map(f => at(self.faces, f)), }
      let (v, _) = part.measure(coarse=true)
      guard (v > 0.0) == (i == 0) else {
        raise NotCovered("a body of several shells")
      }
    }
  }
  let mut base = 0
  let shell_records : Array[@brep.Shell] = []
  for s in shells {
    let oriented : Array[@brep.OrientedFace] = []
    for k in 0..<s.length() {
      let face = base + k
      oriented.push({
        face,
        forward: at(self.faces, at(old_faces, face)).forward,
      })
    }
    base = base + s.length()
    shell_records.push(Faces(faces=oriented, wires=[]))
  }
  let regions : Array[@brep.Region] = [
    { shells: [0], void_: false, },
    { shells: Array::makei(shells.length(), i => i), void_: false, },
  ]
  for i in 1..<shells.length() {
    regions.push({ shells: [i], void_: true, })
  }
  {
    body: {
      version: @brep.VERSION,
      tolerance: self.tolerance,
      regions,
      shells: shell_records,
      faces,
      edges,
      vertices,
    },
    faces: from,
    warning,
  }
}
