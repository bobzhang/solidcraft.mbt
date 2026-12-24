// Ported from crates/doc/src/eval_solid_sweep.rs: the step that makes everything a body passes
// through as it is slid or carried along a line. A turn, a screw and a path that bends are not
// covered.

///|
let solid_sweep_fields : Array[String] = [
  "id", "name", "type", "suppressed", "component", "body_names", "requested_body_names",
  "param_names", "name_kept_by", "tool", "motion", "path_sketch", "path", "axis",
  "origin", "distance", "angle", "pitch", "operation", "targets", "target_features",
  "participants",
]

///|
fn Run::solid_sweep_step(self : Run, f : Feature) -> Unit raise Failure {
  for name, value in f.fields {
    if !solid_sweep_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a solid sweep with `\{name}`")
    }
  }
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  let name = f.text("tool", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  if !body.not_final.is_empty() || body.name_note is Some(_) {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("the swept volume of a mesh")
  }
  if body.is_surface() {
    raise Invalid(
      "swept volume: the body is not one closed solid (as where a face of it is missing)",
    )
  }
  let by = match f.text("motion", "path") {
    "slide" => {
      let along = self.axis(f)
      if field(f.fields, "distance") is None {
        raise Invalid("solid sweep: give the distance")
      }
      let distance = self.length_of(f, "distance")
      if distance == 0.0 {
        raise Invalid("solid sweep: the distance must not be zero")
      }
      along.scale(distance)
    }
    "path" => {
      guard whole(f.fields.get("path_sketch")) is Some(sketch) else {
        raise Invalid("solid sweep: pick the path's sketch")
      }
      let curves = f.names("path")
      if curves.is_empty() {
        raise Invalid("solid sweep: pick the path's curves")
      }
      let seen = Seen::AsMade([self.document.owner_of(sketch)])
      let entries = curves.map(id => (sketch, id))
      let nan = @double.not_a_number
      let nowhere = @values.vec3(nan, nan, nan)
      let route = route_of(
        self.read_curves(f, entries, seen),
        nowhere,
        "solid sweep:",
      )
      guard route.spans() is [Line(a~, b~)] else {
        raise NotCovered("the swept volume of a body along a path that bends")
      }
      b - a
    }
    other => raise NotCovered("the swept volume of a body by a `\{other}`")
  }
  let placed = self.seen_from(f, body)
  let key = [
    "solid_sweep",
    f.id.to_string(),
    body.shape.revision.to_string(),
    vec_key(placed.point(@values.vec3_zero)),
    [0, 1, 2].map(c => vec_key(placed.axis(c))).join(";"),
    vec_key(by),
  ].join("|")
  guard self.keep(key, () => {
      let brep = if placed.is_identity() {
        brep
      } else {
        moved_brep(brep, placed)
      }
      Tools([{ brep: slid(brep, by), roles: [], prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  let tools = tools.map(t => {
    ..t,
    roles: if t.roles.is_empty() {
      t.brep.faces.map(_ => [])
    } else {
      t.roles
    },
  })
  self.apply_solid_sweep(f, key, tools, operation, targets, i)
}

///|
/// Everything `brep` passes through as it slides by `by`: a torus's stadium, or the body united
/// with the prisms of the faces that lead.
fn slid(brep : @brep.Brep, by : @values.Vec3) -> @brep.Brep raise Failure {
  let doing = "the swept volume of a body:"
  let whole = try @loft.torus_slid(brep, by) catch {
    e => raise loft_failure(e, doing)
  } noraise {
    made => made
  }
  if whole is Some(made) {
    return made.brep
  }
  let round = try @loft.round_slid(brep, by) catch {
    e => raise loft_failure(e, doing)
  } noraise {
    made => made
  }
  match round {
    Some([made]) => return made
    Some([a, b]) => {
      guard boolean_brep(a, b, Join) is Some((joined, _)) &&
        volume_of(joined) is Some(all) &&
        volume_of(a) is Some(half) &&
        (all - 2.0 * half).abs() <= 1.0e-9 * all else {
        raise NotCovered("the swept volume of a ball that can't be joined")
      }
      return joined
    }
    _ => ()
  }
  let prisms = try @loft.leading_prisms(brep, by) catch {
    e => raise loft_failure(e, doing)
  } noraise {
    made => made
  }
  guard volume_of(brep) is Some(own) else {
    raise NotCovered("the swept volume of a body that can't be measured")
  }
  let mut most = own
  let mut out = brep
  for p in prisms {
    guard volume_of(p) is Some(v) &&
      boolean_brep(out, p, Join) is Some((joined, _)) else {
      raise NotCovered("the swept volume of a body that can't be joined")
    }
    most = most + v
    out = joined
  }
  // no less than the body, no more than its parts, and just those where it is convex
  guard volume_of(out) is Some(volume) else {
    raise NotCovered("the swept volume of a body that can't be measured")
  }
  let near = 1.0e-9 * most
  if volume < own - near ||
    volume > most + near ||
    (is_convex_flat(brep) && (volume - most).abs() > near) {
    raise NotCovered("the swept volume of a body whose parts don't join whole")
  }
  out
}

///|
/// Whether the body has flat faces only and lies behind each.
fn is_convex_flat(brep : @brep.Brep) -> Bool {
  guard brep.shells is [Faces(faces=oriented, ..)] else { return false }
  for o in oriented {
    guard brep.faces.get(o.face) is Some(face) &&
      face.surface is Plane(origin~, u_axis~, v_axis~) &&
      u_axis.cross(v_axis).normalized() is Some(n) else {
      return false
    }
    let n = if o.forward { n } else { n.scale(-1.0) }
    if brep.vertices.any(v => (v.point - origin).dot(n) > 1.0e-7) {
      return false
    }
  }
  true
}
