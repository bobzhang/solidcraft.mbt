// The lumps of a body as records of their own. Ported from `Brep::part`, `canonical`,
// `material_regions` and `compound` of solidcore's crates/cad-values/src/brep/part.rs
// (unlike the engine around it, which is new).

///|
/// Part of a record: a record of its own in canonical order, and where each of its faces,
/// edges and vertices was in the whole.
#derive(Eq, @debug.Debug)
pub(all) struct Lump {
  brep : @brep.Brep
  faces : Array[Int32]
  edges : Array[Int32]
  vertices : Array[Int32]
}

///|
/// New numbers in the order things are first seen.
priv struct Renumber {
  new : Array[Int32]
  old : Array[Int32]
}

///|
fn Renumber::new(n : Int32) -> Renumber {
  { new: Array::make(n, -1), old: [], }
}

///|
fn[T] item(list : Array[T], i : Int32, what : String) -> T raise BooleanError {
  match list.get(i) {
    Some(x) => x
    None => raise BadOperand("it refers to a missing \{what}")
  }
}

///|
fn Renumber::visit(self : Renumber, i : Int32) -> Int32 raise BooleanError {
  let k = item(self.new, i, "part")
  if k >= 0 {
    return k
  }
  let k = self.old.length()
  self.new[i] = k
  self.old.push(i)
  k
}

///|
fn Renumber::get(self : Renumber, i : Int32) -> Int32 raise BooleanError {
  let k = item(self.new, i, "part")
  if k < 0 {
    raise BadOperand("a part refers to something outside it")
  }
  k
}

///|
/// The bounded regions of a record that are material, in its order: its lumps.
pub fn material_regions(b : @brep.Brep) -> Array[Int32] {
  let out = []
  for i, r in b.regions {
    if i > 0 && !r.void_ {
      out.push(i)
    }
  }
  out
}

///|
/// The lumps of a body, each with the voids in it, in the record's order. Material inside a
/// void is a lump of its own. A body in one piece is its own only lump.
pub fn lumps(b : @brep.Brep) -> Array[Lump] raise BooleanError {
  let all = material_regions(b)
  if all.length() < 2 {
    return [
      {
        brep: b,
        faces: Array::makei(b.faces.length(), i => i),
        edges: Array::makei(b.edges.length(), i => i),
        vertices: Array::makei(b.vertices.length(), i => i),
      },
    ]
  }
  all.map(r => part(b, [r]))
}

///|
/// The record of some of a record's material regions, each with the voids in it.
pub fn part(
  b : @brep.Brep,
  regions : ArrayView[Int32],
) -> Lump raise BooleanError {
  // which region each closed shell encloses (the region listing it first), and which region
  // lies around it (0 for the open)
  let encloses = Array::make(b.shells.length(), -1)
  let around = Array::make(b.shells.length(), 0)
  for r, region in b.regions {
    for k, s in region.shells {
      let _ = item(b.shells, s, "shell")
      if r > 0 && k == 0 {
        encloses[s] = r
      } else {
        around[s] = r
      }
    }
  }
  // the part's regions over the source's shells: each material region as it is, each void
  // in one by its outer shell, and the infinite region around every outer shell whose
  // surrounding void is not in the part
  let voids : Array[(Int32, Array[Int32])] = []
  let kept : Array[(Array[Int32], Bool)] = []
  let outers = []
  for r in regions {
    let region = item(b.regions, r, "region")
    guard r > 0 && !region.void_ && region.shells.get(0) is Some(outer) else {
      raise BadOperand("a part's region isn't bounded material")
    }
    outers.push(outer)
    kept.push((region.shells.copy(), false))
    for k, s in region.shells {
      if k > 0 && encloses[s] >= 0 {
        voids.push((encloses[s], [s]))
      }
    }
  }
  let outer = []
  for s in outers {
    match voids.iter().find_first(v => v.0 == around[s]) {
      Some(v) => v.1.push(s)
      None => outer.push(s)
    }
  }
  let source : Array[(Array[Int32], Bool)] = [(outer, false)]
  source.append(kept)
  for v in voids {
    source.push((v.1, true))
  }
  renumbered(b, source)
}

///|
/// The record of `source` (each region's shells and whether it is a void, the infinite one
/// first), renumbered in canonical order.
fn renumbered(
  b : @brep.Brep,
  source : Array[(Array[Int32], Bool)],
) -> Lump raise BooleanError {
  let shells = Renumber::new(b.shells.length())
  let faces = Renumber::new(b.faces.length())
  let direction = Array::make(b.faces.length(), true)
  let regions : Array[@brep.Region] = []
  for r in source {
    let mapped = []
    for s in r.0 {
      mapped.push(shells.visit(s))
      if item(b.shells, s, "shell") is Faces(faces=uses, ..) {
        for f in uses {
          let _ = item(b.faces, f.face, "face")
          if faces.new[f.face] < 0 {
            direction[f.face] = f.forward
          }
          let _ = faces.visit(f.face)
        }
      }
    }
    regions.push({ shells: mapped, void_: r.1, })
  }
  let edges = Renumber::new(b.edges.length())
  let walked : Array[Array[@brep.EdgeUseRef]] = Array::makei(b.edges.length(), _ => {
    []
  })
  for k, f in faces.old {
    for li, l in b.faces[f].loops {
      guard l is Edges(edges=uses) else { continue }
      let n = uses.length()
      for step in 0..<n {
        let p = if direction[f] { step } else { n - 1 - step }
        let u = uses[p]
        let _ = edges.visit(u.edge)
        walked[u.edge].push({
          face: k,
          loop_: li,
          position: p,
          upper: !u.forward,
        })
      }
    }
  }
  for s in shells.old {
    let wires = match b.shells[s] {
      Faces(wires~, ..) => wires
      Wire(edges~) => edges
      Vertex(_) => []
    }
    for e in wires {
      let _ = edges.visit(e)
    }
  }
  let vertices = Renumber::new(b.vertices.length())
  for e in edges.old {
    let (v0, v1) = b.edges[e].vertices
    let _ = vertices.visit(v0)
    let _ = vertices.visit(v1)
  }
  for f in faces.old {
    for l in b.faces[f].loops {
      if l is Vertex(vertex~) {
        let _ = vertices.visit(vertex)
      }
    }
  }
  for s in shells.old {
    if b.shells[s] is Vertex(vertex~) {
      let _ = vertices.visit(vertex)
    }
  }
  let new_shells = shells.old.map(s => {
    match b.shells[s] {
      Faces(faces=uses, wires~) =>
        @brep.Shell::Faces(
          faces=uses.map(f => { face: faces.get(f.face), forward: f.forward, }),
          wires=wires.map(e => edges.get(e)),
        )
      Wire(edges=wire) => Wire(edges=wire.map(e => edges.get(e)))
      Vertex(vertex~) => Vertex(vertex=vertices.get(vertex))
    }
  })
  let new_faces = faces.old.map(f => {
    let face = b.faces[f]
    let loops = face.loops.map(l => {
      match l {
        Edges(edges=uses) =>
          @brep.Loop::Edges(
            edges=uses.map(u => { ..u, edge: edges.get(u.edge), }),
          )
        Vertex(vertex~) => Vertex(vertex=vertices.get(vertex))
      }
    })
    { ..face, loops, }
  })
  let new_edges = edges.old.map(e => {
    let edge = b.edges[e]
    let (v0, v1) = edge.vertices
    {
      ..edge,
      vertices: (vertices.get(v0), vertices.get(v1)),
      uses: part_uses(edge.uses, faces, walked[e]),
    }
  })
  let brep : @brep.Brep = {
    version: b.version,
    tolerance: b.tolerance,
    regions,
    shells: new_shells,
    faces: new_faces,
    edges: new_edges,
    vertices: vertices.old.map(v => b.vertices[v]),
  }
  brep.validate_built() catch {
    e => raise Failed(e.to_string())
  }
  { brep, faces: faces.old, edges: edges.old, vertices: vertices.old, }
}

///|
/// An edge's uses on the part's faces: the source's radial cycle without the other faces'
/// uses, turned to start at the first the walk meets; the walk's own order where the source
/// doesn't name exactly those.
fn part_uses(
  uses : Array[@brep.EdgeUseRef],
  faces : Renumber,
  walked : Array[@brep.EdgeUseRef],
) -> Array[@brep.EdgeUseRef] {
  let kept : Array[@brep.EdgeUseRef] = []
  for u in uses {
    if faces.new.get(u.face) is Some(k) && k >= 0 {
      kept.push({ ..u, face: k, })
    }
  }
  if kept.length() != walked.length() ||
    !walked.iter().all(w => kept.contains(w)) {
    return walked
  }
  guard walked.get(0) is Some(first) && kept.search(first) is Some(at) else {
    return kept
  }
  let n = kept.length()
  Array::makei(n, i => kept[(at + i) % n])
}

///|
/// Records of bodies apart from each other as one record of all their material, in canonical
/// order. `faces`, `edges` and `vertices` number the inputs one after another.
pub fn compound(records : ArrayView[@brep.Brep]) -> Lump raise BooleanError {
  let open_ = []
  let regions : Array[@brep.Region] = []
  let shells : Array[@brep.Shell] = []
  let faces : Array[@brep.Face] = []
  let edges : Array[@brep.Edge] = []
  let vertices : Array[@brep.Vertex] = []
  let mut tolerance = 0.0
  for r in records {
    tolerance = dmax(tolerance, r.tolerance)
    let (s0, f0, e0, v0) = (
      shells.length(),
      faces.length(),
      edges.length(),
      vertices.length(),
    )
    if r.regions.is_empty() {
      raise BadOperand("it has no regions")
    }
    for i, region in r.regions {
      let list = region.shells.map(s => s + s0)
      if i == 0 {
        open_.append(list)
      } else {
        regions.push({ shells: list, void_: region.void_, })
      }
    }
    for s in r.shells {
      shells.push(
        match s {
          Faces(faces=uses, wires~) =>
            Faces(
              faces=uses.map(f => { ..f, face: f.face + f0, }),
              wires=wires.map(e => e + e0),
            )
          Wire(edges=wire) => Wire(edges=wire.map(e => e + e0))
          Vertex(vertex~) => Vertex(vertex=vertex + v0)
        },
      )
    }
    for f in r.faces {
      faces.push({
        ..f,
        loops: f.loops.map(l => {
          match l {
            Edges(edges=uses) =>
              Edges(edges=uses.map(u => { ..u, edge: u.edge + e0, }))
            Vertex(vertex~) => Vertex(vertex=vertex + v0)
          }
        }),
      })
    }
    for e in r.edges {
      edges.push({
        ..e,
        vertices: (e.vertices.0 + v0, e.vertices.1 + v0),
        uses: e.uses.map(u => { ..u, face: u.face + f0, }),
      })
    }
    vertices.append(r.vertices)
  }
  let all : @brep.Brep = {
    version: @brep.VERSION,
    tolerance,
    regions: [{ shells: open_, void_: false, }, ..regions],
    shells,
    faces,
    edges,
    vertices,
  }
  part(all, material_regions(all))
}
