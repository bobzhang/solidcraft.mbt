// The structural rules of the topology records: references, loops, regions and shells, each
// edge's list of uses and the canonical order. Ported from
// solidcore/crates/cad-values/src/brep/topology.rs. Indices are hostile: every lookup is
// checked, and work is linear in the records.

///|
/// How far a pcurve's interval may differ from its edge's: this fraction of the interval's
/// magnitude (at least 1).
const PCURVE_INTERVAL : Double = 1.0e-9

///|
fn[T] lookup(items : Array[T], i : Int32, what : String) -> T raise Invalid {
  match items.get(i) {
    Some(item) => item
    None => raise Invalid(what)
  }
}

///|
/// The next index in a first-appearance order: `seen[i]` is set the first time `i` turns up,
/// and that must be in index order (the first new one is `next`).
priv struct Order {
  seen : Array[Bool]
  mut next : Int32
  what : String
}

///|
fn Order::new(n : Int32, what : String) -> Order {
  { seen: Array::make(n, false), next: 0, what, }
}

///|
fn Order::visit(self : Order, i : Int32) -> Bool raise Invalid {
  if lookup(self.seen, i, self.what) {
    return false
  }
  require(i == self.next, self.what)
  self.seen[i] = true
  self.next += 1
  true
}

///|
fn Order::complete(self : Order) -> Unit raise Invalid {
  require(self.next == self.seen.length(), self.what)
}

///|
fn check_topology(b : Brep) -> Unit raise Invalid {
  let (listed, outer_of) = check_regions(b)
  check_sides(b)
  for f in b.faces {
    check_loops(b, f)
  }
  check_closed(b, listed, outer_of)
  let direction = check_face_order(b)
  check_edge_order(b, direction)
  check_vertex_order(b)
}

///|
/// Regions and shells: how many regions list each shell, and how many as their outer shell.
fn check_regions(b : Brep) -> (Array[Int32], Array[Int32]) raise Invalid {
  let n = b.shells.length()
  let listed = Array::make(n, 0)
  let outer_of = Array::make(n, 0)
  let infinite = lookup(b.regions, 0, "region count")
  require(!infinite.void_, "the infinite region is a void")
  // The last region (numbered from 1) that listed each shell: a repeat within one region
  // shows in one lookup, so the check stays linear.
  let last_region = Array::make(n, 0)
  for r, region in b.regions {
    require(region.shells.length() <= n, "region shells")
    for k, s in region.shells {
      let last = lookup(last_region, s, "region shell reference")
      require(last != r + 1, "shell listed twice in a region")
      last_region[s] = r + 1
      listed[s] += 1
      if r > 0 && k == 0 {
        require(b.shells[s] is Faces(..), "outer shell is not a face shell")
        outer_of[s] += 1
      }
    }
    require(
      r == 0 || !region.shells.is_empty(),
      "bounded region without an outer shell",
    )
  }
  (listed, outer_of)
}

///|
fn check_wires(b : Brep, wires : Array[Int32]) -> Unit raise Invalid {
  for e in wires {
    require(
      lookup(b.edges, e, "wire edge reference").uses.is_empty(),
      "wire edge with face uses",
    )
  }
}

///|
/// Shells: their references, and who uses each face.
fn check_sides(b : Brep) -> Unit raise Invalid {
  let face_uses : Array[Array[(Int32, Bool)]] = Array::makei(b.faces.length(), _ => {
    []
  })
  for s, shell in b.shells {
    match shell {
      Faces(faces~, wires~) => {
        require(!faces.is_empty(), "empty shell")
        for f in faces {
          lookup(face_uses, f.face, "oriented face reference").push(
            (s, f.forward),
          )
        }
        check_wires(b, wires)
      }
      Wire(edges~) => {
        require(!edges.is_empty(), "empty wire shell")
        check_wires(b, edges)
      }
      Vertex(vertex~) =>
        lookup(b.vertices, vertex, "vertex shell reference") |> ignore
    }
  }
  for uses in face_uses {
    match uses {
      [_] => ()
      [(a, fa), (b, fb)] => require(a != b && fa != fb, "a face's two sides")
      _ => raise Invalid("face used by neither one nor two oriented faces")
    }
  }
}

///|
/// A face's loops: references, shape and connectivity.
fn check_loops(b : Brep, f : Face) -> Unit raise Invalid {
  require(f.loops.get(0) is Some(Edges(..)), "outer loop is not an edge loop")
  for l in f.loops {
    match l {
      Vertex(vertex~) =>
        lookup(b.vertices, vertex, "vertex loop reference") |> ignore
      Edges(edges~) => {
        require(!edges.is_empty(), "empty loop")
        let mut first : Int32? = None
        let mut last : Int32? = None
        for u in edges {
          let edge = lookup(b.edges, u.edge, "edge reference")
          let (a, z) = edge.vertices
          let (start, end) = if u.forward { (a, z) } else { (z, a) }
          require(
            match last {
              None => true
              Some(v) => v == start
            },
            "disconnected loop",
          )
          if first is None {
            first = Some(start)
          }
          last = Some(end)
          guard u.pcurve.interval() is Some((p0, p1)) else {
            raise Invalid("pcurve interval")
          }
          let (e0, e1) = edge.interval
          let mut scale = 1.0
          for x in [e0.abs(), e1.abs()] {
            if x > scale {
              scale = x
            }
          }
          let scale = PCURVE_INTERVAL * scale
          require(
            (p0 - e0).abs() <= scale && (p1 - e1).abs() <= scale,
            "pcurve interval differs from its edge's",
          )
        }
        require(first == last, "open loop")
      }
    }
  }
}

///|
/// The edges the faces of a shell use, once a use.
fn each_edge(
  b : Brep,
  faces : Array[OrientedFace],
  f : (Int32) -> Unit,
) -> Unit {
  for side in faces {
    guard b.faces.get(side.face) is Some(face) else { continue }
    for l in face.loops {
      if l is Edges(edges~) {
        for u in edges {
          f(u.edge)
        }
      }
    }
  }
}

///|
/// Shells: a closed face shell (every edge on its faces used at least twice among them)
/// separates two regions and encloses one; any other shell lies in one region.
fn check_closed(
  b : Brep,
  listed : Array[Int32],
  outer_of : Array[Int32],
) -> Unit raise Invalid {
  // Every edge reference was checked with the loops.
  let count = Array::make(b.edges.length(), 0)
  for s, shell in b.shells {
    let closed = match shell {
      Faces(faces~, ..) => {
        each_edge(b, faces, e => count[e] += 1)
        let mut closed = true
        each_edge(b, faces, e => if count[e] < 2 { closed = false })
        each_edge(b, faces, e => count[e] = 0)
        closed
      }
      Wire(..) | Vertex(..) => false
    }
    if closed {
      require(
        listed[s] == 2 && outer_of[s] == 1,
        "a closed shell bounds two regions and encloses one",
      )
    } else {
      require(
        listed[s] == 1 && outer_of[s] == 0,
        "an open, wire or vertex shell lies in one region",
      )
    }
  }
}

///|
/// Shells and faces in first appearance walking regions, shells, oriented faces. Gives the
/// direction each face is walked in: its first oriented face's.
fn check_face_order(b : Brep) -> Array[Bool] raise Invalid {
  let shells = Order::new(b.shells.length(), "shells out of canonical order")
  let faces = Order::new(b.faces.length(), "faces out of canonical order")
  let direction = Array::make(b.faces.length(), true)
  for region in b.regions {
    for s in region.shells {
      if shells.visit(s) && b.shells[s] is Faces(faces=uses, ..) {
        for f in uses {
          if faces.visit(f.face) {
            direction[f.face] = f.forward
          }
        }
      }
    }
  }
  shells.complete()
  faces.complete()
  direction
}

///|
/// Edges in first appearance walking faces, loops, oriented edges (backwards in a face whose
/// first side is reversed), then wire edges walking shells; each edge's uses in that walk's
/// order, the first one primary.
fn check_edge_order(b : Brep, direction : Array[Bool]) -> Unit raise Invalid {
  let edges = Order::new(b.edges.length(), "edges out of canonical order")
  let walked : Array[Array[EdgeUseRef]] = Array::makei(b.edges.length(), _ => [])
  for fi, f in b.faces {
    for li, l in f.loops {
      guard l is Edges(edges=uses) else { continue }
      let n = uses.length()
      for k in 0..<n {
        let p = if direction[fi] { k } else { n - 1 - k }
        let u = uses[p]
        edges.visit(u.edge) |> ignore
        walked[u.edge].push({
          face: fi,
          loop_: li,
          position: p,
          upper: !u.forward,
        })
      }
    }
  }
  for shell in b.shells {
    match shell {
      Faces(wires~, ..) | Wire(edges=wires) =>
        for e in wires {
          edges.visit(e) |> ignore
        }
      Vertex(..) => ()
    }
  }
  edges.complete()
  for i, edge in b.edges {
    let walked = walked[i]
    require(
      edge.uses.length() == walked.length(),
      "edge uses do not list the edge's uses",
    )
    require(
      edge.uses.get(0) == walked.get(0),
      "edge's primary use is not its first",
    )
    // As many entries as uses, and each one a use not listed before: each use once.
    let left : Map[(Int32, Int32, Int32), Bool] = Map([])
    for u in walked {
      left[(u.face, u.loop_, u.position)] = u.upper
    }
    for u in edge.uses {
      let key = (u.face, u.loop_, u.position)
      require(
        left.get(key) == Some(u.upper),
        "edge use listed twice or not a use of the edge",
      )
      left.remove(key)
    }
  }
}

///|
/// Vertices in first appearance walking edges (start, end), then vertex loops walking faces
/// and loops, then vertex shells walking shells.
fn check_vertex_order(b : Brep) -> Unit raise Invalid {
  let vertices = Order::new(
    b.vertices.length(),
    "vertices out of canonical order",
  )
  for e in b.edges {
    vertices.visit(e.vertices.0) |> ignore
    vertices.visit(e.vertices.1) |> ignore
  }
  for f in b.faces {
    for l in f.loops {
      if l is Vertex(vertex~) {
        vertices.visit(vertex) |> ignore
      }
    }
  }
  for shell in b.shells {
    if shell is Vertex(vertex~) {
      vertices.visit(vertex) |> ignore
    }
  }
  vertices.complete()
}
