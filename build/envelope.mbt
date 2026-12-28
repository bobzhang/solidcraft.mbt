// A component's envelope: the box around every body placed inside the component, those of the
// components in it at any depth and in each of their places. Ported from crates/doc/src/envelope.rs.

///|
/// The most bodies one envelope is made around, places times bodies.
const MAX_ENVELOPED : Int32 = 200_000

///|
/// Whether the feature makes the envelope of its component.
fn Feature::makes_envelope(self : Feature) -> Bool {
  self.kind == "bounding_solid" && is_on(self.fields, "contents")
}

///|
/// Whether the body is the envelope of a component.
fn Run::is_envelope(self : Run, body : Body) -> Bool {
  self.document.features
  .iter()
  .any(f => f.id == body.feature && f.makes_envelope())
}

///|
/// The names of the bodies that are envelopes of components.
pub fn Model::envelopes(self : Model) -> Array[String] {
  let makers = Set::from_iter(
    self.run.document.features
    .iter()
    .filter(f => f.makes_envelope())
    .map(f => f.id),
  )
  if makers.is_empty() {
    return []
  }
  self
  .own_bodies()
  .iter()
  .filter(b => makers.contains(b.feature))
  .map(b => b.name)
  .collect()
}

///|
/// The box around everything placed inside the component of `f`, in its frame. No envelope has
/// another in it.
fn Run::contents_box(self : Run, f : Feature) -> Box raise Failure {
  let what = "the envelope of a component"
  if self.unsure {
    raise NotCovered("\{what} whose bodies aren't all known")
  }
  let (_, poses) = self.document.linked() catch {
    _ => raise NotCovered("\{what} with linked parts")
  }
  if !poses.is_empty() {
    raise NotCovered("\{what} with parts of a flexible one")
  }
  let own : Map[UInt64, Array[Body]] = Map([])
  for body in self.bodies {
    if !self.is_envelope(body) {
      match own.get(body.component) {
        Some(list) => list.push(body)
        None => own[body.component] = [body]
      }
    }
  }
  let unplaced = self.unplaced_at(self.document.features.length())
  let inside : Map[UInt64, Array[Occurrence]] = Map([])
  for o in self.document.occurrences {
    if !unplaced.contains(o.id) {
      match inside.get(o.parent) {
        Some(list) => list.push(o)
        None => inside[o.parent] = [o]
      }
    }
  }
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let mut count = 0
  let mut level = [(f.component, Placement::identity())]
  for depth = 0; !level.is_empty(); depth = depth + 1 {
    if depth > MAX_PLACEMENT_DEPTH || level.length() > MAX_SHOWN {
      raise Invalid(
        "the component places more than \{MAX_SHOWN} parts or nests them deeper than \{MAX_PLACEMENT_DEPTH} levels, too many to bound",
      )
    }
    let next = []
    for item in level {
      let (component, at) = item
      for body in own.get(component).unwrap_or([]) {
        count += 1
        if count > MAX_ENVELOPED {
          raise Invalid(
            "the component holds more than \{MAX_ENVELOPED} placed bodies to bound",
          )
        }
        if body.not_final is [why, ..] {
          raise NotCovered(
            "\{what} around `\{body.name}`, which isn't final (\{why}),",
          )
        }
        let at = match self.document.offset(body.name) {
          Some(offset) => at.times(offset)
          None => at
        }
        let placed = body.shape.at(at)
        let box = match (placed.brep, placed.mesh) {
          (Some(brep), _) => exact_box(brep)
          (None, Some(mesh)) => mesh.box()
          (None, None) =>
            raise NotCovered(
              "\{what} around `\{body.name}`, which wasn't rebuilt,",
            )
        }
        lo = @values.vec3(
          fmin(lo.x, box.lo.x),
          fmin(lo.y, box.lo.y),
          fmin(lo.z, box.lo.z),
        )
        hi = @values.vec3(
          fmax(hi.x, box.hi.x),
          fmax(hi.y, box.hi.y),
          fmax(hi.z, box.hi.z),
        )
      }
      for o in inside.get(component).unwrap_or([]) {
        self.document.looked.insert(o.component)
        self.read_at[o.id] = o.transform
        next.push((o.component, at.times(o.transform)))
      }
    }
    level = next
  }
  if !(lo.x <= hi.x && lo.y <= hi.y && lo.z <= hi.z) {
    raise Invalid("the component holds no bodies to bound")
  }
  { lo, hi, }
}
