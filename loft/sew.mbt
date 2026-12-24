// New in this port, in place of solidcore-sweep's `copy_faces` and stitch: the walls of a
// sweep's stretches, each a body of a sibling package, put together at the sections they share.

///|
/// An edge's curve with its parameter.
fn edge_curve(e : @brep.Edge) -> SectionCurve raise LoftError {
  let spline = (knots : Array[Double], points : Array[@geom.HPoint]) => {
    let c : SectionCurve = {
      degree: knots.length() - points.length() - 1,
      knots,
      points,
    }
    c
  }
  match e.parameters() {
    Line(start~, end~) => {
      // over the edge's own stretch of it, which need not be from 0 to 1
      let (lo, hi) = e.interval
      let on = (t : Double) => h_at(start + (end - start).scale(t), 1.0)
      let ends = if lo == 0.0 && hi == 1.0 {
        [h_at(start, 1.0), h_at(end, 1.0)]
      } else {
        [on(lo), on(hi)]
      }
      spline([lo, lo, hi, hi], ends)
    }
    Spline(knots~, points~) => spline(knots, points.map(p => h_at(p, 1.0)))
    RationalSpline(knots~, homogeneous~) => spline(knots, homogeneous)
    _ => raise Failed("a stretch's edge without a curve")
  }
}

///|
/// Whether two edges are one curve at one pace, and the same way round.
fn coincide(a : @brep.Edge, b : @brep.Edge) -> Bool? raise LoftError {
  let (p, q) = (edge_curve(a), edge_curve(b))
  let on = (i : (Double, Double), t : Double) => i.0 + (i.1 - i.0) * t
  for same in [true, false] {
    let mut fits = true
    for i in 0..<=16 {
      let t = i.to_double() / 16.0
      if !(distance(
          p.eval(on(a.interval, t)),
          q.eval(on(b.interval, if same { t } else { 1.0 - t })),
        ) <=
        1.0e-6) {
        fits = false
        break
      }
    }
    if fits {
      return Some(same)
    }
  }
  None
}

///|
/// The (u, v) curve of an edge over `from` as that of an edge over `to`.
fn repaced(
  c : @brep.Curve2,
  from : (Double, Double),
  to : (Double, Double),
  same : Bool,
) -> @brep.Curve2 {
  if same && from == to {
    return c
  }
  let turned = (knots : Array[Double]) => {
    let out = knots.map(k => {
      let t = (k - from.0) / (from.1 - from.0)
      let t = if same { t } else { 1.0 - t }
      if t == 1.0 {
        to.1
      } else {
        to.0 + (to.1 - to.0) * t
      }
    })
    if same {
      out
    } else {
      out.rev()
    }
  }
  match c {
    Spline(knots~, points~) =>
      Spline(
        knots=turned(knots),
        points=if same { points } else { points.rev() },
      )
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots=turned(knots),
        homogeneous=if same { homogeneous } else { homogeneous.rev() },
      )
  }
}

///|
/// The parts in one body, each on the next at the sections between them and, for a closed one,
/// the last on the first: the caps left, then the walls. `corners`: whether the path has a
/// corner before each part; flat walls run on over it. `free`: whether a part's flat walls that
/// don't are surfaces of their own, as the original leaves those of a skin.
fn sewn(
  parts : Array[Part],
  closed : Bool,
  corners : Array[Bool],
  free? : Array[Bool] = [],
) -> Solid raise LoftError {
  let folds : Array[Int32] = []
  let vertices : Array[@brep.Vertex] = []
  let edges : Array[@brep.Edge] = []
  let caps : Array[(@brep.Face, Bool, FaceOrigin)] = []
  let walls : Array[(@brep.Face, Bool, FaceOrigin)] = []
  let own : Array[Bool] = []
  let mut first_section : Array[Int32] = []
  let mut section : Array[Int32] = []
  let last = parts.length() - 1
  for i, part in parts {
    let b = part.brep
    let edge_to : Array[(Int32, Bool)] = Array::make(
      b.edges.length(),
      (-1, true),
    )
    let vertex_to = Array::make(b.vertices.length(), -1)
    let rim = (cap : FaceOrigin) => {
      let out : Array[Int32] = []
      for k, o in part.origins {
        if o == cap {
          for l in at(b.faces, k).loops {
            if l is Edges(edges~) {
              for u in edges {
                out.push(u.edge)
              }
            }
          }
        }
      }
      out
    }
    // the section's edges as those already there
    let laid = (items : Array[Int32], there : Array[Int32]) => {
      guard items.length() == there.length() else {
        raise Failed("a sweep's stretches meet in different sections")
      }
      let left = there.copy()
      for e in items {
        let own = at(b.edges, e)
        let mut found = -1
        for k, g in left {
          let kept = at(edges, g)
          if coincide(kept, own) is Some(same) {
            edge_to[e] = (g, same)
            let (v, w) = if same {
              kept.vertices
            } else {
              (kept.vertices.1, kept.vertices.0)
            }
            vertex_to[own.vertices.0] = v
            vertex_to[own.vertices.1] = w
            found = k
            break
          }
        }
        guard found >= 0 else {
          raise Unsupported(
            "a sweep whose stretches meet along different curves",
          )
        }
        ignore(left.remove(found))
      }
    }
    let (starts, ends) = (rim(StartCap), rim(EndCap))
    if i > 0 {
      laid(starts, section)
      if corners.get(i) is Some(true) {
        folds.append(section)
      }
    }
    if closed && i > 0 && i == last {
      laid(ends, first_section)
    }
    for e, own in b.edges {
      if edge_to[e].0 >= 0 {
        continue
      }
      let vertex = (v : Int32) => {
        if at(vertex_to, v) < 0 {
          vertex_to[v] = vertices.length()
          vertices.push(at(b.vertices, v))
        }
        vertex_to[v]
      }
      let from = vertex(own.vertices.0)
      let to = vertex(own.vertices.1)
      edge_to[e] = (edges.length(), true)
      edges.push({ ..own, vertices: (from, to), uses: [], })
    }
    section = ends.map(e => edge_to[e].0)
    if i == 0 {
      first_section = starts.map(e => edge_to[e].0)
      if closed && corners.get(0) is Some(true) {
        folds.append(first_section)
      }
    }
    guard b.shells is [Faces(faces=oriented, ..)] else {
      raise Failed("a sweep's stretch is not one solid")
    }
    for o in oriented {
      let origin = at(part.origins, o.face)
      let dropped = match origin {
        StartCap => i > 0 || closed
        EndCap => i < last || closed
        _ => false
      }
      if dropped {
        continue
      }
      let face = at(b.faces, o.face)
      let loops : Array[@brep.Loop] = []
      for l in face.loops {
        guard l is Edges(edges=items) else {
          raise Failed("a sweep's stretch closes in a point")
        }
        let row : Array[@brep.OrientedEdge] = []
        for u in items {
          let (g, same) = at(edge_to, u.edge)
          row.push({
            edge: g,
            forward: u.forward == same,
            pcurve: repaced(
              u.pcurve,
              at(b.edges, u.edge).interval,
              at(edges, g).interval,
              same,
            ),
          })
        }
        loops.push(Edges(edges=row))
      }
      let item = ({ ..face, loops, }, o.forward, origin)
      match origin {
        StartCap => caps.insert(0, item)
        EndCap => caps.push(item)
        _ => {
          walls.push(item)
          own.push(free.get(i).unwrap_or(false))
        }
      }
    }
  }
  numbered(vertices, edges, [..caps, ..flattened(edges, walls, folds, own)])
}

///|
/// The faces as a body or, holding nothing, as a `sheet`, its edges and vertices numbered as the faces meet them. The first
/// face is one of the outside's.
fn numbered(
  vertices : Array[@brep.Vertex],
  edges : Array[@brep.Edge],
  items : Array[(@brep.Face, Bool, FaceOrigin)],
  sheet? : Bool = false,
) -> Solid raise LoftError {
  // the faces that hang together, those with the first face in front: the body's outside; any
  // others are the walls of a hollow all round
  let part = Array::makei(items.length(), i => i)
  let least = Array::make(edges.length(), items.length())
  let mut settled = false
  while !settled {
    settled = true
    for f, item in items {
      for l in item.0.loops {
        guard l is Edges(edges=row) else { continue }
        for u in row {
          if at(least, u.edge) < part[f] {
            part[f] = least[u.edge]
            settled = false
          } else if part[f] < least[u.edge] {
            least[u.edge] = part[f]
            settled = false
          }
        }
      }
    }
  }
  let sizes : Array[Int32] = []
  let sorted : Array[(@brep.Face, Bool, FaceOrigin)] = []
  for i in 0..<items.length() {
    if part[i] == i {
      let before = sorted.length()
      for f, item in items {
        if part[f] == i {
          sorted.push(item)
        }
      }
      sizes.push(sorted.length() - before)
    }
  }
  let items = sorted
  let edge_number = Array::make(edges.length(), -1)
  let vertex_number = Array::make(vertices.length(), -1)
  let out_edges : Array[@brep.Edge] = []
  let out_vertices : Array[@brep.Vertex] = []
  let faces : Array[@brep.Face] = []
  let oriented : Array[@brep.OrientedFace] = []
  for f, item in items {
    let loops : Array[@brep.Loop] = []
    for l, loop_ in item.0.loops {
      guard loop_ is Edges(edges=row) else { continue }
      let out : Array[@brep.OrientedEdge] = []
      // walked backwards on a face whose normal points in
      for k in 0..<row.length() {
        let position = if item.1 { k } else { row.length() - 1 - k }
        let u = row[position]
        if at(edge_number, u.edge) < 0 {
          let e = at(edges, u.edge)
          let number = (v : Int32) => {
            if at(vertex_number, v) < 0 {
              vertex_number[v] = out_vertices.length()
              out_vertices.push(at(vertices, v))
            }
            vertex_number[v]
          }
          let a = number(e.vertices.0)
          let b = number(e.vertices.1)
          edge_number[u.edge] = out_edges.length()
          out_edges.push({ ..e, vertices: (a, b), uses: [], })
        }
        let edge = edge_number[u.edge]
        out_edges[edge].uses.push({
          face: f,
          loop_: l,
          position,
          upper: !u.forward,
        })
        if item.1 {
          out.push({ ..u, edge, })
        } else {
          out.insert(0, { ..u, edge, })
        }
      }
      loops.push(Edges(edges=out))
    }
    faces.push({ ..item.0, loops, })
    oriented.push({ face: f, forward: item.1, })
  }
  let shells : Array[@brep.Shell] = []
  let regions : Array[@brep.Region] = [{ shells: [0], void_: false, }]
  let within : Array[Int32] = []
  let mut from = 0
  for n in sizes {
    within.push(shells.length())
    let start = from
    shells.push(
      Faces(faces=Array::makei(n, i => oriented[start + i]), wires=[]),
    )
    from = from + n
  }
  regions.push({ shells: within, void_: false, })
  for s in 1..<shells.length() {
    regions.push({ shells: [s], void_: true, })
  }
  let brep : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: 2.0 * BODY_TOL,
    regions: if sheet {
      [{ shells: within, void_: false, }]
    } else {
      regions
    },
    shells,
    faces,
    edges: out_edges,
    vertices: out_vertices,
  }
  brep.validate_built() catch {
    e => raise Failed("the result is no valid body: \{e}")
  }
  { brep, origins: items.map(x => x.2), }
}
