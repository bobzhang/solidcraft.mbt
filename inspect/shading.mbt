// Ported from crates/engine/src/cmd/surface_analysis.rs and, for what each colour says,
// crates/viewport-gpu/shaders/viewport.wgsl (`analysis`) and crates/viewport-gpu/src/view.rs
// (`AccessMap`): the numbers by which a body's mesh is coloured.

///|
/// A direction, up for none; refused when it has no length.
fn towards(
  direction : @values.Vec3?,
  name : String,
) -> @values.Vec3 raise Refused {
  match direction {
    None => @values.vec3(0.0, 0.0, 1.0)
    Some(d) =>
      match d.normalized() {
        Some(d) if d.is_finite() => d
        _ =>
          raise Refused("The \{name} must be a direction other than 0, 0, 0.")
      }
  }
}

///|
/// The draft at each corner of each triangle, three to a triangle, in degrees: 90 facing the pull, 0 along it, −90 facing away.
pub fn draft(
  mesh : @tess.BodyMesh,
  pull? : @values.Vec3,
) -> Array[Double] raise Refused {
  let pull = towards(pull, "pull")
  mesh.normals.map(n => {
    match n.normalized() {
      Some(n) =>
        @det.asin(n.dot(pull).fmax(-1.0).fmin(1.0)) * 180.0 / 3.141592653589793
      None => 0.0
    }
  })
}

///|
/// The curvature at each corner of each triangle, three to a triangle, in 1/mm: the larger
/// principal curvature of the face's own surface there, either way. Two faces that share a
/// vertex have their own there. None at a place that can't be read, and on a face that can't.
pub fn curvature_map(
  body : @brep.Brep,
  mesh : @tess.BodyMesh,
) -> Array[Double?] {
  let out : Array[Double?] = Array::make(
    3 * mesh.triangles.length(),
    None,
  )
  let faces : Array[Array[Int32]] = Array::makei(
    body.faces.length(),
    _ => [],
  )
  for i in 0..<mesh.triangles.length() {
    let face = mesh.face_of_triangle[i]
    if face >= 0 && face < faces.length() {
      faces[face].push(i)
    }
  }
  for f in 0..<faces.length() {
    let surf = Surf::of(body.faces[f]) catch { _ => continue }
    let read : Map[Int32, (Double, Double)?] = Map([])
    let bends : Map[Int32, Double] = Map([])
    let seeds = seeds(surf, body.faces[f].domain)
    let place = (i : Int32, near : (Double, Double)?) => {
      if read.contains(i) {
        return
      }
      let p = mesh.positions[i]
      let accept = (uv : (Double, Double)?) => {
        match uv {
          Some(uv) =>
            match surf.partials(uv.0, uv.1, 0) {
              Some(d) => (d[0][0] - p).len()
              None => 1.0 / 0.0
            }
          None => 1.0 / 0.0
        }
      }
      let mut found = match near {
        Some(near) => surf.nearest(p, near)
        None => None
      }
      let mut gap = accept(found)
      let close = 1.0e-5 * (1.0 + p.len())
      if !(gap <= close) {
        // From the nearest of the places looked at all over the face.
        let mut best = 1.0 / 0.0
        let mut start = (0.0, 0.0)
        for s in seeds {
          let d = (s.1 - p).len()
          if d < best {
            best = d
            start = s.0
          }
        }
        let again = surf.nearest(p, start)
        let d = accept(again)
        if d < gap {
          gap = d
          found = again
        }
      }
      // An edge's vertices lie as far off as the edge does from the face.
      let found = if gap <= 1.0e-2 { found } else { None }
      read[i] = found
      if found is Some(uv) && !surf.at_pole(uv.0, uv.1, POLE_REACH) {
        if round_bend(body.faces[f].surface, p) is Some(k) {
          bends[i] = k
        } else if surf.partials(uv.0, uv.1, 2) is Some(d) {
          let k = match principal_curvatures(d) {
            Some((a, b, _)) => Some(a.abs().fmax(b.abs()))
            None => if surf is Flat(_, _, _) { Some(0.0) } else { None }
          }
          if k is Some(k) {
            bends[i] = k
          }
        }
      }
    }
    // Each triangle is looked for from a corner already found.
    for i in faces[f] {
      let t = mesh.triangles[i]
      let mut near = None
      for i in [t.0, t.1, t.2] {
        if read.get(i) is Some(Some(uv)) {
          near = Some(uv)
        }
      }
      for i in [t.0, t.1, t.2] {
        place(i, near)
        if near is None && read.get(i) is Some(Some(uv)) {
          near = Some(uv)
        }
      }
    }
    // A pole takes the largest of its neighbours.
    for i in faces[f] {
      let t = mesh.triangles[i]
      let found = [bends.get(t.0), bends.get(t.1), bends.get(t.2)]
      let mut most : Double? = None
      for k in found {
        if k is Some(k) && !(most is Some(m) && m >= k) {
          most = Some(k)
        }
      }
      for c in 0..<3 {
        out[3 * i + c] = if found[c] is None { most } else { found[c] }
      }
    }
  }
  out
}

///|
/// Places all over a spline, from which the nearest point is looked for.
fn seeds(
  surf : Surf,
  domain : ((Double, Double), (Double, Double)),
) -> Array[((Double, Double), @values.Vec3)] {
  guard surf is Net(_) else {
    return [((0.0, 0.0), @values.vec3(0.0, 0.0, 0.0))]
  }
  let (ku, kv) = surf.knots()
  let us = look_pieces(domain.0, knots_inside(ku, domain.0, None), 1)
  let vs = look_pieces(domain.1, knots_inside(kv, domain.1, None), 1)
  // At most about 60 000 places.
  let step = 1 + us.length() * vs.length() / 60000
  let out = []
  let mut n = 0
  for v in vs {
    for u in us {
      n += 1
      if n % step == 0 {
        let uv = (0.5 * (u.0 + u.1), 0.5 * (v.0 + v.1))
        if surf.partials(uv.0, uv.1, 0) is Some(d) {
          out.push((uv, d[0][0]))
        }
      }
    }
  }
  out
}

///|
/// The radius a curvature map shows as sharpest when none is given: a tenth of the largest
/// body, 10 mm with none.
pub fn usual_radius(meshes : Array[@tess.BodyMesh]) -> Double {
  let mut size = 0.0
  for mesh in meshes {
    if box_of(mesh) is Some((lo, hi)) {
      size = size.fmax((hi - lo).len())
    }
  }
  if size > 0.0 {
    size / 10.0
  } else {
    10.0
  }
}

///|
fn box_of(mesh : @tess.BodyMesh) -> (@values.Vec3, @values.Vec3)? {
  guard mesh.positions is [first, ..] else { return None }
  let mut lo = first
  let mut hi = first
  for p in mesh.positions {
    lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
    hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
  }
  Some((lo, hi))
}

///|
/// How high bodies are, seen from a direction, on a grid of squares.
pub struct HeightMap {
  /// The direction seen from.
  towards : @values.Vec3
  /// The two ways across: a point p lies at pixel (p·u + u0)·scale, (p·v + v0)·scale.
  u : @values.Vec3
  u0 : Double
  v : @values.Vec3
  v0 : Double
  scale : Double
  size : Int32
  /// p·towards of the highest point in each pixel, along u first; −∞ where nothing is.
  heights : Array[Double]
}

///|
/// The heights of the meshes seen from `direction`; none where there is nothing to see.
pub fn height_map(
  meshes : Array[@tess.BodyMesh],
  direction? : @values.Vec3,
  size~ : Int32 = 1024,
) -> HeightMap? raise Refused {
  if size < 8 || size > 4096 {
    raise Refused("A height map has 8 to 4096 squares a side.")
  }
  let d = towards(direction, "direction")
  let across = if d.x.abs() < 0.9 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 1.0, 0.0)
  }
  guard d.cross(across).normalized() is Some(u) else { return None }
  let v = d.cross(u)
  let inf = 1.0 / 0.0
  let mut u_lo = inf
  let mut u_hi = -inf
  let mut v_lo = inf
  let mut v_hi = -inf
  for mesh in meshes {
    for p in mesh.positions {
      let (a, b) = (p.dot(u), p.dot(v))
      u_lo = u_lo.fmin(a)
      u_hi = u_hi.fmax(a)
      v_lo = v_lo.fmin(b)
      v_hi = v_hi.fmax(b)
    }
  }
  let extent = (u_hi - u_lo).fmax(v_hi - v_lo)
  if !(extent.is_finite() && extent > 1.0e-9) {
    return None
  }
  // One pixel of margin on each side.
  let scale = (size - 2).to_double() / extent
  let u0 = 1.0 / scale - u_lo
  let v0 = 1.0 / scale - v_lo
  let heights = Array::make(size * size, -inf)
  let raise_to = (x : Int32, y : Int32, z : Double) => {
    if x >= 0 && y >= 0 && x < size && y < size {
      let at = y * size + x
      heights[at] = heights[at].fmax(z)
    }
  }
  for mesh in meshes {
    let seen = mesh.positions.map(p => {
      ((p.dot(u) + u0) * scale, (p.dot(v) + v0) * scale, p.dot(d))
    })
    for t in mesh.triangles {
      let (a, b, c) = (seen[t.0], seen[t.1], seen[t.2])
      let area = (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
      // Of a triangle seen from the side the corners still count.
      if area.abs() < 1.0e-12 {
        for p in [a, b, c] {
          raise_to(p.0.to_int(), p.1.to_int(), p.2)
        }
        continue
      }
      let x0 = a.0.fmin(b.0).fmin(c.0).floor().to_int()
      let x1 = a.0.fmax(b.0).fmax(c.0).ceil().to_int()
      let y0 = a.1.fmin(b.1).fmin(c.1).floor().to_int()
      let y1 = a.1.fmax(b.1).fmax(c.1).ceil().to_int()
      for y in y0..<=y1 {
        for x in x0..<=x1 {
          let (px, py) = (x.to_double() + 0.5, y.to_double() + 0.5)
          let w0 = ((b.0 - px) * (c.1 - py) - (b.1 - py) * (c.0 - px)) / area
          let w1 = ((c.0 - px) * (a.1 - py) - (c.1 - py) * (a.0 - px)) / area
          let w2 = 1.0 - w0 - w1
          if w0 >= -1.0e-9 && w1 >= -1.0e-9 && w2 >= -1.0e-9 {
            raise_to(x, y, w0 * a.2 + w1 * b.2 + w2 * c.2)
          }
        }
      }
    }
  }
  Some({ towards: d, u, u0, v, v0, scale, size, heights, })
}

///|
/// Whether a tool coming from the map's direction reaches a point of a face with this normal:
/// the face looks that way and nothing lies above it, to a pixel and a half.
pub fn HeightMap::reaches(
  self : HeightMap,
  at : @values.Vec3,
  normal : @values.Vec3,
) -> Bool {
  guard normal.normalized() is Some(n) else { return false }
  let c = n.dot(self.towards)
  if !(c > 0.02) {
    return false
  }
  let x = ((at.dot(self.u) + self.u0) * self.scale).floor().to_int()
  let y = ((at.dot(self.v) + self.v0) * self.scale).floor().to_int()
  if x < 0 || y < 0 || x >= self.size || y >= self.size {
    return true
  }
  let top = self.heights[y * self.size + x]
  let slack = 1.5 /
    self.scale *
    (1.0 + (1.0 - c * c).fmax(0.0).sqrt() / c.fmax(0.05))
  at.dot(self.towards) >= top - slack
}

///|
/// Whether each corner of each triangle is reached, three to a triangle; inside a large face the
/// map itself tells more.
pub fn accessibility(mesh : @tess.BodyMesh, map : HeightMap) -> Array[Bool] {
  let out = []
  for i, t in mesh.triangles {
    for c, k in [t.0, t.1, t.2] {
      out.push(map.reaches(mesh.positions[k], mesh.normals[3 * i + c]))
    }
  }
  out
}
