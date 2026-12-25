// Occurrences that follow other things of the design when it changes: those moved by expressions
// (`follow_expressed_moves` of `crates/engine/src/cmd/component.rs`) and those kept at the mirror
// image of another (`crates/doc/src/occurrence_mirror.rs`).

///|
/// The most mirror images a design keeps (`MAX_MIRRORS`).
const MAX_MIRRORS : Int32 = 10000

///|
/// The most bodies a component's box gathers (`MAX_SHAPE_BODIES`).
const MAX_SHAPE_BODIES : Int32 = 10000

///|
const MOVE_NOT_FOLLOWED : String = "It may stand elsewhere: it was moved by an expression, and following that after a change can't be done yet"

///|
const IMAGE_NOT_FOLLOWED : String = "It may stand elsewhere: it is the mirror image of another part, and following that after a change can't be done yet"

///|
/// An occurrence kept at the mirror image of another (`OccurrenceMirror`).
priv struct MirrorImage {
  occurrence : UInt64
  source : UInt64
  plane : Json?
  /// The component the plane is in.
  frame : UInt64
  /// The reflection in the part's own frame that follows the mirror.
  own : Placement?
}

///|
fn Document::mirror_images(self : Document) -> Array[MirrorImage] {
  let out = []
  for item in list_in(object_in(self.root.get("assembly")), "mirrors") {
    let fields = object_in(Some(item))
    out.push({
      occurrence: whole(fields.get("occurrence")).unwrap_or(0),
      source: whole(fields.get("source")).unwrap_or(0),
      plane: fields.get("plane"),
      frame: whole(fields.get("frame")).unwrap_or(0),
      own: fields.get("local").bind(m => Placement::read(m)),
    })
  }
  out
}

///|
/// The mirror images that are there, each with the occurrence it follows
/// (`mirror_occurrence_sources`).
fn Document::image_sources(
  self : Document,
  inactive : Set[UInt64],
) -> Map[UInt64, UInt64] {
  let out : Map[UInt64, UInt64] = Map([])
  let images = self.mirror_images()
  if images.is_empty() {
    return out
  }
  let present : Set[UInt64] = Set([])
  for o in self.occurrences {
    if !inactive.contains(o.id) {
      present.insert(o.id)
    }
  }
  for m in images.iter().take(MAX_MIRRORS.to_int()) {
    if m.occurrence != m.source &&
      present.contains(m.occurrence) &&
      present.contains(m.source) &&
      !out.contains(m.occurrence) {
      out[m.occurrence] = m.source
    }
  }
  out
}

///|
fn Placement::to_json_columns(self : Placement) -> Json {
  Json::array(self.columns.map(c => Json::array(c.map(v => Json::number(v)))))
}

///|
/// Whether it turns a part inside out and keeps its size (`is_reflection`).
fn Placement::is_reflection(self : Placement) -> Bool {
  let m = self.columns
  m.all(column => column.all(@values.is_finite)) &&
  m[3][0].abs() <= 1.0e9 &&
  m[3][1].abs() <= 1.0e9 &&
  m[3][2].abs() <= 1.0e9 &&
  m[0][3].abs() < 1.0e-9 &&
  m[1][3].abs() < 1.0e-9 &&
  m[2][3].abs() < 1.0e-9 &&
  (m[3][3] - 1.0).abs() < 1.0e-9 &&
  self.deviation() < 1.0e-6 &&
  self.determinant() < 0.0
}

///|
/// What the expressions of a move give now, in place of `at`.
fn Document::lengths_now(
  self : Document,
  expressions : Json?,
  at : Json?,
) -> Array[Double] raise Failure {
  let out = match at {
    Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) => [x, y, z]
    _ => [0.0, 0.0, 0.0]
  }
  if expressions is Some(Array(list)) {
    for i in 0..<3 {
      if list.get(i) is Some(String(e)) {
        let v = self.val(e, Length)
        if !@values.is_finite(v) || v.abs() > 1.0e9 {
          raise Failure::Invalid("`\{e}` gives \{v}")
        }
        out[i] = v
      }
    }
  }
  out
}

///|
/// Moves the occurrences whose moves were typed as expressions by what these give more or less
/// now. Whether that changed the design. A move whose expressions don't work out leaves its
/// occurrence where it is.
fn Model::follow_moves(self : Model) -> Bool raise @design.DesignError {
  let document = self.run.document
  if document.has_captures() ||
    !list_in(document.root, "occurrences").any(o => {
      !list_in(object_in(Some(o)), "expressed_moves").is_empty()
    }) {
    return false
  }
  let numbers = (l : Array[Double]) => Json::array(l.map(v => Json::number(v)))
  let vector = (l : Array[Double]) => @values.vec3(l[0], l[1], l[2])
  let root = self.design.root()
  let mut changed = false
  for item in list_in(root, "occurrences") {
    guard item is Object(o) &&
      o.get("transform").bind(m => Placement::read(m)) is Some(transform) else {
      continue
    }
    let grounded = is_on(o, "grounded")
    let mut shift = @values.vec3_zero
    let now = []
    for m in list_in(o, "expressed_moves") {
      guard m is Object(m) else { continue }
      let was = [m.get("at"), m.get("origin_at")].map(at => {
        self.run.document.lengths_now(None, at) catch {
          _ => [0.0, 0.0, 0.0]
        }
      })
      let next = [
        document.lengths_now(m.get("translate"), m.get("at")),
        document.lengths_now(m.get("origin"), m.get("origin_at")),
      ] catch {
        _ => was
      }
      if !grounded || is_on(m, "grounded_ok") {
        let placed = (name : String) => {
          m
          .get(name)
          .bind(m => Placement::read(m))
          .unwrap_or(Placement::identity())
        }
        let about = vector(next[1]) - vector(was[1])
        let kept = about - placed("rotation").vector(about)
        shift = shift +
          placed("frame").vector(vector(next[0]) - vector(was[0]) + kept)
      }
      now.push((m, was, next))
    }
    let at = transform.point(@values.vec3_zero) + shift
    if shift != @values.vec3_zero {
      if [at.x, at.y, at.z].any(v => !@values.is_finite(v) || v.abs() > 1.0e9) {
        continue
      }
      let columns = transform.columns.map(c => c.copy())
      columns[3][0] = at.x
      columns[3][1] = at.y
      columns[3][2] = at.z
      o["transform"] = { columns, }.to_json_columns()
      changed = true
    }
    for move_ in now {
      let (m, was, next) = move_
      if was != next {
        m["at"] = numbers(next[0])
        if next[1] == [0.0, 0.0, 0.0] {
          m.remove("origin_at")
        } else {
          m["origin_at"] = numbers(next[1])
        }
        changed = true
      }
    }
  }
  if changed {
    self.design.take_root(root)
  }
  changed
}

///|
/// The plane of a mirror in the frame of the component it is kept in, on its face as it is now.
fn Run::mirror_plane(
  self : Run,
  inactive : Set[UInt64],
  f : Feature,
  json : Json?,
  depth : Int32,
) -> @values.Plane raise Failure {
  if depth > 32 {
    raise Invalid("plane offsets nested too deeply")
  }
  if json is Some(Object(fields)) {
    match text_in(fields, "type") {
      Some("face") => return self.attached_plane(inactive, f, fields)
      Some("offset") => {
        let base = self.mirror_plane(inactive, f, fields.get("base"), depth + 1)
        guard expression_in(fields, "distance") is Some(distance) else {
          raise Invalid("damaged design: a plane has no `distance`")
        }
        return base.offset(self.document.val(distance, Length))
      }
      Some("flipped") =>
        return self
          .mirror_plane(inactive, f, fields.get("base"), depth + 1)
          .flipped(is_on(fields, "about_y"))
      _ => ()
    }
  }
  let at = self.plane(f, json, depth, any_frame=true)
  let held = match json {
    // A construction plane on a face stays where it was saved, which is right while its face does.
    Some(Object({ "type": String("construction"), "feature": id, .. })) =>
      if self.document.feature(whole(Some(id)).unwrap_or(0)) is Some(made) &&
        self.document.on_a_face(made.fields.get("plane"), depth) {
        guard self.constructs.get(made.id) is Some({ geometry: Flat(own), .. }) else {
          raise NotCovered("finding the plane of a mirror again")
        }
        let now = self.mirror_plane(
          inactive,
          frame_of(made.component),
          made.fields.get("plane"),
          depth + 1,
        )
        let n = own.plane.normal()
        n.cross(now.normal()).len() <= 1.0e-9 &&
        (now.origin - own.plane.origin).dot(n).abs() <= 1.0e-9
      } else {
        true
      }
    json => !self.document.on_a_face(json, depth)
  }
  if at.left || !held {
    raise NotCovered("finding the plane of a mirror again")
  }
  at.plane
}

///|
/// Whether a saved plane is on a face, or built on one that is.
fn Document::on_a_face(self : Document, json : Json?, depth : Int32) -> Bool {
  match json {
    Some(Object({ "type": String("face"), .. })) => true
    Some(Object({ "base": base, .. })) if depth < 32 =>
      self.on_a_face(Some(base), depth + 1)
    Some(Object({ "type": String("construction"), "feature": id, .. })) if depth <
      32 =>
      self.feature(whole(Some(id)).unwrap_or(0)) is Some(made) &&
      self.on_a_face(made.fields.get("plane"), depth + 1)
    _ => false
  }
}

///|
/// Where the occurrences of `path` put the last one's component (`EmbossFace::component_frame`).
/// Those `inactive` aren't placed now.
fn Document::path_frame(
  self : Document,
  inactive : Set[UInt64],
  component : UInt64,
  path : Array[UInt64],
) -> Placement raise Failure {
  if path.is_empty() {
    return self.component_transform(component)
  }
  let mut at = Placement::identity()
  let mut c = 0UL
  for id in path {
    guard self.occurrences.iter().find_first(o => o.id == id) is Some(o) &&
      o.parent == c &&
      !inactive.contains(id) else {
      raise Invalid("the path to a face no longer leads to it")
    }
    at = at.times(o.transform)
    c = o.component
  }
  if c != component {
    raise Invalid("the path to a face no longer leads to it")
  }
  at
}

///|
/// Whether a body isn't there as the step that made the face held isn't: deleted or suppressed.
fn Run::gone_with_its_step(
  self : Run,
  name : String,
  target : Map[String, Json],
) -> Bool {
  let made = match whole(target.get("origin_feature")) {
    Some(id) => self.document.feature(id).map(f => !f.suppressed)
    None => Some(true)
  }
  !made.unwrap_or(false) &&
  !self.bodies.iter().any(b => b.name.has_prefix("\{name} ("))
}

///|
/// The plane of an attached face, as its body has it now, seen from the frame of `f`
/// (`resolve_face_anchor`). Its normal may point to either side.
fn Run::attached_plane(
  self : Run,
  inactive : Set[UInt64],
  f : Feature,
  fields : Map[String, Json],
) -> @values.Plane raise Failure {
  let lost = Failure::NotCovered("finding the plane of a mirror again")
  guard fields.get("anchor") is Some(Object(anchor)) &&
    held_target(fields) is Some(target) &&
    text_in(target, "body") is Some(name) &&
    !is_on(anchor, "moved_frame") else {
    raise lost
  }
  guard self.find(name) is Some(at) else {
    raise if self.gone_with_its_step(name, target) {
      Invalid("the face `\{name}` had is gone")
    } else {
      lost
    }
  }
  let body = self.bodies[at]
  if body.differs() ||
    body.component != whole(anchor.get("component")).unwrap_or(0) {
    raise lost
  }
  let author_path = numbers_in(anchor, "author_path")
  if f.component != 0 && author_path.is_empty() {
    raise lost
  }
  let document = self.document
  let path = numbers_in(anchor, "path")
  let seen = if f.component == body.component &&
    path == author_path &&
    field(anchor, "placement") is None {
    Placement::identity()
  } else {
    guard document.path_frame(inactive, f.component, author_path).inverse()
      is Some(back) else {
      raise lost
    }
    let source = document.path_frame(inactive, body.component, path)
    match field(anchor, "placement") {
      None => back.times(source)
      Some(json) => {
        guard Placement::read(json) is Some(placement) else { raise lost }
        placement
      }
    }
  }
  let by = match document.offset(body.name) {
    Some(offset) => seen.times(offset)
    None => seen
  }
  let kind = match target.get("certificate") {
    Some(Object(certificate)) => text_in(certificate, "kind")
    _ => None
  }
  let n = stored_plane(fields.get("plane")).normal()
  let own = [text_in(target, "name"), text_in(fields, "name")].filter_map(n => n)
  // A cap held by its curves may be at the other end now, under another name.
  let caps = if kind is Some("extrude_cap") {
    let maker = own
      .get(0)
      .unwrap_or("")
      .split(":")
      .next()
      .map_or("", v => v.to_owned())
    ["top", "bottom", "start", "end"].map(role => "\{maker}:\{role}")
  } else {
    []
  }
  for name in own + caps {
    let looked : Map[String, Json] = {
      "name": Json::string(name),
      "at": Json::array([
        Json::number(0.0),
        Json::number(0.0),
        Json::number(0.0),
      ]),
      "body": Json::string(body.name),
    }
    let found = self.found_faces(f, looked) catch { _ => continue }
    let sides = []
    for hit in found {
      guard flat_side(hit.face.surface) is Some((p, m)) &&
        looks_out(hit.brep, hit.face) is Some(out) else {
        raise lost
      }
      sides.push((by.point(p), by.vector(if out { m } else { -m })))
    }
    guard sides is [(p, m), ..] else { continue }
    if caps.is_empty() || (m - n).len() <= 1.0e-9 {
      if sides.all(side => {
          side.1.dot(m) >= 1.0 - 1.0e-8 && (side.0 - p).dot(m).abs() <= 1.0e-7
        }) &&
        plane_from_normal(p, m) is Some(plane) {
        return plane
      }
      raise lost
    }
  }
  raise lost
}

///|
/// What a component shows: its bodies and those of the components in it, each with where it is in
/// the component's own frame (`component_shape`), by their places among the bodies.
fn Seats::shown_parts(
  self : Seats,
  component : UInt64,
  inactive : Set[UInt64],
) -> Array[(Int32, Placement)] raise Failure {
  let document = self.run.document
  let out = []
  let stack = [(component, Placement::identity(), 0)]
  while stack.pop() is Some((c, at, depth)) {
    if depth > 64 || out.length() >= MAX_SHAPE_BODIES {
      break
    }
    for i, body in self.run.bodies {
      if body.component != c {
        continue
      }
      if body.differs() {
        raise NotCovered(
          "the middle of `\{body.name}`, which isn't rebuilt as SolidCraft makes it,",
        )
      }
      let at = match document.offset(body.name) {
        Some(offset) => at.times(offset)
        None => at
      }
      out.push((i, at))
    }
    if c != 0 {
      for o in document.occurrences {
        if o.parent == c && !inactive.contains(o.id) {
          stack.push((o.component, at.times(o.transform), depth + 1))
        }
      }
    }
  }
  out
}

///|
/// The box of what a component shows, the components in it too, in its own frame
/// (`ComponentShape::bounds`); `None` where it shows nothing.
fn Seats::shown_box(
  self : Seats,
  component : UInt64,
  inactive : Set[UInt64],
) -> Box? raise Failure {
  let mut out : Box? = None
  for part in self.shown_parts(component, inactive) {
    let (i, at) = part
    let body = self.run.bodies[i]
    let brep = if at.is_identity() {
      self.finder.table(i).brep
    } else {
      guard EdgeTable::of(body.shape.at(at), makers=self.run.makers())
        is Some(table) else {
        raise NotCovered("the middle of `\{body.name}`")
      }
      table.brep
    }
    let own = exact_box(brep)
    out = Some(
      match out {
        None => own
        Some(box) =>
          {
            lo: @values.vec3(
              fmin(box.lo.x, own.lo.x),
              fmin(box.lo.y, own.lo.y),
              fmin(box.lo.z, own.lo.z),
            ),
            hi: @values.vec3(
              fmax(box.hi.x, own.hi.x),
              fmax(box.hi.y, own.hi.y),
              fmax(box.hi.z, own.hi.z),
            ),
          }
      },
    )
  }
  out
}

///|
/// Something in the frame of a component that isn't a step of the timeline.
fn frame_of(component : UInt64) -> Feature {
  {
    id: 0,
    name: "the mirror",
    kind: "mirror",
    component,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
}

///|
/// Where a mirror puts its occurrence within that one's parent (`placed_by`): the source's place
/// in the world reflected in the plane, after a reflection of the part in a plane of its own.
fn Seats::image_place(
  self : Seats,
  inactive : Set[UInt64],
  image : MirrorImage,
  source : Occurrence,
  target : Occurrence,
  world : Placement,
  middle : (UInt64, Int32) -> @values.Plane? raise Failure,
) -> Placement raise Failure {
  let document = self.run.document
  guard image.own is Some(own) && own.is_reflection() else {
    raise Invalid("a mirror's own reflection is not a reflection")
  }
  guard document
    .component_transform(image.frame)
    .plane(
      self.run.mirror_plane(inactive, frame_of(image.frame), image.plane, 0),
    )
    is Some(plane) else {
    raise Invalid("the mirror plane is degenerate")
  }
  // Another placement of the same part turns over in the middle the part has now.
  let mut own = own
  if source.component == target.component {
    for axis in 0..<3 {
      if own.columns[axis][axis] < 0.0 {
        if middle(target.component, axis) is Some(plane) {
          own = Placement::reflection(plane)
        }
        break
      }
    }
  }
  guard document.component_transform(target.parent).inverse() is Some(back) else {
    raise Invalid("the mirrored occurrence's parent is singular")
  }
  let at = back.times(Placement::reflection(plane).times(world).times(own))
  if !at.is_placement() {
    raise Invalid("the mirrored placement is not a rigid move")
  }
  at
}

///|
/// The mirror images that stand elsewhere now, those of an occurrence that is gone, by their
/// place in the list, and why others can't be followed.
fn Model::moved_images(
  self : Model,
) -> (Map[UInt64, Placement], Set[Int32], Map[UInt64, String]) {
  let document = self.run.document
  let moved : Map[UInt64, Placement] = Map([])
  let gone : Set[Int32] = Set([])
  let behind : Map[UInt64, String] = Map([])
  let seats = self.seats()
  let by_id : Map[UInt64, Occurrence] = Map([])
  for o in document.occurrences {
    if !by_id.contains(o.id) {
      by_id[o.id] = o
    }
  }
  let inactive = self.run.inactive_at(self.marker)
  let middles : Map[(UInt64, Int32), @values.Plane?] = Map([])
  let middle = (component : UInt64, axis : Int32) => {
    match middles.get((component, axis)) {
      Some(found) => found
      None => {
        let found = match seats.shown_box(component, inactive) {
          None => None
          Some(box) =>
            plane_from_normal(
              (box.lo + box.hi).scale(0.5),
              [@values.vec3_x, @values.vec3_y, @values.vec3_z][axis],
            )
        }
        middles[(component, axis)] = found
        found
      }
    }
  }
  let images = document.mirror_images()
  let worlds = seats.setting().worlds() catch { _ => Map([]) }
  for k, image in images {
    if k >= MAX_MIRRORS {
      break
    }
    guard by_id.get(image.occurrence) is Some(target) &&
      by_id.get(image.source) is Some(source) &&
      image.occurrence != image.source else {
      gone.insert(k)
      continue
    }
    try {
      guard worlds.get(image.source) is Some(world) else {
        raise Failure::Invalid("occurrence transform")
      }
      let at = seats.image_place(
        inactive,
        image,
        source,
        target,
        { columns: world.columns(), },
        middle,
      )
      let mut same = true
      for i in 0..<4 {
        for j in 0..<4 {
          same = same &&
            (at.columns[i][j] - target.transform.columns[i][j]).abs() < 1.0e-12
        }
      }
      if !same {
        moved[image.occurrence] = at
      }
    } catch {
      NotCovered(_) => behind[image.occurrence] = IMAGE_NOT_FOLLOWED
      // SolidCraft leaves it where it is as well: the plane is gone, say.
      _ => ()
    }
  }
  (moved, gone, behind)
}

///|
/// Puts every mirror image where its source and plane have it now, and drops the mirrors whose
/// occurrence or source is gone. The copies of components follow, but `jointed`, which joints
/// place; without `jointed` they stay. Says on what can't be followed that it may stand elsewhere.
fn Model::follow_mirrors(
  self : Model,
  jointed : Set[UInt64]?,
) -> Unit raise @design.DesignError {
  if self.run.document.has_captures() {
    self.run.behind = self.run.document.may_be_behind()
    return
  }
  let mut behind : Map[UInt64, String] = Map([])
  // SolidCraft refreshes a design twice after a change: an image of a copy that follows an image
  // comes with the second.
  for _ in 0..<2 {
    let (any, not_followed) = self.follow_mirrors_once()
    behind = not_followed
    guard any && jointed is Some(jointed) && self.copies_components() else {
      break
    }
    self.place_copies(jointed)
  }
  self.run.behind = behind
}

///|
/// Whether a mirror image moved, or a mirror went, and why others can't be followed. An image of
/// an image takes a pass more, so the passes repeat until nothing moves.
fn Model::follow_mirrors_once(
  self : Model,
) -> (Bool, Map[UInt64, String]) raise @design.DesignError {
  let mut any = false
  let passes = self.run.document.mirror_images().length()
  for _ in 0..<=passes {
    if self.run.document.mirror_images().is_empty() {
      return (any, Map([]))
    }
    let (moved, gone, behind) = self.moved_images()
    if moved.is_empty() && gone.is_empty() {
      return (any, behind)
    }
    let root = self.design.root()
    for item in list_in(root, "occurrences") {
      if item is Object(o) &&
        whole(o.get("id")) is Some(id) &&
        moved.get(id) is Some(at) {
        o["transform"] = at.to_json_columns()
      }
    }
    if !gone.is_empty() && root.get("assembly") is Some(Object(assembly)) {
      let kept = []
      for k, item in list_in(assembly, "mirrors") {
        if !gone.contains(k) {
          kept.push(item)
        }
      }
      if kept.is_empty() {
        assembly.remove("mirrors")
        if assembly.is_empty() {
          root.remove("assembly")
        }
      } else {
        assembly["mirrors"] = Json::array(kept)
      }
    }
    self.design.take_root(root)
    self.work_out(AsSaved)
    any = true
  }
  (any, self.moved_images().2)
}

///|
/// The mirror images that don't stand where their source and plane have them, or may not.
fn Model::images_to_follow(self : Model) -> Map[UInt64, String] {
  if self.run.document.has_captures() {
    return self.run.document.may_be_behind()
  }
  if self.run.document.mirror_images().is_empty() {
    return Map([])
  }
  let (moved, _, behind) = self.moved_images()
  for id in moved.keys() {
    behind[id] = IMAGE_NOT_FOLLOWED
  }
  behind
}

///|
/// The occurrences moved by expressions or kept at a mirror image, which don't follow a change
/// of a design with captured positions yet.
fn Document::may_be_behind(self : Document) -> Map[UInt64, String] {
  let out : Map[UInt64, String] = Map([])
  for item in list_in(self.root, "occurrences") {
    let o = object_in(Some(item))
    if !list_in(o, "expressed_moves").is_empty() &&
      whole(o.get("id")) is Some(id) {
      out[id] = MOVE_NOT_FOLLOWED
    }
  }
  for image in self.mirror_images() {
    out[image.occurrence] = IMAGE_NOT_FOLLOWED
  }
  out
}
