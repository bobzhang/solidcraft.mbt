// Drilled holes: where one is placed, which way it goes, and the bodies it cuts. Ported from
// the Hole arm of `eval_feature_kind`, `hole_spots`, `single_hole_position`, `hole_depth_to`,
// `sketch_hole_spots` and `hole_dir_into_face` of `crates/doc/src/eval.rs`; `hole_tools.mbt`
// has the start on the surface and the tools.
//
// Modelled threads, hardware, reference edges, far-side seats, head clearances and holes to a
// construction are `NotCovered`.

///|
/// The fields a hole may have for this package to drill it.
let hole_fields : Array[String] = [
  "at", "body_names", "clearance", "component", "depth", "diameter", "direction",
  "face_names", "from_position", "hand", "hardware", "hole", "id", "mirror_outward",
  "name", "name_kept_by", "old_surface_start", "param_names", "participants", "points",
  "position", "suppressed", "thread", "thread_class", "thread_depth", "to", "to_ref",
  "type", "requested_body_names",
]

///|
/// A hole as it was drilled, for copies of it.
priv struct Drilled {
  /// Where it was placed, with what the names of its faces have for the sketch point there.
  spots : Array[(@values.Vec3, String)]
  direction : @values.Vec3
  /// The normal of the sketch it follows, and whether it goes the other way.
  side : (@values.Vec3, Bool)?
  drill : Drill
  /// The bodies it was given.
  participants : Array[String]
  /// A spot inside a body goes back to its surface.
  from_inside : Bool
  /// Why its copies aren't made.
  only_here : String?
}

///|
fn Drilled::scope(self : Drilled) -> Array[String] {
  if self.side is Some(_) && !self.participants.contains("*") {
    self.participants
  } else {
    []
  }
}

///|
fn Run::hole_step(self : Run, f : Feature) -> Unit raise Failure {
  for name, value in f.fields {
    if !hole_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a hole with `\{name}`")
    }
  }
  let diameter = self.length_of(f, "diameter")
  let depth = if field(f.fields, "depth") is Some(_) {
    Some(self.length_of(f, "depth"))
  } else {
    None
  }
  let mut tip = None
  let mut clearance = 0.0
  let kind : @dress.HoleKind = match field(f.fields, "hole") {
    None => Simple
    Some(Object(fields)) => {
      for name, value in fields {
        if !(name
          is ("type"
          | "tip_angle"
          | "cb_diameter"
          | "cb_depth"
          | "cs_diameter"
          | "cs_angle"
          | "head_clearance")) &&
          !(value is (Null | False)) {
          raise NotCovered("a hole with `\{name}`")
        }
      }
      if field(fields, "tip_angle") is Some(_) {
        tip = Some(self.value_of(fields, "tip_angle", Angle))
      }
      match fields.get("type") {
        Some(String("simple")) => Simple
        Some(String("drilled")) =>
          Drilled(
            tip_angle=tip.unwrap_or(self.value_of(fields, "tip_angle", Angle)),
          )
        Some(String("counterbore")) =>
          Counterbore(
            diameter=self.value_of(fields, "cb_diameter", Length),
            depth=self.value_of(fields, "cb_depth", Length),
          )
        Some(String("countersink")) => {
          if field(fields, "head_clearance") is Some(_) {
            clearance = self.value_of(fields, "head_clearance", Length)
          }
          Countersink(
            diameter=self.value_of(fields, "cs_diameter", Length),
            angle=self.value_of(fields, "cs_angle", Angle),
          )
        }
        _ => raise NotCovered("a hole of this kind")
      }
    }
    _ => raise Invalid("damaged design: `hole` is not a hole's kind")
  }
  self.check_thread(f, diameter)
  let drill : Drill = { diameter, depth, kind, tip, clearance, }
  if self.bodies.is_empty() ||
    self.targets(f, f.names("participants")).is_empty() {
    if self.unsure {
      raise NotCovered("what it needs from an earlier step")
    }
    raise Invalid("there is no body to cut or intersect")
  }
  let free = is_on(f.fields, "from_position")
  let to = field(f.fields, "to") is Some(_) ||
    field(f.fields, "to_ref") is Some(_)
  if free && (to || field(f.fields, "points") is Some(_)) {
    raise Invalid(
      "from_position needs a position without to, sketch points or reference edges",
    )
  }
  let single = match field(f.fields, "points") {
    Some(Object(points)) if is_on(points, "single") => Some(points)
    Some(points) => {
      if to {
        raise NotCovered("holes at sketch points to an object")
      }
      return self.point_holes(f, points, drill)
    }
    None => None
  }
  let participants = f.names("participants")
  let placed = field(f.fields, "at")
  let position = match (single, placed) {
    (Some(points), _) => self.sketch_point(f, points)
    (None, Some(_)) => {
      let p = self.triple(placed, Length)
      if ![p.x, p.y, p.z].all(c => @values.is_finite(c) && c.abs() < 1.0e9) {
        raise Invalid("the hole's position is out of range")
      }
      p
    }
    (None, None) => self.triple(f.fields.get("position"), Length)
  }
  let along = self.triple(f.fields.get("direction"), Unitless)
  guard along.is_finite() && along.normalized() is Some(dir) else {
    raise Invalid(
      "the direction is zero: give it a direction [x, y, z] that isn't [0, 0, 0]",
    )
  }
  let mut p = position
  let note = match f.names("face_names").get(0) {
    None | Some("") => None
    Some(_) if single is Some(_) || free => None
    Some(name) => {
      let (at, note) = self.on_named_face(f, name, position, dir)
      if (at - position).len() > 1.0e-9 {
        if placed is Some(_) {
          raise NotCovered("a hole beside the face it was placed on")
        }
        p = at
      }
      note
    }
  }
  // Designs of before format 78 drill into the material whichever way they say.
  let turned = is_on(f.fields, "mirror_outward") || self.document.format < 78
  let mut start = p
  let mut dir = dir
  if free {
    for i in self.targets(f, participants) {
      if on_skin(self.met_by_hole(f, i), p, dir) {
        raise Invalid(
          "the hole's position is already on a face. Omit from_position",
        )
      }
    }
  } else {
    start = self.surface_start(f, p, dir, participants)
    if turned {
      let own = self.targets(f, participants).map(i => self.met_by_hole(f, i))
      let way = into_face(own, start, dir)
      dir = if way == dir && !participants.is_empty() {
        into_face(self.bodies.filter_map(b => b.shape.brep), start, dir)
      } else {
        way
      }
      start = self.surface_start(f, start, dir, participants)
    }
  }
  let drill = match (field(f.fields, "to_ref"), field(f.fields, "to")) {
    (Some(json), _) =>
      match self.object_ref(f, json) {
        Point(t) => { ..drill, depth: Some(self.depth_to(f, t, start, dir)), }
        Flat(plane) => {
          let n = plane.normal()
          let rate = dir.dot(n)
          if rate.abs() < 1.0e-9 {
            raise Invalid(
              "the plane runs along the hole, so it gives no end; pick a plane across the hole",
            )
          }
          let d = (plane.origin - start).dot(n) / rate
          if !(d > 1.0e-6) {
            raise Invalid("the hole's To object is not ahead of the hole")
          }
          { ..drill, depth: Some(d), }
        }
      }
    (None, Some(to)) => {
      let t = self.triple(Some(to), Length)
      { ..drill, depth: Some(self.depth_to(f, t, start, dir)), }
    }
    (None, None) => drill
  }
  self.sources[f.id] = Hole({
    spots: [(p, "")],
    direction: dir,
    side: None,
    drill,
    participants,
    from_inside: true,
    only_here: if free {
      Some("copies of a hole that starts in the air")
    } else if to {
      Some("copies of a hole to an object")
    } else {
      None
    },
  })
  let sound = !self.bodies.any(b => b.differs())
  if sound && note is Some(note) {
    self.notes.push(note)
  }
  self.cut_holes(
    f,
    [(start, "")],
    dir,
    drill,
    if free {
      InAir
    } else {
      OnFace
    },
  )
}

///|
/// Where a hole's tools begin.
priv enum Begins {
  OnFace
  /// In the material, on the plane of its sketch, when it lies there.
  Within
  /// At its position, nothing above it.
  InAir
}

///|
/// Cuts holes at these starts, and says which take nothing away.
fn Run::cut_holes(
  self : Run,
  f : Feature,
  starts : Array[(@values.Vec3, String)],
  dir : @values.Vec3,
  drill : Drill,
  begins : Begins,
) -> Unit raise Failure {
  self.hole_starts[f.id] = (starts, dir)
  let participants = f.names("participants")
  let cut = self.targets(f, participants)
  let tools = []
  for one in starts {
    let (start, role) = one
    tools.append(
      self.hole_tools(
        start,
        dir,
        drill,
        cut,
        begins,
        roles => made_names(roles.map(own => own.map(r => "\{role}\{r}")), f.id),
        "hole|\{f.id}|\{role}",
      ),
    )
  }
  let sound = !self.unsure && !self.bodies.any(b => b.differs())
  let gone = cut.map(i => self.bodies[i].name)
  let before = self.bodies.copy()
  let took = self
    .apply_operands(f, tools, "cut", participants, k => self.new_name(f, k))
    .unwrap_or([])
  let missed = took.filter(t => !t).length()
  let threaded = self.note_hole_threads(
    f,
    starts.map(s => (s.0, dir)),
    drill,
    missed == took.length(),
    before,
  )
  if missed == took.length() && self.unsure {
    raise NotCovered("what it needs from an earlier step")
  }
  if !sound {
    return
  }
  if missed == took.length() && starts.length() <= 1 {
    self.notes.push("the hole removes no material")
  } else if missed > 0 && took.length() == starts.length() {
    self.notes.push("\{missed} of \{starts.length()} holes remove no material")
  }
  let gone = gone.filter(name => self.find(name) is None)
  if !gone.is_empty() {
    self.notes.push("the hole removes all of \{gone.join(", ")}")
  }
  self.notes.append(threaded)
}

///|
/// A thread that is only noted changes nothing of the hole. Its size is checked against the
/// hole's as far as that can be without the tables of threads.
fn Run::check_thread(
  _ : Run,
  f : Feature,
  diameter : Double,
) -> Unit raise Failure {
  let thread = match field(f.fields, "thread") {
    None => {
      if field(f.fields, "thread_depth") is Some(_) {
        raise Invalid("thread depth requires a tapped hole")
      }
      if field(f.fields, "thread_class") is Some(_) {
        raise Invalid("a thread class needs a tapped hole")
      }
      return
    }
    Some(String(thread)) => thread
    Some(_) => raise Invalid("damaged design: `thread` is not a thread's name")
  }
  guard nominal_size(thread) is Some(size) &&
    diameter < size &&
    diameter > size * 0.7 else {
    raise NotCovered("a hole with this thread")
  }
}

///|
/// The size of a thread named like `M6`, `M8x1` or `1/4-20 UNC`, in mm.
fn nominal_size(thread : String) -> Double? {
  let number = (s : StringView) => {
    guard !s.is_empty() && s.iter().all(c => c.is_ascii_digit() || c == '.') else {
      return None
    }
    let x = @string.parse_double(s) catch { _ => return None }
    if x > 0.0 && @values.is_finite(x) {
      Some(x)
    } else {
      None
    }
  }
  if thread.strip_prefix("M") is Some(rest) {
    return match rest.split_once("x") {
      Some((size, pitch)) =>
        match (number(size), number(pitch)) {
          (Some(size), Some(pitch)) if pitch < size => Some(size)
          _ => None
        }
      None => number(rest)
    }
  }
  guard thread.split_once("-") is Some((size, rest)) &&
    rest.split_once(" ") is Some((turns, family)) &&
    number(turns) is Some(_) &&
    family.to_owned() is ("UNC" | "UNF") else {
    return None
  }
  match size.split_once("/") {
    Some((a, b)) =>
      match (number(a), number(b)) {
        (Some(a), Some(b)) => Some(a / b * 25.4)
        _ => None
      }
    None => number(size).map(x => x * 25.4)
  }
}

///|
/// The one sketch point a Single hole follows.
fn Run::sketch_point(
  self : Run,
  f : Feature,
  points : Map[String, Json],
) -> @values.Vec3 raise Failure {
  guard whole(points.get("sketch")) is Some(sketch) else {
    raise Invalid("damaged design: `points` is not a list of sketch points")
  }
  let ss = self.sketch_for(f, sketch, own=true)
  guard list_in(points, "ids").get(0) is Some(String(id)) else {
    raise Invalid("a Single hole needs its sketch point")
  }
  guard ss.sketch.resolve_point(id) is Some(i) &&
    ss.sketch.points.get(i) is Some(point) else {
    raise Unknown("sketch point `\{id}`")
  }
  ss.plane.to_world(point.pos)
}

///|
/// How deep a hole goes to reach the face at a point, or to be level with the point where none
/// is there (`hole_depth_to`).
fn Run::depth_to(
  self : Run,
  f : Feature,
  t : @values.Vec3,
  start : @values.Vec3,
  dir : @values.Vec3,
) -> Double raise Failure {
  let mut d = (t - start).dot(dir)
  for i, body in self.bodies {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("a hole beside a body not rebuilt")
    }
    let box = curve_box(brep)
    let band = fmax(box.size() * 1.0e-3, CURVED_FACE_BAND)
    if box.apart({ lo: t, hi: t, }.grown(band)) {
      continue
    }
    let brep = self.met_by_hole(f, i)
    let away = @faces.distances(brep, t) catch {
      _ => raise NotCovered("telling which face a hole goes to")
    }
    let on = away.filter(x => x <= band)
    if on.is_empty() {
      continue
    }
    guard on is [only] &&
      only <= 1.0e-6 &&
      away.search_by(x => x == only) is Some(k) &&
      brep.faces.get(k) is Some(face) &&
      line_meets(face.surface, start, dir) is Some(meets) else {
      raise NotCovered("telling which face a hole goes to")
    }
    // Where the axis meets that face, whatever it meets first.
    let met = meets.filter(h => {
      let q = start + dir.scale(h)
      h > 0.0 && (on_side(brep, q, dir) catch { _ => false })
    })
    stable_sort(met, (a, b) => (a - d).abs().compare((b - d).abs()))
    if met.get(0) is Some(h) {
      d = h
      break
    }
  }
  if !(d > 1.0e-6) {
    raise Invalid("the hole's To object is not ahead of the hole")
  }
  d
}

///|
/// Drills a hole at each of these points of a sketch, square to it and into the material
/// (`hole_spots`).
fn Run::point_holes(
  self : Run,
  f : Feature,
  points : Json,
  drill : Drill,
) -> Unit raise Failure {
  guard points is Object(points) && whole(points.get("sketch")) is Some(id) else {
    raise Invalid("damaged design: `points` is not a list of sketch points")
  }
  let ss = self.sketch_for(f, id, own=true)
  let ids = []
  for json in list_in(points, "ids") {
    guard json is String(id) else {
      raise Invalid("damaged design: `points` is not a list of sketch points")
    }
    ids.push(id)
  }
  if ids.is_empty() || ids.length() > 10000 {
    raise Invalid("a hole needs 1…10000 points")
  }
  // Two ids of one point drill one hole, named after the point's own id when that is listed.
  let drilled = Set([])
  let spots = []
  let gone = []
  for id in ids {
    guard ss.sketch.resolve_point(id) is Some(i) &&
      ss.sketch.points.get(i) is Some(point) else {
      gone.push(id)
      continue
    }
    if drilled.contains(i) {
      continue
    }
    drilled.insert(i)
    let name = if ids.contains(point.id) { point.id } else { id }
    spots.push((ss.plane.to_world(point.pos), name))
  }
  let list = (ids : Array[String]) => ids.map(id => "`\{id}`").join(", ")
  if spots.is_empty() {
    raise Unknown(
      "sketch point(s) \{list(ids)} (none of the hole's points is left in its sketch)",
    )
  }
  if !gone.is_empty() {
    self.notes.push(
      "sketch point(s) \{list(gone)} no longer in the sketch: not drilled there (edit the Hole to drop them)",
    )
  }
  let legacy = is_on(points, "legacy_face_roles") &&
    spots.length() == ids.length()
  let participants = f.names("participants")
  let normal = ss.plane.x.cross(ss.plane.y)
  let flip = is_on(points, "flip")
  let from_inside = match self.document.index.get(id) {
    // Older designs took every one back to the surface (`v53/hole-sketch-plane-start`).
    _ if is_on(f.fields, "old_surface_start") => true
    Some(at) =>
      match self.document.features.get(at) {
        Some(sketch) if sketch.kind == "sketch" =>
          follows_face(sketch.fields.get("plane"))
        _ => true
      }
    None => true
  }
  let spots = spots.map(s => {
    (s.0, if legacy { "" } else { "\{point_role(s.1)}:" })
  })
  let hole : Drilled = {
    spots,
    direction: normal,
    side: Some((normal, flip)),
    drill,
    participants,
    from_inside,
    only_here: None,
  }
  let scope = hole.scope()
  let side = self.sketch_side(f, spots.map(s => s.0), normal, scope)
  let dir = if flip { -side } else { side }
  let starts = spots.map(s => {
    (self.on_surface(f, s.0, dir, scope, from_inside).0, s.1)
  })
  self.sources[f.id] = Hole({ ..hole, direction: dir, })
  self.cut_holes(
    f,
    starts,
    dir,
    drill,
    if from_inside {
      OnFace
    } else {
      Within
    },
  )
}

///|
/// What the names of a hole's faces have for its sketch point (`hole_point_role`).
fn point_role(id : String) -> String raise Failure {
  let plain = id.length() <= 64 &&
    id
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' ||
      c == '.'
    })
  if !plain {
    raise NotCovered("a hole at a sketch point with such an id")
  }
  "point:\{id}"
}

///|
/// `dir`, or its mirror image in the face at `p` when it leaves every body there
/// (`hole_dir_into_face`).
fn into_face(
  bodies : Array[@brep.Brep],
  p : @values.Vec3,
  dir : @values.Vec3,
) -> @values.Vec3 raise Failure {
  if bodies.any(b => enters(b, p, dir)) {
    return dir
  }
  let mut best : @values.Vec3? = None
  for b in bodies {
    if !enters(b, p, -dir) {
      continue
    }
    let mut flat = false
    for face in b.faces {
      guard flat_side(face.surface) is Some((origin, normal)) &&
        (p - origin).dot(normal).abs() <= exact_size(b) * 1.0e-5 else {
        continue
      }
      let out = if normal.dot(dir) > 0.0 { normal } else { -normal }
      if out.dot(dir) > 1.0e-9 && enters(b, p, -out) {
        flat = true
        if !(best is Some(n) && n.dot(dir) >= out.dot(dir)) {
          best = Some(out)
        }
      }
    }
    if !flat {
      raise NotCovered("turning a hole into a curved face")
    }
  }
  match best {
    Some(n) => {
      let turned = dir - n.scale(2.0 * n.dot(dir))
      turned.normalized().unwrap_or(dir)
    }
    None => dir
  }
}

///|
fn kind_key(kind : @dress.HoleKind) -> String {
  match kind {
    Simple => "="
    Drilled(tip_angle~) => "d\{bits(tip_angle)}"
    Counterbore(diameter~, depth~) => "b\{bits(diameter)},\{bits(depth)}"
    Countersink(diameter~, angle~) => "s\{bits(diameter)},\{bits(angle)}"
  }
}

///|
/// Whether the line through `p` along `dir` meets the box grown by `pad` (`hole_axis_meets`).
fn Box::met_by(
  self : Box,
  p : @values.Vec3,
  dir : @values.Vec3,
  pad : Double,
) -> Bool {
  let mut lo = @double.neg_infinity
  let mut hi = @double.infinity
  for
    axis in [
      (p.x, dir.x, self.lo.x, self.hi.x),
      (p.y, dir.y, self.lo.y, self.hi.y),
      (p.z, dir.z, self.lo.z, self.hi.z),
    ] {
    let (o, d, min, max) = axis
    if d.abs() < 1.0e-12 {
      if o < min - pad || o > max + pad {
        return false
      }
    } else {
      let a = (min - pad - o) / d
      let c = (max + pad - o) / d
      lo = fmax(lo, fmin(a, c))
      hi = fmin(hi, fmax(a, c))
    }
  }
  lo <= hi
}

///|
/// Where the axis through `p` meets the flat face `name` names, and what is said when it no
/// longer does.
fn Run::on_named_face(
  self : Run,
  f : Feature,
  name : String,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> (@values.Vec3, String?) raise Failure {
  let mut stem = false
  let hits = []
  // Of faces known by number alone, the one the hole was placed on.
  let one = FaceFinder::new(self, f).numbered(
    Array::makei(self.bodies.length(), i => i),
    name,
    p,
  )
  for b, body in self.bodies {
    guard EdgeTable::of(body.shape) is Some(table) else { continue }
    if one is Some(At(k, i)) {
      if k == b && table.brep.faces.get(i) is Some(face) {
        hits.push((table, face))
      }
      continue
    }
    if table.only_side(name, p) is Some(only) {
      for i in only {
        hits.push((table, table.brep.faces[i]))
      }
      continue
    }
    for i, face in table.brep.faces {
      match table.level(i, name) {
        Some(level) if level.exactly() => hits.push((table, face))
        Some(_) => stem = true
        None => ()
      }
    }
  }
  if hits.is_empty() {
    if stem || needs_more(name) || self.unsure {
      raise NotCovered("finding the face `\{elided(name)}` again")
    }
    raise reselect(f, name)
  }
  // Of a face in pieces, the one the hole is on.
  let mut met = None
  for hit in hits {
    let (table, face) = hit
    guard flat_side(face.surface) is Some((origin, normal)) &&
      normal.dot(dir).abs() > 1.0e-9 else {
      // On a round face it stays where it is while it is still on it.
      if hits.length() == 1 &&
        line_meets(face.surface, p, dir) is Some(meets) &&
        meets.any(t => t.abs() <= 1.0e-9) &&
        on_side(table.brep, p, dir) {
        return (p, None)
      }
      raise NotCovered("a hole placed on a curved face")
    }
    let q = p + dir.scale((origin - p).dot(normal) / dir.dot(normal))
    if on_side(table.brep, q, normal) {
      if (q - p).len() <= 1.0e-9 {
        return (p, None)
      }
      met = Some(q)
    }
  }
  match met {
    Some(q) =>
      if hits.length() == 1 {
        (q, None)
      } else {
        raise NotCovered("finding the face `\{elided(name)}` again")
      }
    None => {
      if hits.length() > 1 {
        raise NotCovered("finding the face `\{elided(name)}` again")
      }
      (
        p,
        Some(
          "the hole's position [\{shown(p.x)}, \{shown(p.y)}, \{shown(p.z)}] is no longer on face `\{name}`: it stays where it was placed",
        ),
      )
    }
  }
}

///|
/// A flat surface's point and unit normal, whichever way it faces.
fn flat_side(surface : @brep.Surface) -> (@values.Vec3, @values.Vec3)? {
  let (origin, normal) = match surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis.cross(v_axis))
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, (u_point - origin).cross(v_point - origin))
    // A straight wall saved as a patch of four corners.
    Spline(points=[[a, b], [c, d]], ..) => {
      let n = (c - a).cross(b - a)
      let size = (d - a).len()
      guard n.normalized() is Some(unit) &&
        (d - a).dot(unit).abs() <= 1.0e-12 * size else {
        return None
      }
      (a, n)
    }
    _ => return None
  }
  normal.normalized().map(n => (origin, n))
}

///|
/// Whether there is material on one side of `p` along `normal` and none on the other.
fn on_side(
  brep : @brep.Brep,
  p : @values.Vec3,
  normal : @values.Vec3,
) -> Bool raise Failure {
  enters(brep, p, normal) || enters(brep, p, -normal)
}

///|
/// How far from a point on the skin `boolean` can tell which side of it another lies.
fn skin_step(brep : @brep.Brep) -> Double {
  fmax(exact_size(brep) * 1.0e-6, fmax(brep.tolerance, 2.0e-5) * 4.0)
}

///|
/// Whether a line through `p` along `dir` goes from the air straight into the body there.
fn enters(
  brep : @brep.Brep,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> Bool raise Failure {
  let step = skin_step(brep)
  sunk_there(brep, p - dir.scale(step)) is Some(false) &&
  sunk_there(brep, p + dir.scale(step)) is Some(true)
}

///|
/// Whether `p` lies in the body; None on its skin, which is neither in the material nor in the air.
fn sunk_there(brep : @brep.Brep, p : @values.Vec3) -> Bool? raise Failure {
  let inside = @boolean.contains(brep, [p][:]) catch {
    e => {
      let near = @faces.distances(brep, p) catch { _ => [] }
      let tol = fmax(brep.tolerance, 1.0e-7) * 2.0
      if near.any(d => d <= tol) {
        return None
      }
      raise NotCovered("telling where a hole starts (\{e.message()})")
    }
  }
  inside.get(0)
}
