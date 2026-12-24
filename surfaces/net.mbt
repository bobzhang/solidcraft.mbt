// The faces of a surface feature's result put together: `Parts` of
// crates/kernel-solidcore/src/surfaces.rs. New in this port: edges split and sewn here, which
// the original leaves to SMLib.

///|
priv struct NEdge {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  ends : (Int32, Int32)
  tolerance : Double
}

///|
priv struct NUse {
  edge : Int32
  forward : Bool
  pcurve : @brep.Curve2
}

///|
/// A face, its loops counter-clockwise about its surface's own normal (holes clockwise), and
/// whether the body faces the way that normal does.
priv struct NFace {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  domain : ((Double, Double), (Double, Double))
  mut loops : Array[Array[NUse]]
  mut forward : Bool
  from : @brep.FaceHistory
}

///|
priv struct Net {
  mut tolerance : Double
  vertices : Array[@brep.Vertex]
  edges : Array[NEdge]
  faces : Array[NFace]
}

///|
fn Net::new(tolerance : Double) -> Net {
  { tolerance, vertices: [], edges: [], faces: [], }
}

///|
fn NEdge::parameters(self : NEdge) -> @brep.Curve {
  match self.nurbs {
    Some(c) => c
    None => self.curve
  }
}

///|
fn NFace::parameters(self : NFace) -> @brep.Surface {
  match self.nurbs {
    Some(s) => s
    None => self.surface
  }
}

///|
/// Adds the faces of `body` for which `keep` gives a history, their edges and vertices with
/// them. Gives the new number of each edge kept.
fn Net::add(
  self : Net,
  body : @brep.Brep,
  keep : (Int32) -> @brep.FaceHistory?,
) -> Array[Int32?] raise SurfacesError {
  body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  let sides = body.faces.map(_ => true)
  let seen = body.faces.map(_ => false)
  for shell in body.shells {
    guard shell is Faces(faces~, wires~) && wires.is_empty() else {
      raise NotCovered("a body with loose edges or points")
    }
    for f in faces {
      if !at(seen, f.face) {
        seen[f.face] = true
        sides[f.face] = f.forward
      }
    }
  }
  self.tolerance = fmax(self.tolerance, body.tolerance)
  let vertex : Array[Int32?] = body.vertices.map(_ => None)
  let edge : Array[Int32?] = body.edges.map(_ => None)
  let vertex_of = (v : Int32) => {
    match at(vertex, v) {
      Some(n) => n
      None => {
        let n = self.vertices.length()
        self.vertices.push(at(body.vertices, v))
        vertex[v] = Some(n)
        n
      }
    }
  }
  for i, f in body.faces {
    guard keep(i) is Some(from) else { continue }
    let loops = []
    for l in f.loops {
      guard l is Edges(edges=uses) else {
        raise NotCovered("a face with a point for a boundary")
      }
      loops.push(
        uses.map(u => {
          let n = match at(edge, u.edge) {
            Some(n) => n
            None => {
              let e = at(body.edges, u.edge)
              let ends = (vertex_of(e.vertices.0), vertex_of(e.vertices.1))
              let n = self.edges.length()
              self.edges.push({
                curve: e.curve,
                nurbs: e.nurbs,
                interval: e.interval,
                ends,
                tolerance: e.tolerance,
              })
              edge[u.edge] = Some(n)
              n
            }
          }
          { edge: n, forward: u.forward, pcurve: u.pcurve, }
        }),
      )
    }
    self.faces.push({
      surface: f.surface,
      nurbs: f.nurbs,
      domain: f.domain,
      loops,
      forward: at(sides, i),
      from,
    })
  }
  edge
}

///|
/// How often the faces use each edge.
fn Net::uses(self : Net) -> Array[Int32] raise SurfacesError {
  let count = self.edges.map(_ => 0)
  for f in self.faces {
    for l in f.loops {
      for u in l {
        put(count, u.edge, at(count, u.edge) + 1)
      }
    }
  }
  count
}

///|
/// The shell each face is in (its first face's number), by the edges faces share.
fn Net::shells(self : Net) -> Array[Int32] raise SurfacesError {
  let of = Array::makei(self.faces.length(), i => i)
  let first : Array[Int32?] = self.edges.map(_ => None)
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        match at(first, u.edge) {
          None => put(first, u.edge, Some(i))
          Some(j) => {
            let a = at(of, i)
            let b = at(of, j)
            if a != b {
              let (keep, gone) = if a < b { (a, b) } else { (b, a) }
              for k, x in of {
                if x == gone {
                  of[k] = keep
                }
              }
            }
          }
        }
      }
    }
  }
  of
}

///|
/// The record in canonical order, and its faces' histories. A shell whose every edge two faces
/// use bounds a solid; the others lie open in the space around.
fn Net::finish(
  self : Net,
) -> (@brep.Brep, Array[@brep.FaceHistory]) raise SurfacesError {
  guard !self.faces.is_empty() else {
    raise NotCovered("nothing would be left")
  }
  let shell_of = self.shells()
  let count = self.uses()
  let firsts : Array[Int32] = []
  for s in shell_of {
    if !firsts.contains(s) {
      firsts.push(s)
    }
  }
  let new_edge : Array[Int32?] = self.edges.map(_ => None)
  let old_edges : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let faces : Array[@brep.Face] = []
  let history = []
  let shells : Array[@brep.Shell] = []
  let regions : Array[@brep.Region] = [
    { shells: Array::makei(firsts.length(), i => i), void_: false, },
  ]
  for s, first in firsts {
    let list : Array[@brep.OrientedFace] = []
    let mut closed = true
    for old, f in self.faces {
      guard at(shell_of, old) == first else { continue }
      let i = faces.length()
      list.push({ face: i, forward: f.forward, })
      let loops : Array[@brep.Loop] = []
      for li, l in f.loops {
        let n = l.length()
        for k in 0..<n {
          let k = if f.forward { k } else { n - 1 - k }
          let u = at(l, k)
          let e = match at(new_edge, u.edge) {
            Some(e) => e
            None => {
              let e = old_edges.length()
              put(new_edge, u.edge, Some(e))
              old_edges.push(u.edge)
              uses.push([])
              e
            }
          }
          if at(count, u.edge) < 2 {
            closed = false
          }
          at(uses, e).push({
            face: i,
            loop_: li,
            position: k,
            upper: !u.forward,
          })
        }
        loops.push(
          Edges(
            edges=l.map(u => {
              guard at(new_edge, u.edge) is Some(edge) else {
                raise Broken("an edge without a number")
              }
              (
                { edge, forward: u.forward, pcurve: u.pcurve, } :
                @brep.OrientedEdge)
            }),
          ),
        )
      }
      faces.push({
        surface: f.surface,
        nurbs: f.nurbs,
        domain: f.domain,
        loops,
      })
      history.push(f.from)
    }
    shells.push(Faces(faces=list, wires=[]))
    if closed {
      regions.push({ shells: [s], void_: false, })
    }
  }
  let new_vertex : Array[Int32?] = self.vertices.map(_ => None)
  let vertices : Array[@brep.Vertex] = []
  let number = (v : Int32) => {
    match at(new_vertex, v) {
      Some(n) => n
      None => {
        let n = vertices.length()
        vertices.push(at(self.vertices, v))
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
      curve: e.curve,
      nurbs: e.nurbs,
      interval: e.interval,
      vertices: (a, b),
      tolerance: e.tolerance,
      uses: at(uses, k),
    })
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: self.tolerance,
    regions,
    shells,
    faces,
    edges,
    vertices,
  }
  body.validate_built() catch {
    e => raise Broken("the result: " + e.to_string())
  }
  (body, history)
}

///|
/// The box of the loops' trims in a face's parameters, by their control points: `uv_box`.
fn uv_box(loops : Array[Array[NUse]]) -> ((Double, Double), (Double, Double))? {
  let mut u0 = @double.infinity
  let mut u1 = @double.neg_infinity
  let mut v0 = @double.infinity
  let mut v1 = @double.neg_infinity
  for l in loops {
    for use_ in l {
      let points = match use_.pcurve {
        Spline(points~, ..) => points
        RationalSpline(homogeneous~, ..) =>
          homogeneous.map(h => v2(h.x / h.z, h.y / h.z))
      }
      for p in points {
        u0 = fmin(u0, p.x)
        u1 = fmax(u1, p.x)
        v0 = fmin(v0, p.y)
        v1 = fmax(v1, p.y)
      }
    }
  }
  let good = u0.is_finite() && v0.is_finite() && u1 > u0 && v1 > v0
  if good && u1.is_finite() && v1.is_finite() {
    Some(((u0, u1), (v0, v1)))
  } else {
    None
  }
}

///|
/// What a surface feature gives.
pub(all) struct Made {
  /// The body: an open sheet (or several side by side), or a solid where it closes.
  body : @brep.Brep
  /// What each face of `body` comes from, in the original's terms.
  faces : Array[@brep.FaceHistory]
  /// What the original says about a result it builds with a reservation.
  notes : Array[String]
}

///|
fn Net::made(
  self : Net,
  notes~ : Array[String] = [],
) -> Made raise SurfacesError {
  let (body, faces) = self.finish()
  { body, faces, notes, }
}

///|
/// The history of a face that is face `face` of `operand`, bounded differently or as it was.
fn same_face(
  operand : Int32,
  face : Int32,
  change : @brep.Change,
) -> @brep.FaceHistory {
  { origins: [Face(operand~, face~)], change, }
}
