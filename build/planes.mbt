// Where sketches lie. Ported from `Document::resolve_plane_in` of
// `crates/doc/src/document.rs`, with the step to format 6 of older designs.
//
// A plane on a face is taken where the design has it stored. Those built on faces, edges and
// points are in `georef.mbt`.

///|
/// A plane, and whether it is only as the design stored it.
pub struct SketchPlane {
  plane : @values.Plane
  /// The plane is on a face, and lies where the face was when the design was saved: it
  /// was not looked up in the body as it is now.
  stored : Bool
  /// That face is not in that plane any more.
  left : Bool
  /// Only the plane itself is known: its origin, its axes and its side may be other than the
  /// original's.
  loose : Bool
}

///|
fn stored_plane(json : Json?) -> @values.Plane raise Failure {
  let plane : @values.Plane = match json {
    Some(json) =>
      @json.from_json(json) catch {
        _ => raise Invalid("damaged design: a plane is not whole")
      }
    None => raise Invalid("damaged design: a plane is not whole")
  }
  sound(plane)
}

///|
fn sound(plane : @values.Plane) -> @values.Plane raise Failure {
  guard @geom.plane_new(plane.origin, plane.x, plane.y) is Some(plane) else {
    raise Invalid("degenerate plane")
  }
  plane
}

///|
fn vector_in(
  fields : Map[String, Json],
  name : String,
) -> @values.Vec3 raise Failure {
  match fields.get(name) {
    Some(json) =>
      @json.from_json(json) catch {
        _ => raise Invalid("damaged design: `\{name}` is not a vector")
      }
    None => raise Invalid("damaged design: `\{name}` is not a vector")
  }
}

///|
/// A point given by three expressions, or numbers.
fn Document::placed_point(
  self : Document,
  json : Json?,
) -> @values.Vec3 raise Failure {
  guard json is Some(Array([x, y, z])) else {
    raise Invalid("damaged design: a point is not whole")
  }
  let length = (json : Json) => {
    match json {
      String(e) => self.val(e, Length)
      Number(x, ..) => x
      _ => raise Failure::Invalid("damaged design: a point is not whole")
    }
  }
  @values.vec3(length(x), length(y), length(z))
}

///|
/// A saved plane as it is now. `any_frame` is for who needs the plane alone, not where on it its
/// frame lies nor which side it faces.
fn Run::plane(
  self : Run,
  f : Feature,
  json : Json?,
  depth : Int32,
  any_frame~ : Bool = false,
) -> SketchPlane raise Failure {
  let at = self.plane_of(f, json, depth, any_frame)
  if at.loose && !any_frame {
    raise NotCovered("telling which way an edge runs")
  }
  at
}

///|
fn Run::plane_of(
  self : Run,
  f : Feature,
  json : Json?,
  depth : Int32,
  any_frame : Bool,
) -> SketchPlane raise Failure {
  if depth > 32 {
    raise Invalid("plane offsets nested too deeply")
  }
  guard json is Some(Object(fields)) && fields.get("type") is Some(String(kind)) else {
    raise Invalid("damaged design: a plane is not whole")
  }
  match kind {
    "origin" | "named" => {
      guard fields.get("name") is Some(String(name)) else {
        raise Invalid("damaged design: a plane has no name")
      }
      // The step to format 6: `y` of the front plane used to go up.
      if self.document.format < 6 && name is ("XZ" | "FRONT") {
        return {
          plane: {
            origin: @values.vec3_zero,
            x: @values.vec3_x,
            y: @values.vec3_z,
          },
          stored: false,
          left: false,
          loose: false,
        }
      }
      guard @values.Plane::named(name) is Some(plane) else {
        raise Unknown("plane `\{name}`")
      }
      { plane, stored: false, left: false, loose: false, }
    }
    "custom" =>
      {
        plane: stored_plane(fields.get("plane")),
        stored: false,
        left: false,
        loose: false,
      }
    "face" => {
      let plane = stored_plane(fields.get("plane"))
      // Without an anchor only a sketch's own plane follows its face (`face_drawn_on`).
      if field(fields, "anchor") is None &&
        !(text_in(fields, "name") is Some(name) && name.has_prefix("sheet:")) {
        return { plane, stored: false, left: false, loose: false, }
      }
      if self.plane_now(f, fields, plane) is Some(plane) {
        return { plane, stored: false, left: false, loose: false, }
      }
      let left = self.face_left(f, fields, plane) ||
        self.face_lost(f, fields, plane) ||
        self.may_have_shifted(f, fields, plane)
      { plane, stored: true, left, loose: false, }
    }
    "placed" => {
      let o = self.document.placed_point(fields.get("origin"))
      if !(o.is_finite() &&
        o.x.abs() < 1.0e9 &&
        o.y.abs() < 1.0e9 &&
        o.z.abs() < 1.0e9) {
        raise Invalid("the plane's origin is out of range")
      }
      {
        plane: sound({
          origin: o,
          x: vector_in(fields, "x_dir"),
          y: vector_in(fields, "y_dir"),
        }),
        stored: false,
        left: false,
        loose: false,
      }
    }
    "offset" => {
      let base = self.plane(f, fields.get("base"), depth + 1)
      guard expression_in(fields, "distance") is Some(distance) else {
        raise Invalid("damaged design: a plane has no `distance`")
      }
      { ..base, plane: base.plane.offset(self.document.val(distance, Length)), }
    }
    "flipped" => {
      let base = self.plane(f, fields.get("base"), depth + 1, any_frame~)
      { ..base, plane: base.plane.flipped(is_on(fields, "about_y")), }
    }
    "construction" => {
      let placement = match field(fields, "placement") {
        None => None
        Some(json) => {
          guard Placement::read(json) is Some(placement) &&
            placement.is_placement() else {
            raise Invalid("invalid captured construction plane placement")
          }
          Some(placement)
        }
      }
      // Old designs name the plane.
      let (id, called) = match (fields.get("feature"), fields.get("name")) {
        (None, Some(String(name))) => (self.document.find_feature(name), name)
        (id, _) => {
          let id = whole(id).unwrap_or(0)
          (id, id.to_string())
        }
      }
      guard self.document.feature(id) is Some(feature) else {
        raise Unknown("construction plane `\{called}`")
      }
      guard feature.kind == "construction_plane" else {
        raise Unknown("construction plane `\{feature.name}`")
      }
      let base = match self.constructs.get(id) {
        // Evaluated already: as it came out.
        Some({ geometry: Flat(at), .. }) => at
        _ =>
          self.plane(
            feature,
            feature.fields.get("plane"),
            depth + 1,
            any_frame~,
          )
      }
      match placement {
        None => base
        Some(placement) => {
          guard placement.plane(base.plane) is Some(plane) else {
            raise Invalid(
              "a sketch plane cannot be placed: the placement is not a rigid motion",
            )
          }
          { ..base, plane, }
        }
      }
    }
    "at_angle" => self.plane_at_angle(f, fields, depth)
    other => self.geo_plane(f, other, fields, depth)
  }
}
