// Gussets: a triangular plate in the corner between two flat faces, as a body of its own. Ported from
// `crates/doc/src/gusset.rs`; its outline is `@frame.gusset_plan`. The areas that the original takes
// from planar booleans come here from the overlap of slabs 1 mm thick.

///|
/// The member and line a support lies on; `None` where what made its body is no frame member
/// (`member`).
fn Run::gusset_member(
  self : Run,
  target : Map[String, Json],
) -> (UInt64, String)? raise Failure {
  guard whole(target.get("origin_feature")) is Some(origin) &&
    text_in(target, "body") is Some(name) else {
    raise bad_frame("a gusset's `supports`")
  }
  guard self.document.feature(origin) is Some(source) else {
    raise Invalid("gusset support producer no longer exists")
  }
  if source.kind != "frame_member" {
    return None
  }
  if self.frames_left.contains(origin) {
    raise NotCovered("a gusset on a frame that can't be rebuilt yet")
  }
  guard self.find(name) is Some(at) &&
    self.bodies[at].feature == origin &&
    self.line_of_body(origin, name) is Some(line) else {
    raise Invalid("gusset support is no longer the selected member")
  }
  Some((origin, line))
}

///|
/// A support's material, its plane in the plate's own component (`face`).
fn Run::gusset_support(
  self : Run,
  f : Feature,
  support : Map[String, Json],
) -> @frame.GussetSupport raise Failure {
  guard support.get("plane") is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) else {
    raise Invalid("gusset support must be an attached face")
  }
  let kept = match field(support, "member") {
    None => None
    Some(Object(m)) =>
      match (whole(m.get("feature")), text_in(m, "line")) {
        (Some(feature), Some(line)) => Some((feature, line))
        _ => raise bad_frame("a gusset's `member`")
      }
    _ => raise bad_frame("a gusset's `member`")
  }
  if self.gusset_member(target) != kept {
    raise Invalid("gusset support's member identity changed")
  }
  guard text_in(target, "body") is Some(name) && self.find(name) is Some(at) else {
    raise Unknown(
      "attached body `\{text_in(target, "body").unwrap_or("")}` no longer exists",
    )
  }
  if !self.bodies[at].missing().is_empty() {
    raise NotCovered("a gusset on a body that lacks a step")
  }
  let hits = self.supported_faces(f, fields, name, "", one=true)
  let mut plane : @values.Plane? = None
  let regions = []
  for hit in hits {
    if hit.brep.faces.length() > MAX_SUPPORT_FACES {
      raise Invalid("gusset support exceeds the 4096-face limit")
    }
    guard flat_side(hit.face.surface) is Some((p, m)) &&
      looks_out(hit.brep, hit.face) is Some(forward) else {
      raise Invalid("gusset support face must be planar")
    }
    let own = plane_at(
      hit.by.point(p),
      hit.by.vector(if forward { m } else { -m }),
      "gusset support face must be planar",
    )
    let shared = match plane {
      None => {
        plane = Some(own)
        own
      }
      Some(first) => {
        let b = exact_box(hit.brep)
        let size = (b.hi - b.lo).len()
        @frame.gusset_same_plane(
          first,
          own,
          size,
          fmin(fmax(size * 1.0e-6, 1.0e-9), 1.0e-3),
        ) catch {
          e => raise frame_failure(e)
        }
        first
      }
    }
    // The plane as the body has it, for the face's own points.
    guard hit.by.inverse() is Some(back) else {
      raise Invalid("gusset support placement is not invertible")
    }
    let there : @values.Plane = {
      origin: back.point(shared.origin),
      x: back.vector(shared.x),
      y: back.vector(shared.y),
    }
    for ring in hit.face.loops {
      if ring is Edges(edges~) {
        for u in edges {
          match hit.brep.edges[u.edge].curve {
            Line(..) | Circle(..) => ()
            // The original reads an ellipse as a spline.
            Ellipse(..) =>
              raise Invalid(
                "not supported yet: a gusset on a face bounded by a free-form spline edge",
              )
            _ => raise NotCovered("a gusset on a face with a free-form edge")
          }
        }
      }
    }
    regions.push(flat_face_region(hit.brep, hit.face, there))
  }
  guard plane is Some(plane) else {
    raise Invalid("gusset support has no material")
  }
  { plane, regions, }
}

///|
/// Whether a strip lies on a support's material, but for the little it may miss (`prepare`).
fn gusset_covered(
  support : @frame.GussetSupport,
  contact : @frame.GussetContact,
) -> Unit raise Failure {
  let strip = prism_of(@values.plane_xy, contact.region, 0.0, 1.0).brep
  let mut left = stock_mass(strip).0
  for region in support.regions {
    let slab = prism_of(@values.plane_xy, region, 0.0, 1.0).brep
    if boolean_brep(strip, slab, Intersect) is Some((both, _)) {
      left -= stock_mass(both).0
    }
  }
  if !left.is_finite() || left > contact.maximum_uncovered {
    raise Invalid(
      "gusset contact must fit entirely on both selected faces; reduce the legs/thickness or change the joint offset",
    )
  }
}

///|
/// The first of `name(1)`, `name(2)`… that no body has and the design doesn't keep (`free_name`).
fn Run::free_body_name(self : Run, name : (Int32) -> String) -> String {
  let reserved = self.document.reserved_body_names
  for i in 1..<=(self.bodies.length() + reserved.length() + 2) {
    let n = name(i)
    if self.find(n) is None && !reserved.contains(n) {
      return n
    }
  }
  name(1)
}

///|
/// A Gusset feature (`evaluate`).
fn Run::frame_gusset_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a gusset", [
    "supports", "leg1", "leg2", "thickness", "relief", "clip", "offset", "placement",
  ])
  guard f.fields.get("supports") is Some(Array([Object(a), Object(b)])) else {
    raise Invalid("a gusset requires exactly two supports")
  }
  if a.get("plane") == b.get("plane") {
    raise Invalid("select two different support faces")
  }
  let side : @frame.GussetSide = match text_in(f.fields, "placement") {
    Some("center") => Center
    Some("positive") => Positive
    Some("negative") => Negative
    _ => raise bad_frame("a gusset's `placement`")
  }
  let a = self.gusset_support(f, a)
  let b = self.gusset_support(f, b)
  let value = (name : String) => self.value_of(f.fields, name, Length)
  let sizes : @frame.GussetSizes = {
    leg1: value("leg1"),
    leg2: value("leg2"),
    thickness: value("thickness"),
    relief: value("relief"),
    clip: value("clip"),
    offset: value("offset"),
  }
  let plan = @frame.gusset_plan(a, b, sizes, side) catch {
    e => raise frame_failure(e)
  }
  gusset_covered(a, plan.contacts.0)
  gusset_covered(b, plan.contacts.1)
  let tool = numbered_prism(f, plan.plane, plan.profile, plan.start, plan.end)
  let name = if f.body_names.get(0) is Some(n) && !n.is_empty() {
    self.new_name(f, 0)
  } else {
    self.free_body_name(i => if i == 1 { "Gusset" } else { "Gusset (\{i})" })
  }
  self.apply_operands(f, [tool], "new_body", [], _ => name) |> ignore
}
