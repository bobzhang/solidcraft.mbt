// Changing a joint. Ported from `edit_joint` of `crates/engine/src/cmd/joints.rs`.

///|
/// The joint with another kind (`apply_joint_kind_change`): what changes its unit goes, and,
/// when it is changed as a plain joint, the constraint it was made as.
fn Joint::with_kind(self : Joint, kind : Kind, plain : Bool) -> Joint {
  let was = self.kind
  let same = (i : Int32) => was.is_angle(i) == kind.is_angle(i)
  let n = kind.count()
  let limits = Array::makei(n, i => {
    if same(i) {
      self.limits.get(i).unwrap_or(None)
    } else {
      None
    }
  })
  let mut exprs = {
    ..self.exprs,
    values: self.exprs.values[:].iter().take(n).collect(),
    limits: self.exprs.limits[:].iter().take(n).collect(),
  }
  for i in 0..<n {
    if !same(i) {
      exprs = exprs.with_value(i, None).with_limit(i, (None, None))
    }
  }
  let mut constraint = self.constraint
  if plain && kind != was {
    if constraint is Some(Tangent) {
      exprs = { ..exprs, offset: None, }
    }
    constraint = None
  }
  let rest = self.rest.copy()
  let list = (name : String) => {
    guard rest.get(name) is Some(Array(items)) else { return None }
    Some(
      Array::makei(if items.length() < n { items.length() } else { n }, i => {
        if same(i) {
          items[i]
        } else {
          Json::null()
        }
      }),
    )
  }
  let keep = (name : String, items : Array[Json]) => {
    while items.last() is Some(Null) {
      ignore(items.pop())
    }
    if items.is_empty() {
      rest.remove(name)
    } else {
      rest[name] = Json::array(items)
    }
  }
  if list("dynamics") is Some(items) {
    keep("dynamics", items)
  }
  if kind is Rigid {
    rest.remove("base_values")
    rest.remove("base_exprs")
  } else {
    if rest.get("base_values") is Some(Array(base)) {
      rest["base_values"] = Json::array(
        Array::makei(n, i => base.get(i).unwrap_or(Json::number(0))),
      )
    }
    if list("base_exprs") is Some(items) {
      keep("base_exprs", items)
    }
  }
  let values = Array::makei(n, i => self.values.get(i).unwrap_or(0.0))
  { ..self, kind, values, limits, exprs, constraint, rest, }
}

///|
/// Refuses another kind for a joint while a motion link ties a value the kind doesn't have
/// or has in another unit (`kind_change_keeps_links`).
fn Assembly::kind_keeps_links(
  self : Assembly,
  was : Joint,
  kind : Kind,
) -> Unit raise JointError {
  if was.kind == kind {
    return
  }
  let keeps = (i : Int32) => {
    i < kind.count() && was.kind.is_angle(i) == kind.is_angle(i)
  }
  for n, l in self.links {
    let i = if l.a == was.id && !keeps(l.ia) {
      l.ia
    } else if l.b == was.id && !keeps(l.ib) {
      l.ib
    } else {
      continue
    }
    let value = was.kind.dofs().get(i).unwrap_or("value")
    let other = if l.a == was.id { l.b } else { l.a }
    let with_ = if other == was.id {
      "its other value"
    } else {
      match self.joint(other) {
        Some(o) => o.name
        None => "another joint"
      }
    }
    let why = if i >= kind.count() {
      "and a \{kind.name()} joint has no \{value}"
    } else if kind.is_angle(i) {
      "which would become an angle"
    } else {
      "which would become a distance"
    }
    raise Invalid(
      "\{was.name} cannot become \{kind.name()}: motion link \{n}\{l.words()} ties its \{value} to \{with_}, \{why}. Delete the link first (joint.delete with link: \{n})",
    )
  }
}

///|
/// The replaced origin with the alignment of the one before, when both are on one part and
/// the new one has none (`retain_alignment`).
fn retain_alignment(origin : Origin, saved : Origin) -> Origin raise JointError {
  guard saved.snap.alignment() is Some(x) &&
    origin.occurrence == saved.occurrence &&
    origin.inside == saved.inside &&
    origin.snap.alignment() is None else {
    return origin
  }
  let snap : Snap = match origin.snap {
    FaceCenter(x=Some(_), ..)
    | CircleCenter(x=Some(_), ..)
    | Plane(x=Some(_), ..)
    | Axis(x=Some(_), ..)
    | SketchPoint(x=Some(_), ..) => return origin
    FaceCenter(pick~, face~, ..) => FaceCenter(pick~, face~, x=Some(x))
    CircleCenter(pick~, face~, end~, ..) =>
      CircleCenter(pick~, face~, end~, x=Some(x))
    Plane(plane~, pick~, ..) => Plane(plane~, pick~, x=Some(x))
    Axis(axis~, pick~, ..) => Axis(axis~, pick~, x=Some(x))
    _ =>
      raise Invalid(
        "secondary alignment needs a face, circle, plane or axis origin",
      )
  }
  { ..origin, snap, }
}

///|
/// Changes a joint (`joint.edit`).
pub fn Setting::edit(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  change : Change,
) -> Edited raise JointError {
  self.edit_as(assembly, id, change, true)
}

///|
/// The change itself; not `plain`, the joint stays the constraint it is, whatever its kind.
fn Setting::edit_as(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  change : Change,
  plain : Bool,
) -> Edited raise JointError {
  let saved = assembly.find_joint(id)
  self.free_joint(assembly, id)
  if change.keep_in_place {
    for
      given in [
        ("offset", change.offset is Some(_)),
        ("offset_x", change.offset_x is Some(_)),
        ("offset_y", change.offset_y is Some(_)),
        ("angle", change.angle is Some(_)),
        ("flip", change.flip is Some(_)),
      ][:] {
      if given.1 {
        raise Invalid("give either keep_in_place or \{given.0}, not both")
      }
    }
  }
  if change.kind is Some(kind) {
    assembly.kind_keeps_links(saved, kind)
  }
  let number = (e : String?, angle : Bool) => {
    match e {
      Some(e) => Some(self.entry(e, angle))
      None => None
    }
  }
  let offset = number(change.offset, false)
  let offset_x = number(change.offset_x, false)
  let offset_y = number(change.offset_y, false)
  let angle = number(change.angle, true)
  let name = match filled(change.name) {
    Some(name) => {
      let name = name.trim().to_owned()
      if name.char_length() > 128 && name != saved.name {
        raise Invalid("`name` must be at most 128 characters")
      }
      name
    }
    None =>
      match change.kind {
        Some(kind) if plain =>
          assembly.name_for_kind(saved, kind).unwrap_or(saved.name)
        _ => saved.name
      }
  }
  let sides = change.a is Some(_) || change.b is Some(_)
  let side = (given : Origin?, saved : Origin) => {
    match given {
      Some(o) => {
        ignore(self.origin_frame(o))
        retain_alignment(self.through_subassembly(o), saved)
      }
      None => saved
    }
  }
  let a = side(change.a, saved.a)
  let b = side(change.b, saved.b)
  if sides {
    self.check_sides(assembly, a, b)
    if saved.constraint is Some(Center) &&
      (
        !plain ||
        change.kind is None ||
        (change.kind is Some(kind) && kind == saved.kind)
      ) {
      ignore(Constraint::Center.kept(a, b))
    }
  }
  let mut assembly = assembly
  if change.kind is Some(kind) && kind != saved.kind {
    assembly = {
      ..assembly,
      rest: assembly.studies_with(key => study_key(key, saved, kind)),
    }
  }
  let mut j = { ..saved, a, b, name, }
  if change.kind is Some(kind) {
    j = j.with_kind(kind, plain)
  }
  if change.keep_in_place {
    return self.edit_in_place(assembly, saved, j, change)
  }
  check_alignment(
    a,
    b,
    offset_x.unwrap_or(saved.offset_x),
    offset_y.unwrap_or(saved.offset_y),
  )
  let kind_stays = j.kind == saved.kind
  if saved.constraint is Some(_) &&
    kind_stays &&
    (
      offset_x.unwrap_or(saved.offset_x) != saved.offset_x ||
      offset_y.unwrap_or(saved.offset_y) != saved.offset_y ||
      typed(change.offset_x) is Some(_) ||
      typed(change.offset_y) is Some(_)
    ) {
    raise Invalid(
      "lateral offsets require a plain joint; assembly constraints keep their reference geometry",
    )
  }
  if offset_x is Some(x) {
    j = {
      ..j,
      offset_x: x,
      exprs: { ..j.exprs, offset_x: typed(change.offset_x), },
    }
  }
  if offset_y is Some(y) {
    j = {
      ..j,
      offset_y: y,
      exprs: { ..j.exprs, offset_y: typed(change.offset_y), },
    }
  }
  if offset is Some(o) {
    // A tangent's offset is its gap: the radius is added when it is solved.
    let e = match typed(change.offset) {
      None if j.constraint is Some(Tangent) => Some("\{shown(o)} mm")
      e => e
    }
    j = { ..j, offset: o, exprs: { ..j.exprs, offset: e, }, }
  }
  if angle is Some(angle) {
    j = { ..j, angle, exprs: { ..j.exprs, angle: typed(change.angle), }, }
  }
  j = {
    ..j,
    flip: change.flip.unwrap_or(j.flip),
    suppressed: change.suppressed.unwrap_or(j.suppressed),
  }
  // Another side turns B least, as a new joint does.
  if sides &&
    change.angle is None &&
    !j.kind.is_relation() &&
    j.exprs.angle is None &&
    j.a.snap.alignment() is None &&
    j.b.snap.alignment() is None {
    j = { ..j, angle: self.least_turn_angle(j), }
  }
  let near = (now : Double?, was : Double) => {
    match now {
      Some(now) => (now - was).abs() <= 1.0e-9
      None => true
    }
  }
  // The tilt of an angle relation alone goes on from the values it has.
  let tilt_only = angle is Some(_) &&
    saved.kind is Angle &&
    !saved.suppressed &&
    !sides &&
    kind_stays &&
    near(offset, saved.offset) &&
    near(offset_x, saved.offset_x) &&
    near(offset_y, saved.offset_y) &&
    change.flip.unwrap_or(saved.flip) == saved.flip
  let reseat = !tilt_only &&
    (
      change.kind is Some(_) ||
      offset is Some(_) ||
      offset_x is Some(_) ||
      offset_y is Some(_) ||
      angle is Some(_) ||
      change.flip is Some(_) ||
      sides
    )
  if reseat && j.starts_where_it_is() && self.relation_values(j) is Some(values) {
    j = { ..j, values, }
  }
  let assembly = assembly.with_joint(j)
  let placed = if reseat || tilt_only || change.suppressed is Some(false) {
    self.settle(assembly, id)
  } else {
    self.resolve(assembly)
  }
  let warnings = []
  if change.flip is None &&
    saved.flip &&
    change.a is Some(_) &&
    change.b is Some(_) &&
    a != saved.a &&
    b != saved.b {
    warnings.push(
      "\{j.name}: flip: true is kept from the joint as it was, set for its old faces; with the new faces a and b, b may now face the other way: pass flip: false to turn it back, or flip: true to keep it",
    )
  }
  { placed, joint: id, warnings, }
}

///|
/// A motion study's key after its joint became another kind: dropped with its value, without
/// its expressions where the unit changes (`clear_incompatible_study_keys`).
fn study_key(
  key : Map[String, Json],
  was : Joint,
  kind : Kind,
) -> Map[String, Json]? {
  guard key.get("joint") is Some(Number(joint, ..)) &&
    joint.to_uint64() == was.id else {
    return Some(key)
  }
  let index : Int32 = match key.get("index") {
    Some(Number(i, ..)) => i.to_int()
    _ => 0
  }
  if index >= kind.count() {
    return None
  }
  if was.kind.is_angle(index) == kind.is_angle(index) {
    return Some(key)
  }
  let key = key.copy()
  key.remove("exprs")
  key.remove("curves")
  Some(key)
}
