// What a new Endplate Connector starts with: which picked ends it takes, the variant it is saved with, its mark and
// its plate. Ported from `fit`, `taken_ends`, `mm` and the plate given to none in `end_plate_cmd` of
// `crates/engine/src/cmd/frame_end_plate.rs`, and `next_mark` of `crates/doc/src/end_plate.rs`. A saved end holds its
// place in the document's frames alone, so an end picked through a placed copy is seen in its component's place.

///|
/// What an Endplate Connector on some ends starts with.
pub struct PlateStart {
  /// The type's `variant` as the step saves it: that of the step being changed, else of the first end that fits;
  /// `None` when none does.
  variant : Json?
  /// The next free mark, EP-n.
  mark : String
  /// The places in `ends` of those that fit.
  fitted : Array[Int32]
  /// The others, and why.
  left_out : Array[(Int32, String)]
  priv frames : Array[EndFrame]
}

///|
/// The outlines of the fitted ends' sections in plate mm, outer loop first, where members cut back `depth` behind
/// their end faces meet the plate: an inward plate's thickness and its face plate's, 0 for an outward one.
pub fn PlateStart::sections(
  self : PlateStart,
  depth : Double,
) -> Array[Array[Array[@values.Vec2]]] {
  self.frames.map(fr => fr.section_at(depth))
}

///|
/// The plate given to a connector that names none: x0, x1, y0 and y1 as the step saves them, the sections' box at
/// `depth` and 20 mm all round.
pub fn PlateStart::plate(
  self : PlateStart,
  depth : Double,
) -> (String, String, String, String)? {
  let mut low = @values.vec2(@double.infinity, @double.infinity)
  let mut high = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for section in self.sections(depth) {
    if section is [outer, ..] {
      for q in outer {
        low = @values.vec2(fmin(low.x, q.x), fmin(low.y, q.y))
        high = @values.vec2(fmax(high.x, q.x), fmax(high.y, q.y))
      }
    }
  }
  if ![low.x, low.y, high.x, high.y].all(@values.is_finite) {
    return None
  }
  let mm = (x : Double) => {
    "\{@values.round_half_away(x * 1.0e4) / 1.0e4 + 0.0} mm"
  }
  Some(
    (mm(low.x - 20.0), mm(high.x + 20.0), mm(low.y - 20.0), mm(high.y + 20.0)),
  )
}

///|
/// An end a connector has: its mark, the member and the picked face's normal in the world.
priv struct TakenEnd {
  mark : String
  feature : UInt64
  line : String
  normal : @values.Vec3
}

///|
/// An entry of a step's `ends`, seen from the world.
fn Run::taken_end(
  self : Run,
  component : UInt64,
  mark : String,
  end : Json,
) -> TakenEnd? {
  guard end is Object({ "plane": Object(plane), "member": Object(member_), .. }) &&
    text_in(plane, "type") is Some("face") &&
    whole(member_.get("feature")) is Some(feature) &&
    member_.get("line") is Some(String(line)) else {
    return None
  }
  let plane = stored_plane(plane.get("plane")) catch { _ => return None }
  let normal = self.document
    .component_transform(component)
    .vector(plane.normal())
  Some({ mark, feature, line, normal, })
}

///|
/// A library profile with its dimensions as plain numbers, as a variant keeps it (`ProfileSpec::of_profile`).
fn resolved_profile(profile : @frame.Profile) -> Json {
  let dims : Array[(String, Double?)] = match profile {
    Bar(width~, height~, corner_radius~) =>
      [
        ("corner_radius", corner_radius),
        ("height", Some(height)),
        ("width", Some(width)),
      ]
    RoundBar(diameter~) => [("diameter", Some(diameter))]
    RectTube(width~, height~, wall~, outer_radius~, inner_radius~) =>
      [
        ("height", Some(height)),
        ("inner_radius", inner_radius),
        ("outer_radius", outer_radius),
        ("wall", Some(wall)),
        ("width", Some(width)),
      ]
    RoundTube(diameter~, wall~) =>
      [("diameter", Some(diameter)), ("wall", Some(wall))]
    Angle(width~, height~, thickness~, root_radius~, toe_radius~) =>
      [
        ("height", Some(height)),
        ("root_radius", root_radius),
        ("thickness", Some(thickness)),
        ("toe_radius", toe_radius),
        ("width", Some(width)),
      ]
    Channel(
      height~,
      width~,
      web~,
      flange~,
      root_radius~,
      toe_radius~,
      flange_slope~,
    ) =>
      [
        ("flange", Some(flange)),
        ("flange_slope", flange_slope),
        ("height", Some(height)),
        ("root_radius", root_radius),
        ("toe_radius", toe_radius),
        ("web", Some(web)),
        ("width", Some(width)),
      ]
    IBeam(height~, width~, web~, flange~, root_radius~) =>
      [
        ("flange", Some(flange)),
        ("height", Some(height)),
        ("root_radius", root_radius),
        ("web", Some(web)),
        ("width", Some(width)),
      ]
  }
  let kind = match profile {
    Bar(..) => "bar"
    RoundBar(..) => "round_bar"
    RectTube(..) => "rect_tube"
    RoundTube(..) => "round_tube"
    Angle(..) => "angle"
    Channel(..) => "channel"
    IBeam(..) => "i_beam"
  }
  let spec : Map[String, Json] = { "kind": Json::string(kind) }
  for d in dims {
    if d.1 is Some(x) {
      let unit = if d.0 == "flange_slope" { "deg" } else { "mm" }
      spec[d.0] = Json::string("\{@frame.short(x)} \{unit}")
    }
  }
  Json::object(spec)
}

///|
/// A variant as a step saves it.
fn variant_json(variant : @frame.EndVariant, profile : @frame.Profile) -> Json {
  let out : Map[String, Json] = {
    "profile": { "source": "library", "profile": resolved_profile(profile) },
    "tilt": Json::number(variant.tilt),
    "axis": Json::string(if variant.axis is X { "x" } else { "y" }),
  }
  if variant.sign is Some(s) {
    out["sign"] = Json::number(s.to_double())
  }
  Json::object(out)
}

///|
/// Refuses a picked plane that is on no frame member (`end_cap::member`).
fn Run::on_member(self : Run, plane : Map[String, Json]) -> Unit raise Failure {
  guard text_in(plane, "type") is Some("face") &&
    held_target(plane) is Some(target) &&
    whole(target.get("origin_feature")) is Some(origin) else {
    raise Invalid("an end cap needs a planar face picked on a frame member")
  }
  guard self.document.feature(origin) is Some(source) else {
    raise Invalid("the capped member's feature no longer exists")
  }
  if source.kind != "frame_member" {
    raise Invalid("the face is not on a frame member")
  }
  if self.picked_member(plane) is None {
    raise Invalid("the face is no longer on the member it was picked on")
  }
}

///|
/// Whether the end `end` fits, and its frame (`fit`).
fn Run::fitted_end(
  self : Run,
  step : Feature,
  end : Json,
  taken : Array[TakenEnd],
  picked : Array[TakenEnd],
  want : @frame.EndVariant?,
) -> (EndFrame, TakenEnd) raise Failure {
  guard end is Object(fields) && fields.get("plane") is Some(Object(plane)) else {
    raise bad_frame("an end plate's `ends`")
  }
  // A face a connector made: its plate, or a member end it cut back.
  if held_target(plane) is Some(target) &&
    whole(target.get("origin_feature")) is Some(origin) &&
    self.document.feature(origin)
    is Some({ kind: "frame_end_plate", fields: made, .. }) {
    raise Invalid("this end already has \{text_in(made, "mark").unwrap_or("")}")
  }
  self.on_member(plane)
  let fr = self.end_frame(step, fields)
  guard self.taken_end(step.component, "", end) is Some(mine) else {
    raise Invalid("the picked face is not an end of the member")
  }
  let here = self.document.component_transform(step.component)
  let axis = here.vector(fr.plane.normal())
  let same = (other : TakenEnd) => {
    other.feature == mine.feature &&
    other.line == mine.line &&
    (other.normal.dot(axis) > 0.0) == (mine.normal.dot(axis) > 0.0)
  }
  if taken.search_by(same) is Some(i) {
    raise Invalid("this end already has \{taken[i].mark}")
  }
  if picked.any(same) {
    raise Invalid("this end is picked twice")
  }
  match want {
    None =>
      if fr.variant.profile is None {
        raise Invalid("not supported yet: sketch profiles")
      }
    Some(want) =>
      if @frame.misfit(want, fr.variant) is Some(why) {
        raise Invalid(why)
      }
  }
  (fr, mine)
}

///|
/// What an Endplate Connector of component `component` on `ends` (entries of the step's `ends`, their numbers not
/// needed) starts with. `except` is the step being changed: its own ends are free again, and the ends must fit the
/// variant it has.
pub fn Model::end_plate_start(
  self : Model,
  ends : Array[Json],
  except? : UInt64,
  component~ : UInt64 = 0,
) -> PlateStart {
  // An edited step sees the design as it was before it, its own ends not cut back (`redefine`).
  let run = match except {
    Some(id) => self.run_before(id)
    None => self.run
  }
  let step : Feature = {
    id: 0xffffffffffffffffUL,
    name: "",
    kind: "frame_end_plate",
    component,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
  let taken : Array[TakenEnd] = []
  let marks : Array[String] = []
  let mut variant : Json? = None
  let mut want : @frame.EndVariant? = None
  for f in run.document.features {
    guard f.kind == "frame_end_plate" else { continue }
    let mark = text_in(f.fields, "mark").unwrap_or("")
    marks.push(mark)
    if except is Some(id) && f.id == id {
      variant = f.fields.get("variant")
      want = Some(run.end_variant(variant)) catch { _ => None }
      continue
    }
    for end in list_in(f.fields, "ends") {
      if run.taken_end(f.component, mark, end) is Some(e) {
        taken.push(e)
      }
    }
  }
  let mut n = 1
  while marks.contains("EP-\{n}") {
    n += 1
  }
  let picked : Array[TakenEnd] = []
  let fitted : Array[Int32] = []
  let frames : Array[EndFrame] = []
  let left_out : Array[(Int32, String)] = []
  for i, end in ends {
    let (fr, mine) = run.fitted_end(step, end, taken, picked, want) catch {
      e => {
        left_out.push((i, e.message()))
        continue
      }
    }
    if want is None && fr.variant.profile is Some(profile) {
      want = Some(fr.variant)
      variant = Some(variant_json(fr.variant, profile))
    }
    picked.push(mine)
    fitted.push(i)
    frames.push(fr)
  }
  { variant, mark: "EP-\{n}", fitted, left_out, frames, }
}
