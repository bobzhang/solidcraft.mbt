// The names of a body's faces by where they lie, for a step that reports no history of its faces:
// `geometric_names`, `vote`, `samples`, `closest` and `FaceIndex` of `crates/doc/src/naming.rs`. What that file
// does for patterns, extrusions and rounded clearances only is left out: those have a history here.

///|
/// Up to this many sample points per face.
const NAME_SAMPLES : Int32 = 9

///|
/// The most bodies that are asked.
const NAME_INPUTS : Int32 = 64

///|
/// The triangles of one face and their box.
priv struct FaceTriangles {
  mut lo : @values.Vec3
  mut hi : @values.Vec3
  triangles : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
}

///|
/// The box grown by `by` holds `p`.
fn FaceTriangles::reaches(
  self : FaceTriangles,
  p : @values.Vec3,
  by : Double,
) -> Bool {
  self.lo.x - by <= p.x &&
  p.x <= self.hi.x + by &&
  self.lo.y - by <= p.y &&
  p.y <= self.hi.y + by &&
  self.lo.z - by <= p.z &&
  p.z <= self.hi.z + by
}

///|
/// A body's faces as the display mesh at its usual closeness has them: the mesh the names are read from.
fn faces_as_triangles(
  brep : @brep.Brep,
) -> Array[FaceTriangles] raise @tess.TessError {
  let mesh = @tess.tessellate(brep, Display(Normal))
  let (big, small) = (@double.infinity, @double.neg_infinity)
  let faces = brep.faces.map(_ => {
    let empty : FaceTriangles = {
      lo: @values.vec3(big, big, big),
      hi: @values.vec3(small, small, small),
      triangles: [],
    }
    empty
  })
  for i, t in mesh.triangles {
    guard mesh.face_of_triangle.get(i) is Some(f) &&
      faces.get(f) is Some(face) &&
      mesh.positions.get(t.0) is Some(a) &&
      mesh.positions.get(t.1) is Some(b) &&
      mesh.positions.get(t.2) is Some(c) else {
      continue
    }
    for p in [a, b, c] {
      face.lo = @values.vec3(
        face.lo.x.min(p.x),
        face.lo.y.min(p.y),
        face.lo.z.min(p.z),
      )
      face.hi = @values.vec3(
        face.hi.x.max(p.x),
        face.hi.y.max(p.y),
        face.hi.z.max(p.z),
      )
    }
    face.triangles.push((a, b, c))
  }
  faces
}

///|
/// Centroids of a face's triangles, spread over it.
fn FaceTriangles::samples(self : FaceTriangles) -> Array[@values.Vec3] {
  let all = self.triangles.map(t => (t.0 + t.1 + t.2).scale(1.0 / 3.0))
  if all.length() <= NAME_SAMPLES {
    return all
  }
  let step = all.length().to_double() / NAME_SAMPLES.to_double()
  Array::makei(NAME_SAMPLES, i => all[(i.to_double() * step).to_int()])
}

///|
/// The point of triangle `abc` nearest `p`. A side of no length (a cone's tip repeats its apex) has no inside
/// to be projected on.
fn nearest_on_triangle(
  p : @values.Vec3,
  t : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> @values.Vec3 {
  let (a, b, c) = t
  let (ab, ac, ap) = (b - a, c - a, p - a)
  let (d1, d2) = (ab.dot(ap), ac.dot(ap))
  if d1 <= 0.0 && d2 <= 0.0 {
    return a
  }
  let bp = p - b
  let (d3, d4) = (ab.dot(bp), ac.dot(bp))
  if d3 >= 0.0 && d4 <= d3 {
    return b
  }
  let vc = d1 * d4 - d3 * d2
  if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 && d1 - d3 > 0.0 {
    return a + ab.scale(d1 / (d1 - d3))
  }
  let cp = p - c
  let (d5, d6) = (ab.dot(cp), ac.dot(cp))
  if d6 >= 0.0 && d5 <= d6 {
    return c
  }
  let vb = d5 * d2 - d1 * d6
  if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 && d2 - d6 > 0.0 {
    return a + ac.scale(d2 / (d2 - d6))
  }
  let va = d3 * d6 - d5 * d4
  if va <= 0.0 && d4 - d3 >= 0.0 && d5 - d6 >= 0.0 && d4 - d3 + (d5 - d6) > 0.0 {
    return b + (c - b).scale((d4 - d3) / (d4 - d3 + (d5 - d6)))
  }
  let den = va + vb + vc
  if den.abs() < 1.0e-300 {
    return a
  }
  a + ab.scale(vb / den) + ac.scale(vc / den)
}

///|
/// The face a point lies on (within `tol`).
fn face_under_point(
  faces : Array[FaceTriangles],
  p : @values.Vec3,
  tol : Double,
) -> Int32? {
  let mut best : (Double, Int32)? = None
  for i, face in faces {
    if !face.reaches(p, tol) {
      continue
    }
    let mut d = @double.max_value
    for t in face.triangles {
      let q = (nearest_on_triangle(p, t) - p).len()
      if q < d {
        d = q
      }
    }
    if d <= tol && (best is None || (best is Some((least, _)) && d < least)) {
      best = Some((d, i))
    }
  }
  best.map(b => b.1)
}

///|
/// The face most of `points` lie on, if it holds at least half of them: its name, pieces counted together.
fn name_voted(
  points : Array[@values.Vec3],
  inputs : Array[(Array[FaceTriangles], Array[FaceName])],
  tol : Double,
) -> String? {
  let votes : Array[(String, Int32)] = []
  for p in points {
    for input in inputs {
      guard face_under_point(input.0, p, tol) is Some(f) &&
        input.1.get(f) is Some(n) else {
        continue
      }
      let n = strip_piece(n.name)
      match votes.search_by(v => v.0 == n) {
        Some(k) => votes[k] = (n, votes[k].1 + 1)
        None => votes.push((n, 1))
      }
      break
    }
  }
  let mut most = 0
  for v in votes {
    most = most.max(v.1)
  }
  if most * 2 < points.length().max(1) {
    return None
  }
  match votes.filter(v => v.1 == most) {
    [(name, _)] => Some(name)
    _ => None
  }
}

///|
/// The names of the faces of `brep`, which the step `f` made of the bodies as they are now: each face is called
/// as the one most of it lies on, within a ten-thousandth of the body's size, and else new. SolidCraft reads
/// this off its display mesh, so a curved face that moved by less may lose its name too, where its triangles
/// are others than before.
fn Run::names_by_place(
  self : Run,
  f : Feature,
  brep : @brep.Brep,
) -> Array[FaceName] raise Failure {
  let doing = "naming the faces of a body by where they lie"
  let made = faces_as_triangles(brep) catch {
    e => raise NotCovered("\{doing}: \{e.message()}")
  }
  let size = @tess.body_size(brep).max(1.0e-6)
  let tol = (size * 1.0e-4).max(1.0e-6)
  let inputs : Array[(Array[FaceTriangles], Array[FaceName])] = []
  for body in self.bodies {
    guard body.shape.brep is Some(b) else { continue }
    let faces = faces_as_triangles(b) catch {
      e => raise NotCovered("\{doing}: \{e.message()}")
    }
    let near = faces.any(x => {
      made.any(y => {
        x.lo.x <= y.hi.x + tol &&
        y.lo.x <= x.hi.x + tol &&
        x.lo.y <= y.hi.y + tol &&
        y.lo.y <= x.hi.y + tol &&
        x.lo.z <= y.hi.z + tol &&
        y.lo.z <= x.hi.z + tol
      })
    })
    if near && inputs.length() < NAME_INPUTS {
      inputs.push((faces, body.shape.faces))
    }
  }
  let named = made.mapi((i, face) => {
    let name = name_voted(face.samples(), inputs, tol).unwrap_or(
      "F\{f.id}:face:\{i}",
    )
    let named : Named = { face: FaceName::unverified(name), origins: [], }
    named
  })
  qualified(
    named,
    adjacent_faces(brep),
    if self.document.format >= 29 {
      Some(() => face_middles(brep))
    } else {
      None
    },
  )
}

///|
/// The shape of the body `body` a step made without a history of its faces.
fn Run::remade_by_place(
  self : Run,
  f : Feature,
  body : String,
  made : @surfaces.Made,
) -> Shape raise Failure {
  Shape::new(
    Some(made.body),
    self.names_in(body, self.names_by_place(f, made.body)),
    said=made.notes.join("; "),
  )
}

///|
/// What such names hang on besides the step: every body there is.
fn Run::places_key(self : Run) -> String {
  keyed(self.bodies.map(b => b.shape.revision))
}
