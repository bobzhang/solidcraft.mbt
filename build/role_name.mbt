// The names of a loft's faces no history names (a wall of a free-form curve): the loft's part of
// `role_name`, with `Curves`, `samples` and `normals`, of `crates/doc/src/naming.rs`.

///|
/// The most sample points a face is named by.
const SAMPLES = 9

///|
/// The curve of the sketch nearest `q`, the first of the nearest in the sketch's order.
fn nearest_drawn(sketch : @sketch.Sketch, q : @values.Vec2) -> String? {
  let mut best : (Double, String)? = None
  for i, curve in sketch.curves {
    if curve.construction {
      continue
    }
    let segs : Array[@values.Seg2] = match curve.kind {
      Line(..) | Arc(..) =>
        match @sketch.line_or_arc_seg(sketch, i) {
          Some(seg) => [seg]
          None => []
        }
      Circle(c~, r~) =>
        match sketch.point(c) {
          Some(center) => [Arc(center~, radius=r, start=0.0, sweep=@values.TAU)]
          None => []
        }
      _ => sketch.exact_pieces(i)
    }
    for seg in segs {
      let pts = @geom.seg_polyline(seg, 1.0e-3)
      for k in 1..<pts.length() {
        let (a, b) = (pts[k - 1], pts[k])
        let d = b - a
        let t = if d.len2() > 0.0 {
          ((q - a).dot(d) / d.len2()).clamp(min=0.0, max=1.0)
        } else {
          0.0
        }
        let far = (a + d.scale(t)).dist(q)
        if !(best is Some((near, _)) && !(far < near)) {
          best = Some((far, curve.id))
        }
      }
    }
  }
  best.map(b => b.1)
}

///|
/// The loft's roles, those of its faces without one told by where the face starts in the first
/// section's sketch. The flags say which roles follow history.
fn nearest_roles(
  brep : @brep.Brep,
  roles : Array[Array[String]],
  first : Solved,
) -> Array[(Array[String], Bool)] {
  let known = roles.map(own => (own, true))
  if !roles.any(own => own.is_empty()) {
    return known
  }
  let mesh = @tess.tessellate(brep, Display(Normal)) catch { _ => return known }
  let centres : Array[Array[@values.Vec3]] = roles.map(_ => [])
  let normals : Array[Array[@values.Vec3]] = roles.map(_ => [])
  for i, t in mesh.triangles {
    guard mesh.face_of_triangle.get(i) is Some(face) &&
      centres.get(face) is Some(own) &&
      normals.get(face) is Some(across) &&
      mesh.positions.get(t.0) is Some(a) &&
      mesh.positions.get(t.1) is Some(b) &&
      mesh.positions.get(t.2) is Some(c) else {
      continue
    }
    own.push((a + b + c).scale(1.0 / 3.0))
    if (b - a).cross(c - a).normalized() is Some(n) {
      across.push(n)
    }
  }
  let plane = first.plane
  let n = plane.x.cross(plane.y)
  let height = (p : @values.Vec3) => (p - plane.origin).dot(n)
  known.mapi((i, own) => {
    guard own.0.is_empty() &&
      centres.get(i) is Some(all) &&
      normals.get(i) is Some(ns) &&
      !all.is_empty() else {
      return own
    }
    let points = if all.length() <= SAMPLES {
      all
    } else {
      let step = all.length().to_double() / SAMPLES.to_double()
      Array::makei(SAMPLES, k => {
        let at = (k.to_double() * step).to_int()
        all.get(at).unwrap_or(all[0])
      })
    }
    let mut flat = !ns.is_empty()
    for k in 1..<ns.length() {
      if !(ns[k - 1].cross(ns[k]).len() < 1.0e-6) {
        flat = false
      }
    }
    if flat && points.all(p => height(p).abs() < 1.0e-6 * (1.0 + p.len())) {
      return (["start"], false)
    }
    if flat && ns.all(m => m.cross(n).len() < 1.0e-6) {
      return (["end"], false)
    }
    let mut low = points[0]
    for p in points {
      if height(p).abs() < height(low).abs() {
        low = p
      }
    }
    match nearest_drawn(first.sketch, plane.to_local(low)) {
      Some(id) => (["side:\{id}"], false)
      None => own
    }
  })
}
