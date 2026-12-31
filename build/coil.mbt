// Coils: a section carried round a helix. Ported from the Coil arm of `eval_feature_kind` in
// `crates/doc/src/eval.rs`; the sweeping itself is `dress`'s.

///|
fn Run::coil_step(self : Run, f : Feature) -> Unit raise Failure {
  let reversed = is_on(f.fields, "reversed")
  let clockwise = is_on(f.fields, "clockwise")
  let start = self.coil_start(f)
  let pitch = self.length_of(f, "pitch")
  let turns = self.value_of(f.fields, "turns", Unitless)
  let base = start.origin
  guard start.dir.normalized() is Some(up) else { raise Invalid("coil axis") }
  if field(f.fields, "sketch") is Some(_) {
    if ["diameter", "section_size", "start_angle"].any(name => {
        field(f.fields, name) is Some(_)
      }) ||
      f.text("section", "circular") != "circular" ||
      whole_number(f.fields.get("position")) != Some(0) ||
      f.text("end_cut", "axial") != "axial" {
      raise Invalid(
        "a coil with a `sketch` cannot also set `diameter`, `section_size`, `section`, `section_position`, `start_angle` or `end_cut`",
      )
    }
    self.coil_of_sketch(f, base, if reversed { -up } else { up }, pitch, turns)
    return
  }
  if field(f.fields, "profiles") is Some(picked) &&
    !(Pick::read(Some(picked), 0) is All) {
    raise Invalid("a coil's `profiles` need a `sketch`")
  }
  let diameter = if field(f.fields, "diameter") is Some(_) {
    self.length_of(f, "diameter")
  } else {
    guard start.diameter is Some(d) else {
      raise Invalid(
        "a coil needs a `sketch`, a `diameter`, or a circular edge or round end face to take it from",
      )
    }
    d
  }
  if field(f.fields, "section_size") is None {
    raise Invalid("a coil needs a `sketch` or a `section_size`")
  }
  let section_size = self.length_of(f, "section_size")
  if !(diameter > 0.0 && section_size > 0.0 && turns > 0.0) {
    raise Invalid(
      "the coil diameter, section size and revolutions must be positive",
    )
  }
  let section : @dress.CoilShape = match f.text("section", "circular") {
    "circular" => Circular
    "square" => Square
    "triangle" => Triangle
    _ => raise NotCovered("a coil of this section")
  }
  guard whole_number(f.fields.get("position")) is Some(position) else {
    raise Invalid("damaged design: `position` is not a number")
  }
  let depth = match section {
    Triangle => section_size * 3.0.sqrt() / 2.0
    Circular | Square => section_size
  }
  if diameter / 2.0 + position.to_double() * depth / 2.0 <= depth / 2.0 {
    raise Invalid("the section reaches the coil's axis")
  }
  let start_angle = if field(f.fields, "start_angle") is Some(_) {
    self.value_of(f.fields, "start_angle", Angle)
  } else {
    0.0
  }
  let spec : @dress.CoilSpec = {
    base,
    axis: up,
    reversed,
    diameter,
    pitch,
    turns,
    section_size,
    section,
    position,
    start_angle,
    clockwise,
    square_ends: f.text("end_cut", "axial") == "square",
  }
  let key = [
    "coil",
    f.id.to_string(),
    vec_key(base),
    vec_key(up),
    ..[diameter, pitch, turns, section_size, start_angle].map(bits),
    f.text("section", "circular"),
    "\{position} \{reversed} \{clockwise} \{spec.square_ends}",
  ].join("|")
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  guard self.keep(key, () => {
      let made = @dress.coil(spec) catch {
        e => raise dress_failure(e, "coiling")
      }
      // The original gives a coil's faces no names of their own.
      Tools([{ brep: made.body, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}

///|
/// Where a coil starts and the way it grows, with the diameter the picked edge or face gives it.
priv struct CoilStart {
  origin : @values.Vec3
  dir : @values.Vec3
  diameter : Double?
}

///|
/// A coil's axis, stored or picked.
fn Run::coil_start(self : Run, f : Feature) -> CoilStart raise Failure {
  let at = (line : Line) => {
    ({ origin: line.origin, dir: line.dir, diameter: None, } : CoilStart)
  }
  let axis = match field(f.fields, "axis_ref") {
    None =>
      return {
        origin: self.point(f.fields.get("base")),
        dir: self.axis(f),
        diameter: None,
      }
    Some(Object(axis)) => axis
    Some(_) => raise Invalid("damaged design: `axis_ref` is not an axis")
  }
  let named = text_in(axis, "axis").unwrap_or("")
  match text_in(axis, "type") {
    Some("construction") => {
      let id = whole(axis.get("feature")).unwrap_or(0)
      if whole(f.fields.get("sketch")) is Some(sketch) &&
        self.document.feature(sketch) is Some(drawn) &&
        self.document.feature(id) is Some(made) &&
        made.component == drawn.component &&
        self.document.transferred_frame(f, drawn.component) is Some(_) {
        raise NotCovered("a coil moved to another component with its axis")
      }
      at(self.construction_axis(f, id))
    }
    Some("model") => {
      let (kind, fields) = reference(axis.get("geo"))
      if kind is ("edge" | "face") &&
        !self.document.component_transform(f.component).is_identity() {
        raise NotCovered("a coil about an edge or a face in a moved component")
      }
      if kind == "face" && self.coil_end_face(f, fields) is Some(start) {
        return start
      }
      let line = self.model_axis(f, axis.get("geo"))
      let diameter = match kind {
        "edge" =>
          if self.picked_edge(f, fields).2.curve is Circle(radius~, ..) {
            Some(2.0 * radius)
          } else {
            None
          }
        "face" =>
          if analytic_of(self.found_face(f, fields).face.surface)
            is Some(Round(_, _, radius)) {
            Some(2.0 * radius)
          } else {
            None
          }
        _ => None
      }
      { origin: line.origin, dir: line.dir, diameter, }
    }
    Some("line") =>
      {
        origin: self.point(axis.get("origin")),
        dir: self.triple(axis.get("dir"), Unitless),
        diameter: None,
      }
    Some("sketch_line") => {
      let owner = match whole(axis.get("sketch")) {
        Some(owner) => Some(owner)
        None => whole(f.fields.get("sketch"))
      }
      guard owner is Some(owner) else {
        raise Invalid("a sketch-line axis needs its owning sketch")
      }
      let ss = self.sketch_for(f, owner)
      let id = text_in(axis, "curve").unwrap_or("")
      match ss.curve(id) {
        Some({ kind: Line(a~, b~), .. }) => {
          let a = ss.sketch.point(a).unwrap_or(@values.vec2_zero)
          let b = ss.sketch.point(b).unwrap_or(@values.vec2_zero)
          at({
            origin: ss.plane.to_world(a),
            dir: ss.plane.dir_to_world(b - a),
          })
        }
        Some(_) => raise Invalid("`\{id}` is not a line")
        None =>
          if ss.sketch.has_drawn_wires() {
            raise NotCovered("a line of a 3D curve")
          } else {
            raise Unknown("sketch line `\{id}`")
          }
      }
    }
    Some("world") => {
      let dir = match named.to_upper() {
        "X" => @values.vec3_x
        "Y" => @values.vec3_y
        "Z" => @values.vec3_z
        _ => raise Unknown("axis `\{named}`")
      }
      let frame = self.document.component_transform(f.component)
      if frame.is_identity() {
        return at({ origin: @values.vec3_zero, dir, })
      }
      guard frame.inverse() is Some(inverse) else {
        raise Invalid("the feature's component frame is invalid")
      }
      at({ origin: inverse.point(@values.vec3_zero), dir: inverse.vector(dir), })
    }
    Some("sketch_axis") => {
      guard whole(f.fields.get("sketch")) is Some(owner) else {
        raise Invalid("a sketch axis needs its owning sketch")
      }
      let plane = self.sketch_for(f, owner).plane
      let dir = match named {
        "x" => plane.x
        "y" => plane.y
        _ => raise Unknown("sketch axis `\{named}`")
      }
      at({ origin: plane.origin, dir, })
    }
    _ => raise NotCovered("a coil about a picked axis")
  }
}

///|
/// The start on a flat face: its centre, the way out of it and the diameter of its largest
/// whole circle, whose centre it then is. `None` for a face that isn't flat (`coil_end_face_on`).
fn Run::coil_end_face(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> CoilStart? raise Failure {
  let hit = self.found_face(f, fields)
  guard flat_side(hit.face.surface) is Some((point, normal)) else {
    return None
  }
  let dir = hit.by.vector(normal)
  let mut best : (@values.Vec3, Double)? = None
  let rings : Array[Array[@values.Vec3]] = []
  let mut straight = true
  for ring in hit.face.loops {
    guard ring is Edges(edges~) else {
      straight = false
      continue
    }
    let corners = []
    for used in edges {
      guard hit.brep.edges.get(used.edge) is Some(edge) else {
        raise NotCovered("the middle of a face like this")
      }
      match edge.curve {
        Line(start~, end~) =>
          corners.push(if used.forward { start } else { end })
        Circle(frame~, radius~) => {
          straight = false
          if edge.vertices.0 == edge.vertices.1 {
            match best {
              Some((c, r)) if r == radius && (c - frame.origin).len() > 1.0e-9 =>
                raise NotCovered("telling the round edges of a face apart")
              Some((_, r)) if r >= radius => ()
              _ => best = Some((frame.origin, radius))
            }
          }
        }
        _ => straight = false
      }
    }
    rings.push(corners)
  }
  if best is Some((centre, radius)) {
    return Some({
      origin: hit.by.point(centre),
      dir,
      diameter: Some(2.0 * radius),
    })
  }
  // The middle of an outline of straight edges.
  guard straight else { raise NotCovered("the middle of a face like this") }
  let mut area = 0.0
  let mut sum = @values.vec3_zero
  for corners in rings {
    for i, a in corners {
      let b = corners.get(i + 1).unwrap_or(corners.get(0).unwrap_or(a))
      let twice = (a - point).cross(b - point).dot(normal)
      area += twice
      sum = sum + (a - point + (b - point)).scale(twice / 3.0)
    }
  }
  guard area > 0.0 else { raise Invalid("the face has no centre") }
  Some({
    origin: hit.by.point(point + sum.scale(1.0 / area)),
    dir,
    diameter: None,
  })
}

///|
/// A coil of a sketch's closed profile about `axis`, the way it grows.
fn Run::coil_of_sketch(
  self : Run,
  f : Feature,
  base : @values.Vec3,
  axis : @values.Vec3,
  pitch : Double,
  turns : Double,
) -> Unit raise Failure {
  let ss = self.profile_sketch(f)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let regions = select_profiles(ss, Pick::read(Some(picked), 0), self.notes)
  if regions.any(r => !r.holes.is_empty()) {
    raise Invalid("a coil from a sketch takes a profile without holes")
  }
  guard regions is [region] else {
    raise Invalid(
      "a coil from a sketch takes one closed profile (the sketch has \{regions.length()})",
    )
  }
  // Clockwise turns the other way and grows the same way.
  let (axis, pitch) = if is_on(f.fields, "clockwise") {
    (-axis, -pitch)
  } else {
    (axis, pitch)
  }
  unfolded_section(ss.plane, region.outer, base, axis, pitch)
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  let key = [
    "coil of a sketch",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picked.stringify(),
    vec_key(base),
    vec_key(axis),
    bits(pitch),
    bits(turns),
  ].join("|")
  guard self.keep(key, () => {
      let made = @dress.helix(ss.plane, region.outer, base, axis, pitch, turns) catch {
        e => raise dress_failure(e, "coiling")
      }
      Tools([{ brep: made.body, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}

///|
/// Refuses a section some of which leaves its plane on one side and some on the other as the
/// coil turns (`require_unfolded_screw_section`). One in a half plane through the axis isn't
/// asked.
fn unfolded_section(
  plane : @values.Plane,
  outline : @values.Loop2,
  origin : @values.Vec3,
  axis : @values.Vec3,
  pitch : Double,
) -> Unit raise Failure {
  let points = []
  for s in outline.segs {
    for i in 0..<32 {
      points.push(plane.to_world(s.point_at(i.to_double() / 32.0)))
    }
  }
  let out = points.map(p => {
    let r = p - origin
    r - axis.scale(r.dot(axis))
  })
  let far = out.fold(init=@values.vec3_zero, (a, b) => {
    if b.len() > a.len() {
      b
    } else {
      a
    }
  })
  if far.normalized() is Some(e) {
    let slack = 1.0e-9 * (1.0 + far.len())
    if out.all(r => {
        let along = r.dot(e)
        along >= -slack && (r - e.scale(along)).len() <= slack
      }) {
      return
    }
  }
  guard plane.x.cross(plane.y).normalized() is Some(normal) else {
    raise Invalid("the coil's profile plane or axis")
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for p in points {
    let moving = axis.cross(p - origin) + axis.scale(pitch / @values.TAU)
    let speed = moving.dot(normal)
    lo = fmin(lo, speed)
    hi = fmax(hi, speed)
  }
  let scale = fmax(fmax(hi.abs(), lo.abs()), @double.min_positive)
  if !(@values.is_finite(lo) && @values.is_finite(hi)) ||
    !(lo > 1.0e-9 * scale || hi < -1.0e-9 * scale) {
    raise Invalid(
      "the coil's profile would sweep over itself: as the coil turns, part of it moves off its plane on one side and part on the other (it reaches the line in its plane where the motion runs along the plane); keep the profile to one side of that line, or sketch it on a plane through the axis",
    )
  }
}

///|
/// A small whole number, 0 when absent.
fn whole_number(json : Json?) -> Int32? {
  match json {
    None | Some(Null) => Some(0)
    Some(Number(x, ..)) if x == x.floor() && x.abs() < 1.0e6 => Some(x.to_int())
    _ => None
  }
}
