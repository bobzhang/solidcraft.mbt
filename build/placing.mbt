// Align, Replace Face and Bounding Solid. Ported from their arms and `align_motion` in
// `crates/doc/src/eval_more.rs` and `crates/doc/src/eval.rs`, `AlignFrame::resolve` of
// `crates/doc/src/document.rs`, `face_onto_plane` of `solidcore/crates/cad-geom/src/plane_geom.rs`
// and `Vec3::least_turn_to` of `solidcore/crates/solidcore-kernel/src/geom/vector3d.rs`.

///|
/// The least turn taking `from` onto `to`: the unit axis, along `from` × `to`, and the angle.
/// Parallel or opposite, the axis is one square to `from`.
fn turn_onto(from : @values.Vec3, to : @values.Vec3) -> (@values.Vec3, Double)? {
  if !(from.is_finite() && to.is_finite()) ||
    from.len() == 0.0 ||
    to.len() == 0.0 {
    return None
  }
  let unit = (v : @values.Vec3) => {
    let l = v.len()
    if l > 1.0e-9 && @values.is_finite(l) {
      Some(@values.vec3(v.x / l, v.y / l, v.z / l))
    } else {
      None
    }
  }
  let cross = from.cross(to)
  let angle = @det.atan2(cross.len(), from.dot(to))
  let axis = match unit(cross) {
    Some(axis) => axis
    None => {
      let k = if from.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y }
      unit(from.cross(k)).unwrap_or(@values.vec3_z)
    }
  }
  Some((axis, angle))
}

///|
/// How a flat face comes onto a plane.
priv enum OntoPlane {
  Slide(Double)
  Turn(axis~ : @values.Vec3, angle~ : Double, translate~ : @values.Vec3)
}

///|
fn face_onto_plane(
  at : @values.Vec3,
  normal : @values.Vec3,
  target : @values.Plane,
) -> OntoPlane? {
  let tn = target.normal()
  if normal.dot(tn).abs() >= 1.0 - 1.0e-9 {
    return Some(Slide((target.origin - at).dot(normal)))
  }
  guard normal.normalized() is Some(n) else { return None }
  // The target's side that the face already faces: a turn under a quarter turn.
  let to = if n.dot(tn) < 0.0 { -tn } else { tn }
  let across = n.cross(to)
  guard across.normalized() is Some(axis) else { return None }
  Some(
    Turn(
      axis~,
      angle=@det.atan2(across.len(), n.dot(to)),
      translate=to.scale((target.origin - at).dot(to)),
    ),
  )
}

///|
/// A plane a step's bodies or faces come onto.
fn Run::target_plane(
  self : Run,
  f : Feature,
  json : Json?,
) -> @values.Plane raise Failure {
  let seat = self.plane(f, json, 0)
  if seat.left {
    raise NotCovered("the plane of a face that has moved")
  }
  seat.plane
}

///|
fn set_in(fields : Map[String, Json], name : String) -> Json? {
  match fields.get(name) {
    None | Some(Null) => None
    json => json
  }
}

///|
/// A side of an Align found again from a sketch: its point and unit way (`AlignFrame::resolve`).
fn Run::align_frame(
  self : Run,
  f : Feature,
  json : Json,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let (kind, fields) = reference(Some(json))
  if kind == "origin" {
    let m = self.frame_as_designed(fields.get("origin").unwrap_or(Json::null())) catch {
      e => raise from_joint(e)
    }
    guard m.axis(2).normalized() is Some(z) && m.axis(3).is_finite() else {
      raise Invalid("the frame has no finite origin and direction")
    }
    return (m.axis(3), z)
  }
  let ss = match kind {
    "sketch_point" | "sketch_curve" =>
      self.sketch_for(f, whole(fields.get("sketch")).unwrap_or(0), bare=true)
    _ => raise Invalid("damaged design: an align frame of no kind")
  }
  let o = if kind == "sketch_point" {
    let id = text_in(fields, "point").unwrap_or("")
    match ss.sketch.point_index(id) {
      Some(i) if ss.sketch.point(i) is Some(p) => ss.plane.to_world(p)
      _ => raise Unknown("sketch point `\{id}`")
    }
  } else {
    let id = text_in(fields, "curve").unwrap_or("")
    let c = match ss.curve(id) {
      None => raise Unknown("sketch curve `\{id}`")
      Some(curve) =>
        match curve.kind {
          Circle(c~, ..) | Arc(c~, ..) | Ellipse(c~, ..) => c
          _ =>
            raise Invalid(
              "sketch curve `\{id}` is not a circle, arc or ellipse",
            )
        }
    }
    guard ss.sketch.point(c) is Some(p) else {
      raise Invalid("sketch curve `\{id}` has no centre")
    }
    ss.plane.to_world(p)
  }
  guard ss.plane.normal().normalized() is Some(z) && o.is_finite() else {
    raise Invalid("the frame has no finite origin and direction")
  }
  (o, z)
}

///|
/// A joint origin's frame on its part, as the bodies are at this step
/// (`resolve_origin_as_designed`).
fn Run::frame_as_designed(
  self : Run,
  json : Json,
) -> @joints.Mat raise @joints.JointError {
  let origin = @joints.Origin::read(json)
  if !origin.inside.is_empty() {
    raise NotCovered("aligning by a part inside a linked subassembly")
  }
  Seats::new(self, self.bodies, self.at).setting().on_part(origin)
}

///|
/// The move an Align makes of its bodies (`align_motion`): the turn that makes the sides meet
/// about `from`, the offset (along a target plane's normal only), then `angle` about the target's
/// way.
fn Run::align_motion(self : Run, f : Feature) -> Placement raise Failure {
  let fields = f.fields
  let way = (name : String) => {
    match set_in(fields, name) {
      Some(_) => @geom.directed_unit(vector_in(fields, name))
      None => None
    }
  }
  let from_plane = set_in(fields, "from_plane")
  let from_frame = set_in(fields, "from_frame")
  let to_plane = set_in(fields, "to_plane")
  let to_frame = set_in(fields, "to_frame")
  let (from, from_normal) = if from_frame is Some(frame) {
    let (o, z) = self.align_frame(f, frame)
    (o, Some(z))
  } else if from_plane is Some(_) {
    let plane = self.target_plane(f, from_plane)
    (plane.origin, Some(plane.normal()))
  } else {
    (vector_in(fields, "from"), way("from_normal"))
  }
  let onto_plane = to_frame is None && to_plane is Some(_)
  let (to, to_normal) = if to_frame is Some(frame) {
    let (o, z) = self.align_frame(f, frame)
    (o, Some(z))
  } else if onto_plane {
    let plane = self.target_plane(f, to_plane)
    (plane.origin, Some(plane.normal()))
  } else {
    (vector_in(fields, "to"), way("to_normal"))
  }
  let flip = is_on(fields, "flip")
  let from_held = from_plane is Some(_) || from_frame is Some(_)
  let to_held = to_plane is Some(_) || to_frame is Some(_)
  // Designs of before format 90 are marked so when they are opened
  // (`align-flip-against-plane-or-frame`).
  let moves_only = is_on(fields, "flip_moves_only")
  let derive_way = flip && !moves_only
  let ways = match (from_normal, to_normal) {
    (Some(a), Some(b)) => Some((a, b))
    (None, Some(b)) if derive_way && to_held => Some((-b, b))
    (Some(a), None) if derive_way && from_held => Some((a, -a))
    _ => None
  }
  // Onto the target's axis, never a plane.
  let coaxial = if is_on(fields, "coaxial") && !onto_plane {
    ways.map(w => w.1)
  } else {
    None
  }
  let mut motion = Placement::identity()
  if ways is Some((a, b)) {
    let meet = if coaxial is Some(_) {
      @geom.with_sense_of(b, a, 1.0e-24).unwrap_or(-b)
    } else {
      -b
    }
    let want = if flip { -meet } else { meet }
    if turn_onto(a, want) is Some((axis, angle)) && angle.abs() > 1.0e-12 {
      motion = Placement::rigid(@values.vec3_zero, from, axis, angle)
    }
  }
  let d = to - from
  let d = match (onto_plane, to_normal, coaxial) {
    (true, Some(n), _) => n.scale(d.dot(n))
    (_, _, Some(n)) => d - n.scale(d.dot(n))
    _ => d
  }
  let d = match set_in(fields, "axes") {
    None => d
    Some(Array([])) => raise Invalid("the align axes enable none of X, Y and Z")
    Some(Array(axes)) => {
      let mut kept = @values.vec3_zero
      let mut used = false
      for json in axes {
        let axis = vector_in({ "axis": json }, "axis")
        if @geom.directed_unit(axis) is Some(axis) {
          kept = kept + axis.scale(d.dot(axis))
          used = true
        }
      }
      if !used {
        raise Invalid("the align axes have no direction")
      }
      kept
    }
    Some(_) => raise Invalid("damaged design: `axes` is not a list")
  }
  motion = Placement::translation(d).then_onto(motion)
  if set_in(fields, "angle") is Some(_) {
    let angle = self.value_of(fields, "angle", Angle)
    if !@values.is_finite(angle) {
      raise Invalid("the Align angle is not a finite number")
    }
    guard to_normal is Some(n) else {
      raise Invalid(
        "an Align angle turns about the target's direction: move onto a frame, a face or a plane",
      )
    }
    if angle.abs() > 1.0e-12 {
      motion = Placement::rigid(@values.vec3_zero, motion.point(from), n, angle).times(
        motion,
      )
    }
  }
  if !motion.columns.all(c => c.all(x => @values.is_finite(x))) {
    raise Kernel("non-finite transform")
  }
  motion
}

///|
/// `motion` with this translation added after it.
fn Placement::then_onto(self : Placement, motion : Placement) -> Placement {
  let t = self.columns[3]
  let last = motion.columns[3]
  {
    columns: [
      motion.columns[0],
      motion.columns[1],
      motion.columns[2],
      [last[0] + t[0], last[1] + t[1], last[2] + t[2], last[3]],
    ],
  }
}

///|
fn Run::align_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = self.inputs(f, "bodies", "body_features")
  let motion = self.align_motion(f)
  if names.is_empty() {
    raise Invalid("no bodies to align")
  }
  if !list_in(f.fields, "body_features").is_empty() {
    let homes : Set[UInt64] = Set([])
    for n in names {
      if self.find(n) is Some(i) {
        homes.insert(self.bodies[i].component)
      }
    }
    if homes.length() > 1 {
      raise NotCovered("aligning bodies of several components at once")
    }
  }
  self.each_moved(f, names, names.map(_ => motion), false)
}

///|
/// The body a pick without a name is on (`body_at`).
fn Run::body_under(
  self : Run,
  f : Feature,
  picks : Array[@values.Vec3],
) -> Int32 raise Failure {
  match owner_of(f) {
    Some(name) => {
      let pieces = self.bodies.any(b => {
        b.split_from is Some(from) && from == name
      })
      if pieces {
        raise NotCovered("telling a body from the pieces it was split into")
      }
      guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
      i
    }
    None => {
      if picks.is_empty() {
        raise Invalid("no faces selected")
      }
      match self.bodies {
        [] => raise Invalid("there is no body")
        [_] => 0
        _ => raise NotCovered("a face picked without its body")
      }
    }
  }
}

///|
/// Moves flat faces onto a plane, each turned to it where it must be.
fn Run::replace_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let target = self.target_plane(f, f.fields.get("target"))
  let picks = points_of(f, "faces")
  let owner = self.body_under(f, picks)
  let name = self.bodies[owner].name
  for k, p in picks {
    let finder = FaceFinder::new(self, f)
    let (face, normal) = finder.flat_under(owner, p)
    let how = match face_onto_plane(p, normal, target) {
      Some(how) => how
      None =>
        raise Invalid("not supported yet: replacing a face that is not planar")
    }
    if how is Slide(d) && d.abs() <= 1.0e-9 {
      continue
    }
    let step = match how {
      Slide(d) => bits(d)
      Turn(axis~, angle~, translate~) =>
        "\{vec_key(translate)}|\{vec_key(axis)}|\{bits(angle)}"
    }
    let edit : FaceEdit = {
      owner: Some(name),
      points: () => [p],
      again: (brep, faces, names, _) => {
        let apart = divided_faces(names)
        try {
          match how {
            Slide(d) => @faces.offset_faces(brep, faces, d, apart~)
            Turn(axis~, angle~, translate~) =>
              @faces.transform_face(
                brep,
                faces[0],
                translate,
                p,
                axis,
                angle,
                apart~,
              )
          }
        } catch {
          e => raise faces_failure(e, "replacing a face:")
        }
      },
      key: "replace_face|\{k}|\{vec_key(p)}|\{step}",
    }
    self.edit_faces(
      f,
      { body: owner, faces: [face], at: [p], which: [0], },
      edit,
    )
  }
}

///|
/// The flat face through `p` and the way it looks (`planar_normal_at`): the only one whose plane
/// runs through the pick, as the nearest of several is told by samples of its edges.
fn FaceFinder::flat_under(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> (Int32, @values.Vec3) raise Failure {
  let table = self.table(body)
  let near = fmax(table.size * 2.0e-3, 1.0e-3) * 5.0
  let far = face_distances(table.brep, p)
  let through = []
  for i, face in table.brep.faces {
    if flat_side(face.surface) is Some((origin, normal)) &&
      (p - origin).dot(normal).abs() <= near {
      through.push((i, normal, far.get(i).unwrap_or(@double.infinity)))
    }
  }
  through.sort_by((a, b) => a.2.compare(b.2))
  let reach = kernel_reach(table.size)
  match through {
    [] =>
      raise Invalid("not supported yet: replacing a face that is not planar")
    [(_, _, d), .. rest] if d > reach &&
      d <= near &&
      !rest.any(other => other.2 <= near * 2.0) =>
      raise Kernel("no face at \{p}")
    [(i, normal, d)] if d <= reach => (i, normal)
    // Clear of the edges of every other flat face.
    [(i, normal, d), (_, _, next), ..] if d <= reach && next > near * 2.0 =>
      (i, normal)
    _ => raise NotCovered("telling which face was picked")
  }
}

///|
/// A box around bodies, grown by a margin on each side.
fn Run::bounding_step(self : Run, f : Feature) -> Unit raise Failure {
  let fields = f.fields
  let margin = match set_in(fields, "margin") {
    Some(_) => self.length_of(f, "margin")
    None => 0.0
  }
  let margins = list_in(fields, "margins")
  if !margins.is_empty() && margins.length() != 6 {
    raise Invalid("damaged design: `margins` is not whole")
  }
  let side = (i : Int32) => {
    match margins.get(i) {
      None => margin
      json => {
        let one : Map[String, Json] = { "margin": json.unwrap_or(Json::null()) }
        self.value_of(one, "margin", Length)
      }
    }
  }
  let lo = @values.vec3(side(0), side(2), side(4))
  let hi = @values.vec3(side(1), side(3), side(5))
  if f.makes_envelope() {
    // One smaller than what is in it could miss a contact.
    if [lo.x, lo.y, lo.z, hi.x, hi.y, hi.z].iter().any(x => x < 0.0) {
      raise Invalid("an envelope's margin cannot be negative")
    }
    let box = self.contents_box(f)
    self.add_box(f, box.lo - lo, box.hi + hi)
    return
  }
  let all = f.names("bodies").is_empty() &&
    list_in(fields, "body_features").is_empty()
  let names = if all {
    self.bodies.map(b => b.name)
  } else {
    self.inputs(f, "bodies", "body_features")
  }
  let inf = @double.infinity
  let mut min = @values.vec3(inf, inf, inf)
  let mut max = @values.vec3(-inf, -inf, -inf)
  for body in self.bodies {
    if !names.contains(body.name) {
      continue
    }
    if body.component != f.component {
      raise NotCovered("a box around the bodies of other components")
    }
    if body.not_final is [why, ..] {
      raise NotCovered(
        "a box around `\{body.name}`, which isn't final (\{why}),",
      )
    }
    for p in self.shown_points(body) {
      min = @values.vec3(fmin(min.x, p.x), fmin(min.y, p.y), fmin(min.z, p.z))
      max = @values.vec3(fmax(max.x, p.x), fmax(max.y, p.y), fmax(max.z, p.z))
    }
  }
  if !(min.x <= max.x && min.y <= max.y && min.z <= max.z) {
    raise Invalid("no bodies to bound")
  }
  self.add_box(f, min - lo, max + hi)
}

///|
/// The body of a Bounding Solid, from corner to corner.
fn Run::add_box(
  self : Run,
  f : Feature,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Unit raise Failure {
  if !(a.x < b.x && a.y < b.y && a.z < b.z) {
    raise Invalid(
      "a side's margin reaches past the opposite side of the bodies",
    )
  }
  let tool = box_tool(a, b)
  let name = self.unique_name(f.body_names.get(0).unwrap_or("Bounding"))
  let faces = made_names(tool.brep.faces.mapi((i, _) => ["face:\{i}"]), f.id)
  self.add(f, name, Shape::new(Some(tool.brep), faces))
}

///|
/// The points a body is drawn with: its corners where it is flat all over, else its mesh.
fn Run::shown_points(
  self : Run,
  body : Body,
) -> Array[@values.Vec3] raise Failure {
  if body.shape.mesh is Some(mesh) {
    return mesh.body().points
  }
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("a box around `\{body.name}`, which wasn't rebuilt,")
  }
  if brep.edges.all(e => e.curve is Line(..)) &&
    brep.faces.all(face => flat_side(face.surface) is Some(_)) {
    return brep.vertices.map(v => v.point)
  }
  // A moved body is drawn with the mesh it had before, moved.
  let moved = body.changed.any(i => {
    self.document.features.get(i) is Some(g) &&
    g.kind
    is ("move" | "align" | "pattern" | "mirror" | "scale" | "body_transfer")
  })
  if moved {
    raise NotCovered("a box around a round body that was moved")
  }
  let mesh = @tess.tessellate(brep, Display(Normal)) catch {
    e => raise NotCovered("the mesh of `\{body.name}` (\{e.message()})")
  }
  mesh.positions
}
