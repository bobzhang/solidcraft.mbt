// New in this port, not ported: deleting the wall between a cone and the flat end of a turned
// part. The original closes these by extending the faces round the gap and trimming them
// (`heal_extending_curved`); here the piece between the wall and the cone is cut off. What comes
// of it was told from the app (0.70.0, packs 440000 to 442000 and 453800): all round, the cone
// runs on to its tip, before the end or past it, and the end goes; in a part turn of less than
// half, the end stays and gets smaller. The rest it refuses.

///|
/// The body without `gone` and what lies between them and the cone run on. `None` where the
/// selection is not that shape.
fn Model::run_cone_over(
  self : Model,
  body : @brep.Brep,
  gone : Array[Int32],
) -> Edited? raise FacesError {
  let tol = self.size * 1.0e-6
  let users = self.users()
  let mut cone : (Int32, @values.Vec3, @values.Vec3, Double)? = None
  let mut end : (Int32, @values.Vec3, @values.Vec3)? = None
  let walls = []
  let sides : Array[Int32] = []
  for i in gone {
    let f = self.face(i)
    match f.sup {
      Cyl(o, z, _) | Cone(o, z, _) => walls.push((i, o, z))
      Plane(p, n) if end is None => end = Some((i, p, n))
      _ => return None
    }
    for l in f.loops {
      for u in l {
        for g in at(users, u.edge) {
          if gone.contains(g) || sides.contains(g) {
            continue
          }
          match self.face(g).sup {
            Cone(v, z, k) if cone is None => cone = Some((g, v, z, k))
            Cone(_, _, _) if cone is Some(c) && c.0 == g => ()
            Plane(_, _) => sides.push(g)
            _ => return None
          }
        }
      }
    }
  }
  guard cone is Some((cone, v, a, k)) && !walls.is_empty() else { return None }
  let height = (p : @values.Vec3) => (p - v).dot(a)
  let off_axis = (p : @values.Vec3) => (p - v).cross(a).len()
  for w in walls {
    if w.2.cross(a).len() > 1.0e-9 || off_axis(w.1) > tol {
      return None
    }
  }
  // the flat end, and the flat sides of a part turn
  for g in sides {
    guard self.face(g).sup is Plane(p, n) else { return None }
    if n.cross(a).len() <= 1.0e-9 {
      guard end is None else { return None }
      end = Some((g, p, n))
    } else if n.dot(a).abs() > 1.0e-9 || (p - v).dot(n).abs() > tol {
      return None
    }
  }
  guard end is Some((end, p, n)) && n.cross(a).len() <= 1.0e-9 else {
    return None
  }
  let top = height(p)
  // the walls as (height, radius), from the cone to the end
  let profile : Array[(Double, Double)] = []
  for w in walls {
    for u in self.corners(self.face(w.0)) {
      let q = self.point(u)
      let at_ = (height(q), off_axis(q))
      if !profile.any(x => {
          (x.0 - at_.0).abs() <= tol && (x.1 - at_.1).abs() <= tol
        }) {
        profile.push(at_)
      }
    }
  }
  if profile.length() != walls.length() + 1 {
    return None
  }
  profile.sort_by((x, y) => (y.0 - top).abs().compare((x.0 - top).abs()))
  let from = profile[0]
  let last = profile[profile.length() - 1]
  if (last.0 - top).abs() > tol ||
    (from.1 - from.0.abs() * k).abs() > tol ||
    from.0.abs() <= tol {
    return None
  }
  let onward = if top > from.0 { 1.0 } else { -1.0 }
  for i in 1..<profile.length() {
    if (profile[i].0 - profile[i - 1].0) * onward <= tol {
      return None
    }
  }
  // all round without flat sides; past the tip the end is of no use
  let tip = sides.all(g => g == end)
  let inside = self.face(cone).outward() > 0.0
  if (tip && !inside) || (!tip && (gone.contains(end) || top * from.0 <= 0.0)) {
    return None
  }
  if top.abs() <= tol {
    return None
  }
  let short = tip && top * from.0 > 0.0
  // the cone runs through the material behind the walls
  for i in 1..<profile.length() {
    let (h, r) = profile[i]
    let there = if h * from.0 > 0.0 { h.abs() * k } else { 0.0 }
    let deep = if inside { r - there } else { there - r }
    if deep <= tol {
      return None
    }
  }
  // nothing else of the end is cut away with it
  let rim = top.abs() * k
  for l in self.face(end).loops {
    for u in l {
      let by = at(users, u.edge)
      if by.any(g => g != end && (gone.contains(g) || sides.contains(g))) {
        continue
      }
      if tip {
        return None
      }
      for s in 0..<8 {
        let r = off_axis(self.edge(u.edge).path.at(s.to_double() / 8.0).0)
        if (if inside { r > rim - tol } else { r < rim + tol }) {
          return None
        }
      }
    }
  }
  let points = profile.map(x => (x.1, x.0))
  if short {
    points.push((rim, top))
  } else if tip {
    points.push((0.0, top))
    points.push((0.0, 0.0))
  } else {
    points.push((rim, top))
  }
  // the tool's seam off the part, or on the part's own
  let mut start = v3(0.0, 0.0, 0.0)
  for l in self.face(cone).loops {
    for u in l {
      if at(users, u.edge).any(g => gone.contains(g)) {
        let path = self.edge(u.edge).path
        let q = path.at(if tip { 0.0 } else { 0.5 }).0 - v
        let q = unit_of(q - a.scale(q.dot(a)))
        start = if tip { q } else { -q }
      }
    }
  }
  let run = (a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) => {
    @boolean.boolean(a, b, op) catch {
      e =>
        raise Unsupported("running the cone on over the end: \{e.to_string()}")
    }
  }
  let on_cone = (b : @brep.Brep) => {
    b.faces.map(f => {
      match f.surface {
        Cone(..) => [cone]
        _ => []
      }
    })
  }
  let tool = turned(v, a, points, start~)
  let cut = run(body, tool, Difference)
  guard cut.body is Some(result) else { return None }
  let whole = volume_of(tool)
  let part = (volume_of(body) - volume_of(result)) / whole
  if !(if tip {
      (part - 1.0).abs() <= 1.0e-6
    } else {
      part > 1.0e-6 && part < 0.5 - 1.0e-6
    }) {
    return None
  }
  let own = Array::makei(body.faces.length(), i => [i])
  let mut faces = origins_of(cut.origins, own, on_cone(tool))
  let mut result = result
  if short {
    // the tip lies past the end
    let more = turned(v, a, [(0.0, top), (rim, top), (0.0, 0.0)], start~)
    let put = run(result, more, Union)
    guard put.body is Some(b) else { return None }
    faces = origins_of(put.origins, faces, on_cone(more))
    result = b
  }
  let left = body.faces.length() -
    gone.length() -
    (if tip && !gone.contains(end) { 1 } else { 0 })
  if result.faces.length() != left ||
    result.regions.length() != body.regions.length() {
    return None
  }
  Some({ body: result, faces, added: [], })
}
