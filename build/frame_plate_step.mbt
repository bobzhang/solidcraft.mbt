// Mounting plates: a perforated outline extruded as a body of its own on a flat face of a frame
// member, or of any other solid. Ported from `crates/doc/src/frame_plate.rs`.
//
// The original takes the face's frame from its kernel for a face not known by its history name;
// here it comes from what made the face (`source_frame`), or else is the one saved.

///|
/// Most holes round a bolt circle.
const MAX_BOLTS : UInt64 = 128

///|
/// Most faces of a body a plate lies on.
const MAX_SUPPORT_FACES : Int32 = 4096

///|
/// A length of a plate, in its bounds (`plate_length`).
fn plate_length(
  value : Double,
  positive~ : Bool = false,
) -> Double raise Failure {
  if !value.is_finite() || value.abs() > 1.0e6 || (positive && value <= 1.0e-5) {
    raise Invalid(
      "plate lengths must be finite, at most 1e6 mm, and sizes greater than 0.00001 mm",
    )
  }
  value
}

///|
/// A part of a plate the design holds, tagged by `tag`, with no other fields than `names`.
fn plate_part(
  f : Feature,
  part : String,
  tag : String,
  kinds : Array[(String, Array[String])],
) -> (String, Map[String, Json]) raise Failure {
  guard f.fields.get(part) is Some(Object(fields)) &&
    text_in(fields, tag) is Some(kind) &&
    kinds.search_by(k => k.0 == kind) is Some(i) &&
    fields.iter().all(e => e.0 == tag || kinds[i].1.contains(e.0)) else {
    raise bad_frame("a mounting plate's `\{part}`")
  }
  (kind, fields)
}

///|
/// The plate's outline and holes, each hole clear of the outline and of the others
/// (`plate_region`).
fn Run::plate_region(self : Run, f : Feature) -> @values.Region2 raise Failure {
  let (shape, sizes) = plate_part(f, "shape", "shape", [
    ("rectangle", ["width", "height"]),
    ("round", ["diameter"]),
  ])
  let (pattern, holes) = plate_part(f, "holes", "pattern", [
    ("none", []),
    ("rectangle", ["diameter", "pitch_x", "pitch_y"]),
    ("circle", ["diameter", "pitch_diameter", "count", "angle"]),
  ])
  let angle = if pattern == "circle" {
    self.value_of(holes, "angle", Angle)
  } else {
    0.0
  }
  let size = (fields : Map[String, Json], name : String) => {
    plate_length(self.value_of(fields, name, Length), positive=true)
  }
  let v = @values.vec2
  let round = shape == "round"
  let (outer, bounds) = if round {
    let d = size(sizes, "diameter")
    (@values.Loop2::circle(@values.vec2_zero, d / 2.0), (d, d))
  } else {
    let w = size(sizes, "width")
    let h = size(sizes, "height")
    (
      @values.Loop2::polygon([
        v(-w / 2.0, -h / 2.0),
        v(w / 2.0, -h / 2.0),
        v(w / 2.0, h / 2.0),
        v(-w / 2.0, h / 2.0),
      ]),
      (w, h),
    )
  }
  if pattern == "none" {
    return { outer, holes: [], }
  }
  let (diameter, centres) = if pattern == "rectangle" {
    let d = size(holes, "diameter")
    let x = size(holes, "pitch_x") / 2.0
    let y = size(holes, "pitch_y") / 2.0
    (d, [v(-x, -y), v(x, -y), v(x, y), v(-x, y)])
  } else {
    guard whole(holes.get("count")) is Some(count) else {
      raise bad_frame("a mounting plate's `holes`")
    }
    if count < 2 || count > MAX_BOLTS {
      raise Invalid("a bolt circle must have 2…128 holes")
    }
    if !angle.is_finite() || angle.abs() > 1.0e6 {
      raise Invalid("bolt pattern angle must be finite and at most 1e6 radians")
    }
    let d = size(holes, "diameter")
    let r = size(holes, "pitch_diameter") / 2.0
    let n = count.to_int()
    (
      d,
      Array::makei(n, i => {
        let a = angle + @values.TAU * i.to_double() / n.to_double()
        v(@det.cos(a) * r, @det.sin(a) * r)
      }),
    )
  }
  let r = diameter / 2.0
  for i, p in centres {
    let clearance = if round {
      bounds.0 / 2.0 - p.len()
    } else {
      fmin(bounds.0 / 2.0 - p.x.abs(), bounds.1 / 2.0 - p.y.abs())
    }
    if clearance <= r + 1.0e-5 {
      raise Invalid(
        "bolt holes must stay strictly inside the plate's perimeter",
      )
    }
    for k in 0..<i {
      if (p - centres[k]).len() <= diameter + 1.0e-5 {
        raise Invalid("bolt holes must not overlap or touch")
      }
    }
  }
  {
    outer,
    holes: centres.map(p => {
      @profile.Loop2Geom::reversed(@values.Loop2::circle(p, r))
    }),
  }
}

///|
/// The line of the frame member whose face a plate lies on; `None` where the face isn't that of a
/// body a frame member made itself (`plate_member`).
fn Run::plate_member(
  self : Run,
  target : Map[String, Json],
) -> (UInt64, String)? raise Failure {
  guard whole(target.get("origin_feature")) is Some(origin) &&
    text_in(target, "body") is Some(name) else {
    raise bad_frame("a mounting plate's `plane`")
  }
  guard self.document.feature(origin) is Some(source) else {
    raise Invalid("plate support producer no longer exists")
  }
  if source.kind != "frame_member" {
    return None
  }
  if self.frames_left.contains(origin) {
    raise NotCovered("a mounting plate on a frame that can't be rebuilt yet")
  }
  guard self.find(name) is Some(at) else {
    raise Invalid("plate support body no longer exists")
  }
  if self.bodies[at].feature != origin {
    return None
  }
  guard self.line_of_body(origin, name) is Some(line) else {
    raise Invalid("plate support is no longer the selected frame member")
  }
  Some((origin, line))
}

///|
/// Whether a body is a copy that a pattern or mirror may have turned: the frame of its faces turns
/// with it, which isn't known here.
fn Run::turned_copy(self : Run, body : Body) -> Bool {
  match self.document.feature(body.feature) {
    Some({ kind: "mirror", .. }) => true
    Some({ kind: "pattern", fields, .. }) =>
      !(fields.get("pattern") is Some(Object(p)) &&
      text_in(p, "type") is Some("rectangular"))
    _ => false
  }
}

///|
/// The face a plate lies on, in the plate's component: centred on its area, its axes those the
/// pick was measured in (`support_plane`).
fn Run::plate_support(self : Run, f : Feature) -> @values.Plane raise Failure {
  guard f.fields.get("plane") is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) else {
    raise Invalid("a mounting plate requires a direct persistent planar face")
  }
  let kept = match field(f.fields, "member") {
    None => None
    Some(Object(m)) =>
      match (whole(m.get("feature")), text_in(m, "line")) {
        (Some(feature), Some(line)) => Some((feature, line))
        _ => raise bad_frame("a mounting plate's `member`")
      }
    _ => raise bad_frame("a mounting plate's `member`")
  }
  if self.plate_member(target) != kept {
    raise Invalid(
      "plate support's member identity changed; select its face again",
    )
  }
  guard text_in(target, "body") is Some(name) && self.find(name) is Some(at) else {
    raise Unknown(
      "attached body `\{text_in(target, "body").unwrap_or("")}` no longer exists",
    )
  }
  let body = self.bodies[at]
  if !body.missing().is_empty() {
    raise NotCovered("a mounting plate on a body that lacks a step")
  }
  let saved = stored_plane(fields.get("plane"))
  let hits = self.supported_faces(f, fields, name, "", one=true)
  guard hits is [first, ..] && flat_side(first.face.surface) is Some((p, m)) else {
    raise Invalid("attached face no longer has an exact planar source")
  }
  let out = (hit : FoundFace) => {
    guard flat_side(hit.face.surface) is Some((_, n)) &&
      looks_out(hit.brep, hit.face) is Some(forward) else {
      return None
    }
    Some(if forward { n } else { -n })
  }
  guard out(first) is Some(n) else {
    raise Invalid("attached face no longer has an exact planar source")
  }
  if hits.length() > 1 {
    for hit in hits {
      guard flat_side(hit.face.surface) is Some((q, _)) && out(hit) is Some(k) else {
        raise Invalid("attached face pieces are not exactly planar")
      }
      if n.dot(k) < 1.0 - 1.0e-8 || (q - p).dot(m).abs() > 1.0e-7 {
        raise Invalid("attached face pieces no longer share one oriented plane")
      }
    }
  }
  let (x, y) = self.support_axes(f, anchor, target, body, first, saved, p, n)
  if first.brep.faces.length() > MAX_SUPPORT_FACES {
    raise Invalid("plate support exceeds the 4096-face work limit")
  }
  let mut area = 0.0
  let mut centre = @values.vec3_zero
  for hit in hits {
    guard hit.brep.faces.search_by(g => physical_equal(g, hit.face)) is Some(i) else {
      raise Invalid("plate support face no longer exists")
    }
    let (a, c) = @tess.face_centre(hit.brep, i) catch {
      e => raise NotCovered("measuring the face under a plate (\{e})")
    }
    area += a
    centre = centre + c.scale(a)
  }
  if !area.is_finite() || area <= 1.0e-10 {
    raise Invalid("plate support face has no area")
  }
  let on = first.by.point(p)
  let n = x.cross(y)
  let centre = first.by.point(centre.scale(1.0 / area))
  { origin: centre - n.scale((centre - on).dot(n)), x, y, }
}

///|
/// The axes a pick on a face was measured in, in `f`'s component: `p` on the face, `n` out of it.
fn Run::support_axes(
  self : Run,
  f : Feature,
  anchor : Map[String, Json],
  target : Map[String, Json],
  body : Body,
  hit : FoundFace,
  saved : @values.Plane,
  p : @values.Vec3,
  n : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let far = Failure::NotCovered("a mounting plate on a face of this kind")
  if is_on(anchor, "moved_frame") ||
    is_on(anchor, "old_kernel_frame") ||
    field(anchor, "placement") is Some(_) ||
    body.shape.metal is Some(_) ||
    self.turned_copy(body) {
    raise far
  }
  guard anchor.get("x_axis") is Some(Array([Number(a, ..), Number(b, ..)])) else {
    raise bad_frame("a mounting plate's `plane`")
  }
  let lineage = target.get("certificate") is Some(Object(c)) &&
    text_in(c, "kind") is Some("lineage")
  let frame = if lineage {
    lineage_frame(p, n)
  } else {
    self.source_frame(f, target, p, n)
  }
  let out = hit.by.vector(n)
  let x = match frame {
    Some(frame) => hit.by.vector(frame.x.scale(a) + frame.y.scale(b))
    // The one saved, on a face that still faces the way it did.
    None => {
      if lineage || (saved.normal() - out).len() > 1.0e-9 {
        raise far
      }
      saved.x
    }
  }
  guard x.normalized() is Some(x) && out.cross(x).normalized() is Some(y) else {
    raise Invalid("attached sketch basis is degenerate")
  }
  (x, y)
}

///|
/// A Mounting Plate feature (`evaluate`).
fn Run::frame_plate_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a mounting plate", [
    "plane", "member", "shape", "holes", "thickness", "offset", "x_offset", "y_offset",
    "angle",
  ])
  let turn = self.value_of(f.fields, "angle", Angle)
  if !turn.is_finite() || turn.abs() > 1.0e6 {
    raise Invalid("plate angle must be finite and at most 1e6 radians")
  }
  let region = self.plate_region(f)
  let t = plate_length(
    self.value_of(f.fields, "thickness", Length),
    positive=true,
  )
  let z = plate_length(self.value_of(f.fields, "offset", Length))
  let dx = plate_length(self.value_of(f.fields, "x_offset", Length))
  let dy = plate_length(self.value_of(f.fields, "y_offset", Length))
  let support = self.plate_support(f)
  let (s, c) = (@det.sin(turn), @det.cos(turn))
  let plane : @values.Plane = {
    origin: support.origin + support.x.scale(dx) + support.y.scale(dy),
    x: support.x.scale(c) + support.y.scale(s),
    y: support.y.scale(c) - support.x.scale(s),
  }
  let tool = numbered_prism(f, plane, region, z, z + t)
  let name = self.new_name(f, 0)
  self.apply_operands(f, [tool], "new_body", [], _ => name) |> ignore
}
