// New in this port: chamfers a hair under the size that takes a flat face whole. The original
// intersects the body with each chamfer alone (solidcore-ops's blend/taken_whole.rs), so that
// their planes stay at their own size and meet in a ridge or a point that hair over the face.

///|
/// The body of equal chamfers beside square edges with each one's plane moved out, as it lies
/// `short` nearer to its edge, and the corners and edges where the planes around them meet now.
fn Draft::chamfers_out(self : Draft, short : Double) -> Draft raise DressError {
  let faces = self.faces.copy()
  let moved : Array[Int32] = []
  for i, f in faces {
    guard f.from is Blend(_) else { continue }
    guard f.surface is Plane(origin~, u_axis~, v_axis~) else {
      raise too_large()
    }
    let out = u_axis.cross(v_axis)
    let out = if f.forward { out } else { -out }
    let origin = origin + out.scale(short * 0.5.sqrt())
    faces[i] = { ..f, surface: Plane(origin~, u_axis~, v_axis~), }
    moved.push(i)
  }
  // the planes at each corner of a moved face
  let around_corner : Map[Int32, Array[Int32]] = Map([])
  for i, f in faces {
    for q in f.loops.flatten() {
      for v in [q.start(self), q.end(self)] {
        match around_corner.get(v) {
          Some(list) => if !list.contains(i) { list.push(i) }
          None => around_corner[v] = [i]
        }
      }
    }
  }
  let vertices = self.vertices.copy()
  for v, list in around_corner {
    guard list.iter().any(i => moved.contains(i)) else { continue }
    let old = at(vertices, v).point
    let planes : Array[(@values.Vec3, Double)] = []
    for i in list {
      guard at(faces, i).surface is Plane(origin~, u_axis~, v_axis~) else {
        raise too_large()
      }
      let n = u_axis.cross(v_axis)
      planes.push((n, n.dot(origin - old)))
    }
    guard planes.length() >= 3 else { raise too_large() }
    // the three that meet at the widest angles
    let mut best : ((Int32, Int32, Int32), Double) = ((0, 1, 2), 0.0)
    for a in 0..<planes.length() {
      for b in 0..<a {
        for c in 0..<b {
          let d = planes[a].0.dot(planes[b].0.cross(planes[c].0)).abs()
          if d > best.1 {
            best = ((a, b, c), d)
          }
        }
      }
    }
    guard best.1 > 1.0e-3 else { raise too_large() }
    let ((a, b, c), _) = best
    let (p, q, r) = (planes[a], planes[b], planes[c])
    let det = p.0.dot(q.0.cross(r.0))
    let by = (q.0.cross(r.0).scale(p.1) +
    r.0.cross(p.0).scale(q.1) +
    p.0.cross(q.0).scale(r.1)).scale(1.0 / det)
    // more than three planes meet in one point only where they did and moved alike
    guard planes.iter().all(x => (x.0.dot(by) - x.1).abs() <= 1.0e-9) else {
      raise too_large()
    }
    vertices[v] = { ..at(vertices, v), point: old + by, }
  }
  let edges = self.edges.copy()
  let changed : Array[Int32] = []
  let used : Map[Int32, Bool] = Map([])
  for f in faces {
    for q in f.loops.flatten() {
      used[q.edge] = true
    }
  }
  for i, e in edges {
    // an edge that closed up with its face has no ends any more
    guard used.contains(i) else { continue }
    let (a, b) = (at(vertices, e.ends.0).point, at(vertices, e.ends.1).point)
    if a == at(self.vertices, e.ends.0).point &&
      b == at(self.vertices, e.ends.1).point {
      continue
    }
    guard e.curve is Line(..) && (b - a).len() > 1.0e-3 else {
      raise too_large()
    }
    edges[i] = {
      ..e,
      curve: Line(start=a, end=b),
      nurbs: None,
      interval: (0.0, 1.0),
    }
    changed.push(i)
  }
  for i, f in faces {
    let all = moved.contains(i)
    guard all ||
      f.loops.iter().any(l => l.iter().any(q => changed.contains(q.edge))) else {
      continue
    }
    guard f.surface is Plane(..) else { raise too_large() }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      let uses : Array[DUse] = []
      for q in l {
        uses.push(
          if all || changed.contains(q.edge) {
            { ..q, pcurve: plane_pcurve(f.surface, at(edges, q.edge)), }
          } else {
            q
          },
        )
      }
      loops.push(uses)
    }
    faces[i] = { ..f, loops, }.reaching()
  }
  { ..self, vertices, edges, faces, }
}
