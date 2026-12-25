// Revolves: a profile turned about a line of its plane. Ported from the Revolve arm of
// `eval_feature_kind`, `revolve_profile`, `revolve_axis`, `line_in_sketch_plane`,
// `revolve_axis_profiles`, `revolve_extent_for_handle` and `has_seam_in_plane` in
// `crates/doc/src/eval.rs`.

///|
/// How far a whole turn's tool is turned so its seam leaves the profile plane, rad.
const SEAM_TURN : Double = 0.5

///|
fn Run::revolve_step(self : Run, f : Feature) -> Unit raise Failure {
  if field(f.fields, "to") is Some(_) || field(f.fields, "to_ref") is Some(_) {
    raise NotCovered("a revolve to an object")
  }
  let ss = self.profile_sketch(f)
  let axis_json = match field(f.fields, "axis") {
    Some(Object(axis)) => axis
    _ => raise Invalid("damaged design: `axis` is not a revolve's axis")
  }
  let ss = with_axis_profiles(ss, whole(f.fields.get("sketch")), axis_json)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let pick = Pick::read(Some(picked), 0)
  let notes = []
  let regions = @regions.merge_regions(select_profiles(ss, pick, notes))
  let (o, d) = self.revolve_axis(f, ss, axis_json)
  let angle = self.value_of(f.fields, "angle", Angle)
  let other = match field(f.fields, "angle2") {
    Some(_) => Some(self.value_of(f.fields, "angle2", Angle))
    None => None
  }
  let (start, sweep) = match other {
    Some(other) => (-other, angle + other)
    None =>
      if is_on(f.fields, "symmetric") {
        (-angle / 2.0, angle)
      } else {
        (0.0, angle)
      }
  }
  if !(@values.is_finite(start) &&
    @values.is_finite(sweep) &&
    sweep.abs() > 1.0e-9 &&
    sweep.abs() <= TAU + 1.0e-9) {
    raise Invalid(
      "the size of the revolve angle must be more than 0 and at most 360°; a negative angle turns the other way",
    )
  }
  let by_normal = f.text("convention", "legacy_axis_start") == "sketch_normal"
  let join_curves = is_on(f.fields, "join_profile_curves")
  let join_arcs = join_curves || is_on(f.fields, "join_profile_arcs")
  let one_curve = if join_curves { one_curve_of(ss) } else { (_, _) => false }
  self.notes.append(notes)
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  let axis = ss.plane.dir_to_world(d)
  let origin = ss.plane.to_world(o)
  let turn_seam = operation != "new_body" &&
    (sweep.abs() - TAU).abs() <= 1.0e-9 &&
    self.seam_in_plane(f, targets, ss.plane, origin, axis)
  let key = [
    "revolve",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picked.stringify(),
    Json::object(axis_json).stringify(),
    vec_key(origin),
    vec_key(axis),
    bits(start),
    bits(sweep),
    "\{by_normal} \{join_arcs} \{join_curves} \{turn_seam}",
  ].join("|")
  guard self.keep(key, () => {
      Tools(
        regions.map(region => {
          let turn_about = if by_normal {
            @primitives.canonical_revolve_axis(ss.plane, region, o, d) catch {
              e => raise primitive_failure(e)
            }
          } else {
            axis
          }
          let turn = if by_normal { start } else { -start }
          let made = try {
            let made = @primitives.revolve_region(
              ss.plane,
              region,
              o,
              d,
              sweep,
              join_arcs~,
              one_curve~,
            )
            let made = if turn.abs() < 1.0e-12 {
              made
            } else {
              turned(made, origin, turn_about, turn)
            }
            if turn_seam {
              turned(made, origin, turn_about, SEAM_TURN)
            } else {
              made
            }
          } catch {
            e => raise primitive_failure(e)
          }
          let loops = [region.outer, ..region.holes]
          let roles = made.origins.map(from => {
            match from {
              StartCap => ["start"]
              EndCap => ["end"]
              Segment(loop_~, segments~) =>
                side_roles(ss, loops, loop_, segments)
              Named(_) => []
            }
          })
          { brep: made.brep, roles, prism: None, }
        }),
      )
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}

///|
const TAU : Double = 6.283185307179586

///|
fn turned(
  solid : @primitives.Solid,
  origin : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> @primitives.Solid raise @primitives.PrimitiveError {
  @primitives.transform(
    solid,
    @primitives.motion(@values.vec3_zero, origin, axis, angle),
  )
}

///|
/// Whether a region has two pieces of one free-form curve, which the original turns into
/// one face.
fn curve_in_pieces(ss : Solved, region : @values.Region2) -> Bool {
  let seen = []
  for l in [region.outer, ..region.holes] {
    for seg in l.segs {
      if ss.curves.find_free_form(seg) is Some(id) {
        if seen.contains(id) {
          return true
        }
        seen.push(id)
      }
    }
  }
  false
}

///|
/// Whether a loop of the region starts within a free-form curve, though it has others: the original starts it
/// where that curve does.
fn curve_over_seam(ss : Solved, region : @values.Region2) -> Bool {
  [region.outer, ..region.holes]
  .iter()
  .any(l => {
    let own = l.segs.map(s => ss.curves.find_free_form(s))
    own.length() > 1 &&
    own[0] is Some(first) &&
    own[own.length() - 1] == Some(first) &&
    own.iter().any(c => c != Some(first))
  })
}

///|
/// A sketch without profiles closed by the construction line it is turned about.
fn with_axis_profiles(
  ss : Solved,
  sketch : UInt64?,
  axis : Map[String, Json],
) -> Solved {
  guard ss.profiles.is_empty() &&
    axis.get("type") is Some(String("sketch_line")) &&
    axis.get("curve") is Some(String(id)) &&
    (field(axis, "sketch") is None || whole(axis.get("sketch")) == sketch) &&
    ss.curve(id) is Some(line) &&
    line.kind is Line(..) &&
    (line.centerline || line.construction) &&
    !line.infinite else {
    return ss
  }
  let (was_centre, was_construction) = (line.centerline, line.construction)
  line.centerline = false
  line.construction = false
  let profiles = @regions.find_profiles(ss.sketch)
  line.centerline = was_centre
  line.construction = was_construction
  { ..ss, profiles, }
}

///|
/// The axis in the sketch: a point and a direction (`revolve_axis`).
fn Run::revolve_axis(
  self : Run,
  f : Feature,
  ss : Solved,
  axis : Map[String, Json],
) -> (@values.Vec2, @values.Vec2) raise Failure {
  let named = match axis.get("axis") {
    Some(String(name)) => name
    _ => ""
  }
  match axis.get("type") {
    Some(String("sketch_line")) => {
      let id = match axis.get("curve") {
        Some(String(id)) => id
        _ => ""
      }
      if field(axis, "sketch") is Some(_) &&
        whole(axis.get("sketch")) != whole(f.fields.get("sketch")) {
        let line = self.sketch_line(f, axis)
        return line_in_sketch_plane(ss, line.origin, line.dir)
      }
      match ss.curve(id) {
        None => raise Unknown("sketch line `\{id}`")
        Some({ kind: Line(a~, b~), .. }) => {
          let pa = ss.sketch.point(a).unwrap_or(@values.vec2_zero)
          let pb = ss.sketch.point(b).unwrap_or(@values.vec2_zero)
          (pa, pb - pa)
        }
        Some(_) => raise Invalid("`\{id}` is not a line")
      }
    }
    Some(String("sketch_axis")) =>
      match named.to_lower() {
        "x" => (@values.vec2_zero, { x: 1.0, y: 0.0, })
        "y" => (@values.vec2_zero, { x: 0.0, y: 1.0, })
        other => raise Unknown("sketch axis `\{other}`")
      }
    Some(String("world")) => {
      let up = named.to_upper()
      let d : @values.Vec3 = match up {
        "X" => { x: 1.0, y: 0.0, z: 0.0, }
        "Y" => { x: 0.0, y: 1.0, z: 0.0, }
        "Z" => { x: 0.0, y: 0.0, z: 1.0, }
        other => raise Unknown("axis `\{other}`")
      }
      let pl = ss.plane
      if d.dot(pl.normal()).abs() > 1.0e-9 ||
        pl.height(@values.vec3_zero).abs() > 1.0e-9 {
        raise Invalid("the \{up} axis does not lie in the sketch plane")
      }
      (pl.to_local(@values.vec3_zero), { x: d.dot(pl.x), y: d.dot(pl.y), })
    }
    Some(String("line")) => {
      let origin = self.triple(axis.get("origin"), Length)
      let dir = self.triple(axis.get("dir"), Unitless)
      line_in_sketch_plane(ss, origin, dir)
    }
    Some(String("model")) => {
      let line = self.model_axis(f, axis.get("geo"))
      line_in_sketch_plane(ss, line.origin, line.dir)
    }
    Some(String("construction")) => {
      let id = whole(axis.get("feature")).unwrap_or(0)
      let line = self.construction_axis(f, id)
      // The way its definition points it, before its Reverse direction.
      let dir = if self.document.feature(id) is Some(g) &&
        is_on(g.fields, "reverse") {
        -line.dir
      } else {
        line.dir
      }
      line_in_sketch_plane(ss, line.origin, dir)
    }
    _ => raise Invalid("damaged design: `axis` is not a revolve's axis")
  }
}

///|
fn line_in_sketch_plane(
  ss : Solved,
  origin : @values.Vec3,
  dir : @values.Vec3,
) -> (@values.Vec2, @values.Vec2) raise Failure {
  let pl = ss.plane
  guard dir.normalized() is Some(d) else {
    raise Invalid("revolve axis has no direction")
  }
  if d.dot(pl.normal()).abs() > 1.0e-9 || pl.height(origin).abs() > 1.0e-6 {
    raise Invalid("the revolve axis does not lie in the sketch plane")
  }
  (pl.to_local(origin), { x: d.dot(pl.x), y: d.dot(pl.y), })
}

///|
/// Whether a body the feature works on holds a seam in the profile's plane on a surface
/// turned about the same axis.
fn Run::seam_in_plane(
  self : Run,
  f : Feature,
  named : Array[String],
  plane : @values.Plane,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> Bool {
  for body in self.bodies {
    if body.component != f.component ||
      !(named.is_empty() || named.contains(body.name)) {
      continue
    }
    guard body.shape.brep is Some(brep) else { continue }
    let size = exact_size(brep)
    let tolerance = fmax(size, 1.0e-9) * 1.0e-6
    for face in brep.faces {
      if !turns_about(face.surface, origin, axis, tolerance, size) {
        continue
      }
      let seen = []
      for l in face.loops {
        guard l is Edges(edges=uses) else { continue }
        for use_ in uses {
          if !seen.contains(use_.edge) {
            seen.push(use_.edge)
            continue
          }
          if brep.edges.get(use_.edge) is Some(edge) &&
            [edge.vertices.0, edge.vertices.1].all(v => {
              brep.vertices.get(v) is Some(v) &&
              plane.height(v.point).abs() <= tolerance
            }) {
            return true
          }
        }
      }
    }
  }
  false
}

///|
/// Whether a surface is one of revolution about the line through `origin` along `axis`.
fn turns_about(
  surface : @brep.Surface,
  origin : @values.Vec3,
  axis : @values.Vec3,
  tolerance : Double,
  reach : Double,
) -> Bool {
  guard axis.normalized() is Some(axis) else { return false }
  let off = (p : @values.Vec3) => {
    let v = p - origin
    (v - axis.scale(v.dot(axis))).len()
  }
  match surface {
    Cylinder(frame~, ..) | Cone(frame~, ..) | Torus(frame~, ..) =>
      frame.x_axis.cross(frame.y_axis).cross(axis).len() * reach <= tolerance &&
      off(frame.origin) <= tolerance
    Sphere(frame~, ..) => off(frame.origin) <= tolerance
    _ => false
  }
}
