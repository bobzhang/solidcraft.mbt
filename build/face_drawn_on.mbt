// The plane of a sketch on a face that is held by its name or its pick alone, without an anchor:
// `face_plane` and `off_its_face` of `crates/doc/src/eval.rs`.

///|
/// How far a face's normal may lean from the saved plane's, as one less their product.
const SAME_WAY : Double = 1.0e-6

///|
/// The saved plane moved along its normal onto the face: the one of the saved name, or without a
/// name the nearest to the pick of the flat faces that look the same way. `None` where the
/// sketch lies on something else.
fn Run::face_drawn_on(self : Run, f : Feature) -> @values.Plane? raise Failure {
  guard f.fields.get("plane") is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    field(fields, "anchor") is None else {
    return None
  }
  let saved = stored_plane(fields.get("plane"))
  let at = vector_in(fields, "at")
  let n = saved.normal()
  // how far along the normal a flat face that looks the plane's way lies
  let along = (brep : @brep.Brep, face : @brep.Face, by : Placement) => {
    guard flat_face(face.surface) is Some((p, m)) &&
      looks_out(brep, face) is Some(out) &&
      by.vector(if out { m } else { -m }).dot(n) > 1.0 - SAME_WAY else {
      return None
    }
    Some((by.point(p) - saved.origin).dot(n))
  }
  if text_in(fields, "name") is Some(name) && name != "" {
    if name.has_prefix("sheet:") {
      return None
    }
    let finder = FaceFinder::new(self, f)
    let written = face_written_now(name)
    if !self.bodies.all(b => {
        (Some(self.seen_from(f, b).is_identity()) catch { _ => None })
        is Some(true)
      }) {
      raise NotCovered("a sketch on a face named in another component")
    }
    match finder.locate(None, written, at) {
      At(b, i) => {
        let brep = finder.table(b).brep
        guard along(brep, brep.faces[i], Placement::identity()) is Some(off) else {
          raise reselect(f, name)
        }
        return Some(saved.offset(off))
      }
      lost => {
        // Its maker still makes a face of that role, told apart in another way than when the
        // design was saved: the pick decides, where the plane is the one it was.
        let root = name_root(written)
        if root != "" &&
          !name.has_prefix("?") &&
          self.bodies.any(b => b.shape.faces.any(n => name_root(n.name) == root)) {
          for b in self.every_body() {
            let table = finder.table(b)
            let all = Array::makei(table.brep.faces.length(), i => i)
            for i in finder.on(b, all, at, saved_reach) {
              if along(table.brep, table.brep.faces[i], Placement::identity())
                is Some(off) &&
                off.abs() <= fmax(exact_size(table.brep) * 1.0e-6, 1.0e-6) {
                self.notes.push(
                  "face `\{elided(name)}` has a new name; the sketch stays on the same plane, found again at its saved point",
                )
                return Some(saved)
              }
            }
          }
        }
        if self.suppressed_makers(f, name) ||
          (lost is Gone && finder.unsure(written)) {
          raise NotCovered("finding the face `\{elided(name)}` again")
        }
        raise reselect(f, name)
      }
    }
  }
  let mut best = @double.infinity
  let mut found = 0.0
  let mut size = 0.0
  let near = []
  for body in self.bodies {
    if body.is_mesh() {
      continue
    }
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    let by = self.seen_from(f, body)
    let q = into_body(by, at)
    let far = face_distances(brep, q)
    for i, face in brep.faces {
      if along(brep, face, by) is Some(off) && far.get(i) is Some(d) {
        near.push((d, off))
        if d < best {
          best = d
          found = off
          size = exact_size(brep)
        }
      }
    }
  }
  if near.is_empty() {
    self.notes.push(
      "the face the sketch was on is gone; the sketch stays where it was",
    )
    return Some(saved)
  }
  // SolidCraft measures to its display mesh.
  if near.any(o => (o.1 - found).abs() > 1.0e-9 && o.0 - best <= size * 1.0e-3) {
    raise NotCovered("a face picked without a name")
  }
  let level = (at - saved.origin).dot(n) - found
  if (best * best - level * level).max(0.0).sqrt() > fmax(size * 1.0e-3, 1.0e-3) {
    self.notes.push(
      "no face is at the point the sketch was placed on, [\{at.x}, \{at.y}, \{at.z}]; the sketch is on the plane of the nearest flat face facing the same way: check it",
    )
  }
  Some(saved.offset(found))
}

///|
/// A face name up to its first `@` (a copy or a move) or `#` (a piece) outside brackets.
fn name_root(name : String) -> String {
  let mut depth = 0
  let out = StringBuilder()
  for c in name {
    match c {
      '(' | '[' => depth += 1
      ')' | ']' => depth = if depth > 0 { depth - 1 } else { 0 }
      '@' | '#' if depth == 0 => break
      _ => ()
    }
    out.write_char(c)
  }
  out.to_string()
}
