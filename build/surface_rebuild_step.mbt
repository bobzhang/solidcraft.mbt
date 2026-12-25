// Rebuild Surface: `eval` of `crates/doc/src/eval_net_edit.rs`, with `one_face_at` of
// `crates/doc/src/appearance.rs`.

///|
/// The largest tolerance a rebuild takes, in mm.
const MAX_REBUILD_TOLERANCE : Double = 100.0

///|
/// The highest degree a rebuild asks for.
const MAX_REBUILD_DEGREE : Int64 = 16L

///|
/// The most control points along u or v a rebuild asks for.
const MAX_REBUILD_POINTS : Int64 = 4096L

///|
/// The one face a pick is on: the face that holds it, or else the only nearest one within a twentieth of
/// the body's size.
fn FaceFinder::one_face_at(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
  doing : String,
) -> Int32 raise Failure {
  let pick = "[\{p.x}, \{p.y}, \{p.z}]"
  let name = self.run.bodies[body].name
  match self.faces_held(body, p) {
    Ok(face) => face
    Err(0) => raise Invalid("\{doing}: no face of `\{name}` at \{pick}")
    Err(n) =>
      raise Invalid(
        "\{doing}: the pick at \{pick} is on or as near \{n} faces of `\{name}` (an edge or a corner): pick inside one face",
      )
  }
}

///|
/// The one face a pick is on, or how many hold it or lie as near.
fn FaceFinder::faces_held(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> Result[Int32, Int32] raise Failure {
  let brep = self.table(body).brep
  let far = face_distances(brep, p)
  // The halves of a wall all round are one face to the original.
  let one_of = (found : Array[Int32]) => {
    let apart = []
    let mut rest = found
    while rest is [first, ..] {
      let whole = self.halves(body, first)
      apart.push(first)
      rest = rest.filter(i => !whole.contains(i))
    }
    match apart {
      [one] => Ok(one)
      _ => Err(apart.length())
    }
  }
  let within = (reach : Double) => {
    Array::makei(far.length(), i => i).filter(i => far[i] <= reach)
  }
  let on = within(brep.tolerance)
  let near = far.fold(init=@double.infinity, (a, b) => if b < a { b } else { a })
  let size = exact_size(brep)
  let found = if !on.is_empty() {
    one_of(on)
  } else if near <= size * 0.05 + 1.0e-6 {
    one_of(within(near + brep.tolerance))
  } else {
    Err(0)
  }
  guard found is Ok(picked) else { return found }
  // The original's edges carry tolerances of their own (a loft's walls miss the points their
  // sections were drawn through), so that two faces may hold a pick close to an edge.
  // A pick off every face is measured to a curved face's rim on its mesh only.
  let beside = if on.is_empty() {
    near + size * 2.0e-3
  } else {
    2.0 * near + 20.0 * brep.tolerance
  }
  if (on.is_empty() || near <= size * 1.0e-3) &&
    within(beside).any(i => {
      i != picked && !self.halves(body, picked).contains(i)
    }) {
    raise NotCovered("a face picked beside an edge")
  }
  found
}

///|
/// A pair of whole numbers saved for u and v.
fn net_counts(f : Feature, key : String) -> (Int64, Int64) raise Failure {
  let (u, v) = net_pair(f.fields, key)
  let whole = (json : Json) => {
    guard json is Number(n, ..) &&
      n >= 0.0 &&
      n <= 4294967295.0 &&
      n == n.floor() else {
      raise Failure::Invalid("damaged design: a rebuild's `\{key}`")
    }
    n.to_int64()
  }
  (whole(u), whole(v))
}

///|
/// The faces of a body at the step's picks refitted in place: the body keeps its name, its faces,
/// edges and their names.
fn Run::surface_rebuild_step(self : Run, f : Feature) -> Unit raise Failure {
  let doing = "Rebuild Surface"
  f.only(doing, [
    "body", "faces", "degree", "spans", "tolerance", "continuity", "face_names",
    "plain_face_names",
  ])
  let keep = match field(f.fields, "continuity") {
    None | Some(String("keep")) => true
    Some(String("g0")) => false
    _ => raise Invalid("damaged design: a rebuild's `continuity`")
  }
  let (degree, spans) = (net_counts(f, "degree"), net_counts(f, "spans"))
  let tolerance = self.length_of(f, "tolerance")
  if !(tolerance.is_finite() &&
    tolerance > 0.0 &&
    tolerance <= MAX_REBUILD_TOLERANCE) {
    raise Invalid(
      "\{doing}: the tolerance must be greater than 0 and at most 100 mm, not \{tolerance}",
    )
  }
  let good = (d : Int64) => d >= 1L && d <= MAX_REBUILD_DEGREE
  if !good(degree.0) || !good(degree.1) {
    raise Invalid("\{doing}: each degree must be 1 to 16")
  }
  if spans.0 < 1L || spans.1 < 1L {
    raise Invalid("\{doing}: each span count must be at least 1")
  }
  if spans.0 + degree.0 > MAX_REBUILD_POINTS ||
    spans.1 + degree.1 > MAX_REBUILD_POINTS {
    raise Invalid("\{doing}: spans plus degree must be at most 4096 each way")
  }
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  let finder = FaceFinder::new(self, f)
  let brep = finder.table(i).brep
  let names = f.names("face_names")
  let picked = []
  for k, p in points_of(f, "faces") {
    let written = names.get(k).unwrap_or("")
    let face = if written == "" {
      finder.one_face_at(i, p, doing)
    } else {
      face_at(body.shape, p, written)
    }
    if !picked.contains(face) {
      picked.push(face)
    }
  }
  if picked.is_empty() {
    raise Invalid("\{doing}: pick the faces to rebuild")
  }
  self.no_offsets()
  if picked.iter().any(face => self.cut_at_mitre(brep, face, self.at)) {
    raise NotCovered("the net of a wall cut at a sweep's mitre")
  }
  let turned = self.faces_exchanged(
    brep,
    name,
    self.at,
    degree.0 != degree.1 || spans.0 != spans.1,
  )
  let pair = (face : Int32, n : (Int64, Int64)) => {
    let (u, v) = (n.0.to_int(), n.1.to_int())
    if turned.contains(face) {
      (v, u)
    } else {
      (u, v)
    }
  }
  let edits = picked.map(face => {
    let e : @surfaces.FaceRebuild = {
      face,
      degree: pair(face, degree),
      spans: pair(face, spans),
    }
    e
  })
  let make = () => {
    @surfaces.rebuild_faces(brep, edits, tolerance, keep) catch {
      Refused(why) => raise Invalid("\{doing}: \{why}")
      e => raise sheet_failure(e, "rebuilding a surface")
    }
  }
  let key = "surface_rebuild|\{f.id}|\{body.shape.revision}|\{keyed(picked)}|\{degree.0},\{degree.1}|\{spans.0},\{spans.1}|\{bits(tolerance)}|\{keep}" +
    self.naming_key(name)
  let shape = self.one(key, () => {
    let made = make()
    self.remade(f, name, made.made, [body.shape])
  })
  // told from the nets themselves, so that a shape kept from before says it too
  let mut larger = 0
  for face in picked {
    let was = net_size(brep, face)
    if (spans.0 + degree.0) * (spans.1 + degree.1) > was {
      larger += 1
    }
  }
  if larger > 0 {
    self.notes.push(
      "the rebuilt net is larger than its input on \{larger} of \{picked.length()} face(s)",
    )
  }
  let sector = @surfaces.moves_flat_sector(brep, edits) catch { _ => false }
  if sector {
    self.notes.push(
      "SolidCraft may refuse this rebuild: it moves the edge of a flat face turned part of the way round",
    )
  }
  self.change(i, shape)
}

///|
/// The control points of a face's net.
fn net_size(brep : @brep.Brep, face : Int32) -> Int64 {
  match brep.faces.get(face) {
    Some({ surface: Spline(points~, ..), .. }) =>
      points.fold(init=0L, (n, r) => n + r.length().to_int64())
    Some({ surface: RationalSpline(homogeneous~, ..), .. }) =>
      homogeneous.fold(init=0L, (n, r) => n + r.length().to_int64())
    _ => 0L
  }
}

///|
/// The faces of body `name` whose u and v the original holds the other way round, before feature `before`:
/// where a stitch turned a sheet's face over it exchanges the two, and the port keeps the surface and
/// says that the body faces the other way. Reverse Normal exchanges nothing in either. Where it can't be
/// told and `matters`, that is said.
fn Run::faces_exchanged(
  self : Run,
  brep : @brep.Brep,
  name : String,
  before : Int32,
  matters : Bool,
) -> Array[Int32] raise Failure {
  let mut stitched = false
  let mut reversed = false
  let mut plain = true
  for i in 0..<before {
    guard self.document.features.get(i) is Some(g) && !g.suppressed else {
      continue
    }
    match g.kind {
      "stitch" => {
        plain = plain && !reversed
        stitched = true
      }
      "reverse_normal" => {
        // one before the stitch, of another body or of some faces only
        plain = plain &&
          stitched &&
          g.text("body", "") == name &&
          list_in(g.fields, "faces").is_empty()
        reversed = !reversed
      }
      _ => ()
    }
  }
  if !stitched {
    return []
  }
  if !plain && matters {
    raise NotCovered("faces both stitched and turned over")
  }
  let against = faces_turned(brep)
  if reversed && material_regions(brep) == 0 {
    Array::makei(brep.faces.length(), i => i).filter(i => !against.contains(i))
  } else {
    against
  }
}

///|
/// The faces of a sheet that face against their surfaces' normals.
fn faces_turned(brep : @brep.Brep) -> Array[Int32] {
  let out = []
  if material_regions(brep) == 0 {
    for shell in brep.shells {
      guard shell is Faces(faces~, ..) else { continue }
      for f in faces {
        if !f.forward {
          out.push(f.face)
        }
      }
    }
  }
  out
}
