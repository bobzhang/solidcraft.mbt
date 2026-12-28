// Stitching: `stitch`, `stitch_at_requested_tolerance` of
// crates/kernel-solidcore/src/surfaces.rs and its check in checks.rs. New in this port: the
// sewing (sew.mbt), which the original leaves to SMLib.

///|
/// The bodies sewn into one along the edges that run together within `tolerance` (zero or less:
/// a millionth of the largest body's size and 1e-6 mm): each edge first split where another
/// body's corner lies on it, the faces turned to face one way as the first body's do, and a
/// solid where they close. Each face is the face of its body (operand k is `bodies[k]`) and
/// keeps its name. Where more than two sheets meet along an edge two are sewn there (of four, two
/// and two), and one left over keeps an edge of its own between the same corners.
pub fn stitch(
  bodies : Array[@brep.Brep],
  tolerance : Double,
) -> Made raise SurfacesError {
  guard !bodies.is_empty() else { raise Refused("nothing to stitch") }
  let net = Net::new(0.0)
  let mut size = 0.0
  let vertex_owner = []
  let edge_owner = []
  for k, b in bodies {
    net.add(b, i => Some(same_face(k, i, Kept))) |> ignore
    size = fmax(size, @tess.body_size(b))
    while vertex_owner.length() < net.vertices.length() {
      vertex_owner.push(k)
    }
    while edge_owner.length() < net.edges.length() {
      edge_owner.push(k)
    }
  }
  if net.faces.iter().any(f => creased(f.parameters())) {
    raise NotCovered("stitching a sheet with a crease inside a face")
  }
  let tol = if tolerance.is_finite() && tolerance > 0.0 {
    tolerance
  } else {
    size * 1.0e-6 + 1.0e-6
  }
  net.split_at_junctions(vertex_owner, edge_owner, tol)
  let shared = []
  for i, n in net.uses() {
    if n > 1 {
      shared.push(i)
    }
  }
  net.sew(tol)
  net.none_laid_on(shared, tol)
  net.encloses_nothing(tol)
  net.face_one_way()
  net.face_out(tol)
  net.made()
}

///|
/// Raises where more than two sheets meet along an edge and some of the sheets close round a
/// space: takes away every sheet with a free side, until none has one or none is left.
fn Net::encloses_nothing(self : Net, tol : Double) -> Unit raise SurfacesError {
  // the edges running the same course as each, itself included
  let same : Array[Array[Int32]] = self.edges.mapi((i, _) => [i])
  let count = self.uses()
  let mut many = false
  for i, a in self.edges {
    for j in 0..<i {
      let b = at(self.edges, j)
      let turned = a.ends == (b.ends.1, b.ends.0)
      if count[i] > 0 &&
        count[j] > 0 &&
        (a.ends == b.ends || turned) &&
        !(course(a, b, turned, tol) is Apart) {
        same[i].push(j)
        same[j].push(i)
        many = true
      }
    }
  }
  if !many {
    return
  }
  let left = self.faces.map(_ => true)
  for ;; {
    let mut changed = false
    for i, f in self.faces {
      if left[i] &&
        f.loops
        .iter()
        .any(l => {
          l
          .iter()
          .any(u => {
            at(same, u.edge).iter().fold(init=0, (n, e) => n + count[e]) < 2
          })
        }) {
        left[i] = false
        changed = true
        for l in f.loops {
          for u in l {
            count[u.edge] -= 1
          }
        }
      }
    }
    if !changed {
      break
    }
  }
  if left.contains(true) {
    raise NotCovered(
      "more than two sheets sewn along one edge round a closed space",
    )
  }
}

///|
/// Turns the closed shells to face out of what they enclose.
fn Net::face_out(self : Net, tol : Double) -> Unit raise SurfacesError {
  let shell_of = self.shells()
  let count = self.uses()
  let closed = []
  for i in 0..<self.faces.length() {
    if at(shell_of, i) == i {
      let mut whole = true
      for k, f in self.faces {
        if at(shell_of, k) == i &&
          !f.loops.iter().all(l => l.iter().all(u => count[u.edge] > 1)) {
          whole = false
        }
      }
      if whole {
        closed.push(i)
      }
    }
  }
  if closed.length() > 1 {
    raise NotCovered("sewing several closed bodies at once")
  }
  for i in closed {
    let one = Net::new(self.tolerance)
    for v in self.vertices {
      one.vertices.push(v)
    }
    for e in self.edges {
      one.edges.push(e)
    }
    for k, f in self.faces {
      if at(shell_of, k) == i {
        one.faces.push(f)
      }
    }
    let (body, _) = one.finish()
    let m = @tess.measure(body) catch {
      e => raise NotCovered("measuring what the sheets enclose: \{e.message()}")
    }
    if !(m.volume.abs() > tol * m.area * 0.1) {
      raise NotCovered("sheets that lie on one another")
    }
    if m.volume < 0.0 {
      for k, f in self.faces {
        if at(shell_of, k) == i {
          f.forward = !f.forward
        }
      }
    }
  }
}

///|
/// How many edges of `body` one face alone uses: the count the original's warning gives,
/// ``Stitch result `{name}` remains open (boundary edges: {n}).``
pub fn boundary_edges(body : @brep.Brep) -> Int32 {
  body.edges.iter().filter(e => e.uses.length() == 1).count()
}
