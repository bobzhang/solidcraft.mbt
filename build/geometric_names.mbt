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
/// The face is of a free-form surface.
fn free_form(face : @brep.Face) -> Bool {
  match face.surface {
    Spline(..) | RationalSpline(..) => true
    _ => false
  }
}

///|
/// The step a name begins with, and its number where it is one: `F2` of `F2:side:c1`, `F2` and 3 of `F2:face:3`.
fn maker_and_number(name : String) -> (String, Int32?) {
  guard name.split_once(":") is Some((maker, rest)) else { return (name, None) }
  let number = strip_piece(rest.to_owned())
    .strip_prefix("face:")
    .bind(k => {
      if !k.is_empty() && k.length() < 9 && k.iter().all(c => c is ('0'..<='9')) {
        Some(k.iter().fold(init=0, (n, c) => n * 10 + (c.to_int() - '0')))
      } else {
        None
      }
    })
  (maker.to_owned(), number)
}

///|
/// What a face of the step `f` is called that lies on none of before: by its number in SolidCraft's body.
/// Sewing (`merge_shells` of `solidcore`) puts the shell of one vertex of each pair before the other's, in the
/// order of the vertices along (1, 1, 1), and of vertices at one place those of the later sheet come first: two
/// sheets, and the walls of one chain, come out the other way round. Where the kernel's vertices differ in the
/// last digit, as those of lines may, it is as it falls. Where the number isn't known the face keeps the name
/// it had up to version 21 (`were`): SolidCraft then doesn't find it, instead of finding another face. So too
/// where the step is `unsure` that the body is in as many faces and edges there.
fn Run::names_of_new(
  self : Run,
  f : Feature,
  brep : @brep.Brep,
  were : Array[FaceName],
  unsure : Bool,
) -> Array[String] {
  let n = brep.faces.length()
  let step = "F\{f.id}"
  let known = were.map(w => maker_and_number(w.name))
  let others = known.filter(x => !(x.0 == step && x.1 is Some(_)))
  let backward = i => n - 1 - i
  let order : ((Int32) -> Int32)? = if unsure {
    None
  } else if n == 1 {
    Some(i => i)
  } else if known.length() != n {
    None
  } else if @surfaces.boundary_edges(brep) == 0 {
    // as the step that made the whole body has them
    match others {
      [(maker, _), ..] if others.length() == n &&
        others.all(x => x.0 == maker) &&
        self.document.features.any(g => {
          "F\{g.id}" == maker &&
          g.kind is ("extrude" | "revolve" | "box" | "cylinder")
        }) => Some(i => i)
      _ => None
    }
  } else if n == 2 && known[0].0 != known[1].0 {
    if brep.faces.all(free_form) {
      Some(backward)
    } else {
      None
    }
  } else if others.any(x => x.1 is Some(_)) &&
    known
    .mapi((i, x) => x.0 == step || x.1 is None || x.1 == Some(backward(i)))
    .all(x => x) {
    Some(backward)
  } else {
    None
  }
  Array::makei(n, i => {
    match order {
      Some(place) => "\{step}:face:\{place(i)}"
      None =>
        match were.get(i) {
          Some(was) if !was.unnamed(f.id) => strip_piece(was.name)
          // a face of the step's own: there it is numbered in any case
          _ => "\{step}:face:\{if n == 2 { 1 - i } else { i }}"
        }
    }
  })
}

///|
/// Numbers the walls of a sheet the step `f` drew along one open chain as SolidCraft does: the last first
/// (`Run::names_of_new`). `from`: the first of its bodies.
fn Run::number_backward(
  self : Run,
  f : Feature,
  from : Int32,
  key : String,
) -> Unit raise Failure {
  guard self.bodies.length() == from + 1 else { return }
  let shape = self.bodies[from].shape
  let n = shape.faces.length()
  guard n > 1 &&
    shape.brep is Some(brep) &&
    shape.faces.any(x => x.unnamed(f.id)) else {
    return
  }
  let turned = self.one("\{key}|backward", () => {
    Shape::new(
      Some(brep),
      shape.faces.mapi((i, face) => {
        let name = "F\{f.id}:face:\{n - 1 - i}"
        if face.name == "F\{f.id}:face:\{i}" && face.name != name {
          { ..face, name, aliases: [..face.aliases, FORMER + face.name], }
        } else {
          face
        }
      }),
    )
  })
  self.bodies[from] = { ..self.bodies[from], shape: turned, }
}

///|
/// Where the numbers begin that SolidCraft gives no face: more than any body here has faces with only a number.
const APART : Int32 = 100_000

///|
/// `name` with each number the step `maker` gave a face raised by `APART`.
fn numbered_apart(name : String, maker : String) -> String {
  let parts = name.split("\{maker}:face:").map(x => x.to_owned()).to_array()
  let out = StringBuilder()
  for i, part in parts {
    if i > 0 {
      out.write_string("\{maker}:face:")
      let digits = part.iter().take_while(c => c >= '0' && c <= '9').count()
      let number = @string.parse_int(part[:digits]) catch { _ => APART }
      if number < APART {
        out.write_string((number + APART).to_string())
        out.write_string(part[digits:].to_owned())
        continue
      }
    }
    out.write_string(part)
  }
  out.to_string()
}

///|
/// A path with a corner and a spline leaves walls with nothing but a number, and SolidCraft counts them in
/// another order: of 26 such designs 24 had other numbers there, 11 of them one of ours on another face. So
/// they get numbers it gives no face: a pick by one of these is then gone there, and not elsewhere. A name with
/// its own number is found here by the picked point (`FaceFinder::numbered`), or refused.
fn Run::number_apart(
  self : Run,
  f : Feature,
  route : Route,
  key : String,
) -> Unit raise Failure {
  guard route is Drawn(path) &&
    path.iter().any(p => !(p.seg is (Line(..) | Arc(..)))) &&
    route.has_corner() else {
    return
  }
  for b in 0..<self.bodies.length() {
    let shape = self.bodies[b].shape
    guard shape.faces.any(face => face.unnamed(f.id)) else { continue }
    let maker = "F\{f.id}"
    let apart = self.one("\{key}|apart|\{b}", () => {
      Shape::new(
        shape.brep,
        shape.faces.map(face => {
          ..face,
          name: numbered_apart(face.name, maker),
          synonyms: face.synonyms.map(n => numbered_apart(n, maker)),
          aliases: face.aliases.map(n => numbered_apart(n, maker)),
        }),
      )
    })
    self.bodies[b] = { ..self.bodies[b], shape: apart, }
  }
}

///|
/// The names of the faces of `brep`, which the step `f` made of the bodies as they are now: each face is called
/// as the one most of it lies on, within a ten-thousandth of the body's size, and else new. SolidCraft reads
/// this off its display mesh, so a curved face that moved by less may lose its name too, where its triangles
/// are others than before.
fn Run::names_where_they_lie(
  self : Run,
  f : Feature,
  brep : @brep.Brep,
  were : Array[FaceName],
  unsure : Bool,
) -> Array[FaceName] raise Failure {
  let new = self.names_of_new(f, brep, were, unsure)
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
    let name = name_voted(face.samples(), inputs, tol).unwrap_or(new[i])
    let named : Named = {
      face: FaceName::unverified(name),
      origins: [],
      place: None,
    }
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
  sources : Array[Shape],
  unsure~ : Bool = false,
) -> Shape raise Failure {
  // Up to version 21 they were named after the faces they were made from.
  let were = self.remade(
      f,
      body,
      made,
      sources.map(s => {
        ..s,
        faces: s.faces.map(n => { ..n, name: n.before(), aliases: [], }),
      }),
    ).faces
  let names = self.names_where_they_lie(f, made.body, were, unsure)
  let named = names.mapi((i, name) => {
    match were.get(i) {
      Some(was) if was.name != name.name =>
        { ..name, aliases: [..name.aliases, FORMER + was.name], }
      _ => name
    }
  })
  Shape::new(
    Some(made.body),
    self.names_in(body, named),
    said=made.notes.join("; "),
  )
}

///|
/// What such names hang on besides the step: every body there is.
fn Run::places_key(self : Run) -> String {
  keyed(self.bodies.map(b => b.shape.revision))
}
