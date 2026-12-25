// End caps: a plate closing the open end of a frame member, its outline the outside of the
// member's profile set in from the edge. Ported from `evaluate`, `member` and `cap_name` of
// `crates/doc/src/end_cap.rs`, `member_section` of `eval_frame.rs` and `frame_paths.rs`, and
// `section` of `eval_frame_trim.rs`; the outline is `frame`'s (`end_cap.mbt`).

///|
/// Most end faces one end cap feature closes.
const MAX_CAPPED : Int32 = 256

///|
/// How far a picked end face may lie from the member's end as made.
const CAP_END_TOL : Double = 1.0e-3

///|
/// A member as an End Cap measures it: the plane square to its line at its start as cut, its
/// length, its profile there, and whether each of its ends is open.
priv struct EndSection {
  plane : @values.Plane
  length : Double
  region : @values.Region2
  open : (Bool, Bool)
}

///|
/// The line of the frame member whose body is `body` (`member_of_body`).
fn Run::line_of_body(self : Run, feature : UInt64, body : String) -> String? {
  for r in self.frame_members {
    if r.feature == feature && r.body == body {
      return Some(r.line)
    }
  }
  for r in self.frame_paths {
    if r.feature == feature && r.body == body {
      return Some(r.line)
    }
  }
  None
}

///|
/// A member as it was cut, trims included (`member_section`).
fn Run::end_section(
  self : Run,
  feature : UInt64,
  line : String,
) -> EndSection raise Failure {
  if self.frame_paths.search_by(r => r.feature == feature && r.line == line)
    is Some(i) {
    let r = self.frame_paths[i]
    guard r.straight is Some((plane, length)) else {
      raise Invalid("not supported yet: end caps on curved frame members")
    }
    return { plane, length, region: r.region, open: (true, true), }
  }
  guard self.frame_members.search_by(r => r.feature == feature && r.line == line)
    is Some(i) else {
    raise Unknown("line `\{line}` of the member feature")
  }
  let r = self.frame_members[i]
  let s = r.stock.member_at(r.at)
  guard (s.b - s.a).normalized() is Some(dir) else {
    raise Invalid("line `\{line}` has no length")
  }
  let (lo, hi) = r.shift
  let (plane, regions, _) = @frame.along(
    (r.stock.placed)(r.at, s.a + dir.scale(lo)),
    r.stock.regions,
    dir,
  )
  guard regions is [region, ..] else {
    raise Invalid("the member profile has no area")
  }
  if r.ends is (None, None) {
    let length = s.a.dist(s.b) + hi - lo
    return { plane, length, region, open: r.open, }
  }
  let laid = r.laid()
  let axis = of_member(line, () => laid.member_.axis(r.ends))
  let frame = laid.member_.frame
  let plane = {
    ..frame,
    origin: frame.origin + laid.member_.dir.scale(axis.t0),
  }
  { plane, length: axis.length, region, open: r.open, }
}

///|
/// A capped end, worked out before any body changes.
priv struct PlannedCap {
  body : String
  /// The end, in the cap's component.
  plane : @values.Plane
  region : @values.Region2
  /// The cap's extent along the plane's normal, and the slab cut from an inward cap's member.
  cap : (Double, Double)
  cut : (@values.Region2, Double, Double)?
  /// The member's component to the cap's.
  by : Placement
  /// Whether it is the end of the member's line, not its start.
  at_end : Bool
}

///|
fn cap_length(v : Double, what : String, min : Double) -> Double raise Failure {
  if !v.is_finite() || v > 1.0e6 || v < min {
    raise Invalid(
      "the end cap's \{what} must be a length from \{shown(min)} to 1e6 mm",
    )
  }
  v
}

///|
/// The flat faces of `body` that lie where a pick was saved, facing as it did then: for a face whose
/// name isn't known here.
fn Run::faces_under(
  self : Run,
  f : Feature,
  body : String,
  fields : Map[String, Json],
  saved : @values.Plane,
) -> Array[FoundFace] raise Failure {
  guard self.find(body) is Some(i) &&
    self.bodies[i].shape.brep is Some(brep) &&
    (Some(vector_in(fields, "at")) catch { _ => None }) is Some(at) &&
    (Some(self.seen_from(f, self.bodies[i])) catch { _ => None }) is Some(by) &&
    by.inverse() is Some(back) else {
    return []
  }
  let q = back.point(at)
  let n = back.vector(saved.normal())
  if (q - back.point(saved.origin)).dot(n).abs() > OUTLINE_FIT ||
    !enters(brep, q, -n) {
    return []
  }
  let found = []
  let on = []
  for k, face in brep.faces {
    if flat_side(face.surface) is Some((p, m)) &&
      (q - p).dot(n).abs() <= OUTLINE_FIT &&
      m.cross(n).len() <= 1.0e-9 &&
      looks_out(brep, face) is Some(forward) &&
      (if forward { m } else { -m }).dot(n) > 0.0 {
      found.push({ body: self.bodies[i], brep, face, by, at: q, })
      on.push(k)
    }
  }
  // Of several in one plane, the one the pick lies on.
  if found.length() > 1 {
    let far = face_distances(brep, q)
    let held = on
      .mapi((k, i) => (k, far.get(i)))
      .filter(x => x.1 is Some(d) && d <= OUTLINE_FIT)
    if held is [(k, _)] {
      return [found[k]]
    }
  }
  found
}

///|
/// The pieces of the face of `body` that a pick holds, where they are now; `what` goes before a
/// refusal. With `one`, several faces on the pick's plane that can't be told apart are too many.
fn Run::supported_faces(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  body : String,
  what : String,
  one~ : Bool,
) -> Array[FoundFace] raise Failure {
  let saved = stored_plane(fields.get("plane"))
  let known = (hit : FoundFace) => {
    match hit.brep.faces.search_by(g => physical_equal(g, hit.face)) {
      Some(i) => hit.body.shape.faces.get(i) is Some(n) && n.verified
      None => false
    }
  }
  let sure = (hits : Array[FoundFace]) => !hits.is_empty() && hits.all(known)
  // A face that is whole again never stands for the piece of it that was picked
  // (`lineage_face_indices` of `crates/doc/src/config_certificates.rs`).
  if held_target(fields) is Some(target) &&
    target.get("certificate") is Some(Object(certificate)) &&
    text_in(certificate, "kind") is Some("lineage") &&
    text_in(target, "name") is Some(name) &&
    name.has_suffix("]") &&
    self.find(body) is Some(i) {
    let names = self.bodies[i].shape.faces
    let stem = strip_piece(name)
    let whole = names.filter(n => strip_piece(n.name) == stem)
    if !whole.is_empty() &&
      whole.all(n => n.name == stem) &&
      names.all(n => n.verified && !n.aliases.contains(name)) {
      let why = "face `\{name}` on `\{body}` no longer exists"
      raise if what.is_empty() {
        Unknown(why)
      } else {
        Invalid("\{what}unknown \{why}")
      }
    }
  }
  let hits = self.held_faces(f, fields, saved)
  if sure(hits) {
    return hits
  }
  let picked = fields.copy()
  picked["body"] = Json::string(body)
  let named = self.found_faces(f, picked) catch { _ => [] }
  if sure(named) {
    return named
  }
  match self.faces_under(f, body, fields, saved) {
    [] => ()
    [_, _, ..] if one =>
      raise NotCovered("telling the pieces of a picked face apart")
    found => return found
  }
  guard self.find(body) is Some(i) &&
    self.bodies[i].shape.faces.all(n => n.verified) else {
    raise NotCovered("finding the picked face by its name")
  }
  let _ = self.found_faces(f, picked) catch {
    NotCovered(why) => raise NotCovered(why)
    e =>
      raise if what.is_empty() { e } else { Invalid("\{what}\{e.message()}") }
  }
  if what.is_empty() {
    raise Unknown("attached face no longer exists")
  }
  raise Invalid("\{what}unknown attached face no longer exists")
}

///|
/// The face an end cap was picked on, where it is now: a point of its plane and the way it faces out
/// of its body.
fn Run::capped_face(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  body : String,
) -> (FoundFace, @values.Vec3, @values.Vec3) raise Failure {
  let what = "the capped end face: "
  guard self.supported_faces(f, fields, body, what, one=false) is [hit, ..] else {
    raise Invalid("\{what}attached face no longer exists")
  }
  guard flat_side(hit.face.surface) is Some((at, normal)) &&
    looks_out(hit.brep, hit.face) is Some(forward) else {
    raise Invalid("\{what}attached face no longer has an exact planar source")
  }
  let n = hit.by.vector(if forward { normal } else { -normal })
  guard n.normalized() is Some(n) else {
    raise Invalid("the member's placement is degenerate")
  }
  (hit, hit.by.point(at), n)
}

///|
fn Run::planned_cap(
  self : Run,
  f : Feature,
  end : Json,
  sizes : (Double, Double, Double),
  inward : Bool,
) -> PlannedCap raise Failure {
  let (t, d, c) = sizes
  let unpicked = Failure::Invalid(
    "an end cap needs a planar face picked on a frame member",
  )
  guard end
    is Object({ "plane": Object(fields), "member": Object(member_), .. }) &&
    whole(member_.get("feature")) is Some(member_id) &&
    member_.get("line") is Some(String(member_line)) else {
    raise bad_frame("an end cap's `ends`")
  }
  guard fields.get("type") is Some(String("face")) &&
    held_target(fields) is Some(target) &&
    text_in(target, "body") is Some(body) &&
    whole(target.get("origin_feature")) is Some(origin) else {
    raise unpicked
  }
  guard self.document.feature(origin) is Some(source) else {
    raise Invalid("the capped member's feature no longer exists")
  }
  if source.kind != "frame_member" {
    raise Invalid("the face is not on a frame member")
  }
  if self.frames_left.contains(origin) {
    raise NotCovered("an end cap on a frame that can't be rebuilt yet")
  }
  guard self.line_of_body(origin, body) is Some(line) else {
    // A member that was not made has its line and no body.
    if member_id == origin &&
      self.frames.get(origin) is Some(lines) &&
      lines.contains(member_line) {
      raise Invalid(
        "the capped end face: unknown attached body `\{body}` no longer exists",
      )
    }
    raise Invalid("the face is no longer on the member it was picked on")
  }
  if member_id != origin || member_line != line {
    raise Invalid("the capped face is no longer on the member it was picked on")
  }
  guard self.find(body) is Some(at) else {
    raise Invalid(
      "the capped end face: unknown attached body `\{body}` no longer exists",
    )
  }
  if !self.bodies[at].missing().is_empty() {
    raise NotCovered("an end cap on a member that lacks a step")
  }
  let (hit, point, normal) = self.capped_face(f, fields, body)
  let section = self.end_section(origin, line)
  let by = hit.by
  guard by.plane(section.plane) is Some(plane) else {
    raise Invalid("the member's placement is degenerate")
  }
  let along = plane.normal()
  let facing = normal.dot(along)
  if facing.abs() < 1.0 - 1.0e-7 {
    raise Invalid(
      "the picked face is not an end of the member (it is not square to the member's line)",
    )
  }
  // Only at an open end: the face lies on the member's start or end as made, and that end is not
  // butted against or coped to another member.
  let len = section.length
  let at = (point - plane.origin).dot(along)
  if !((at.abs() < CAP_END_TOL && section.open.0) ||
    ((at - len).abs() < CAP_END_TOL && section.open.1)) {
    raise Invalid(
      "the picked face is not an open end of the member (it is butted against or coped to another member)",
    )
  }
  let plane = { ..plane, origin: plane.origin + along.scale(at), }
  let outer = section.region.outer
  let outline = @frame.cap_chamfered(
    @frame.cap_inset(@frame.cap_outline(outer), d),
    c,
  ) catch {
    e => raise frame_failure(e)
  }
  let region : @values.Region2 = { outer: outline, holes: [], }
  // Along the plane's normal: the member lies behind an end facing that way.
  let ahead = facing > 0.0
  if !inward {
    let cap = if ahead { (0.0, t) } else { (-t, 0.0) }
    return { body, plane, region, cap, cut: None, by, at_end: ahead, }
  }
  if t >= len - 1.0e-3 {
    raise Invalid(
      "an inward end cap \{@frame.short(t)} mm thick needs a longer member",
    )
  }
  // A slab wider than the profile and past the end, so no face of it lies on the member's.
  let bb = @profile.Loop2Geom::polyline(outer, 1.0e-3).bounds()
  let size = bb.max - bb.min
  let m = 1.0 + 0.01 * (size.x * size.x + size.y * size.y).sqrt()
  let (lo, hi) = (bb.min - @values.vec2(m, m), bb.max + @values.vec2(m, m))
  let slab : @values.Region2 = {
    outer: @values.Loop2::polygon([
      lo,
      @values.vec2(hi.x, lo.y),
      hi,
      @values.vec2(lo.x, hi.y),
    ]),
    holes: [],
  }
  let (cap, a, b) = if ahead { ((-t, 0.0), -t, m) } else { ((0.0, t), -m, t) }
  { body, plane, region, cap, cut: Some((slab, a, b)), by, at_end: ahead, }
}

///|
/// A free body name for the cap on a member: `<member> End Cap`, then `… (2)`, `… (3)`…
fn Run::cap_name(
  self : Run,
  f : Feature,
  k : Int32,
  member_ : String,
) -> String {
  if f.body_names.get(k) is Some(n) && !n.is_empty() {
    return self.new_name(f, k)
  }
  let base = "\{member_} End Cap"
  let reserved = self.reserved
  let tries = self.bodies.length() +
    reserved.length() +
    f.body_names.length() +
    2
  for i in 1..<=tries {
    let n = if i == 1 { base } else { "\{base} (\{i})" }
    if self.find(n) is None &&
      !reserved.contains(n) &&
      !f.body_names.contains(n) {
      return n
    }
  }
  base
}

///|
/// Faces named by their places in the body (`numbered_tool`). The places are the original kernel's own,
/// which follow from how it lies: a pick by such a name is found by where it was made.
fn numbered_names(brep : @brep.Brep, feature : UInt64) -> Array[FaceName] {
  brep.faces.mapi((k, _) => FaceName::unverified("F\{feature}:face:\{k}"))
}

///|
/// A slab whose faces are named by their places (`numbered_tool`).
fn numbered_prism(
  f : Feature,
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
) -> Operand raise Failure {
  let brep = prism_of(plane, whole_arcs(region).0, lo, hi).brep
  {
    brep,
    names: numbered_names(brep, f.id),
    key: [
      "cap",
      f.id.to_string(),
      plane_key(plane),
      region.outer.segs.map(seg_key).join(","),
      bits(lo),
      bits(hi),
    ].join("|"),
    trace: None,
  }
}

///|
/// An End Cap feature (`evaluate`).
fn Run::frame_end_cap_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("an end cap", [
    "ends", "thickness", "offset", "ratio", "chamfer", "direction",
  ])
  let ends = list_in(f.fields, "ends")
  if ends.is_empty() {
    raise Invalid("pick at least one open end face of a frame member")
  }
  if ends.length() > MAX_CAPPED {
    raise Invalid("at most \{MAX_CAPPED} end faces in one end cap feature")
  }
  let t = cap_length(
    self.value_of(f.fields, "thickness", Length),
    "thickness",
    0.01,
  )
  let d = match (field(f.fields, "offset"), field(f.fields, "ratio")) {
    (Some(_), None) =>
      cap_length(self.value_of(f.fields, "offset", Length), "inset", 0.0)
    (None, Some(_)) => {
      let r = self.value_of(f.fields, "ratio", Unitless)
      if !(r >= 0.0 && r <= 1000.0) {
        raise Invalid(
          "the end cap's inset ratio must be from 0 to 1000 times the thickness",
        )
      }
      r * t
    }
    // Neither: flush with the outside of the profile.
    (None, None) => 0.0
    _ =>
      raise Invalid(
        "give the end cap's inset as either a length or a ratio of the thickness, not both",
      )
  }
  let c = cap_length(self.value_or(f, "chamfer", Length, 0.0), "chamfer", 0.0)
  let inward = match field(f.fields, "direction") {
    None | Some(String("outward")) => false
    Some(String("inward")) => true
    _ => raise bad_frame("an end cap's `direction`")
  }
  let planned : Array[PlannedCap] = []
  for end in ends {
    let p = self.planned_cap(f, end, (t, d, c), inward)
    // The same end, however it was picked: the same body with an earlier cap on this end plane.
    if planned.any(q => {
        q.body == p.body &&
        q.plane.origin.dist(p.plane.origin) < 1.0e-6 &&
        q.plane.normal().dot(p.plane.normal()).abs() > 1.0 - 1.0e-9
      }) {
      raise Invalid("an end face is picked twice")
    }
    planned.push(p)
  }
  for k, p in planned {
    if p.cut is Some((slab, a, b)) {
      guard self.find(p.body) is Some(i) else {
        raise Invalid("the capped member's body no longer exists")
      }
      guard p.by.inverse() is Some(back) && back.plane(p.plane) is Some(at) else {
        raise Invalid("the member's placement is degenerate")
      }
      let tool = numbered_prism(f, at, slab, a, b)
      let shape = self.after_boolean(f, p.body, self.bodies[i].shape, tool, Cut)
      if shape.brep is None {
        raise Invalid(
          "cutting the member back for an inward end cap left nothing",
        )
      }
      self.change(i, shape)
    }
    let tool = numbered_prism(f, p.plane, p.region, p.cap.0, p.cap.1)
    let name = self.cap_name(f, k, p.body)
    self.apply_operands(f, [tool], "new_body", [], _ => name) |> ignore
    self.on_ends.push((p.body, p.at_end, name))
  }
}
