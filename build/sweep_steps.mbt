// The steps of sweeps and pipes. Ported from the Sweep and Pipe arms of
// `eval_feature_kind`, `sweep_control` and `swept_region` of `crates/doc/src/eval.rs`, and
// `ProfileRoles::swept` and `pipe_tool` of `crates/doc/src/lineage.rs`.

///|
/// The fields of a sweep this package reads; any other makes a different sweep.
let sweep_fields : Array[String] = [
  "rails", "rail_fit", "id", "name", "type", "suppressed", "component", "body_names",
  "requested_body_names", "param_names", "name_kept_by", "sketch", "profiles", "path_sketch",
  "path", "path_body", "path_edges", "orientation", "twist", "scale", "operation",
  "targets", "target_features", "participants", "whole_curves", "profile_frame",
  "least_face_piece_order",
]

///|
let pipe_fields : Array[String] = [
  "id", "name", "type", "suppressed", "component", "body_names", "requested_body_names",
  "param_names", "name_kept_by", "path_sketch", "path", "path_body", "path_edges",
  "diameter", "wall", "operation", "targets", "target_features", "participants",
  "profile_frame", "least_face_piece_order",
]

///|
/// Whether the path is lines all running the same way.
fn Route::runs_straight(self : Route) -> Bool {
  let ways = []
  let add = (d : @values.Vec3) => {
    match d.normalized() {
      Some(d) => ways.push(d)
      None => ()
    }
  }
  match self {
    Drawn(path) =>
      for p in path {
        guard p.seg is Line(a~, b~) else { return false }
        add(p.plane.to_world(b) - p.plane.to_world(a))
      }
    Spatial(path) =>
      for s in path {
        guard s is Line(a~, b~) else { return false }
        add(b - a)
      }
  }
  guard ways.get(0) is Some(first) else { return false }
  ways.all(d => first.cross(d).len() <= 1.0e-12 && first.dot(d) > 0.0)
}

///|
fn Route::spans(self : Route) -> Array[@geom.PathSpan] {
  match self {
    Drawn(path) => path.map(p => @geom.PathSpan::of_sketch(p.plane, p.seg))
    Spatial(path) => path
  }
}

///|
/// What a sweep does besides following its path (`sweep_control`), its rails from their ends
/// nearest the path's start; `None` when it does nothing more. Along one line there is nothing
/// to keep parallel from.
fn Run::sweep_control(
  self : Run,
  f : Feature,
  route : Route,
  start : @values.Vec3,
) -> @loft.SweepControl? raise Failure {
  let rails = list_in(f.fields, "rails")
  if rails.length() > 16 {
    raise Invalid("a loft takes 1…16 guide rails (a sweep one or two)")
  }
  let start = match route.spans() {
    [s, ..] => s.start()
    [] => start
  }
  let rails = rails.map(rail => self.rail_points(f, rail, start))
  let orientation : @loft.Orientation = match field(f.fields, "orientation") {
    None | Some(String("perpendicular")) => Perpendicular
    Some(String("parallel")) => Parallel
    Some(Object(way)) if way.contains("direction") =>
      Direction(vector_in(way, "direction"))
    _ => raise Invalid("damaged design: `orientation` is not whole")
  }
  let twist = if field(f.fields, "twist") is Some(_) {
    self.value_of(f.fields, "twist", Angle)
  } else {
    0.0
  }
  let scale = if field(f.fields, "scale") is Some(_) {
    self.value_of(f.fields, "scale", Unitless)
  } else {
    1.0
  }
  let fit : @loft.RailFit = match field(f.fields, "rail_fit") {
    None | Some(String("scale")) => Scale
    Some(String("stretch")) => Stretch
    _ => raise Invalid("damaged design: `rail_fit` is not whole")
  }
  let still = twist == 0.0 && scale == 1.0 && rails.is_empty()
  match orientation {
    Perpendicular if still => None
    Parallel if still && route.runs_straight() => None
    _ => Some({ orientation, twist, scale, rails, fit, })
  }
}

///|
/// Tells the options from any other.
fn control_key(control : @loft.SweepControl?) -> String {
  guard control is Some(c) else { return "" }
  let way = match c.orientation {
    Perpendicular => "perpendicular"
    Parallel => "parallel"
    Direction(d) => vec_key(d)
  }
  let rails = c.rails.map(r => r.map(vec_key).join(";")).join("|")
  "\{way}|\{bits(c.twist)}|\{bits(c.scale)}|\{fit_key(c.fit)}|\{rails}"
}

///|
/// The names of the faces of a swept region.
fn swept_roles(
  ss : Solved,
  region : @values.Region2,
  origins : Array[@loft.FaceOrigin],
) -> Array[Array[String]] {
  origins.map(origin => {
    match origin {
      StartCap => ["start"]
      EndCap => ["end"]
      Side(loop_~, segments=[own, ..]) =>
        side_roles(ss, loops_of(region), loop_, own)
      _ => []
    }
  })
}

///|
fn Run::sweep_step(self : Run, f : Feature) -> Unit raise Failure {
  for name, value in f.fields {
    if !sweep_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a sweep with `\{name}`")
    }
  }
  let along_body = text_in(f.fields, "path_body")
  let own = whole(f.fields.get("path_sketch"))
  let entries = if along_body is Some(_) {
    []
  } else {
    list_in(f.fields, "path").map(e => path_entry(e, own))
  }
  let profile = whole(f.fields.get("sketch")).unwrap_or(0)
  // a rail is read where it is now, and the rest with it
  let railed = !list_in(f.fields, "rails").is_empty()
  let seen = if along_body is Some(_) || railed {
    Seen::Live
  } else {
    AsMade(
      [
        self.document.owner_of(profile),
        ..entries.map(e => self.document.owner_of(e.0)),
      ],
    )
  }
  let (ss, _) = self.read_sketch(f, profile, seen)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let notes = []
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), notes),
  )
  self.notes.append(notes)
  let start = match regions.get(0) {
    Some(region) => ss.plane.to_world(region.centroid())
    None => @values.vec3_zero
  }
  let route = match along_body {
    Some(name) => self.edge_route(f, name, start, profile=ss.plane)
    None =>
      route_of(
        self.read_curves(f, entries, seen),
        start,
        "sweeping:",
        profile=ss.plane,
      )
  }
  self.mark_straight_spline(f, route)
  let control = self.sweep_control(f, route, start)
  let key = [
    "sweep",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picked.stringify(),
    route.key(),
    control_key(control),
  ].join("|")
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  guard self.keep(key, () => {
      Tools(
        regions.map(region => {
          // along a spline pieces of one line or circle are swept as one wall
          let joined = control is None &&
            route is Drawn(path) &&
            path.iter().any(p => !(p.seg is (Line(..) | Arc(..))))
          if (if joined {
              curve_over_seam(ss, region)
            } else {
              sides_in_pieces(ss, region)
            }) {
            raise Failure::NotCovered(
              "a sweep of a side drawn in several pieces",
            )
          }
          if cornered_tool(ss, region, route, control) is Some(tool) {
            return tool
          }
          let made = try {
            match (route, control) {
              (Drawn(path), None) => @loft.sweep(ss.plane, region, path)
              (Spatial(path), None) => @loft.sweep_along(ss.plane, region, path)
              (_, Some(control)) =>
                @loft.sweep_controlled(ss.plane, region, route.spans(), control)
            }
          } catch {
            e => raise loft_failure(e, "sweeping:")
          }
          let roles = swept_roles(ss, region, made.origins)
          let roles = if control is None {
            drop_unknown_walls(
              ss.plane,
              region,
              route,
              made.brep,
              made.origins,
              roles,
            )
          } else {
            roles
          }
          { brep: made.brep, roles, prism: None, }
        }),
      )
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
  self.number_apart(f, route, key)
}

///|
fn Run::pipe_step(self : Run, f : Feature) -> Unit raise Failure {
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  let diameter = self.length_of(f, "diameter")
  if !(diameter / 2.0 > 1.0e-6) {
    raise Invalid("pipe diameter must be positive")
  }
  let wall = if field(f.fields, "wall") is Some(_) {
    Some(self.length_of(f, "wall"))
  } else {
    None
  }
  for name, value in f.fields {
    if !pipe_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a pipe with `\{name}`")
    }
  }
  // Followed as drawn, from the first curve on.
  let nan = @double.not_a_number
  let nowhere = @values.vec3(nan, nan, nan)
  let along_body = text_in(f.fields, "path_body")
  let route = match along_body {
    Some(name) => self.edge_route(f, name, nowhere)
    None => {
      let sketch = whole(f.fields.get("path_sketch")).unwrap_or(0)
      let seen = Seen::AsMade([self.document.owner_of(sketch)])
      let entries = f.names("path").map(id => (sketch, id))
      route_of(self.read_curves(f, entries, seen), nowhere, "a pipe:")
    }
  }
  self.mark_straight_spline(f, route)
  let key = [
    "pipe",
    f.id.to_string(),
    bits(diameter),
    wall.map_or("", w => bits(w)),
    route.key(),
  ].join("|")
  guard self.keep(key, () => {
      let made = try {
        match route {
          Drawn(path) => @loft.pipe(path, diameter, wall?)
          Spatial(path) => @loft.pipe_along(path, diameter, wall?)
        }
      } catch {
        e => raise loft_failure(e, "a pipe:")
      }
      let roles = made.origins.map(origin => {
        match origin {
          // An edge may run the other way in the original, which swaps its ends.
          StartCap | EndCap if along_body is Some(_) => []
          StartCap => ["start"]
          EndCap => ["end"]
          Side(loop_=0, ..) => ["side"]
          Side(..) => ["inner"]
        }
      })
      Tools([{ brep: made.brep, roles, prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}
