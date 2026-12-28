// Ported from `placed`, `side_by_default` and `placement_offset` of
// crates/engine/src/cmd/drawing_dimension.rs: where a new dimension's line goes when nobody says.

///|
/// How far past a dimension's middle the material is looked for, in millimetres of paper.
const LOOK_PAST_MM : Double = 0.5

///|
/// How near the middle of what a view shows counts as on it.
const ON_CENTRE_MM : Double = 1.0e-6

///|
/// How far a new dimension's line stands from what it measures when the drawing doesn't say.
const SPACING_MM : Double = 10.0

///|
/// How far a new dimension's line stands from what it measures, in millimetres of paper.
pub fn Drawing::dimension_spacing(self : Drawing) -> Double {
  match self.record.get("dimension_spacing") {
    Some({ "offset_mm": Number(mm, ..), .. }) => mm
    _ => SPACING_MM
  }
}

///|
/// The drawing with new dimensions this far from what they measure: more than 0 and at most 5000
/// mm. Those it has stay where they are.
pub fn Drawing::set_dimension_spacing(
  self : Drawing,
  mm : Double,
) -> Drawing raise DrawingError {
  require(
    mm > 0.0 && mm <= MAX_SIDE_MM,
    "the drawing's dimension spacing is more than 0 and at most \{MAX_SIDE_MM} mm",
  )
  // The usual one is saved as nothing.
  let spacing : Json = if mm == SPACING_MM {
    null
  } else {
    { "offset_mm": number(mm) }
  }
  self.with_fields([("dimension_spacing", spacing)])
}

///|
/// Whether a point of the model is in the body or on it.
fn Bodies::in_material(
  self : Bodies,
  part : Part,
  p : Vec3,
) -> Bool raise DrawingError {
  guard part.own.shape.brep is Some(brep) else { return false }
  let q = part.vector_back(p - part.place.point(vec3(0.0, 0.0, 0.0)))
  let caster = self.caster(part, brep)
  let near = fmax(brep.tolerance, 1.0e-6)
  try {
    for i in 0..<brep.faces.length() {
      if caster.on_face(i, q, near) {
        return true
      }
    }
    // The first face met seen from inside; from another side while two are met at one place.
    for
      d in (
        [
          vec3(0.5377, 0.6128, 0.5791),
          vec3(-0.6711, 0.2843, 0.6847),
          vec3(0.3019, -0.8237, 0.4801),
        ] : Array[Vec3]) {
      let d = d.scale(1.0 / d.len())
      let hits = caster.hits(q, d)
      if hits.is_empty() {
        return false
      }
      hits.sort_by((a, b) => a.distance.compare(b.distance))
      if hits.length() > 1 && hits[1].distance - hits[0].distance < 1.0e-4 {
        continue
      }
      return caster.outward(hits[0].face, hits[0].point).dot(d) > 0.0
    }
    false
  } catch {
    e => raise kernel_said(e)
  }
}

///|
/// The side of a new dimension's line, as its offset's sign: away from the material beside the
/// line's middle, else away from the middle of what the view shows.
fn Bodies::side_by_default(
  self : Bodies,
  view : ResolvedView,
  way : Way,
  points : Array[Vec3],
) -> Double raise DrawingError {
  guard points is [first, ..] && points.last() is Some(last) else { return 1.0 }
  let basis = view.basis
  let on = (p : Vec3) => {
    let p = p - basis.origin
    vec2(p.dot(basis.x), p.dot(basis.y))
  }
  let (a, b) = (on(first), on(last))
  guard LineCoords::forward(way, b - a) is Some({ normal: n, .. }) else {
    return 1.0
  }
  let beside = (basis.x.scale(n.x) + basis.y.scale(n.y)).scale(
    LOOK_PAST_MM / view.scale.factor(),
  )
  let at = (first + last).scale(0.5)
  let material = (p : Vec3) => {
    for part in self.parts {
      if (self.in_material(part, p) catch { _ => false }) {
        return true
      }
    }
    false
  }
  match (material(at + beside), material(at - beside)) {
    (true, false) => -1.0
    (false, true) => 1.0
    _ => {
      let box = self.measure(view.drawn())
      let middle = (box.min + box.max).scale(0.5)
      let from_centre = ((a + b).scale(0.5) - middle).dot(n)
      if from_centre < -ON_CENTRE_MM {
        -1.0
      } else {
        1.0
      }
    }
  }
}

///|
/// How much farther than its spacing a distance between two faces stands on each side, for its line
/// to clear the faces' far ends.
fn ResolvedView::face_end_clearance(
  self : ResolvedView,
  way : Way,
  found : Measured,
  bodies : Bodies,
) -> (Double, Double)? raise DrawingError {
  let frame = bodies.view_frame(self, vec2(0.0, 0.0))
  guard self.anchors(frame, found) is Some(on) else { return None }
  let (sin, cos) = turn_sin_cos(self.rotation)
  let turn : Turn = { sin, cos, }
  let on = on.map(p => turn.back(p))
  let extra = (side : Double) => {
    across_ends(on, way, side).map(ends => {
      let (p, q, coords) = ends
      (coords.across(p) - coords.across(q)).abs() * 0.5
    })
  }
  match (extra(-1.0), extra(1.0)) {
    (Some(less), Some(more)) => Some((less, more))
    _ => None
  }
}

///|
/// The offset of a new dimension without a place of its own: its spacing, on the side away from the
/// material, past the faces it runs between, and on the sheet when there is room.
fn Drawing::default_offset(
  self : Drawing,
  record : Map[String, Json],
  kind : Measures,
  found : Measured,
  view : ResolvedView,
  bodies : Bodies,
  lettering? : Lettering,
  clear_ends~ : Bool = true,
  overall~ : Bool = false,
) -> Double raise DrawingError {
  let spacing = self.dimension_spacing()
  let offset = match kind {
    Linear(_, _, way, ..)
    | Length(_, way, ..)
    | Chain(_, way)
    | Baseline(_, _, way)
    | Ordinate(_, _, way) =>
      spacing * bodies.side_by_default(view, way, found.points)
    FlatDistance(body, _, _, way) | FlatLength(body, _, way) =>
      self.outside_the_flat(view, body, way, found, bodies).unwrap_or(spacing)
    _ => spacing
  }
  let extra = match kind {
    Faces(_, _, way) if clear_ends =>
      view.face_end_clearance(way, found, bodies)
    _ => None
  }
  let stored = (offset : Double) => {
    match extra {
      Some((less, _)) if offset < 0.0 => offset - less
      Some((_, more)) => offset + more
      None => offset
    }
  }
  let usual = stored(offset)
  guard (
      overall ||
      kind
      is (Linear(_, _, _, ..) | Radial(_, ..) | Chain(_, _) | Baseline(_, _, _))
    ) &&
    lettering is Some(lettering) &&
    decode_id_of(record, "view") is Some(id) &&
    self.view(id) is Some(on) &&
    self.sheet(on.sheet) is Some(sheet) else {
    return usual
  }
  let room = self.room(sheet)
  // One distance keeps clear of the title block too.
  let room = if kind is Linear(_, _, _, ..) {
    room
  } else {
    { ..room, block: None, }
  }
  let centre = self.view_centre(id)
  let fits = (offset : Double) => {
    let record = record.copy()
    record["offset_mm"] = number(stored(offset))
    try {
      let laid = self.dimension_items(
        Dimension::read(Json::object(record)),
        view,
        bodies,
        [],
        [],
        lettering,
        [],
      )
      let box = { object: 0UL, kind: ObjectKind::Dimension, items: laid.items, }.bounds()
      if box.is_empty() {
        None
      } else {
        Some(room.holds(shifted(box, centre)))
      }
    } catch {
      _ => None
    }
  }
  if !(fits(offset) is Some(false)) {
    return usual
  }
  match fits(-offset) {
    Some(true) => return stored(-offset)
    Some(false) => ()
    None => return usual
  }
  if kind is (Chain(_, _) | Baseline(_, _, _)) {
    let cap = match given(self.record, "text_height") {
      Some(json) => as_number(json, "the drawing's text height")
      None => TEXT_MM
    }
    let nearest = STACK_MM * cap / TEXT_MM
    let own = if offset < 0.0 { -1.0 } else { 1.0 }
    for side in [own, -own] {
      let mut distance = offset.abs() - SET_STEP_MM
      while distance >= nearest {
        match fits(side * distance) {
          Some(true) => return stored(side * distance)
          Some(false) => ()
          None => return usual
        }
        distance -= SET_STEP_MM
      }
    }
  }
  usual
}

///|
/// The offset each stored dimension of the drawing would get as a new one, by its id, with the one
/// it has; for comparisons.
pub fn Drawing::usual_offsets(
  self : Drawing,
  bodies : Bodies,
  lettering : Lettering,
) -> Array[(UInt64, Double, Double)] {
  let out = []
  for json in self.stored("dimensions") {
    try {
      let d = Dimension::read(json)
      guard json is Object(record) else { continue }
      let view = self.resolve(d.view)
      let bodies = self.source_bodies(view, () => Ok(bodies))
      let found = bodies.measured(d, view)
      out.push(
        (
          d.id,
          d.offset,
          self.default_offset(record, d.kind, found, view, bodies, lettering~),
        ),
      )
    } catch {
      _ => ()
    }
  }
  out
}
