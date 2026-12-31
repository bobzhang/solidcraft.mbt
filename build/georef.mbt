// What construction geometry is built on, and the planes, axes and points built. Ported from
// `crates/doc/src/construct.rs`, the `AtAngle` arm of `Document::resolve_plane_in` of
// `crates/doc/src/document.rs`, and `move_turn_line`, `move_constructions_with` and
// `construction_axis_in` of `crates/doc/src/eval.rs`.
//
// Where a result would depend on what this package can't tell to be the original's (which way
// an edge's or a wall's record runs, where in its plane a face was picked), it is `NotCovered`.

///|
/// Construction geometry, in the frame of its feature's component.
priv enum Geometry {
  Flat(SketchPlane)
  /// An axis, and whether its sense is known to be the original's.
  Axis(Line, Bool)
  Spot(@values.Vec3)
}

///|
priv struct Construct {
  component : UInt64
  geometry : Geometry
  /// The bodies it is built on alone: it goes where they are moved.
  bodies : Array[String]
}

///|
/// A flat face, or any plane, as a construction reads it.
priv struct FlatSide {
  plane : @values.Plane
  /// The plane's origin and the side it faces are known to be the original's.
  placed : Bool
  faced : Bool
  stored : Bool
  left : Bool
}

///|
/// A face found again: its surface, and the way from its body into the reader's frame.
priv struct FoundFace {
  body : Body
  brep : @brep.Brep
  face : @brep.Face
  by : Placement
  /// The saved pick, in the body's frame.
  at : @values.Vec3
}

///|
fn worded(e : DatumRefusal, words : (DatumRefusal) -> String?) -> Failure {
  Invalid(words(e).unwrap_or(e.text()))
}

///|
fn no_words(_ : DatumRefusal) -> String? {
  None
}

///|
/// Where the bodies of `body`'s component stand, seen from `f`'s.
fn Run::seen_from(
  self : Run,
  f : Feature,
  body : Body,
) -> Placement raise Failure {
  let here = self.document.component_transform(f.component)
  let world = self.world(body)
  if world == here {
    return Placement::identity()
  }
  guard here.inverse() is Some(back) else {
    raise Invalid("the component has a singular placement")
  }
  back.times(world)
}

///|
fn into_body(by : Placement, p : @values.Vec3) -> @values.Vec3 raise Failure {
  if by.is_identity() {
    return p
  }
  guard by.inverse() is Some(back) else {
    raise Invalid("the component has a singular placement")
  }
  back.point(p)
}

///|
fn text_in(fields : Map[String, Json], name : String) -> String? {
  match fields.get(name) {
    Some(String(s)) if s != "" => Some(s)
    _ => None
  }
}

///|
/// The faces a saved pick means (`face_of`, `locate_face`): several only where a face is in
/// pieces or bodies share its name.
fn Run::found_faces(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> Array[FoundFace] raise Failure {
  let at = vector_in(fields, "at")
  guard text_in(fields, "name") is Some(name) else {
    raise NotCovered("a face picked without a name")
  }
  let name = face_written_now(name)
  let on = text_in(fields, "body")
  let mut loose = false
  let mut exact = false
  let out = []
  let bands = []
  let mut doubt = false
  let mut off = false
  let mut elsewhere = false
  // A side of a part by a name that two of its walls had.
  let sides : Array[(FoundFace, Bool)] = []
  let mut lost = false
  for body in self.bodies {
    if on is Some(on) && on != body.name {
      continue
    }
    guard EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
      loose = true
      continue
    }
    let by = self.seen_from(f, body)
    let p = into_body(by, at)
    match table.on_part_side(name, p) {
      Named => ()
      On(i) => {
        let face = table.brep.faces[i]
        sides.push(
          (
            { body, brep: table.brep, face, by, at: p, },
            table.faces[i].name == name,
          ),
        )
        continue
      }
      Nowhere => {
        lost = true
        continue
      }
    }
    if name.contains(":blend(") {
      if table.former_band(name, p) is Some(i) {
        let face = table.brep.faces[i]
        bands.push({ body, brep: table.brep, face, by, at: p, })
        doubt = doubt || table.faces[i].name != name
      }
    } else if table.faces.any(n => table.makers.may_have_been(n, name)) {
      // Up to version 21 another face was called so: the pick tells, else the name as it is now.
      match table.changed_places(name, p) {
        Some(i) => {
          let face = table.brep.faces[i]
          bands.push({ body, brep: table.brep, face, by, at: p, })
          doubt = true
          elsewhere = true
        }
        None => off = off || !table.on_named(name, p)
      }
    } else if self.makers().sheets &&
      numbered_maker(name) is Some(_) &&
      table.faces.any(n => n.name == name) {
      // The faces of a sheet may be counted in another order here.
      off = off || !table.on_named(name, p)
    }
    for i, face in table.brep.faces {
      match table.level(i, name) {
        None => ()
        Some(level) if level.exactly() => {
          if level is Exact && !table.faces.any(n => n.was(name)) {
            exact = true
          }
          out.push({ body, brep: table.brep, face, by, at: p, })
        }
        Some(_) => loose = true
      }
    }
  }
  if lost || !sides.is_empty() {
    guard sides is [(side, same)] else {
      raise NotCovered("finding the face `\{elided(name)}` again")
    }
    if !same {
      say_of_pick("face", name)
    }
    return [side]
  }
  if (elsewhere || !exact) && bands is [band] {
    if doubt {
      say_of_pick("face", name)
    }
    return [band]
  }
  if off && !out.is_empty() {
    say_of_pick("face", name)
  }
  // The piece of the face that the pick is on, its pieces told apart otherwise than up to version 21.
  if !exact && (loose || out.is_empty()) {
    let under = []
    for body in self.bodies {
      if on is Some(on) && on != body.name {
        continue
      }
      guard EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
        continue
      }
      let by = self.seen_from(f, body)
      let p = into_body(by, at)
      if table.piece_under(name, p) is Some(i) {
        let face = table.brep.faces[i]
        under.push({ body, brep: table.brep, face, by, at: p, })
      }
    }
    if under is [_] {
      say_of_pick("face", name)
      return under
    }
  }
  // The body named may be another piece than SolidCraft names so.
  let other = on is Some(on) &&
    self.find(on) is Some(i) &&
    self.bodies[i].name_note is Some(_)
  if (loose && !exact) ||
    (out.is_empty() && (needs_more(name) || self.unsure || other)) {
    raise NotCovered("finding the face `\{elided(name)}` again")
  }
  if out.is_empty() {
    raise reselect(f, name)
  }
  out
}

///|
fn Run::found_face(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> FoundFace raise Failure {
  match self.found_faces(f, fields) {
    [one] => one
    _ => {
      let name = text_in(fields, "name").unwrap_or("")
      raise NotCovered("finding the face `\{elided(name)}` again")
    }
  }
}

///|
/// A flat face as a plane.
fn Run::flat_face(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> FlatSide raise Failure {
  let sides = []
  for hit in self.found_faces(f, fields) {
    guard flat_side(hit.face.surface) is Some((point, normal)) else {
      raise Invalid("the face is not planar")
    }
    let q = hit.at - normal.scale((hit.at - point).dot(normal))
    // The pick, where it lies on this face and no other of the same plane.
    let faced = enters(hit.brep, q, -normal)
    let alone = hit.brep.faces
      .iter()
      .filter(other => {
        flat_side(other.surface) is Some((o, n)) &&
        n.cross(normal).len() <= 1.0e-9 &&
        (o - q).dot(normal).abs() <= 1.0e-6
      })
      .count() ==
      1
    guard @geom.directed_unit(hit.by.vector(normal)) is Some(n) &&
      plane_from_normal(hit.by.point(q), n) is Some(plane) else {
      raise Invalid("degenerate face")
    }
    sides.push({
      plane,
      placed: faced && alone,
      faced,
      stored: false,
      left: false,
    })
  }
  match sides {
    [one] => one
    [first, .. rest] => {
      let n = first.plane.normal()
      if !rest.all(s => {
          s.plane.normal().cross(n).len() <= 1.0e-9 &&
          s.plane.normal().dot(n) > 0.0 &&
          (s.plane.origin - first.plane.origin).dot(n).abs() <= 1.0e-9
        }) {
        raise NotCovered("telling the pieces of a face apart")
      }
      { ..first, placed: false, faced: false, }
    }
    [] => raise NotCovered("finding a face again")
  }
}

///|
/// The edge a saved pick means, and the way from its body into the reader's frame.
fn Run::found_edge(
  self : Run,
  f : Feature,
  name : String,
  at : @values.Vec3,
) -> (Body, @brep.Brep, @brep.Edge, Placement) raise Failure {
  let hits = []
  for body in self.bodies {
    guard EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
      raise NotCovered("an edge that may be on a body not rebuilt")
    }
    let by = self.seen_from(f, body)
    match table.locate(name, into_body(by, at)) {
      One(hit) =>
        if table.brep.edges.get(hit.edge) is Some(edge) {
          hits.push((body, table.brep, edge, by))
        }
      Pieces(_) | Unsure =>
        raise NotCovered("finding the edge `\{elided(name)}` again")
      Gone => ()
    }
  }
  match hits {
    [one] => one
    [] => {
      if self.unsure || needs_more(name) || self.suppressed_makers(f, name) {
        raise NotCovered("finding the edge `\{elided(name)}` again")
      }
      raise reselect(f, name)
    }
    _ => raise NotCovered("finding the edge `\{elided(name)}` again")
  }
}

///|
fn Run::picked_edge(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> (Body, @brep.Brep, @brep.Edge, Placement) raise Failure {
  let at = vector_in(fields, "at")
  match text_in(fields, "name") {
    Some(name) => self.found_edge(f, name, at)
    None => self.nearest_edge(f, at)
  }
}

///|
/// The edge nearest `at` (`edge_pick` without a name).
fn Run::nearest_edge(
  self : Run,
  f : Feature,
  at : @values.Vec3,
) -> (Body, @brep.Brep, @brep.Edge, Placement) raise Failure {
  let mut best : (Body, @brep.Brep, @brep.Edge, Placement)? = None
  let mut least = @double.infinity
  let mut second = @double.infinity
  let mut size = 1.0
  for body in self.bodies {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("an edge that may be on a body not rebuilt")
    }
    let by = self.seen_from(f, body)
    let p = into_body(by, at)
    size = fmax(size, exact_size(brep))
    for edge in brep.edges {
      let d = edge_distance(edge, p)
      if d < least {
        second = least
        least = d
        best = Some((body, brep, edge, by))
      } else {
        second = fmin(second, d)
      }
    }
  }
  guard best is Some(found) && least <= 1.0e-3 else {
    if self.unsure || least <= 1.0 + 0.02 * size {
      raise NotCovered("an edge picked beside it without a name")
    }
    let c = (x : Double) => (x * 1000.0).round() / 1000.0 + 0.0
    raise Invalid("no edge at [\{c(at.x)}, \{c(at.y)}, \{c(at.z)}]")
  }
  // The original measures along the edges as it draws them, by lines this far off them.
  if second <= least + 4.0e-3 * size + 4.0e-3 {
    raise NotCovered("an edge picked near two edges without a name")
  }
  found
}

///|
fn Line::placed(self : Line, by : Placement) -> Line raise Failure {
  if by.is_identity() {
    return self
  }
  guard @geom.directed_unit(by.vector(self.dir)) is Some(dir) else {
    raise Invalid("the axis has no direction")
  }
  { origin: by.point(self.origin), dir, }
}

///|
/// Whether the edge's record is known to run as the original's: it and its ends lie only on faces
/// that steps made whose records do, and none of the faces beside it is of two that were merged.
fn Run::runs_as_made(
  self : Run,
  shape : Shape,
  brep : @brep.Brep,
  edge : @brep.Edge,
) -> Bool {
  let (kept, untouched) = self.steps_keep_records()
  if !(kept && untouched) {
    return false
  }
  let plain = (i : Int32) => {
    shape.faces.get(i) is Some(face) && self.made_plainly(face.name, false)
  }
  if edge.uses.any(u => {
      !(shape.faces.get(u.face) is Some(face) && face.aliases.is_empty())
    }) {
    return false
  }
  // Round a shell's opening the inner edges may run the other way.
  let hollowed = edge.uses.filter(u => {
    shape.faces.get(u.face) is Some(face) && self.shell_made(face.name)
  })
  if !hollowed.is_empty() && hollowed.length() < edge.uses.length() {
    return false
  }
  let ends = [edge.vertices.0, edge.vertices.1]
  brep.edges.all(e => {
    !(ends.contains(e.vertices.0) || ends.contains(e.vertices.1)) ||
    e.uses.all(u => plain(u.face))
  })
}

///|
/// Whether a shell made the face.
fn Run::shell_made(self : Run, name : String) -> Bool {
  guard name is ['F', .. rest] && rest.split_once(":") is Some((id, _)) else {
    return false
  }
  self.document.features
  .iter()
  .any(g => g.kind == "shell" && g.id.to_string()[:] == id)
}

///|
/// Whether the steps so far leave the walls they don't touch as they were recorded, and the edges:
/// compared with SolidCraft over random designs. Rounds and chamfers leave the edges so on parts
/// made of boxes alone.
fn Run::steps_keep_records(self : Run) -> (Bool, Bool) {
  let mut blends = false
  let mut boxes = true
  for i, g in self.document.features {
    if i >= self.at {
      break
    }
    if g.suppressed {
      continue
    }
    match g.kind {
      "sketch"
      | "construction_plane"
      | "construction_axis"
      | "construction_point"
      | "box"
      | "shell"
      | "move"
      | "scale"
      | "mirror" => ()
      "fillet" | "chamfer" => blends = true
      "cylinder"
      | "cone"
      | "extrude"
      | "hole"
      | "pattern"
      | "combine"
      | "sphere"
      | "torus"
      | "revolve"
      | "loft"
      | "sweep"
      | "pipe" => boxes = false
      _ => return (false, false)
    }
  }
  (true, !blends || boxes)
}

///|
/// Whether every step a face's name tells of makes records that run as the original's: of `wall`s
/// more do than of edges.
fn Run::made_plainly(self : Run, name : String, wall : Bool) -> Bool {
  let text = name.to_array()
  let mut some = false
  for i, c in text {
    if c != 'F' ||
      (
        i > 0 &&
        (text[i - 1].is_ascii_alphabetic() || text[i - 1].is_ascii_digit())
      ) {
      continue
    }
    let mut id : UInt64 = 0
    let mut digits = 0
    for k in (i + 1)..<text.length() {
      guard text[k].is_ascii_digit() && digits < 18 else { break }
      id = id * 10 + (text[k].to_int() - 48).to_uint64()
      digits += 1
    }
    if digits == 0 {
      continue
    }
    guard self.document.feature(id) is Some(g) else { return false }
    match g.kind {
      "box"
      | "cylinder"
      | "cone"
      | "extrude"
      | "mirror"
      | "move"
      | "pattern"
      | "scale"
      | "combine" => ()
      "shell" if !wall => ()
      "hole" if !(wall && name.contains(":point:")) => ()
      "revolve" | "torus" if wall => ()
      _ => return false
    }
    some = true
  }
  some
}

///|
/// Along a straight edge or through a round one, or the axis of a round wall (`model_line`).
/// Which way it runs is the record's; with it, whether that is known to be the original's.
fn Run::model_line(
  self : Run,
  f : Feature,
  kind : String,
  fields : Map[String, Json],
) -> (Line, Bool) raise Failure {
  if kind == "edge" {
    let (body, brep, edge, by) = self.picked_edge(f, fields)
    let line = edge_line(edge) catch {
      NotStraight => {
        let round = edge_circle(edge) catch {
          NotCircular =>
            raise Invalid("the edge is neither straight nor circular")
          e => raise worded(e, no_words)
        }
        // Some round edges are circles no more in SolidCraft's records of a scaled body.
        if self.document.features
          .iter()
          .take(self.at)
          .any(g => g.kind == "scale" && !g.suppressed) {
          raise NotCovered("the axis of a round edge that was scaled")
        }
        round
      }
      e => raise worded(e, no_words)
    }
    return (line.placed(by), self.runs_as_made(body.shape, brep, edge))
  }
  let hit = self.found_face(f, fields)
  guard analytic_of(hit.face.surface) is Some(surface) else {
    if hit.face.surface
      is (Spline(..)
      | RationalSpline(..)
      | PlacedRevolution(..)
      | Blend(..)
      | Sweep(..)) {
      raise NotCovered("the axis of a face like this")
    }
    raise Invalid("the face is not a cylinder, cone or torus")
  }
  let line = surface.axis() catch {
    e =>
      raise worded(e, e => {
        if e is NoAxis {
          Some("the face is not a cylinder, cone or torus")
        } else {
          None
        }
      })
  }
  let sure = self.steps_keep_records().0 &&
    self.made_plainly(text_in(fields, "name").unwrap_or(""), true)
  (line.placed(hit.by), sure)
}

///|
/// The construction `id`, which `f` reads.
fn Run::construct(
  self : Run,
  f : Feature,
  id : UInt64,
  called : String,
) -> Geometry raise Failure {
  let label = match self.document.feature(id) {
    Some(g) => g.name
    None => id.to_string()
  }
  guard self.constructs.get(id) is Some(made) else {
    if self.document.feature(id) is Some(g) &&
      !g.suppressed &&
      self.document.index.get(id) is Some(at) &&
      at < self.at {
      raise NotCovered("what it needs from an earlier step")
    }
    raise Unknown("\{called} `\{label}` (it must come earlier in the timeline)")
  }
  if made.component != f.component &&
    self.document.component_transform(made.component) !=
    self.document.component_transform(f.component) {
    raise NotCovered("construction geometry of another component")
  }
  made.geometry
}

///|
/// A drawn sketch line, from its start to its end.
fn Run::sketch_line(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> Line raise Failure {
  let ss = self.sketch_for(
    f,
    whole(fields.get("sketch")).unwrap_or(0),
    bare=true,
  )
  let id = text_in(fields, "curve").unwrap_or("")
  match ss.curve(id) {
    Some({ kind: Line(a~, b~), .. }) => {
      guard ss.sketch.point(a) is Some(a) && ss.sketch.point(b) is Some(b) else {
        raise Unknown("curve `\{id}`")
      }
      line_through_points(ss.plane.to_world(a), ss.plane.to_world(b)) catch {
        CoincidentPoints => raise Invalid("sketch curve `\{id}` has no length")
        e => raise worded(e, no_words)
      }
    }
    Some(_) => raise Invalid("sketch curve `\{id}` is not a line")
    None =>
      if ss.sketch.has_drawn_wires() {
        raise NotCovered("a line of a 3D curve")
      } else {
        raise Unknown("curve `\{id}`")
      }
  }
}

///|
/// A reference as a line, and whether its sense is known (`line`).
fn Run::line(
  self : Run,
  f : Feature,
  json : Json?,
) -> (Line, Bool) raise Failure {
  let (kind, fields) = reference(json)
  match kind {
    "edge" | "face" => self.model_line(f, kind, fields)
    "sketch_curve" => (self.sketch_line(f, fields), true)
    "world" => {
      let axis = text_in(fields, "axis").unwrap_or("")
      let dir = match axis.to_upper() {
        "X" => @values.vec3_x
        "Y" => @values.vec3_y
        "Z" => @values.vec3_z
        _ => raise Unknown("axis `\{axis}`")
      }
      ({ origin: @values.vec3_zero, dir, }, true)
    }
    "axis" => {
      let id = whole(fields.get("feature")).unwrap_or(0)
      match self.construct(f, id, "construction") {
        Axis(line, sure) => (line, sure)
        _ => raise Invalid("`\{self.label(id)}` is not an axis")
      }
    }
    "datum" | "placed_edge" =>
      raise NotCovered("a reference to a placed component")
    _ => raise Invalid("pick an edge, line or axis")
  }
}

///|
fn Run::label(self : Run, id : UInt64) -> String {
  match self.document.feature(id) {
    Some(g) => g.name
    None => id.to_string()
  }
}

///|
/// A construction axis and the way it points (`construction_axis_in`).
fn Run::construction_axis(
  self : Run,
  f : Feature,
  id : UInt64,
) -> Line raise Failure {
  match self.construct(f, id, "construction axis") {
    Axis(line, true) => line
    Axis(_, false) =>
      raise NotCovered("telling which way a construction axis points")
    _ => raise Invalid("`\{self.label(id)}` is not a construction axis")
  }
}

///|
/// The axis a feature turns about, its largest part positive where a model edge, wall or sketch
/// line gives it (`model_axis_in`).
fn Run::model_axis(self : Run, f : Feature, json : Json?) -> Line raise Failure {
  let (kind, fields) = reference(json)
  match kind {
    "axis" =>
      self.construction_axis(f, whole(fields.get("feature")).unwrap_or(0))
    "edge" | "face" | "sketch_curve" => {
      let line = if kind == "sketch_curve" {
        self.sketch_line(f, fields)
      } else {
        self.model_line(f, kind, fields).0
      }
      guard line.origin.is_finite() &&
        @geom.directed_unit(line.dir) is Some(dir) else {
        raise Invalid("the axis has no direction")
      }
      { origin: line.origin, dir: @geom.canonical_axis_direction(dir), }
    }
    "datum" | "placed_edge" =>
      raise NotCovered("a reference to a placed component")
    _ =>
      raise Invalid(
        "pick a straight or circular edge, or a cylinder, cone or torus face",
      )
  }
}

///|
/// The kind and fields of a reference.
fn reference(json : Json?) -> (String, Map[String, Json]) raise Failure {
  guard json is Some(Object(fields)) && fields.get("type") is Some(String(kind)) else {
    raise Invalid("damaged design: a reference is not whole")
  }
  (kind, fields)
}

///|
/// The end the edges `names` share, nearest `at` (`named_vertex`).
fn Run::named_vertex(
  self : Run,
  f : Feature,
  at : @values.Vec3,
  names : Array[String],
) -> @values.Vec3 raise Failure {
  let near = (p : @values.Vec3) => 1.0e-6 * (1.0 + p.len())
  let found : Array[(Body, @brep.Edge)] = []
  let ends = names.map(name => {
    let (body, brep, edge, by) = self.found_edge(f, name, at)
    // Two names of a corner name two edges: where the body has one edge for both, the corner
    // isn't told by them (the original then takes the nearest corner of any body).
    if found.iter().any(o => physical_equal(o.0, body) && o.1 == edge) {
      raise Failure::NotCovered("a corner whose edges are one here")
    }
    found.push((body, edge))
    [edge.vertices.0, edge.vertices.1].filter_map(v => {
      brep.vertices.get(v).map(v => by.point(v.point))
    })
  })
  guard ends is [first, .. rest] else {
    raise NotCovered("a corner picked without its edges")
  }
  let mut best : @values.Vec3? = None
  for p in first {
    if rest.all(e => e.any(q => (q - p).len() <= near(p))) &&
      !(best is Some(b) && (b - at).len() <= (p - at).len()) {
      best = Some(p)
    }
  }
  guard best is Some(p) else {
    raise NotCovered("finding a corner again whose edges no longer meet")
  }
  if (p - at).len() > near(at) && self.on_one_rim(f, at, names) {
    raise NotCovered("a corner picked on a rim that has it elsewhere here")
  }
  p
}

///|
/// Whether all `names` are pieces of what runs between the same two faces, and `at` still lies on
/// it. Not in the original: which point of a rim cut in pieces the original keeps isn't known for
/// every body here, and with another one the numbers of the pieces mean others.
fn Run::on_one_rim(
  self : Run,
  f : Feature,
  at : @values.Vec3,
  names : Array[String],
) -> Bool raise Failure {
  guard names is [first, .. rest] else { return false }
  let stem = strip_edge_number(first)
  guard rest.all(n => strip_edge_number(n) == stem) else { return false }
  for body in self.bodies {
    guard EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
      continue
    }
    let here = into_body(self.seen_from(f, body), at)
    for i, name in table.names {
      if strip_edge_number(name) == stem &&
        table.distance(i, here) <= 1.0e-5 * (1.0 + here.len()) {
        return true
      }
    }
  }
  false
}

///|
/// A reference as a point (`point`).
fn Run::spot(
  self : Run,
  f : Feature,
  json : Json?,
) -> @values.Vec3 raise Failure {
  let (kind, fields) = reference(json)
  match kind {
    "point" => vector_in(fields, "p")
    "origin" => @values.vec3_zero
    "vertex" => {
      let at = vector_in(fields, "at")
      let names = list_in(fields, "edges").filter_map(n => {
        if n is String(n) {
          Some(n)
        } else {
          None
        }
      })
      if names.length() < 2 || names.length() > 16 {
        raise NotCovered("a corner picked without its edges")
      }
      self.named_vertex(f, at, names)
    }
    "construct_point" => {
      let id = whole(fields.get("feature")).unwrap_or(0)
      match self.construct(f, id, "construction") {
        Spot(p) => p
        _ => raise Invalid("`\{self.label(id)}` is not a point")
      }
    }
    "sketch_point" => {
      let ss = self.sketch_for(
        f,
        whole(fields.get("sketch")).unwrap_or(0),
        bare=true,
      )
      let id = text_in(fields, "point").unwrap_or("")
      match ss.sketch.point_index(id) {
        Some(i) if ss.sketch.point(i) is Some(p) => ss.plane.to_world(p)
        _ =>
          if ss.sketch.has_drawn_wires() {
            raise NotCovered("a point of a 3D curve")
          } else {
            raise Unknown("sketch point `\{id}`")
          }
      }
    }
    "edge" | "face" | "sketch_curve" => self.centre(f, json)
    "snap" => raise NotCovered("a point snapped to an edge or a face")
    "datum" => raise NotCovered("a reference to a placed component")
    _ => raise Invalid("pick a point, vertex or sketch point")
  }
}

///|
/// Where a construction a step runs to is.
priv enum ObjectAt {
  Point(@values.Vec3)
  Flat(@values.Plane)
}

///|
/// The construction plane, or the construction or sketch point, a step runs to (`object_at`).
fn Run::object_ref(
  self : Run,
  f : Feature,
  json : Json,
) -> ObjectAt raise Failure {
  let (kind, fields) = reference(Some(json))
  match kind {
    "plane" => Flat(self.plane(f, fields.get("plane"), 0).plane)
    _ => Point(self.spot(f, Some(json)))
  }
}

///|
/// The centre of a round edge or curve, a sphere or a torus (`centre`).
fn Run::centre(
  self : Run,
  f : Feature,
  json : Json?,
) -> @values.Vec3 raise Failure {
  let (kind, fields) = reference(json)
  match kind {
    "edge" => {
      let (_, _, edge, by) = self.picked_edge(f, fields)
      let round = edge_circle(edge) catch {
        NotCircular => raise Invalid("the edge is not circular")
        e => raise worded(e, no_words)
      }
      by.point(round.origin)
    }
    "sketch_curve" => {
      let ss = self.sketch_for(
        f,
        whole(fields.get("sketch")).unwrap_or(0),
        bare=true,
      )
      let id = text_in(fields, "curve").unwrap_or("")
      match ss.curve(id) {
        Some({ kind: Circle(c~, ..), .. }) | Some({ kind: Arc(c~, ..), .. }) => {
          guard ss.sketch.point(c) is Some(p) else {
            raise Unknown("curve `\{id}`")
          }
          ss.plane.to_world(p)
        }
        Some(_) => raise Invalid("sketch curve `\{id}` is not a circle or arc")
        None => raise Unknown("curve `\{id}`")
      }
    }
    "face" => {
      let hit = self.found_face(f, fields)
      match analytic_of(hit.face.surface) {
        Some(Ball(at, _)) => hit.by.point(at)
        Some(Ring(at, _, major, _)) if major >= 0.0 => hit.by.point(at)
        Some(_) => raise Invalid("the face is not a sphere or torus")
        None => raise NotCovered("the centre of a face like this")
      }
    }
    _ => raise Invalid("pick a circular edge, a sphere or a torus")
  }
}

///|
/// A reference as a plane (`plane`).
fn Run::side(
  self : Run,
  f : Feature,
  json : Json?,
  depth : Int32,
) -> FlatSide raise Failure {
  let (kind, fields) = reference(json)
  let whole_plane = (plane : @values.Plane, stored : Bool, left : Bool) => {
    ({ plane, placed: true, faced: true, stored, left, } : FlatSide)
  }
  match kind {
    "plane" => {
      let at = self.plane(f, fields.get("plane"), depth + 1)
      whole_plane(at.plane, at.stored, at.left)
    }
    "face" => self.flat_face(f, fields)
    "sketch_plane" =>
      whole_plane(
        self.sketch_for(f, whole(fields.get("sketch")).unwrap_or(0), bare=true).plane,
        false,
        false,
      )
    "datum" => raise NotCovered("a reference to a placed component")
    _ => raise Invalid("pick a plane or planar face")
  }
}

///|
/// A plane whose origin and side the result keeps.
fn FlatSide::whole(self : FlatSide) -> @values.Plane raise Failure {
  if !(self.placed && self.faced) {
    raise NotCovered("telling where a face was picked")
  }
  self.plane
}

///|
fn FlatSide::sided(self : FlatSide) -> @values.Plane raise Failure {
  if !self.faced {
    raise NotCovered("telling which way a face looks")
  }
  self.plane
}

///|
fn quoted_angle(self : Run, fields : Map[String, Json]) -> Double raise Failure {
  match expression_in(fields, "angle") {
    Some(angle) => self.document.val(angle, Angle)
    None => 0.0
  }
}

///|
/// A plane at an angle from `base` about a line.
fn Run::plane_at_angle(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  depth : Int32,
) -> SketchPlane raise Failure {
  let base = self.plane(f, fields.get("base"), depth + 1)
  let b = base.plane
  let angle = quoted_angle(self, fields)
  let axis = match field(fields, "line") {
    Some(_) => self.model_axis(f, fields.get("line"))
    None => {
      let o = self.document.placed_point(fields.get("axis_origin"))
      if !(o.is_finite() &&
        o.x.abs() <= 1.0e9 &&
        o.y.abs() <= 1.0e9 &&
        o.z.abs() <= 1.0e9) {
        raise Invalid("the plane's axis origin is out of range")
      }
      { origin: o, dir: vector_in(fields, "axis_dir"), }
    }
  }
  let direction_only = is_on(fields, "direction_only")
  let (at, d) = if direction_only {
    let n = b.normal()
    guard (axis.dir - n.scale(n.dot(axis.dir))).normalized() is Some(d) else {
      raise Invalid(
        "the axis is square to the plane, so it has no direction in the plane",
      )
    }
    let pivot = match field(fields, "pivot") {
      Some(_) => self.spot(f, fields.get("pivot"))
      None => b.origin
    }
    // Kept in the base, so that a pick slightly off it still turns about a line in it.
    (pivot - n.scale(n.dot(pivot - b.origin)), d)
  } else {
    guard axis.dir.normalized() is Some(d) else {
      raise Invalid("rotation axis")
    }
    (axis.origin, d)
  }
  let b = if is_on(fields, "through_axis") && !direction_only {
    if is_on(fields, "auto_base") {
      angle_axis_plane(b, at, d)
    } else {
      onto_axis(b, at, d)
    }
  } else {
    b
  }
  if !(@values.is_finite(angle) && at.is_finite()) {
    raise Invalid("an angle not finite")
  }
  let turn = Placement::rigid(@values.vec3_zero, at, d, angle)
  guard turn.plane(b) is Some(plane) else { raise Invalid("degenerate plane") }
  { ..base, plane, }
}

///|
/// The planes built from model geometry (`resolve_geo_plane`).
fn Run::geo_plane(
  self : Run,
  f : Feature,
  kind : String,
  fields : Map[String, Json],
  depth : Int32,
) -> SketchPlane raise Failure {
  let made = (plane : @values.Plane) => {
    ({ plane, stored: false, left: false, loose: false, } : SketchPlane)
  }
  let loosely = (loose : Bool, plane : @values.Plane) => {
    ..made(plane),
    loose,
  }
  let degenerate = Failure::Invalid("degenerate plane")
  match kind {
    "midplane" => {
      let a = self.side(f, fields.get("a"), depth)
      let b = self.side(f, fields.get("b"), depth)
      let refused = e => worded(e, no_words)
      let m = midplane(a.plane, b.plane) catch { e => raise refused(e) }
      let parallel = (p : @values.Plane, q : @values.Plane) => {
        (planes_meet(p, q) catch {
          ParallelPlanes => return true
          _ => return false
        })
        |> ignore
        false
      }
      let stored = a.stored || b.stored
      let left = a.left || b.left
      if !parallel(a.plane, b.plane) {
        a.sided() |> ignore
        b.sided() |> ignore
        return { plane: m, stored, left, loose: false, }
      }
      if !is_on(fields, "old_frame") {
        // Parallel to a world plane: in that plane's frame. The step to format 64 keeps the
        // midplanes of older designs as they were.
        for name in ["XY", "YZ", "XZ"] {
          if @values.Plane::named(name) is Some(world) && parallel(m, world) {
            let plane = plane_through_point(world, m.origin) catch {
              e => raise refused(e)
            }
            return { plane, stored, left, loose: false, }
          }
        }
      }
      a.whole() |> ignore
      { plane: m, stored, left, loose: false, }
    }
    "two_edges" => {
      let (a, a_sure) = self.line(f, fields.get("a"))
      let (b, b_sure) = self.line(f, fields.get("b"))
      // Which way the second runs counts only where they cross.
      let parallel = a.dir.cross(b.dir).len() <= 1.0e-9
      loosely(
        !(a_sure && (b_sure || parallel)),
        plane_through_lines(a, b) catch {
          NotCoplanar => raise Invalid("the edges are not in one plane")
          CollinearPoints => raise Invalid("the edges are on one line")
          e => raise worded(e, no_words)
        },
      )
    }
    "axis_point" => {
      let (axis, sure) = self.line(f, fields.get("axis"))
      let p = self.spot(f, fields.get("point"))
      loosely(
        !sure,
        plane_through_line_and_point(axis, p) catch {
          PointOnAxis =>
            if reference(fields.get("point")).0 == "edge" {
              raise NotCovered(
                "a plane through an axis and a round edge about it",
              )
            } else {
              raise Invalid(
                "the point is on the axis: pick a point off the axis to define a unique plane. For a plane square to the axis through this point, use Plane Through Point",
              )
            }
          e => raise worded(e, no_words)
        },
      )
    }
    "three_points" => {
      let a = self.spot(f, fields.get("a"))
      let b = self.spot(f, fields.get("b"))
      let c = self.spot(f, fields.get("c"))
      made(
        plane_through_points(a, b, c) catch {
          CollinearPoints | CoincidentPoints =>
            raise Invalid("the three points are on one line")
          e => raise worded(e, no_words)
        },
      )
    }
    "tangent" => {
      if field(fields, "point") is Some(_) {
        if field(fields, "reference") is Some(_) {
          raise Invalid(
            "a point places the plane where it touches, and a reference turns it: give one or the other",
          )
        }
        raise NotCovered("a plane touching a face at a point")
      }
      let (kind, face) = reference(fields.get("face"))
      if kind != "face" {
        raise NotCovered("a plane touching something other than a face")
      }
      let hit = self.found_face(f, face)
      guard analytic_of(hit.face.surface) is Some(surface) else {
        raise NotCovered("a plane touching a face like this")
      }
      if surface is Flat(_, _) && !self.flat_face(f, face).faced {
        raise NotCovered("telling which way a face looks")
      }
      let words = (e : DatumRefusal) => {
        match e {
          ReferenceAlongAxis =>
            Some(
              "the reference is square to the face's axis: every plane tangent to the face meets it at a right angle",
            )
          NoAxis =>
            Some(
              "a sphere has no axis to turn the plane about: leave the angle out",
            )
          PointOnAxis => Some("the point is on the face's axis")
          _ => None
        }
      }
      let at = into_body(hit.by, vector_in(fields, "at"))
      let at = match field(fields, "reference") {
        None => at
        Some(_) => {
          // Only its direction counts, to either side.
          let side = self.side(f, fields.get("reference"), depth)
          let angle = quoted_angle(self, fields)
          if !@values.is_finite(angle) {
            raise Invalid("the angle is not a number")
          }
          guard hit.by.inverse() is Some(back) else { raise degenerate }
          let towards = back.vector(side.plane.normal())
          // The angle turns about the axis, whose sense is the record's.
          if angle != 0.0 && !(surface is (Flat(_, _) | Ball(_, _))) {
            raise NotCovered("a tangent plane turned from its reference")
          }
          surface.facing(at, towards, angle) catch {
            e => raise worded(e, words)
          }
        }
      }
      let foot = surface.foot(at) catch { e => raise worded(e, words) }
      let foot = foot.placed(hit.by)
      guard plane_from_normal(foot.origin, foot.dir) is Some(plane) else {
        raise degenerate
      }
      made(plane)
    }
    "along_path" => made(self.plane_along(f, fields))
    "perpendicular" => {
      let base = self.side(f, fields.get("plane"), depth)
      let (l, sure) = self.line(f, fields.get("line"))
      let side = base.plane
      let plane = plane_perpendicular_through_line(side, l) catch {
        LineSquareToPlane =>
          raise Invalid(
            "the line is square to the plane: every plane through it is perpendicular; pick a line in or along the plane",
          )
        e => raise worded(e, no_words)
      }
      {
        plane,
        stored: base.stored,
        left: base.left,
        loose: !(sure && base.faced),
      }
    }
    "square_to_line" => {
      let (l, sure) = self.line(f, fields.get("line"))
      guard plane_from_normal(self.spot(f, fields.get("point")), l.dir)
        is Some(plane) else {
        raise Invalid("the line has no direction")
      }
      loosely(!sure, plane)
    }
    "through_point" => {
      let base = self.plane(f, fields.get("base"), depth + 1, any_frame=true)
      let p = self.spot(f, fields.get("point"))
      let plane = plane_through_point(base.plane, p) catch {
        e => raise worded(e, no_words)
      }
      { ..base, plane, }
    }
    other => raise NotCovered("a plane of kind `\{other}`")
  }
}

///|
/// The axis a construction axis defines (`resolve_axis`).
fn Run::defined_axis(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> (Line, Bool) raise Failure {
  match text_in(def, "type") {
    Some("through_face") => self.line(f, def.get("face"))
    Some("edge") => {
      let (kind, fields) = reference(def.get("edge"))
      if kind != "edge" {
        return self.line(f, def.get("edge"))
      }
      let (body, brep, edge, by) = self.picked_edge(f, fields)
      let line = edge_line(edge) catch {
        NotStraight => raise Invalid("the edge is not straight")
        e => raise worded(e, no_words)
      }
      (line.placed(by), self.runs_as_made(body.shape, brep, edge))
    }
    Some("normal_to_face") => {
      let (kind, face) = reference(def.get("face"))
      if kind != "face" {
        raise NotCovered("an axis square to something other than a face")
      }
      let hit = self.found_face(f, face)
      guard analytic_of(hit.face.surface) is Some(surface) else {
        raise NotCovered("an axis square to a face like this")
      }
      let sure = !(surface is Flat(_, _)) || self.flat_face(f, face).faced
      let p = into_body(hit.by, self.spot(f, def.get("point")))
      let foot = surface.foot(p) catch {
        PointOnAxis => raise Invalid("the point is on the face's axis")
        e => raise worded(e, no_words)
      }
      (foot.placed(hit.by), sure)
    }
    Some("two_planes") => {
      let a = self.side(f, def.get("a"), 0)
      let b = self.side(f, def.get("b"), 0)
      let line = planes_meet(a.plane, b.plane) catch {
        e => raise worded(e, no_words)
      }
      (line, a.faced && b.faced)
    }
    Some("two_points") => {
      let a = self.spot(f, def.get("a"))
      let b = self.spot(f, def.get("b"))
      let line = line_through_points(a, b) catch {
        CoincidentPoints => raise Invalid("the two points coincide")
        e => raise worded(e, no_words)
      }
      (line, true)
    }
    _ => raise NotCovered("a construction axis of this kind")
  }
}

///|
/// The point a construction point defines (`resolve_point`).
fn Run::defined_point(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> @values.Vec3 raise Failure {
  match text_in(def, "type") {
    Some("at") => self.spot(f, def.get("point"))
    Some("center") => self.centre(f, def.get("of"))
    Some("two_edges") => {
      let a = self.line(f, def.get("a")).0
      let b = self.line(f, def.get("b")).0
      (lines_closest(a, b) catch {
        ParallelLines => raise Invalid("the edges are parallel")
        e => raise worded(e, no_words)
      }).0
    }
    Some("three_planes") => {
      let a = self.side(f, def.get("a"), 0).plane
      let b = self.side(f, def.get("b"), 0).plane
      let c = self.side(f, def.get("c"), 0).plane
      three_planes(a, b, c) catch {
        ParallelPlanes => raise Invalid("two of the planes are parallel")
        ParallelLines => raise Invalid("the planes don't meet in a point")
        e => raise worded(e, no_words)
      }
    }
    Some("edge_and_plane") => {
      let (kind, fields) = reference(def.get("edge"))
      if kind == "edge" {
        let (_, _, edge, _) = self.picked_edge(f, fields)
        guard edge.curve is Line(..) else {
          raise NotCovered("where a curved edge crosses a plane")
        }
      } else if !(kind is ("world" | "axis" | "sketch_curve")) {
        raise NotCovered("where a line like this crosses a plane")
      }
      let line = self.line(f, def.get("edge")).0
      let plane = self.side(f, def.get("plane"), 0).plane
      line_meets_plane(line, plane) catch {
        LineParallelToPlane =>
          raise Invalid("the edge is parallel to the plane")
        e => raise worded(e, no_words)
      }
    }
    Some("average") => {
      let points = list_in(def, "points")
      if points.length() < 2 {
        raise Invalid(
          "a point at the average of points needs two or more points",
        )
      }
      let mut sum = @values.vec3_zero
      for p in points {
        sum = sum + self.spot(f, Some(p))
      }
      sum.scale(1.0 / points.length().to_double())
    }
    Some("along_path") => self.point_along(f, def)
    _ => raise NotCovered("a construction point of this kind")
  }
}

///|
/// The bodies a construction lies on, none when a pick of it is on none (`source_bodies`).
fn Run::source_bodies(
  self : Run,
  f : Feature,
  picks : Array[Json],
) -> Array[String] raise Failure {
  let out = []
  for json in picks {
    let (kind, fields) = reference(Some(json))
    let found = match kind {
      "face" =>
        self.found_faces(f, fields).map(hit => hit.body.name)[:1].to_owned()
      "edge" => [self.picked_edge(f, fields).0.name]
      "vertex" =>
        match list_in(fields, "edges") {
          [String(name), ..] =>
            [self.found_edge(f, name, vector_in(fields, "at")).0.name]
          _ => []
        }
      "axis" | "construct_point" =>
        match self.constructs.get(whole(fields.get("feature")).unwrap_or(0)) {
          Some(made) => made.bodies
          None => []
        }
      _ => []
    }
    if found.is_empty() {
      return []
    }
    for name in found {
      if !out.contains(name) {
        out.push(name)
      }
    }
  }
  out
}

///|
/// A step that makes a plane, an axis or a point.
fn Run::construction_step(self : Run, f : Feature) -> Outcome raise Failure {
  if f.kind == "construction_plane" {
    let at = self.plane(f, f.fields.get("plane"), 0, any_frame=true)
    self.constructs[f.id] = {
      component: f.component,
      geometry: Flat(at),
      bodies: [],
    }
    return Sketch(plane=at.plane, stored=at.stored)
  }
  guard f.fields.get("def") is Some(Object(def)) else {
    raise Invalid("damaged design: the construction is not whole")
  }
  let picks = []
  for name in ["face", "edge", "point", "a", "b", "c", "of", "plane"] {
    if def.get(name) is Some(Object(_) as pick) {
      picks.push(pick)
    }
  }
  let geometry = if f.kind == "construction_axis" {
    let (line, sure) = self.defined_axis(f, def)
    let line = if is_on(f.fields, "reverse") {
      { ..line, dir: -line.dir, }
    } else {
      line
    }
    Geometry::Axis(line, sure)
  } else {
    Spot(self.defined_point(f, def))
  }
  self.constructs[f.id] = {
    component: f.component,
    geometry,
    bodies: self.source_bodies(f, picks),
  }
  Made
}

///|
/// The line a move turns about when an edge or a face was picked for it, in the frame of the
/// bodies moved (`move_turn_line`).
fn Run::turn_line(
  self : Run,
  f : Feature,
  names : Array[String],
  saved : Line,
) -> Line raise Failure {
  let lost = (why : String) => {
    self.notes.push(
      "the edge this turn was picked on was not found (\{why}): it turns about where that edge was",
    )
    saved
  }
  let found = self.model_axis(f, f.fields.get("rotate_about")) catch {
    NotCovered(_) as e => raise e
    e => return lost(e.message())
  }
  let found = match names.iter().filter_map(n => self.find(n)).next() {
    None => found
    Some(i) => {
      let by = self.seen_from(f, self.bodies[i])
      if by.is_identity() {
        found
      } else {
        guard by.inverse() is Some(back) else {
          raise Invalid("the component has a singular placement")
        }
        { origin: back.point(found.origin), dir: back.vector(found.dir), }
      }
    }
  }
  // The found line, pointing the way the saved one did.
  match @geom.directed_unit(found.dir) {
    Some(d) if found.origin.is_finite() &&
      saved.dir.is_finite() &&
      saved.dir.len() > 1.0e-9 =>
      { ..found, dir: if d.dot(saved.dir) < 0.0 { -d } else { d }, }
    _ => lost("it has no direction")
  }
}

///|
/// Takes the constructions built on the bodies a step moved along with them
/// (`move_constructions_with`).
fn Run::carry_constructs(
  self : Run,
  f : Feature,
  names : Array[String],
  motion : Placement,
) -> Unit {
  let ids = (name : String) => {
    list_in(f.fields, name).filter_map(id => whole(Some(id)))
  }
  let carried = ids("carry")
  let left = ids("leave")
  for id, made in self.constructs {
    if left.contains(id) {
      continue
    }
    let on = if carried.contains(id) {
      names.get(0)
    } else if made.bodies.all(b => names.contains(b)) {
      made.bodies.get(0)
    } else {
      None
    }
    guard on is Some(name) && self.find(name) is Some(i) else { continue }
    let body = self.world(self.bodies[i])
    let frame = self.document.component_transform(made.component)
    let by = if body == frame {
      motion
    } else {
      guard body.inverse() is Some(body_back) &&
        frame.inverse() is Some(frame_back) else {
        continue
      }
      frame_back.times(body).times(motion.times(body_back.times(frame)))
    }
    let geometry = match made.geometry {
      Flat(at) =>
        match by.plane(at.plane) {
          Some(plane) => Geometry::Flat({ ..at, plane, })
          None => continue
        }
      Axis(line, sure) =>
        Axis({ origin: by.point(line.origin), dir: by.vector(line.dir), }, sure)
      Spot(p) => Spot(by.point(p))
    }
    self.constructs[id] = { ..made, geometry, }
  }
}
