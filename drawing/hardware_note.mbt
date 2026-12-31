// Ported from crates/doc/src/drawing/hardware_callout.rs, crates/engine/src/drawing_hardware_callout.rs
// and crates/engine/src/cmd/drawing_hardware_callout.rs: a note that reads the press-in hardware of a
// hole, "4× FLUSH NUT M5", and points at the hole.

///|
/// The most copies of a hole a callout can count to.
const MAX_HARDWARE_COPIES : Int32 = 10000

///|
/// What is said of a feature none of whose holes has hardware.
const NO_HARDWARE : String = "the feature has no press-in hardware hole now"

///|
/// One hole with press-in hardware: the feature that made it, and which of the feature's holes it is.
priv struct HardwareRef {
  feature : UInt64
  copy : Int32
}

///|
/// A hole with press-in hardware that a callout on a view can be of, and what the callout would say.
pub struct HardwareHole {
  feature : UInt64
  copy : Int32
  text : String
}

///|
/// What the model has of a hole with hardware.
priv struct HardwareNow {
  hole : @build.PressedIn
  body : String
  hardware : Hardware
}

///|
fn HardwareRef::check(self : HardwareRef) -> Unit raise DrawingError {
  if self.copy < 0 || self.copy >= MAX_HARDWARE_COPIES {
    raise Invalid(
      "a hardware callout's copy is 0 to \{MAX_HARDWARE_COPIES - 1}",
    )
  }
}

///|
fn HardwareRef::read(json : Json) -> HardwareRef raise DrawingError {
  let f = fields_of(json, "a hardware callout's hole", ["feature", "copy"])
  let copy = match given(f, "copy") {
    Some(json) => {
      let n = as_number(json, "a hardware callout's copy")
      guard n == n.floor() && n >= 0.0 && n <= 4294967295.0 else {
        damaged("a hardware callout's copy")
      }
      if n >= MAX_HARDWARE_COPIES.to_double() {
        MAX_HARDWARE_COPIES
      } else {
        n.to_int()
      }
    }
    None => 0
  }
  let hole = { feature: read_number_id(needed(f, "feature")), copy, }
  hole.check()
  hole
}

///|
fn HardwareRef::to_json(self : HardwareRef) -> Json {
  {
    "feature": number(self.feature.to_double()),
    "copy": number(self.copy.to_double()),
  }
}

///|
/// The holes with hardware of each sheet of the model that has some, in the model's order, or why these
/// can't be told.
fn Bodies::pressed_sheets(
  self : Bodies,
) -> Array[(String, Result[Array[@build.PressedIn], DrawingError])] {
  let out = []
  for body in self.model.own_bodies() {
    if body.not_final is [why, ..] {
      let why = "the press-in hardware of the body `\{body.name}`, which isn't built as the design says: \{why}"
      out.push((body.name, Err(DrawingError::NotYet(why))))
      continue
    }
    match self.model.press_in_hardware(body.name) {
      Ok([]) => ()
      Ok(all) => out.push((body.name, Ok(all)))
      Err(why) => out.push((body.name, Err(NotYet(why))))
    }
  }
  out
}

///|
/// What the model has of a hole now. One that is gone is an `Invalid` that says so.
fn Bodies::hardware_now(
  self : Bodies,
  hole : HardwareRef,
) -> HardwareNow raise DrawingError {
  for sheet in self.pressed_sheets() {
    let (body, all) = sheet
    let all = all.unwrap_or_error()
    guard all
      .iter()
      .find_first(h => h.feature == hole.feature && h.copy == hole.copy)
      is Some(found) else {
      continue
    }
    guard HardwareKind::parse(found.kind) is Some(kind) else {
      damaged("unknown press-in hardware `\{found.kind}`")
    }
    let alike = all
      .iter()
      .filter(h => {
        h.kind == found.kind &&
        h.thread == found.thread &&
        h.length == found.length
      })
      .count()
    let hardware : Hardware = {
      kind,
      thread: found.thread,
      length: found.length,
      part: found.part,
      count: alike.to_int64(),
    }
    return { hole: found, body, hardware, }
  }
  if self.model.has_pressed(hole.feature) {
    raise Invalid("the feature has no hardware hole \{hole.copy} now")
  }
  raise Invalid(NO_HARDWARE)
}

///|
/// How a callout's numbers and words are written.
fn Drawing::hardware_style(self : Drawing, bodies : Bodies) -> CalloutStyle {
  {
    units: self.length_unit(bodies.unit).0,
    decimals: 2,
    language: if given(self.record, "language") is Some(String(language)) {
      language
    } else {
      "en"
    },
    count_after: false,
  }
}

///|
/// Where the hole is on the plane of the flat pattern view.
fn ResolvedView::flat_hole(self : ResolvedView, now : HardwareNow) -> Vec2? {
  guard self.flat is Some({ body, .. }) && body == now.body else { return None }
  let { x, y, .. } = self.drawn()
  let p = now.hole.at
  Some(vec2(p.x * x.x + p.y * x.y, p.x * y.x + p.y * y.y))
}

///|
/// The holes with press-in hardware of view `view` that a callout can be of. On a flat pattern view they
/// are its body's, on a view of the model those on a flat panel of a sheet, where a leader can end.
pub fn Drawing::hardware_holes(
  self : Drawing,
  view : UInt64,
  bodies : Bodies,
) -> Array[HardwareHole] raise DrawingError {
  let resolved = self.resolve(view)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  let style = self.hardware_style(own)
  let out = []
  // A feature's holes are numbered in the first sheet that has some.
  let done = []
  for sheet in own.pressed_sheets() {
    let (body, all) = sheet
    let all = match all {
      Ok(all) => all
      Err(why) => {
        // Another body's doesn't matter to the flat pattern of one.
        if resolved.flat is Some(of) && of.body != body {
          continue
        }
        raise why
      }
    }
    let fresh = []
    for h in all {
      if !done.contains(h.feature) && !fresh.contains(h.feature) {
        fresh.push(h.feature)
      }
    }
    for h in all {
      let shown = match resolved.flat {
        Some(of) => of.body == body
        None => h.edges is Some(_) && fresh.contains(h.feature)
      }
      if shown {
        let { feature, copy, .. } = h
        let now = own.hardware_now({ feature, copy, })
        out.push({ feature, copy, text: now.hardware.text(style), })
      }
    }
    done.append(fresh)
  }
  out
}

///|
/// The drawing with a callout of a hole with press-in hardware on view `view`, starting at `at` on the
/// sheet, and the note's id. The hole is number `copy` of `feature`'s. Its leader ends on the hole: in the
/// flat on a flat pattern view, else on the centre of its edge, which is found when not given as `corner`.
pub fn Drawing::add_hardware_callout(
  self : Drawing,
  view : UInt64,
  feature : UInt64,
  copy~ : Int32 = 0,
  at : Vec2,
  corner? : Picked,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let hole : HardwareRef = { feature, copy, }
  hole.check()
  guard self.view(view) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(view)}")
  }
  let place = at - self.view_centre(view)
  require(
    is_paper_coordinate(place.x) && is_paper_coordinate(place.y),
    "`at` is a place on paper",
  )
  let resolved = self.resolve(view)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  let now = own.hardware_now(hole)
  let anchor : Json = match (resolved.flat, corner) {
    (Some(of), None) => {
      if of.body != now.body {
        raise Invalid(
          "the view is the flat pattern of `\{of.body}`, not of `\{now.body}`, which has the hardware",
        )
      }
      { "view": id_json(view) }
    }
    (Some(_), Some(_)) =>
      raise Invalid(
        "a flat pattern view's leader ends on the hole in the flat: give no `corner`",
      )
    (None, None) => {
      let point = own.hardware_corner(now)
      { "corner": { "view": id_json(view), "point": point.to_json() } }
    }
    (None, Some(corner)) => {
      let point = corner.corner()
      if !point.centre {
        raise Invalid(
          "`corner` is the centre of the hole's circular edge, not a corner",
        )
      }
      ignore(own.settled(() => own.point(point), near_points))
      { "corner": { "view": id_json(view), "point": point.to_json() } }
    }
  }
  let id = self.new_id(ids)
  let text = now.hardware.text(self.hardware_style(own))
  self.with_note(
    id,
    Map([
      ("id", id_json(id)),
      ("anchor", anchor),
      ("at", [number(place.x), number(place.y)]),
      ("content", [{ "text": Json::string(text) }]),
      ("align", "left"),
      ("hardware", hole.to_json()),
    ]),
  )
}

///|
/// The centre of the hole's circular edge on the model, on whichever face of the sheet has one.
fn Bodies::hardware_corner(
  self : Bodies,
  now : HardwareNow,
) -> ModelPoint raise DrawingError {
  guard now.hole.edges is Some((a, b)) else {
    raise Invalid("the hole's edge is not on a flat panel of the folded sheet")
  }
  let mut unsure : DrawingError? = None
  for p in [a, b] {
    let edge = Some(self.edge_at(p)) catch { _ => None }
    guard edge is Some({ body, feature, name, path, }) else { continue }
    let point = {
      body,
      feature,
      edges: [name],
      path,
      centre: true,
      end: None,
      found: None,
    }
    try self.settled(() => self.point(point), near_points) catch {
      Invalid(_) => ()
      e => unsure = Some(e)
    } noraise {
      _ => return point
    }
  }
  if unsure is Some(e) {
    raise e
  }
  raise Invalid(
    "the hole's circular edge was not found on the model: give `corner`, its centre",
  )
}

///|
/// What a note says on its sheet: a callout of a hole that is still there what its hardware is now,
/// any other its content.
fn Drawing::note_says(
  self : Drawing,
  note : Note,
  values : FieldValues,
  bodies : Bodies?,
) -> String raise DrawingError {
  if note.hardware is Some(hole) && bodies is Some(bodies) {
    let now = Some(bodies.hardware_now(hole)) catch {
      Invalid(_) => None
      e => raise e
    }
    if now is Some(now) {
      return now.hardware.text(self.hardware_style(bodies))
    }
  }
  note.says(values)
}
