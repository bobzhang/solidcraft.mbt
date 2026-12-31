// Boundary surfaces through a network of curves. Ported from the SurfaceNetwork arm of
// `crates/doc/src/eval_surface.rs`, `network_sources` and `followed` there; the geometry is
// `surfaces`'s `boundary_surface` and `boundary_join`.
//
// Patterns and mirrors do not copy one yet.

///|
/// Which curves of one direction are asked for, and what tells them from any others.
priv struct NetworkSide {
  curves : Array[@surfaces.BoundaryCurve]
  key : String
}

///|
/// The words of a boundary surface that is refused: one the kernel could not make is an
/// operation that failed, the others are its invalid input.
fn network_failure(e : @surfaces.SurfacesError) -> Failure {
  match e {
    Refused(why) if why.has_prefix("the operation failed: ") =>
      Failure::Invalid(why)
    e => sheet_failure(e, "a boundary surface")
  }
}

///|
/// The curves of one direction of a network, labelled `U1`, `U2` … (with `dir` "U"), as
/// `f` sees them. `first_name` is where the names of this direction's edges begin among the
/// feature's (`network_sources`).
fn Run::network_side(
  self : Run,
  f : Feature,
  list : Array[Json],
  dir : String,
  first_name : Int32,
) -> NetworkSide raise Failure {
  if list.length() > 64 {
    raise Failure::Invalid("at most 64 curves each way")
  }
  let all_names = f.names("edge_names")
  let curves : Array[@surfaces.BoundaryCurve] = []
  let keys = []
  let mut next_name = first_name
  for k, json in list {
    let label = "\{dir}\{k + 1}"
    guard json is Object(c) else {
      raise Failure::Invalid("damaged design: \{label} is no curve")
    }
    let ids : Array[String] = []
    for id in list_in(c, "curves") {
      guard id is String(id) else {
        raise Failure::Invalid(
          "damaged design: `curves` is not a list of names",
        )
      }
      ids.push(id)
    }
    guard points_in(Some(Json::array(list_in(c, "edges")))) is Some(picks) else {
      raise Failure::Invalid("damaged design: `edges` is not a list of points")
    }
    let names = picks.mapi((i, _) => all_names.get(next_name + i).unwrap_or(""))
    next_name += picks.length()
    let sketch = field(c, "sketch")
    let body = match field(c, "body") {
      None => None
      Some(String(name)) => Some(name)
      Some(_) => raise Failure::Invalid("damaged design: `body` is no name")
    }
    let point = field(c, "point")
    let given = [
      sketch is Some(_) || !ids.is_empty(),
      body is Some(_) || !picks.is_empty(),
      point is Some(_),
    ]
    if given.filter(g => g).length() != 1 {
      raise Failure::Invalid(
        "\{label} must be sketch curves, a body's edges or a point",
      )
    }
    let (source, key) : (@surfaces.BoundarySource, String) = if point is Some(_) {
      let p = vector_in(c, "point")
      (Point(p), vec_key(p))
    } else if body is Some(name) {
      if picks.is_empty() {
        raise Failure::Invalid("\{label} needs points on the edges of \{name}")
      }
      guard self.find(name) is Some(i) else {
        raise Failure::Unknown("body `\{name}`")
      }
      let body = self.bodies[i]
      if !body.not_final.is_empty() || body.name_note is Some(_) {
        raise Failure::NotCovered("`\{name}`, which this step works on,")
      }
      guard (body.shape.brep, EdgeTable::of(body.shape))
        is (Some(brep), Some(table)) else {
        raise Failure::NotCovered("`\{name}`, which this step works on,")
      }
      let now = picks.mapi((i, p) => self.pick_now(f, [table], names[i], p))
      (Edges(brep, now), "\{body.shape.revision}|\{now.map(vec_key).join(";")}")
    } else {
      guard sketch is Some(sketch) else {
        raise Failure::Invalid("\{label} needs the sketch its curves are in")
      }
      self.network_chain(f, label, whole(Some(sketch)).unwrap_or(0), ids)
    }
    let strength = match c.get("strength") {
      None | Some(Null) => 1.0
      Some(_) =>
        self.value_of(c, "strength", Unitless) catch {
          NotCovered(_) as e => raise e
          e =>
            raise Failure::Invalid("\{label}: tangent strength: \{e.message()}")
        }
    }
    let continuity = continuity_order(c.get("continuity"))
    keys.push("\{key}|\{continuity}|\{bits(strength)}")
    curves.push({ label, source, continuity, strength, })
  }
  { curves, key: keys.join("&"), }
}

///|
/// The one chain the curves `ids` of a sketch make: a 3D sketch's followed through their
/// points, planar ones exactly.
fn Run::network_chain(
  self : Run,
  f : Feature,
  label : String,
  sketch : UInt64,
  ids : Array[String],
) -> (@surfaces.BoundarySource, String) raise Failure {
  if ids.is_empty() || ids.length() > 1000 {
    raise Failure::Invalid("\{label} needs 1 to 1000 curves of its sketch")
  }
  let ss = self.sketch_for(f, sketch, live=true)
  let nan = @double.not_a_number
  if ids.any(id => ss.sketch.wires.any(w => w.id == id)) &&
    spatial_parts(
      self.read_curves(f, ids.map(id => (sketch, id)), Live),
      @values.vec3(nan, nan, nan),
    )
    is Some(parts) {
    let points = shown_points_of(parts)
    let key = "\{ss.revision}|\{ids.join(",")}|\{points.map(vec_key).join(";")}"
    return (Path(points, spans_of(parts)), key)
  }
  guard curve_chains(ss, ids) is [chain] else {
    raise Failure::Invalid(
      "\{label}: its curves must meet end to end in one chain",
    )
  }
  (
    Sketch(ss.plane, chain),
    "\{ss.revision}|\{plane_key(ss.plane)}|\{ids.join(",")}",
  )
}

///|
/// The names of the bodies the curves `u`, then `v`, are edges of.
fn network_bodies(f : Feature) -> Array[String] {
  let out = []
  for json in [..list_in(f.fields, "u"), ..list_in(f.fields, "v")] {
    if json is Object({ "body": String(name), .. }) {
      out.push(name)
    }
  }
  out
}

///|
fn Run::surface_network_step(self : Run, f : Feature) -> Unit raise Failure {
  let operation = f.text("operation", "new_body")
  if !(operation is ("new_body" | "join")) {
    raise Failure::Invalid(
      "a boundary surface is a new body or joins the body of its edges",
    )
  }
  let u = list_in(f.fields, "u")
  let v = list_in(f.fields, "v")
  let mut edges = 0
  for json in u {
    if json is Object(c) {
      edges += list_in(c, "edges").length()
    }
  }
  let us = self.network_side(f, u, "U", 0)
  let vs = self.network_side(f, v, "V", edges)
  let key = "boundary surface|\{f.id}|\{us.key}#\{vs.key}"
  guard self.keep(key, () => {
      let made = @surfaces.boundary_surface(us.curves, vs.curves) catch {
        e => raise network_failure(e)
      }
      Tools([{ brep: made.body, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) &&
    tools is [tool, ..] else {
    return
  }
  if operation == "new_body" {
    self.add_sheets(f, key, tools)
    return
  }
  // Into the body of the first curve picked on a body's edges.
  guard network_bodies(f) is [name, ..] else {
    raise Failure::Invalid(
      "join needs a curve on a body's edges: the surface is sewn into that body",
    )
  }
  guard self.find(name) is Some(i) else {
    raise Failure::Unknown("body `\{name}`")
  }
  let shape = self.bodies[i].shape
  guard shape.brep is Some(target) else {
    raise Failure::NotCovered("`\{name}`, which this step works on,")
  }
  let joined = self.one(
    "\{key}|join|\{self.places_key()}|\{shape.revision}\{self.naming_key(name)}",
    () => {
      let made = @surfaces.boundary_join(target, tool.brep) catch {
        e => raise network_failure(e)
      }
      let sheet = Shape::new(
        Some(tool.brep),
        tool.brep.faces.mapi((k, _) => {
          FaceName::unverified("F\{f.id}:face:\{k}")
        }),
      )
      self.remade_by_place(f, name, made, [shape, sheet])
    },
  )
  self.change(i, joined)
  // The body is made anew: one that stayed a surface though it closes is a solid now.
  self.bodies[i] = { ..self.bodies[i], sheet: false, }
}
