// What each kind of feature does to the bodies. Ported from `eval_feature_kind` and
// `feature_tools_with_constructor` of `crates/doc/src/eval.rs`, `evaluate` of
// `crates/doc/src/body_transfer.rs` and the Remove of `crates/doc/src/eval_more.rs`.

///|
/// The text of field `name`, or `other`.
fn Feature::text(self : Feature, name : String, other : String) -> String {
  match self.fields.get(name) {
    Some(String(s)) => s
    _ => other
  }
}

///|
fn Feature::names(self : Feature, name : String) -> Array[String] raise Failure {
  match field(self.fields, name) {
    None => []
    Some(json) =>
      match texts(json) {
        Some(names) => names
        None =>
          raise Invalid("damaged design: `\{name}` is not a list of names")
      }
  }
}

///|
/// The number the expression in field `name` comes to.
fn Run::length_of(
  self : Run,
  f : Feature,
  name : String,
) -> Double raise Failure {
  self.value_of(f.fields, name, Length)
}

///|
fn Run::value_of(
  self : Run,
  fields : Map[String, Json],
  name : String,
  kind : @expr.Kind,
) -> Double raise Failure {
  match fields.get(name) {
    Some(String(e)) => self.document.val(e, kind)
    Some(Number(x, ..)) => x
    _ => raise Invalid("damaged design: `\{name}` is not an expression")
  }
}

///|
/// Three expressions or numbers.
fn Run::triple(
  self : Run,
  json : Json?,
  kind : @expr.Kind,
) -> @values.Vec3 raise Failure {
  guard json is Some(Array([x, y, z])) else {
    raise Invalid("damaged design: three numbers are missing")
  }
  let one = (json : Json) => {
    match json {
      String(e) => self.document.val(e, kind)
      Number(x, ..) => x
      _ => raise Failure::Invalid("damaged design: three numbers are missing")
    }
  }
  @values.vec3(one(x), one(y), one(z))
}

///|
/// A point given as length expressions (`point`).
fn Run::point(self : Run, json : Json?) -> @values.Vec3 raise Failure {
  let v = self.triple(json, Length)
  if [v.x, v.y, v.z].all(c => @values.is_finite(c) && c.abs() < 1.0e9) {
    v
  } else {
    raise Invalid("the position is out of range")
  }
}

///|
/// A primitive's axis (`direction`): up when none is stored.
fn Run::axis(self : Run, f : Feature) -> @values.Vec3 raise Failure {
  let v = match field(f.fields, "axis") {
    None => @values.vec3_z
    json => self.triple(json, Unitless)
  }
  if !v.is_finite() {
    raise Invalid("the axis is not a finite direction")
  }
  match v.normalized() {
    Some(v) => v
    None =>
      raise Invalid(
        "the axis is zero: give it a direction [x, y, z] that isn't [0, 0, 0]",
      )
  }
}

///|
/// Works feature `f` out over the bodies as they are.
fn Run::step(self : Run, f : Feature) -> Outcome raise Failure {
  if f.kind
    is ("dome"
    | "parting_draft"
    | "replace_face"
    | "surface_fillet"
    | "surface_chamfer"
    | "surface_ruled"
    | "surface_untrim") {
    self.check_face_names(f)
  }
  match f.kind {
    "sketch" => return self.sketch_step(f)
    "surface_untrim" => self.surface_untrim_step(f)
    "surface_ruled" => self.surface_ruled_step(f)
    "surface_from_net" => self.surface_from_net_step(f)
    "surface_rebuild" => self.surface_rebuild_step(f)
    "surface_fair" => self.surface_fair_step(f)
    "edit_face" => self.edit_face_step(f)
    "frame_member" => self.frame_member_step(f)
    "frame_member_turn" => self.frame_member_turn_step(f)
    "frame_trim" => self.frame_trim_step(f)
    "frame_end_cap" => self.frame_end_cap_step(f)
    "frame_plate" => self.frame_plate_step(f)
    "frame_cope" => self.frame_cope_step(f)
    "frame_gusset" => self.frame_gusset_step(f)
    "frame_joint_plate" => self.frame_joint_plate_step(f)
    "frame_end_plate" => self.frame_end_plate_step(f)
    "extrude" => self.extrude_step(f)
    "box" => {
      let s = @values.vec3(
        self.length_of(f, "length"),
        self.length_of(f, "width"),
        self.length_of(f, "height"),
      )
      if field(f.fields, "turn") is Some(_) {
        raise NotCovered("a turned box")
      }
      let at = self.point(f.fields.get("corner"))
      let corner = if is_on(f.fields, "centred") {
        at - s.scale(0.5)
      } else {
        at
      }
      let far = corner + s
      self.tool_step(f, "box|\{f.id}|\{vec_key(corner)}|\{vec_key(far)}", () => {
        box_tool(corner, far)
      })
    }
    "cylinder" | "cone" | "sphere" | "torus" => {
      if !list_in(f.fields, "references").is_empty() {
        raise NotCovered("a \{f.kind} placed from edges")
      }
      let primitive = match f.kind {
        "cylinder" =>
          Cylinder(
            self.point(f.fields.get("base")),
            self.axis(f),
            self.length_of(f, "radius"),
            self.length_of(f, "height"),
          )
        "cone" =>
          Cone(
            self.point(f.fields.get("base")),
            self.axis(f),
            self.length_of(f, "radius"),
            self.length_of(f, "top_radius"),
            self.length_of(f, "height"),
          )
        "sphere" =>
          Sphere(
            self.point(f.fields.get("center")),
            self.length_of(f, "radius"),
          )
        _ =>
          Torus(
            self.point(f.fields.get("center")),
            self.length_of(f, "major"),
            self.length_of(f, "minor"),
          )
      }
      self.tool_step(f, "\{f.kind}|\{f.id}|\{primitive.key()}", () => {
        primitive_tool(primitive)
      })
    }
    "wedge" => {
      if field(f.fields, "turn") is Some(_) {
        raise NotCovered("a turned wedge")
      }
      let size = @values.vec3(
        self.length_of(f, "length"),
        self.length_of(f, "width"),
        self.length_of(f, "height"),
      )
      let corner = self.point(f.fields.get("corner"))
      let x = (self.length_of(f, "top_x_min"), self.length_of(f, "top_x_max"))
      let z = (self.length_of(f, "top_z_min"), self.length_of(f, "top_z_max"))
      let key = "wedge|\{f.id}|\{vec_key(corner)}|\{vec_key(size)}|\{bits(x.0)}|\{bits(x.1)}|\{bits(z.0)}|\{bits(z.1)}"
      self.tool_step(f, key, () => {
        let brep = @extrude.wedge(corner, size, x, z) catch {
          e => raise extrude_failure(e)
        }
        { brep, roles: brep.faces.map(_ => []), prism: None, }
      })
    }
    "split" => self.split_step(f)
    "boss" => self.boss_step(f)
    "patch" => self.patch_step(f)
    "import" => self.import_step(f)
    "cable_body" => self.cable_body_step(f)
    "form" => self.form_step(f)
    "mesh_import" => self.mesh_import_step(f)
    "mesh_convert" => self.mesh_convert_step(f)
    "mesh_reduce" => self.mesh_reduce_step(f)
    "align" => self.align_step(f)
    "cell_grid" => self.cell_grid_step(f)
    "living_hinge" => self.living_hinge_step(f)
    "dome" => self.dome_step(f)
    "parting_draft" => self.parting_draft_step(f)
    "boundary_fill" => self.boundary_fill_step(f)
    "finger_joint" => self.finger_joint_step(f)
    "vertex_chamfer" => self.vertex_chamfer_step(f)
    "replace_face" => self.replace_face_step(f)
    "bounding_solid" => self.bounding_step(f)
    "surface_extrude" => self.surface_extrude_step(f)
    "surface_revolve" => self.surface_revolve_step(f)
    "surface_offset" => self.surface_offset_step(f)
    "surface_midsurface" => self.surface_midsurface_step(f)
    "surface_fillet" => self.surface_fillet_step(f)
    "surface_chamfer" => self.surface_chamfer_step(f)
    "surface_blend" => self.surface_blend_step(f)
    "surface_trim" => self.surface_trim_step(f)
    "surface_loft" => self.surface_loft_step(f)
    "surface_sweep" => self.surface_sweep_step(f)
    "surface_extend" => self.surface_extend_step(f)
    "surface_match" => self.surface_match_step(f)
    "surface_network" => self.surface_network_step(f)
    "surface_boundary" => self.surface_boundary_step(f)
    "stitch" => self.stitch_step(f)
    "unstitch" => self.unstitch_step(f)
    "reverse_normal" => self.reverse_normal_step(f)
    "repair" => self.repair_step(f)
    "dogbone" => self.dogbone_step(f)
    "tab_slot" => self.tab_slot_step(f)
    "rest" => self.rest_step(f)
    "lip" => self.lip_step(f)
    "emboss" => self.emboss_step(f)
    "rib" => self.rib_step(f)
    "thread" => self.thread_step(f)
    "thicken" => self.thicken_step(f)
    "snap_fit" => self.snap_fit_step(f)
    "body_transfer" => self.transfer_step(f)
    "move" => self.move_step(f)
    "scale" => self.scale_step(f)
    "pattern" => self.pattern_step(f)
    "mirror" => self.mirror_step(f)
    "combine" => self.combine_step(f)
    "fillet" | "chamfer" => self.blend_step(f)
    "revolve" => self.revolve_step(f)
    "shell" => self.shell_step(f)
    "offset_face" => self.offset_face_step(f)
    "delete_face" => self.delete_face_step(f)
    "transform_face" => self.transform_face_step(f)
    "draft" => self.draft_step(f)
    "split_face" => self.split_face_step(f)
    "hole" => self.hole_step(f)
    "coil" => self.coil_step(f)
    "sweep" => self.sweep_step(f)
    "loft" => self.loft_step(f)
    "pipe" => self.pipe_step(f)
    "solid_sweep" =>
      self.solid_sweep_step(f) catch {
        NotCovered(why) =>
          self.solid_sweep_by_shape(f) catch {
            NotCovered(_) => raise NotCovered(why)
            e => raise e
          }
        e => raise e
      }
    "sheet_base" => self.sheet_base_step(f)
    "sheet_contour" => self.sheet_contour_step(f)
    "sheet_flange" => self.sheet_flange_step(f)
    "sheet_fold" => self.sheet_fold_step(f)
    "sheet_jog" => self.sheet_jog_step(f)
    "sheet_tab" => self.sheet_tab_step(f)
    "sheet_path" => self.sheet_path_step(f)
    "sheet_corner_join" => self.sheet_corner_step(f)
    "sheet_bead" => self.sheet_bead_step(f)
    "sheet_hem" => self.sheet_hem_step(f)
    "sheet_unfold" => self.sheet_unfold_step(f)
    "sheet_perforate" => self.sheet_perforate_step(f)
    "sheet_convert" | "sheet_recognize" | "sheet_surface_convert" =>
      self.sheet_convert_step(f)
    "remove" => {
      let names = self.inputs(f, "bodies", "body_features")
      if names.is_empty() {
        raise Invalid("no bodies to remove")
      }
      for n in names {
        if self.find(n) is None {
          raise Unknown("body `\{n}`")
        }
      }
      self.bodies = self.bodies.filter(b => !names.contains(b.name))
    }
    "capture_position" => self.capture_step(f)
    "construction_plane" | "construction_axis" | "construction_point" =>
      return self.construction_step(f)
    kind => raise NotCovered("the feature type `\{kind}`")
  }
  Made
}

///|
fn vec_key(v : @values.Vec3) -> String {
  "\{bits(v.x)},\{bits(v.y)},\{bits(v.z)}"
}

///|
fn Primitive::key(self : Primitive) -> String {
  match self {
    Cylinder(b, a, r, h) => "\{vec_key(b)}|\{vec_key(a)}|\{bits(r)}|\{bits(h)}"
    Cone(b, a, r, t, h) =>
      "\{vec_key(b)}|\{vec_key(a)}|\{bits(r)}|\{bits(t)}|\{bits(h)}"
    Sphere(c, r) => "\{vec_key(c)}|\{bits(r)}"
    Torus(c, major, minor) => "\{vec_key(c)}|\{bits(major)}|\{bits(minor)}"
  }
}

///|
/// A feature with one tool that takes part with its participants.
fn Run::tool_step(
  self : Run,
  f : Feature,
  key : String,
  make : () -> Tool raise Failure,
) -> Unit raise Failure {
  guard self.keep(key, () => Tools([make()])) is Tools(tools) else { return }
  self.apply(
    f,
    key,
    tools,
    f.text("operation", "new_body"),
    f.names("participants"),
  )
}

///|
/// The bodies the tools of a feature with `targets` take part with.
fn Run::tool_targets(
  self : Run,
  f : Feature,
  operation : String,
) -> Array[String] raise Failure {
  if operation == "new_body" {
    return f.names("participants")
  }
  let targets = self.inputs(f, "targets", "target_features")
  if targets.is_empty() {
    f.names("participants")
  } else {
    targets
  }
}

///|
/// The bodies a feature names, by their names and by the features that made them
/// (`resolve_body_inputs`).
fn Run::inputs(
  self : Run,
  f : Feature,
  bodies : String,
  features : String,
) -> Array[String] raise Failure {
  let explicit = f.names(bodies)
  let ids = list_in(f.fields, features)
  if ids.is_empty() {
    return explicit
  }
  let out = []
  let start = self.notes.length()
  for name in explicit {
    if self.find(name) is None {
      self.notes.push("`\{name}` is missing and was skipped")
    } else if !out.contains(name) {
      out.push(name)
    }
  }
  for json in ids {
    guard whole(Some(json)) is Some(id) else {
      raise Invalid("damaged design: `\{features}` is not a list of features")
    }
    guard self.document.index.get(id) is Some(at) &&
      self.document.features.get(at) is Some(from) else {
      self.notes.push("feature `\{id}` no longer exists and was skipped")
      continue
    }
    if at >= self.at {
      raise Invalid(
        "feature `\{from.name}` must come before `\{f.name}` in the timeline",
      )
    }
    if from.suppressed {
      self.notes.push("`\{from.name}` is left out: the feature is suppressed")
      continue
    }
    let names = self.feature_bodies.get(id).unwrap_or([])
    if names.is_empty() {
      self.notes.push("`\{from.name}` currently has no bodies")
    }
    for name in names {
      if !out.contains(name) {
        out.push(name)
      }
    }
  }
  if out.is_empty() {
    raise Invalid(
      if self.notes.length() > start {
        "no input bodies remain: \{self.notes[start:].to_owned().join("; ")}"
      } else {
        "no input bodies remain"
      },
    )
  }
  out
}

///|
fn Run::sketch_step(self : Run, f : Feature) -> Outcome raise Failure {
  let at = match self.face_drawn_on(f) {
    Some(plane) => { plane, stored: false, left: false, loose: false, }
    None => self.plane(f, f.fields.get("plane"), 0)
  }
  guard self.sketch_index.get(f.id) is Some(i) else {
    raise Invalid("damaged design: the sketch is not whole")
  }
  let (places, lost) = self.wire_places(f, at.plane)
  let (sketch, trouble) = self.design.evaluated(i, places~) catch {
    Invalid(why) => raise Failure::Invalid(why)
  }
  if !lost.is_empty() {
    self.notes.push(
      "its 3D curves are drawn as they were saved: \{lost.join("; ")}",
    )
  }
  let solved = match self.sketches_before.get(f.id) {
    Some(Ok(old)) if old.given == sketch && old.name == f.name =>
      if old.plane == at.plane {
        old
      } else {
        { ..old, plane: at.plane, }
      }
    _ =>
      Solved::new(
        f.name,
        at.plane,
        sketch,
        trouble,
        links_in(f.fields.get("sketch")),
      )
  }
  let links = match f.fields.get("sketch") {
    Some(Object(sketch)) => list_in(sketch, "links")
    _ => []
  }
  let mut left = at.left
  // What outlines were taken from that can't be compared with them.
  let untold = []
  for link in links {
    guard link is Object(link) else { continue }
    match self.outline_now(f, solved, link) {
      AsSaved => ()
      Changed => left = true
      Untold =>
        if link.get("source") is Some(Object(source)) &&
          text_in(source, "body") is Some(name) &&
          !untold.contains(name) {
          untold.push(name)
        }
    }
  }
  let mut changed = false
  let mut over = []
  let leaning = at.stored ||
    !solved.links.is_empty() ||
    self.document.on_a_face(f.fields.get("plane"), 0)
  if leaning {
    over = self.leans_on(f)
    changed = self.saved_over.get(f.id) is Some(saved) && saved != over
  }
  let followed = if left || changed {
    self.follow(f, at, solved, changed)
  } else {
    None
  }
  if leaning && !self.saved_over.contains(f.id) {
    self.saved_over[f.id] = over
  }
  let solved = followed.unwrap_or(solved)
  self.sketches[f.id] = Ok(solved)
  if followed is None {
    if changed {
      self.stale[f.id] = "the bodies it was drawn on have changed since, and following them can't be rebuilt yet."
      self.notes.push(
        "it lies on a face or holds outlines of bodies that have changed since the design was opened; it is drawn as it was saved",
      )
    }
    if left {
      self.stale[f.id] = "what it was drawn on is not as it was saved, and following it can't be rebuilt yet."
      self.notes.push(
        "the face or outlines it was drawn on are not as they were saved; it is drawn as it was saved",
      )
    }
    if !left && !changed {
      for name in untold {
        self.notes.push(
          "its outline of `\{name}` is shown as it was saved: whether the body has changed since isn't checked here",
        )
      }
    }
  }
  if self.text_to_lay_out(f) {
    self.stale[f.id] = "its text follows a parameter, and laying it out again can't be rebuilt yet."
    self.notes.push("its text follows a parameter; it is drawn as it was saved")
  }
  if solved.trouble is Some(why) {
    self.notes.push(why)
  }
  if solved.incomplete {
    self.notes.push(
      "some profiles may be missing: a group of touching curves is cut into more than 50000 pieces",
    )
  }
  Sketch(plane=solved.plane, stored=at.stored)
}

///|
/// Whether a text in the sketch may have to be laid out again: its words follow a
/// parameter (the saved outlines may be of other words, or by older rules), or a size of it
/// is no longer what it was drawn with.
fn Run::text_to_lay_out(self : Run, f : Feature) -> Bool {
  guard f.fields.get("sketch") is Some(Object(sketch)) else { return false }
  list_in(sketch, "links").any(link => {
    guard link is Object(link) &&
      link.get("source") is Some(Object(source)) &&
      source.get("type") is Some(String("text")) &&
      field(source, "exprs") is Some(exprs) else {
      return false
    }
    guard exprs is Object(exprs) else { return true }
    exprs
    .iter()
    .any(entry => {
      let (name, e) = entry
      let (saved, kind) : (Json?, @expr.Kind) = match name {
        "height" => (source.get("height"), Length)
        "angle" => (source.get("angle"), Angle)
        "x" | "y" =>
          (
            match source.get("at") {
              Some(Array([x, y])) => Some(if name == "x" { x } else { y })
              _ => None
            },
            Length,
          )
        _ => (None, Length)
      }
      match (e, saved) {
        (Null, _) => false
        (String(e), Some(Number(saved, ..))) => {
          let now = self.document.val(e, kind) catch { _ => return true }
          (now - saved).abs() > 1.0e-9
        }
        _ => true
      }
    })
  })
}

///|
/// The bodies and sketches a sketch's plane and links name, with their revisions; every
/// body when the design doesn't say which.
fn Run::leans_on(self : Run, f : Feature) -> Array[(String, Int32)] {
  let bodies = Set([])
  let sketches = Set([])
  let look = (json : Json?) => {
    let left = []
    if json is Some(json) {
      left.push(json)
    }
    let mut named = false
    while left.pop() is Some(json) {
      match json {
        Array(items) => left.append(items)
        Object(fields) => {
          if fields.get("body") is Some(String(name)) {
            bodies.insert(name)
            named = true
          }
          if whole(fields.get("sketch")) is Some(id) {
            sketches.insert(id)
            named = true
          }
          left.append(fields.values().to_array())
        }
        _ => ()
      }
    }
    named
  }
  let links = match f.fields.get("sketch") {
    Some(Object(sketch)) => sketch.get("links")
    _ => None
  }
  let plane = f.fields.get("plane")
  let on_plane = look(plane)
  let on_links = look(links)
  let from_face = self.plane(f, plane, 0).stored catch { _ => true }
  let all = (from_face && !on_plane) ||
    (links is Some(Array([_, ..])) && !on_links)
  let out = []
  for b in self.bodies {
    if all || bodies.contains(b.name) {
      out.push((b.name, b.shape.revision))
    }
  }
  for id in sketches {
    if self.sketches.get(id) is Some(Ok(ss)) {
      out.push((id.to_string(), ss.revision))
    }
  }
  out
}

///|
/// The sketch a feature is drawn from, in the feature's own frame.
fn Run::profile_sketch(self : Run, f : Feature) -> Solved raise Failure {
  self.sketch_for(f, whole(f.fields.get("sketch")).unwrap_or(0))
}

///|
/// The sketch `id` as `f` sees it: through the frame it was made in, or with `live` where the
/// two components are now. With `own` it is as its own component has it. `bare`: one that isn't there
/// is told by its number, as the steps that place something do.
fn Run::sketch_for(
  self : Run,
  f : Feature,
  id : UInt64,
  live~ : Bool = false,
  own~ : Bool = false,
  bare~ : Bool = false,
) -> Solved raise Failure {
  let from = self.document.feature(id)
  let name = match from {
    Some(from) => from.name
    None => id.to_string()
  }
  let ss = match self.sketches.get(id) {
    Some(Ok(ss)) => ss
    Some(Err(NotCovered(what))) => raise NotCovered(what)
    Some(Err(e)) => raise Invalid("sketch `\{name}` failed: \{e.message()}")
    None => {
      if bare {
        raise Unknown("sketch \{id}")
      }
      let name = if from is Some(_) { "`\{name}`" } else { name }
      raise Unknown("sketch \{name} (it must come earlier in the timeline)")
    }
  }
  let owner = match from {
    Some(from) => from.component
    None => 0
  }
  if self.stale.get(id) is Some(why) {
    self.doubts.push(
      "\{f.name} is made from \{name}, which is as it was saved: \{why}",
    )
  }
  if own {
    return ss
  }
  let placement = if live {
    self.document.live_placement(f, owner)
  } else {
    self.document.profile_placement(f, owner)
  }
  match placement {
    Some(placement) => ss.placed(placement)
    None => ss
  }
}

///|
fn plane_key(plane : @values.Plane) -> String {
  "\{vec_key(plane.origin)}|\{vec_key(plane.x)}|\{vec_key(plane.y)}"
}

///|
/// The step to format 76: an extrude of a whole face takes the face as the sketch
/// outlines it. This package reads the saved pick, which names the same profiles.
fn Run::extrude_step(self : Run, f : Feature) -> Unit raise Failure {
  let operation = f.text("operation", "new_body")
  let ss = self.profile_sketch(f)
  let extent = Extent::read(f.fields.get("extent"), self.document.format)
  let end = self.end_face(f, extent, ss.plane)
  let (intervals, to_bodies) = match end {
    None => self.intervals(f, extent, ss.plane, operation)
    Some(end) =>
      // Its length is known with the profiles.
      ([], if extent.to_body_apart { [] } else { [self.bodies[end.body].name] })
  }
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let pick = Pick::read(Some(picked), 0)
  let notes = []
  let thin = match field(f.fields, "thin") {
    None => None
    Some(Object(fields)) => Some(self.thin_wall(fields, ss, pick, notes))
    Some(_) => raise Invalid("damaged design: `thin` is no wall")
  }
  let targets = self.tool_targets(f, operation)
  if operation == "join" && !targets.is_empty() {
    // The body it runs to joins too.
    for name in to_bodies {
      if !targets.contains(name) &&
        self.find(name) is Some(i) &&
        self.bodies[i].component == f.component {
        targets.push(name)
      }
    }
  }
  let end_key = match end {
    Some(end) =>
      "\{end.key}|\{field(f.fields, "extent").unwrap_or(Json::null()).stringify()}"
    None => ""
  }
  let key = [
    "extrude",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    picked.stringify(),
    end_key,
    ..intervals.map(i => i.key()),
    match thin {
      Some(t) => {
        let said = field(f.fields, "thin").map_or("", t => t.stringify())
        "\{said}:\{bits(t.inside)}:\{bits(t.outside)}"
      }
      None => ""
    },
  ].join("|")
  let regions = match thin {
    Some(thin) => thin.regions
    None => {
      let picks = select_profiles(ss, pick, notes)
      let merged = @regions.merge_regions(picks)
      if !merged.any(has_hairline_lobe) {
        merged
      } else {
        // The kernel fails on such an outline, and SolidCraft then takes the slivers beside
        // the profiles along (`with_slivers`). A new body it sometimes builds without them.
        let with_slivers = @regions.with_slivers_between(
          ss.profiles.map(p => p.region),
          picks,
        )
        let merged = @regions.merge_regions(with_slivers)
        if operation == "new_body" ||
          with_slivers.length() == picks.length() ||
          merged.any(has_hairline_lobe) {
          raise NotCovered(
            "an extrude of profiles that meet in hairline slivers",
          )
        }
        merged
      }
    }
  }
  let span = match end {
    Some(end) => Some(self.span_to(end, extent, regions, ss.plane))
    None => None
  }
  self.notes.append(notes)
  if thin is None {
    self.notes.append(
      crossing_loop_notes(
        ss,
        pick,
        f.name,
        if operation == "new_body" {
          "makes a body of"
        } else {
          "takes"
        },
      ),
    )
  }
  // What becomes of the tools of one region, where it takes two.
  let pairs = regions.mapi((k, _) => {
    match intervals {
      [{ beside: Some(_), .. }] => Some(BooleanKind::Join)
      [{ lean: Some(_), .. }] if thin is Some(t) && t.closed[k] => Some(Cut)
      _ => None
    }
  })
  guard self.keep(key, () => {
      let tools = []
      if end is Some(end) && span is Some((start, far)) {
        let interval = Interval::new(
          fmin(start, far),
          fmax(start, far),
          ByHeight,
        )
        for region in regions {
          tools.append(
            end.trim(
              extruded(ss, region, interval, thin?),
              ss.plane,
              start,
              far,
            ),
          )
        }
      }
      for interval in intervals {
        for k, region in regions {
          if thin is Some(thin) && pairs[k] is Some(Cut) {
            let (wall, inner) = closed_wall(ss, region, interval, thin)
            tools.push(wall)
            tools.push(inner)
            continue
          }
          tools.push(extruded(ss, region, interval, thin?))
          if interval.beside is Some(other) {
            tools.push(extruded(ss, region, other))
          }
        }
      }
      Tools(tools)
    })
    is Tools(tools) else {
    return
  }
  if operation == "new_body" &&
    f.text("touching", "separate") == "one_body" &&
    self.document.format >= 96 &&
    intervals.length() * regions.length() > 1 {
    raise NotCovered("an extrude that joins its profiles into one body")
  }
  if intervals is [interval] && pairs.any(p => p is Some(_)) {
    let swapped = interval.sides_swapped(ss.plane.normal())
    let ready = self.paired(f, key, tools, pairs, swapped)
    self.apply_ready(f, ready, operation, targets, ready.map(_ => None))
    return
  }
  self.apply(f, key, tools, operation, targets)
}

///|
fn Run::transfer_step(self : Run, f : Feature) -> Unit raise Failure {
  guard Transfer::read(f) is Some(transfer) &&
    !transfer.bodies.is_empty() &&
    transfer.bodies.length() <= 1000 &&
    count_distinct(transfer.bodies) == transfer.bodies.length() &&
    transfer.transform.is_placement() else {
    raise Invalid("invalid body transfer boundary")
  }
  let at = []
  for name in transfer.bodies {
    guard self.find(name) is Some(i) else {
      raise Unknown("transferred body `\{name}`")
    }
    if self.bodies[i].component != transfer.from {
      raise Invalid(
        "body `\{name}` no longer belongs to transfer source component \{transfer.from}",
      )
    }
    at.push(i)
  }
  let still = transfer.transform.is_identity()
  let shapes = at.map(i => {
    let shape = self.bodies[i].shape
    if still {
      shape
    } else {
      self.moved(f, shape, transfer.transform, "", shape.faces)
    }
  })
  for k, i in at {
    let body = self.bodies[i]
    self.bodies[i] = {
      ..body,
      component: transfer.to,
      shape: shapes[k],
      prism: if still {
        body.prism
      } else {
        None
      },
      changed: if still {
        body.changed
      } else {
        [..body.changed, self.at]
      },
    }
    if !still {
      self.move_threads(i, transfer.transform)
    }
    self.touch(body.name)
  }
}

///|
/// `shape` moved, with other names for its faces.
fn Run::moved(
  self : Run,
  f : Feature,
  shape : Shape,
  by : Placement,
  naming : String,
  names : Array[FaceName],
) -> Shape raise Failure {
  self.one("move|\{f.id}|\{shape.revision}|\{by.key()}|\{naming}", () => {
    ..shape.carried(by, names),
    metal: self.moved_metal(f, shape, by, names),
  })
}

///|
fn Run::move_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = self.inputs(f, "bodies", "body_features")
  let fields = f.fields
  let t = self.triple(fields.get("translate"), Length)
  let angle = match field(fields, "angle") {
    Some(_) => self.value_of(fields, "angle", Angle)
    None => 0.0
  }
  let axis = match field(fields, "rotate_axis") {
    None => @values.vec3_z
    json => self.triple(json, Unitless)
  }
  let origin = match field(fields, "origin") {
    None => @values.vec3_zero
    json => self.point(json)
  }
  let { origin, dir: axis, } : Line = if field(fields, "rotate_about")
    is Some(_) {
    self.turn_line(f, names, { origin, dir: axis, })
  } else {
    { origin, dir: axis, }
  }
  if !(t.is_finite() && origin.is_finite() && @values.is_finite(angle)) {
    raise Kernel("non-finite transform")
  }
  if angle.abs() > 1.0e-12 && axis.normalized() is None {
    raise Kernel("rotation axis")
  }
  // The kernel turns by nothing for a smaller angle about any axis.
  let axis = if angle.abs() > 1.0e-12 { axis } else { @values.vec3_z }
  let motion = Placement::rigid(t, origin, axis, angle)
  let copy = is_on(fields, "copy")
  let frames = list_in(fields, "copy_frames")
  let motions = if frames.is_empty() {
    // A copy goes into the step's component.
    if copy &&
      names.any(n => {
        self.find(n) is Some(i) && self.bodies[i].component != f.component
      }) {
      raise NotCovered("a copy of a body in another component")
    }
    names.map(_ => motion)
  } else {
    // The frame each body stood in, seen from the step's component.
    if !list_in(fields, "body_features").is_empty() {
      raise NotCovered("copies of bodies picked by their steps")
    }
    let read = frames.filter_map(Placement::read)
    if !copy ||
      frames.length() != names.length() ||
      !(read.length() == frames.length() && read.all(m => m.is_placement())) {
      raise Invalid("invalid Move copy placements")
    }
    read.map(frame => {
      if frame.is_identity() {
        motion
      } else {
        frame.times(motion)
      }
    })
  }
  self.each_moved(f, names, motions, copy)
  if !copy {
    self.moves.push((self.at, motion, names))
    self.carry_constructs(f, names, motion)
  }
}

///|
/// Moves each of the bodies `names`, or adds a copy of each there.
fn Run::each_moved(
  self : Run,
  f : Feature,
  names : Array[String],
  motions : Array[Placement],
  copy : Bool,
) -> Unit raise Failure {
  let at = names.map(n => {
    match self.find(n) {
      Some(i) => i
      None => raise Failure::Unknown("body `\{n}`")
    }
  })
  if count_distinct(names) != names.length() && !copy {
    raise NotCovered("a body moved twice in one step")
  }
  let shapes = at.mapi((k, i) => {
    let body = self.bodies[i]
    let faces = body.shape.faces
    if copy {
      body.shape
    } else {
      self.moved(
        f,
        body.shape,
        motions[k],
        self.naming_key(body.name),
        self.names_in(body.name, faces),
      )
    }
  })
  for k, i in at {
    if copy {
      let body = self.bodies[i]
      let base = match f.body_names.get(k) {
        Some(n) if !n.trim().is_empty() => n
        _ => body.name
      }
      self.add_copy(f, body, self.unique_name(base), motions[k], 1, f.component)
    } else {
      self.carries.push((self.at, self.bodies[i].name, motions[k]))
      self.change(i, shapes[k])
      if f.kind != "scale" {
        self.move_threads(i, motions[k])
      }
    }
  }
}

///|
/// Adds the `instance`th copy of `body`, moved.
fn Run::add_copy(
  self : Run,
  f : Feature,
  body : Body,
  name : String,
  motion : Placement,
  instance : Int32,
  component : UInt64,
) -> Unit raise Failure {
  let shape = self.moved(
    f,
    body.shape,
    motion,
    "\{instance}\{self.naming_key(name)}",
    self.names_in(name, copied_names(body.shape.faces, f.id, instance)),
  )
  self.add(
    f,
    name,
    shape,
    component~,
    not_final=body.missing(),
    sheet=body.sheet,
    file_look=body.file_look.map(look => {
      look.copied(body.shape.faces, shape.faces)
    }),
  )
  self.copy_threads(f, body, name, motion)
}

///|
fn Run::scale_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = self.inputs(f, "bodies", "body_features")
  let k = match field(f.fields, "factors") {
    None => {
      let x = self.value_of(f.fields, "factor", Unitless)
      @values.vec3(x, x, x)
    }
    json => self.triple(json, Unitless)
  }
  if ![k.x, k.y, k.z].all(x => @values.is_finite(x) && x > 1.0e-9 && x < 1.0e6) {
    raise Invalid("scale factors must be positive")
  }
  let o = match (self.scale_about(f, names), field(f.fields, "origin")) {
    (Some(p), _) => p
    (None, None) => @values.vec3_zero
    (None, json) => self.triple(json, Length)
  }
  if !o.is_finite() {
    raise Invalid("the point to scale about is not finite")
  }
  let m : Placement = {
    columns: [
      [k.x, 0.0, 0.0, 0.0],
      [0.0, k.y, 0.0, 0.0],
      [0.0, 0.0, k.z, 0.0],
      [o.x * (1.0 - k.x), o.y * (1.0 - k.y), o.z * (1.0 - k.z), 1.0],
    ],
  }
  self.each_moved(f, names, names.map(_ => m), false)
  self.drop_scaled(names, o, k)
}

///|
/// The most copies one pattern makes, the original included.
const MAX_INSTANCES : Int32 = 10000

///|
fn Run::count_in(
  self : Run,
  fields : Map[String, Json],
  name : String,
) -> Int32 raise Failure {
  guard fields.get(name) is Some(String(e)) else {
    raise Invalid("the pattern's count is missing")
  }
  let n = @expr.eval_count(e, self.document.values) catch {
    why => raise Expression(why.message())
  }
  if !(n >= 1.0 && n <= MAX_INSTANCES.to_double()) {
    raise Invalid("pattern count must be 1…\{MAX_INSTANCES}")
  }
  n.to_int()
}

///|
/// How far slot `i` of a pattern lies from the original, in steps
/// (`PatternAlignment::multiplier`).
fn slot_steps(i : Int32, alignment : String, reversed : Bool) -> Double {
  let value = match alignment {
    "left" => -i.to_double()
    "center" =>
      if i % 2 == 0 {
        -(i / 2).to_double()
      } else {
        ((i + 1) / 2).to_double()
      }
    _ => i.to_double()
  }
  if reversed {
    -value
  } else {
    value
  }
}

///|
/// The places of a pattern's copies, the original left out; `None` for a copy the pattern
/// leaves out, which keeps its number (`pattern_slots`).
fn Run::pattern_slots(
  self : Run,
  f : Feature,
  p : Map[String, Json],
) -> Array[Placement?] raise Failure {
  if !list_in(p, "skip_members").is_empty() {
    raise NotCovered("a pattern with parts of its copies left out")
  }
  let (places, columns) = self.pattern_layout(f, p)
  let skip = list_in(p, "skip")
  if skip.is_empty() {
    return places.map(place => Some(place))
  }
  // A copy is told by its row and its place in the row.
  let left : Set[Int32] = Set([])
  let mut outside = 0
  for one in skip {
    guard one is Array([Array([owner, i, j])]) &&
      whole_number(Some(owner)) == Some(0) &&
      whole_number(Some(i)) is Some(i) &&
      whole_number(Some(j)) is Some(j) else {
      raise NotCovered("a pattern with copies of copies left out")
    }
    if i >= 0 &&
      j >= 0 &&
      j < columns &&
      i <= places.length() / columns &&
      (i > 0 || j > 0) &&
      i * columns + j <= places.length() {
      left.insert(i * columns + j - 1)
    } else {
      outside += 1
    }
  }
  if outside > 0 {
    self.notes.push(
      "\{outside} saved \{if outside == 1 { "exclusion is" } else { "exclusions are" }} outside the current pattern.",
    )
  }
  places.mapi((k, place) => if left.contains(k) { None } else { Some(place) })
}

///|
/// Whether a rectangular pattern has all its second direction needs; else it is left out.
fn second_row(p : Map[String, Json]) -> Bool {
  let has = (name : String) => field(p, name) is Some(_)
  has("dir2") &&
  (match p.get("distance2") {
    Some(String("count_extent")) => has("count2") && has("extent2")
    Some(String("spacing_extent")) => has("spacing2") && has("extent2")
    Some(String("count_list")) =>
      has("count2") && !list_in(p, "spacing_list2").is_empty()
    None | Some(Null) | Some(String("count_spacing")) =>
      has("count2") && has("spacing2")
    // A row measured another way is refused where it is laid out.
    _ => true
  })
}

///|
/// How far each of one direction's places lies from the original, which is the first
/// (`pattern_row` and `PatternRow::offsets`). `n` is 1 or 2.
fn Run::row_offsets(
  self : Run,
  p : Map[String, Json],
  n : Int32,
) -> Array[Double] raise Failure {
  let alignment = match p.get(if n == 1 { "alignment" } else { "alignment2" }) {
    Some(String(s)) => s
    _ => "right"
  }
  let reversed = is_on(p, if n == 1 { "reversed" } else { "reversed2" })
  let turns = (i : Int32) => slot_steps(i, alignment, reversed)
  let positive = (name : String) => {
    let v = self.value_of(p, "\{name}\{n}", Length)
    if !@values.is_finite(v) || v <= 0.0 || v >= 1.0e9 {
      raise Failure::Invalid("the pattern's \{name} must be greater than zero")
    }
    v
  }
  let even = (count : Int32, step : Double) => {
    Array::makei(count, i => step * turns(i))
  }
  let distance = match p.get("distance\{n}") {
    None | Some(Null) => "count_spacing"
    Some(String(s)) => s
    Some(_) => ""
  }
  match distance {
    "count_spacing" => {
      let count = self.count_in(p, "count\{n}")
      even(count, self.value_of(p, "spacing\{n}", Length))
    }
    "count_extent" => {
      let count = self.count_in(p, "count\{n}")
      let extent = positive("extent")
      even(
        count,
        if count > 1 {
          extent / (count - 1).to_double()
        } else {
          0.0
        },
      )
    }
    "spacing_extent" => {
      let step = positive("spacing")
      let extent = positive("extent")
      let centred = alignment == "center"
      // How far the copies reach on each side they go to.
      let reach = if centred { extent / 2.0 } else { extent }
      // Float noise such as 0.1 + 0.2 must not lose the copy at the extent's end.
      let tol = 1.0e-9 * fmax(extent, 1.0)
      if step > reach + tol {
        let what = if centred { "half its extent" } else { "its extent" }
        raise Invalid(
          "the pattern's spacing (\{step} mm) is longer than \{what} (\{extent} mm)",
        )
      }
      let sides = if centred { 2 } else { 1 }
      let fit = ((reach + tol) / step).floor()
      if !@values.is_finite(fit) ||
        fit * sides.to_double() >= MAX_INSTANCES.to_double() {
        raise Invalid("pattern count must be 1…\{MAX_INSTANCES}")
      }
      let gaps = fit.to_int() * sides
      if !(is_on(p, "copy_at_end\{n}") && reach - fit * step > tol) {
        return even(gaps + 1, step)
      }
      // The last copy lies at the extent's end; centred, the outermost on each side do.
      let count = gaps + 1 + sides
      let out = even(count, step)
      if centred {
        let mut outer = 0.0
        for i in 0..<count {
          outer = fmax(outer, turns(i).abs())
        }
        out.mapi((i, at) => {
          let m = turns(i)
          if outer > 0.0 && m.abs() == outer {
            if m < 0.0 {
              -(extent / 2.0)
            } else {
              extent / 2.0
            }
          } else {
            at
          }
        })
      } else {
        let last = count - 1
        let mut lo = 0.0
        let mut hi = 0.0
        for i, at in out {
          if i < last {
            lo = fmin(lo, at)
            hi = fmax(hi, at)
          }
        }
        out.mapi((i, at) => {
          if i != last {
            at
          } else if turns(last) >= 0.0 {
            lo + extent
          } else {
            hi - extent
          }
        })
      }
    }
    "count_list" => {
      let count = self.count_in(p, "count\{n}")
      let list = list_in(p, "spacing_list\{n}")
      if list.is_empty() {
        raise Invalid("the pattern's spacing list is missing")
      }
      if list.length() > MAX_INSTANCES {
        raise Invalid(
          "the pattern's spacing list may have at most \{MAX_INSTANCES} spacings",
        )
      }
      let gaps = list.mapi((i, e) => {
        let v = self.value_of({ "gap": e }, "gap", Length)
        if !@values.is_finite(v) || v <= 0.0 || v >= 1.0e9 {
          raise Failure::Invalid(
            "the pattern's spacing list: spacing \{i + 1} must be greater than zero",
          )
        }
        v
      })
      // Out from the original on each side the copies go to, the list's gaps in turn.
      let reach = [0.0]
      let mut far = 0.0
      for i in 0..<(count - 1) {
        far += gaps.get(i % gaps.length()).unwrap_or(0.0)
        reach.push(far)
      }
      Array::makei(count, i => {
        let m = turns(i)
        let at = reach.get(m.abs().to_int()).unwrap_or(0.0)
        if m < 0.0 {
          -at
        } else {
          at
        }
      })
    }
    _ => raise NotCovered("a pattern spaced over its whole length")
  }
}

///|
fn Run::pattern_places(
  self : Run,
  f : Feature,
  p : Map[String, Json],
) -> Array[Placement] raise Failure {
  self.pattern_layout(f, p).0
}

///|
/// The axis a circular pattern turns about: a point on it and its direction.
fn Run::pattern_axis(
  self : Run,
  f : Feature,
  p : Map[String, Json],
) -> (@values.Vec3, @values.Vec3) raise Failure {
  if field(p, "axis_ref") is Some(_) {
    let line = self.model_axis(f, p.get("axis_ref"))
    return (line.origin, line.dir)
  }
  if field(p, "axis_feature") is Some(_) {
    let line = self.construction_axis(
      f,
      whole(p.get("axis_feature")).unwrap_or(0),
    )
    return (line.origin, line.dir)
  }
  let origin = self.triple(p.get("origin"), Length)
  if ![origin.x, origin.y, origin.z].all(c => {
      @values.is_finite(c) && c.abs() < 1.0e9
    }) {
    raise Invalid("the pattern's axis origin is out of range")
  }
  (origin, self.triple(p.get("axis"), Unitless))
}

///|
/// The places of a pattern's copies, the original left out (`pattern_transforms`),
/// and how many there are in a row across.
fn Run::pattern_layout(
  self : Run,
  f : Feature,
  p : Map[String, Json],
) -> (Array[Placement], Int32) raise Failure {
  let text = (name : String, other : String) => {
    match p.get(name) {
      Some(String(s)) => s
      _ => other
    }
  }
  match text("type", "") {
    "circular" => {
      let (origin, axis) = self.pattern_axis(f, p)
      let n = self.count_in(p, "count")
      let total = self.value_of(p, "angle", Angle)
      let full = (total.abs() - @values.TAU).abs() < 1.0e-9
      let step = if full {
        total / n.to_double()
      } else if n > 1 {
        total / (n - 1).to_double()
      } else {
        0.0
      }
      let out = []
      for i in 1..<n {
        let turns = slot_steps(
          i,
          text("alignment", "right"),
          is_on(p, "reversed"),
        )
        out.push(
          Placement::rigid(@values.vec3_zero, origin, axis, step * turns),
        )
      }
      (out, 1)
    }
    "rectangular" => {
      let row = (n : Int32) => {
        guard self.triple(p.get("dir\{n}"), Unitless).normalized() is Some(d) else {
          raise Failure::Invalid(
            "the \{if n == 1 { "first" } else { "second" }} pattern direction must be non-zero and finite",
          )
        }
        self.row_offsets(p, n).map(at => d.scale(at))
      }
      if field(p, "reference1") is Some(_) || field(p, "reference2") is Some(_) {
        raise NotCovered("a pattern up to an object")
      }
      let first = row(1)
      let second = if second_row(p) { row(2) } else { [@values.vec3_zero] }
      if first.length() * second.length() > MAX_INSTANCES {
        raise Invalid("too many pattern instances")
      }
      let out = []
      for i, a in first {
        for j, b in second {
          if i != 0 || j != 0 {
            out.push(Placement::translation(a + b))
          }
        }
      }
      (out, second.length())
    }
    "path" =>
      if self.document.is_component_pattern(f) {
        raise NotCovered("a pattern of components along a path")
      } else {
        (self.path_places(f, p), 1)
      }
    kind => raise NotCovered("a pattern of type `\{kind}`")
  }
}

///|
/// Where the names a pattern stores have that of copy `k` of source `s`: they are kept source by
/// source, as many for each as it had copies then; those of older designs, and a number that
/// doesn't split so, as the copies are made (`pattern_name_slot`).
fn copy_name_slot(
  f : Feature,
  sources : Int32,
  copies : Int32,
  s : Int32,
  k : Int32,
) -> Int32? {
  let stored = f.body_names.length()
  if !is_on(f.fields, "pattern_names_in_order") &&
    sources > 1 &&
    stored > 0 &&
    stored % sources == 0 {
    let per = stored / sources
    return if k < per { Some(s * per + k) } else { None }
  }
  Some(s * copies + k)
}

///|
fn Run::pattern_step(self : Run, f : Feature) -> Unit raise Failure {
  if self.document.is_component_pattern(f) {
    if is_on(f.fields, "join") {
      raise Invalid(
        "`join` joins bodies: a pattern of components places occurrences, which are not joined",
      )
    }
    if field(f.fields, "body_name_template") is Some(_) {
      raise Invalid(
        "body_name_template requires separate body copies (join: false)",
      )
    }
    guard f.fields.get("pattern") is Some(Object(p)) else {
      raise Invalid("damaged design: the pattern is not whole")
    }
    if !list_in(p, "skip").is_empty() || !list_in(p, "skip_members").is_empty() {
      raise NotCovered("a pattern of components with copies left out")
    }
    // The copies are placed once every step is done.
    ignore(self.pattern_places(f, p))
    return
  }
  if !list_in(f.fields, "faces").is_empty() {
    raise NotCovered("a pattern of faces")
  }
  let bodies = f.names("bodies")
  let joins = is_on(f.fields, "join")
  if field(f.fields, "body_name_template") is Some(_) {
    if joins {
      raise Invalid(
        "body_name_template requires separate body copies (join: false)",
      )
    }
  }
  guard f.fields.get("pattern") is Some(Object(p)) else {
    raise Invalid("damaged design: the pattern is not whole")
  }
  let places = self.pattern_slots(f, p)
  let had = self.bodies.map(b => (b.name, b.feature))
  if bodies.is_empty() {
    let given = self.template_names(f, places.length())
    let copying = self.feature_copies(f, places)
    if given is Some(given) {
      self.rename_copies(f, given, copying)
    }
  } else {
    self.copies(f, bodies, places)
  }
  if joins {
    // The bodies copied, or those the copied features made, and then the copies.
    let ids = if bodies.is_empty() { self.document.seeds(f) } else { [] }
    let seeds = self.document.seed_bodies(ids)
    let group = []
    for one in had {
      if bodies.contains(one.0) || ids.contains(one.1) || seeds.contains(one.0) {
        group.push(one.0)
      }
    }
    for body in self.bodies {
      if body.feature == f.id {
        group.push(body.name)
      }
    }
    self.join_copies(f, group)
  }
}

///|
/// Names the bodies that copies of features made by the pattern's template, `given` for the
/// first body of each copy.
fn Run::rename_copies(
  self : Run,
  f : Feature,
  given : Array[String],
  copying : Copying,
) -> Unit raise Failure {
  let copies = self.document
    .seeds(f)
    .any(id => {
      self.document.feature(id) is Some(g) && g.kind is ("pattern" | "mirror")
    })
  let renamed : Map[String, String] = Map([])
  let used = Set([])
  for _, made in copying.made {
    for one in made {
      let (instance, name) = one
      guard !copies &&
        !used.contains(instance) &&
        given.get(instance - 1) is Some(new) else {
        raise NotCovered("a name template for copies of several bodies")
      }
      used.insert(instance)
      renamed[name] = new
    }
  }
  if self.depth >= MAX_NAMED_DEPTH ||
    self.bodies.any(b => b.feature == f.id && !renamed.contains(b.name)) {
    raise NotCovered("a name template for copies of several bodies")
  }
  for i, body in self.bodies {
    if body.feature == f.id && renamed.get(body.name) is Some(name) {
      self.bodies[i] = { ..body, name, }
    }
  }
  self.touched = self.touched.map(name => renamed.get(name).unwrap_or(name))
}

///|
/// Joins these bodies into the first of them (`join_pattern_copies`): one union, whose faces
/// are named by what they were on all the bodies.
fn Run::join_copies(
  self : Run,
  f : Feature,
  group : Array[String],
) -> Unit raise Failure {
  guard group is [kept, .. others] && !others.is_empty() else { return }
  let found = group.map(name => {
    match self.find(name) {
      Some(i) => i
      None => raise Failure::Unknown("body `\{name}`")
    }
  })
  let at = found[0]
  let shapes = []
  for i in found {
    let body = self.bodies[i]
    if body.sheet || body.is_surface() {
      raise NotCovered("joined copies of a surface")
    }
    if body.shape.brep is None {
      if body.is_mesh() {
        raise Failure::Invalid(
          "joining the pattern's copies: invalid input: a union \{NEEDS_SOLID}",
        )
      }
      raise NotCovered("a body this step works on")
    }
    for why in body.missing() {
      if !self.doubts.contains(why) {
        self.doubts.push(why)
      }
    }
    shapes.push(body.shape)
  }
  let threads = found.map(i => self.bodies[i].threads).flatten()
  let doubt = found
    .iter()
    .find_first(i => self.bodies[i].threads_doubt is Some(_))
    .bind(i => self.bodies[i].threads_doubt)
  let key = "joined|\{f.id}|\{shapes.map(s => s.revision.to_string()).join(",")}\{self.naming_key(kept)}"
  let shape = self.one(key, () => {
    guard shapes[0].brep is Some(start) else { return nothing }
    let mut brep = start
    let mut origins = start.faces.mapi((i, _) => [(0, i)])
    for k in 1..<shapes.length() {
      guard shapes[k].brep is Some(tool) else { return nothing }
      guard boolean_brep(brep, tool, Join) is Some((made, from)) else {
        raise Failure::Kernel("join produced nothing")
      }
      let before = origins
      origins = from.map(list => {
        let all = []
        for one in list {
          let own = if one.0 == 0 {
            before.get(one.1).unwrap_or([])
          } else {
            [(k, one.1)]
          }
          for origin in own {
            if !all.contains(origin) {
              all.push(origin)
            }
          }
        }
        all
      })
      brep = made
    }
    let made = brep
    let names = derived_names(
      origins,
      shapes.map(s => s.faces),
      adjacent_faces(made),
      () => face_middles(made),
      self.document.format >= 29,
      f.id,
    )
    Shape::new(Some(made), self.names_in(kept, names))
  })
  if shape.brep is None {
    raise Kernel("join produced nothing")
  }
  self.bodies = self.bodies.filter(b => !others.contains(b.name))
  self.touched = self.touched.filter(name => !others.contains(name))
  guard shape.brep is Some(brep) &&
    material_regions(brep) > 1 &&
    self.find(kept) is Some(at) else {
    self.change(at, shape)
    self.share_threads(threads, doubt, [kept])
    return
  }
  // Each piece that touches none of the others stays a body of its own, in the pattern's component,
  // though the shapes are in the first body's.
  let lumps = @boolean.lumps(brep) catch {
    _ => raise NotCovered("joined copies that stay apart")
  }
  let members : Array[(String, Int32)] = []
  for k, lump in lumps {
    let piece = self.one("piece|\{shape.revision}|\{k}", () => {
      let faces = []
      for i in lump.faces {
        guard shape.faces.get(i) is Some(name) else {
          raise Failure::NotCovered("joined copies that stay apart")
        }
        faces.push(name)
      }
      Shape::new(Some(lump.brep), faces)
    })
    if k == 0 {
      members.push((kept, piece.revision))
      self.change(at, piece)
    } else {
      let name = match f.body_names.get(self.extra) {
        Some(n) if !n.trim().is_empty() => self.unique_name(n)
        _ => self.unique_name(kept)
      }
      self.extra += 1
      members.push((name, piece.revision))
      self.add(f, name, piece)
    }
  }
  self.share_threads(threads, doubt, members.map(m => m.0))
  self.families.push({ members, cut: false, })
}

///|
/// The names a pattern's template gives its copies, `None` when it has none.
fn Run::template_names(
  self : Run,
  f : Feature,
  count : Int32,
) -> Array[String]? raise Failure {
  guard field(f.fields, "body_name_template") is Some(json) else { return None }
  guard json is String(template) && !template.trim().is_empty() else {
    raise Invalid("body_name_template must be a nonempty string")
  }
  if count > 1 && !template.contains("{i}") {
    raise Invalid(
      "body_name_template must contain {i} when creating more than one copy",
    )
  }
  let start = match field(f.fields, "body_name_start") {
    None => 1UL
    Some(json) => {
      guard whole(Some(json)) is Some(n) &&
        n <= 0xFFFFFFFFFFFFFFFFUL - count.to_uint64() else {
        raise Invalid("body_name_start index overflow")
      }
      n
    }
  }
  let taken = Set::from_array(self.bodies.map(b => b.name))
  let out = []
  for k in 0..<count {
    let i = start + k.to_uint64()
    let name = template
      .replace_all(old="{i}", new=i.to_string())
      .replace_all(old="{j}", new="1")
      .trim()
      .to_owned()
    if taken.contains(name) {
      raise Invalid("Body name `\{name}` is already in use")
    }
    taken.insert(name)
    out.push(name)
  }
  Some(out)
}

///|
/// The name of the copy in `slot`, of a body named `source` (`pattern_copy_name`).
fn Run::copy_name(
  self : Run,
  f : Feature,
  slot : Int32?,
  source : String,
) -> String {
  if slot.bind(k => f.body_names.get(k)) is Some(n) && !n.trim().is_empty() {
    return self.unique_name(n)
  }
  let base = if source.trim().is_empty() {
    "Body"
  } else {
    source.trim().to_owned()
  }
  match highest_copy(f, base) {
    Some(h) => first_free(self.names(), "\{base} (\{h + 1})", base, h + 2)
    None => self.unique_name(base)
  }
}

///|
/// The highest number among the feature's stored names that number copies after `base`.
fn highest_copy(f : Feature, base : String) -> Int32? {
  let mut highest = None
  for n in f.body_names {
    if n.trim().strip_prefix("\{base} (") is Some(rest) &&
      rest.strip_suffix(")") is Some(digits) &&
      all_digits(digits) {
      let v = @string.parse_int(digits) catch { _ => continue }
      if !(highest is Some(h) && h >= v) {
        highest = Some(v)
      }
    }
  }
  highest
}

///|
/// A copy of each of `bodies` in each of `places`, given in the feature's frame. A copy left
/// out keeps its name to itself while the others are named.
fn Run::copies(
  self : Run,
  f : Feature,
  bodies : Array[String],
  places : Array[Placement?],
) -> Unit raise Failure {
  let sources = self.copied(f, bodies)
  let given = self.template_names(f, bodies.length() * places.length())
  let left_out : Set[String] = Set([])
  for s, source in sources {
    for k, place in places {
      // The stored name of this copy, else the next number after its source's.
      let name = match given.bind(names => names.get(s * places.length() + k)) {
        Some(name) => name
        None =>
          self.copy_name(
            f,
            copy_name_slot(f, bodies.length(), places.length(), s, k),
            bodies[s],
          )
      }
      guard source is Some(source) else { continue }
      guard place is Some(place) else {
        left_out.insert(name)
        self.bodies.push({ ..source.body, name, shape: nothing, })
        continue
      }
      self.add_copy(
        f,
        source.body,
        name,
        source.motion(place),
        k + 1,
        source.component,
      )
    }
  }
  if !left_out.is_empty() {
    self.bodies = self.bodies.filter(b => !left_out.contains(b.name))
  }
}

///|
fn Run::mirror_step(self : Run, f : Feature) -> Unit raise Failure {
  let bodies = f.names("bodies")
  if bodies.is_empty() {
    let at = self.plane(f, f.fields.get("plane"), 0, any_frame=true)
    ignore(self.feature_copies(f, [Some(Placement::reflection(at.plane))]))
    return
  }
  let at = self.plane(f, f.fields.get("plane"), 0, any_frame=true)
  let mirrored = Placement::reflection(at.plane)
  if !is_on(f.fields, "combine") {
    self.copies(f, bodies, [Some(mirrored)])
    return
  }
  // Each copy into the body it is of, one after the other where it is there twice.
  let join = (k : Int32) => {
    guard self.copied(f, bodies, mine=true).get(k) is Some(Some(source)) else {
      return []
    }
    let name = self.copy_name(f, Some(k), bodies[k])
    self.add_copy(
      f,
      source.body,
      name,
      source.motion(mirrored),
      1,
      source.component,
    )
    [bodies[k], name]
  }
  if set_of(bodies).length() == bodies.length() {
    let groups = Array::makei(bodies.length(), join)
    for group in groups {
      self.join_copies(f, group)
    }
  } else {
    for k in 0..<bodies.length() {
      self.join_copies(f, join(k))
      self.merge_threads(bodies[k])
    }
  }
}

///|
fn Run::combine_step(self : Run, f : Feature) -> Unit raise Failure {
  let target = f.text("target", "")
  let names = self.inputs(f, "tools", "tool_features")
  if names.contains(target) {
    raise Invalid("a body cannot be combined with itself")
  }
  let clearance = self.clearance(f, f.text("operation", "join"))
  if field(f.fields, "placement") is Some(_) {
    raise NotCovered("a combine that moves its tool")
  }
  guard self.find(target) is Some(at) else { raise Unknown("body `\{target}`") }
  if !is_on(f.fields, "keep_tools") {
    for name in f.names("tools") {
      if self.find(name) is Some(i) &&
        self.bodies[i].component != self.bodies[at].component &&
        self.document.occurrences
        .iter()
        .filter(o => o.component == self.bodies[i].component)
        .count() >
        1 {
        raise Invalid(
          "`\{name}` is placed more than once, and combining it would remove all of its placements: keep the tools",
        )
      }
    }
  }
  // A tool whose feature is suppressed is left out.
  let made_off = (name : String) => {
    self.document.features
    .iter()
    .take(self.at)
    .any(g => g.suppressed && g.body_names.iter().any(n => n.trim() == name))
  }
  let there = names.filter(name => {
    let out = self.find(name) is None &&
      self.shown_as(name) is None &&
      made_off(name)
    if out {
      self.notes.push(
        "`\{name}` is left out: the feature that makes it is suppressed",
      )
    }
    !out
  })
  if there.is_empty() && !names.is_empty() {
    return
  }
  let names = there
  let into = self.world(self.bodies[at])
  let operation = match f.text("operation", "join") {
    "new_body" => "join"
    other => other
  }
  let kind = match operation {
    "join" => BooleanKind::Join
    "cut" => Cut
    "intersect" => Intersect
    other => raise NotCovered("the operation `\{other}`")
  }
  // Tools that are further placements: the original finds no body of that name when it names
  // their faces, so they count as made here.
  let elsewhere : Array[String] = []
  let tools = names.map(name => {
    let (tool, world) = match self.find(name) {
      Some(i) => (self.bodies[i], self.world(self.bodies[i]))
      None => {
        guard self.shown_as(name) is Some((tool, world)) else {
          raise Failure::Unknown("body `\{name}`")
        }
        elsewhere.push(name)
        if !is_on(f.fields, "keep_tools") {
          self.notes.push(
            "`\{name}` is kept: it is a placement of `\{tool.name}`, whose other placements show it",
          )
        }
        (tool, world)
      }
    }
    if tool.is_mesh() || self.bodies[at].is_mesh() {
      raise Failure::Invalid("invalid input: a boolean \{NEEDS_SOLID}")
    }
    if tool.shape.metal is Some(m) && m.sheet.is_crossed() {
      raise Failure::NotCovered("combining sheet metal that runs into itself")
    }
    if world == into {
      return (tool, tool.shape)
    }
    guard into.inverse() is Some(inverse) else {
      raise Invalid("`\{target}` is placed where it cannot be combined")
    }
    (tool, tool.shape.at(inverse.times(world)))
  })
  let tools = match clearance {
    None => tools
    Some(by) => {
      let picked = by.picked(tools.map(t => t.1))
      tools.mapi((k, t) => {
        let (tool, shape) = t
        let faces = if by.faces.is_empty() {
          Array::makei(shape.faces.length(), i => i)
        } else {
          picked[k]
        }
        if faces.is_empty() {
          t
        } else {
          (tool, self.grown(f, shape, faces, by))
        }
      })
    }
  }
  let mut shape = self.bodies[at].shape
  let mut left = true
  let mut own = shape.faces.map(_ => true)
  let mut took = false
  let operands = tools.mapi((k, one) => {
    let (tool, tool_shape) = one
    guard tool_shape.brep is Some(brep) else {
      raise Failure::NotCovered("a body this step works on")
    }
    for why in tool.missing() {
      if !self.doubts.contains(why) {
        self.doubts.push(why)
      }
    }
    (
      {
        brep,
        names: if elsewhere.contains(names[k]) {
          made_names(brep.faces.map(_ => []), f.id)
        } else {
          tool_shape.faces
        },
        key: "\{f.id}:\{tool_shape.revision}",
        trace: None,
      } : Operand)
  })
  // The tools of an intersection act as one body (the original's `intersection_tool_union`).
  let operands = if kind is Intersect && operands.length() > 1 {
    [self.united(f, operands)]
  } else {
    operands
  }
  // What cuts a sheet with perforations in its body (`follow_sheets`).
  self.cutters = if kind is Cut { operands } else { [] }
  for tool in operands {
    guard shape.brep is Some(a) else {
      raise NotCovered("a body this step works on")
    }
    let before = shape
    shape = self.one(
      "combine|\{f.id}|\{operation}|\{shape.revision}|\{tool.key}\{self.naming_key(target)}",
      () => {
        let (brep, origins, said) = boolean_said(a, tool.brep, kind)
        guard brep is Some(brep) else { return { ..nothing, said, } }
        let trace = before.traced_with(f.id, tool, origins)
        let names = derived_names(
          trace.paths,
          trace.sources,
          adjacent_faces(brep),
          () => face_middles(brep),
          self.document.format >= 29,
          f.id,
        )
        Shape::new(
          Some(brep),
          self.names_in(target, names),
          same=!(kind is Intersect) && nothing_changed(a, brep, origins, kind),
          origins~,
          trace~,
          said~,
        )
      },
    )
    self.note_said(shape)
    took = took || !shape.same
    own = shape.own(own)
    if shape.brep is None {
      left = false
      break
    }
  }
  if !left && kind is Intersect {
    raise empty_intersection(f, [target], shape.said)
  }
  if left && !took && !tools.is_empty() {
    self.note_unchanged(f, kind)
  }
  if left && kind is Join {
    let apart = self.bodies.any(b => {
      b.name != target && b.split_from == Some(target)
    })
    self.extra = 0
    self.part_touching(f, at, shape, own, apart)
  } else if left {
    self.change_cut(f, at, shape)
  }
  let gone = if is_on(f.fields, "keep_tools") { [] } else { names }
  self.bodies = self.bodies.filter(b => {
    !gone.contains(b.name) && (left || b.name != target)
  })
}
