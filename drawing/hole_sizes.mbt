// Ported from `measure`, `filled_since` and `hole_space` of
// crates/doc/src/drawing/hole_callout.rs: a hole's sizes, and whether later features left it as it
// was drilled.

///|
const HOLE_DIFFERS : String = "the callout of a hole whose faces differ from its feature's sizes"

///|
const HOLE_UNREAD : String = "the callout of a hole that a later feature changed, where its faces don't tell what it is now"

///|
fn is_given(fields : Map[String, Json], name : String) -> Bool {
  !(fields.get(name) is (None | Some(Null)))
}

///|
/// Whether a size read from faces is the one the feature gives.
fn as_asked(read : Double, asked : Double) -> Bool {
  (read - asked).abs() <= 1.0e-5 * (1.0 + asked)
}

///|
/// The sizes the feature gives the hole, or why the hole doesn't have them any more. Raises where
/// its faces don't bear them out.
fn CalledHole::sizes(
  self : CalledHole,
  role : String,
) -> Result[HoleCallout, String] raise DrawingError {
  let fields = self.inputs.fields
  let size = (from : Map[String, Json], name : String) => {
    self.inputs.size(from, name, Length, 1.0e9)
  }
  guard size(fields, "diameter") is Some(diameter) else {
    raise Invalid("damaged design: a hole without a diameter")
  }
  let drilled = (h : SeenHole) => {
    h.walls.iter().any(w => same_length(w.radius, diameter / 2.0))
  }
  if !self.mine.iter().all(drilled) {
    raise NotYet("the callout of a hole that isn't as wide as it was drilled")
  }
  if !self.now.iter().all(drilled) {
    return Err(HOLE_CHANGED)
  }
  let own = self.mine[0]
  let kind = match fields.get("hole") {
    Some(Object(kind)) => kind
    _ => Map([])
  }
  if !self.later.is_empty() {
    self.kept(self.hole_start(role))
  }
  // How deep it is: as its feature says, and as its faces do.
  let free = fields.get("from_position") is Some(True)
  let by_faces = free || is_given(fields, "to") || is_given(fields, "to_ref")
  let asked = size(fields, "depth")
  let depth = if self.now.iter().all(h => h.reach is Through) {
    None
  } else {
    let read = match own.reach {
      Blind(floor, start) if self.mine.length() == 1 =>
        Some((start - floor).abs())
      _ => None
    }
    match (by_faces, read, asked) {
      (true, Some(read), _) => Some(read)
      (true, None, _) =>
        raise NotYet(
          "the callout of a hole whose depth can't be read from its faces",
        )
      (false, Some(read), Some(asked)) if as_asked(read, asked) => Some(asked)
      (false, None, Some(asked)) => Some(asked)
      _ => raise NotYet(HOLE_DIFFERS)
    }
  }
  let form = self.form(kind, size, free)
  let recess = match form {
    Straight => 0.0
    Counterbored(depth~, ..) => depth
    Countersunk(diameter=wide, angle~) =>
      fmax((wide - diameter) / 2.0, 0.0) / @det.tan(angle / 2.0)
  }
  let called : HoleCallout = {
    count: 1,
    unlike: 0,
    diameter,
    thread: None,
    thread_class: None,
    left_hand: false,
    thread_depth: None,
    depth,
    form,
    to_check: [],
  }
  guard fields.get("thread") is Some(String(text)) else { return Ok(called) }
  if fields.get("modeled") is Some(True) {
    raise NotYet("the callout of a hole whose thread is modelled")
  }
  let thread = @threads.read(text) catch {
    Refused(why) =>
      raise Invalid("the hole's thread is not one a tapped hole takes: \{why}")
    NotCovered(why) => raise NotYet(why)
  }
  if thread.class is Some(_) {
    raise NotYet("the callout of a thread named with its class, \{text}")
  }
  let class = match fields.get("thread_class") {
    Some(String(class)) => {
      thread.check_class(class, internal=true) catch {
        Refused(why) => raise Invalid(why)
        NotCovered(why) => raise NotYet(why)
      }
      Some(class)
    }
    _ => None
  }
  let left_hand = match fields.get("hand") {
    Some(String("both")) =>
      return Err("a tapped hole's thread is right- or left-hand, never both")
    Some(String("left")) => true
    _ => thread.left_hand
  }
  // A thread at least as deep as a blind hole runs its length.
  let thread_depth = match size(fields, "thread_depth") {
    Some(t) =>
      match depth {
        Some(depth) if t + recess >= depth - 1.0e-9 * fmax(depth, 1.0) => None
        _ => Some(t + recess)
      }
    None => None
  }
  Ok({
    ..called,
    thread: Some(size_alone(thread.designation)),
    thread_class: class,
    left_hand,
    thread_depth,
    to_check: self.step.notes.filter(note => note.contains("thread")),
  })
}

///|
/// What the hole begins with, as its feature says and its faces bear out.
fn CalledHole::form(
  self : CalledHole,
  kind : Map[String, Json],
  size : (Map[String, Json], String) -> Double? raise DrawingError,
  free : Bool,
) -> HoleForm raise DrawingError {
  match kind.get("type") {
    Some(String("counterbore")) => {
      guard size(kind, "cb_diameter") is Some(wide) &&
        size(kind, "cb_depth") is Some(asked) else {
        raise Invalid("damaged design: a counterbore without its sizes")
      }
      let mut deep = None
      for shape in self.recess_read().unwrap_or([]) {
        match shape {
          Wall(radius) if same_length(radius, wide / 2.0) => ()
          Floor(d, _) => deep = Some(d)
          _ => raise NotYet(HOLE_DIFFERS)
        }
      }
      match deep {
        Some(d) if free => Counterbored(diameter=wide, depth=d)
        None if free =>
          raise NotYet(
            "the callout of a counterbore whose depth can't be read from its faces",
          )
        Some(d) if !as_asked(d, asked) => raise NotYet(HOLE_DIFFERS)
        _ => Counterbored(diameter=wide, depth=asked)
      }
    }
    Some(String("countersink")) => {
      if free {
        raise NotYet("the callout of a countersink that starts in the air")
      }
      guard size(kind, "cs_diameter") is Some(wide) &&
        self.inputs.size(kind, "cs_angle", Angle, PI) is Some(angle) else {
        raise Invalid("damaged design: a countersink without its sizes")
      }
      let apex = wide / 2.0 / @det.tan(angle / 2.0)
      for shape in self.recess_read().unwrap_or([]) {
        guard shape is Tip(half, deep, _) &&
          (half - angle / 2.0).abs() <= 1.0e-6 &&
          as_asked(deep, apex) else {
          raise NotYet(HOLE_DIFFERS)
        }
      }
      Countersunk(diameter=wide, angle~)
    }
    _ => Straight
  }
}

///|
/// A thread's designation without the mark of its hand.
fn size_alone(designation : String) -> String {
  match designation.strip_suffix("-LH") {
    Some(size) => size.to_owned()
    None => designation
  }
}

///|
/// The faces of the hole's recess below its start; None where that can't be read.
fn CalledHole::recess_read(self : CalledHole) -> Array[HoleShape]? {
  for h in self.mine {
    let faces = h.faces.filter(f => f.part != Bore)
    if !faces.is_empty() && h.start is Some(_) {
      let shapes = faces.filter_map(f => f.shape)
      return if shapes.length() == faces.length() { Some(shapes) } else { None }
    }
  }
  None
}

///|
/// How far below the start the floors of these pieces of a hole are, and the walls of its recess with
/// where they begin and end.
fn hole_levels(
  holes : Array[SeenHole],
  start : Vec3,
  way : Vec3,
) -> (Array[Double], Array[(Double, Double, Double)]) raise DrawingError {
  let floors = []
  let recess = []
  for h in holes {
    guard coaxial(start, way, h.on, h.dir, h.walls[0].radius) else {
      raise NotYet(HOLE_UNREAD)
    }
    let below = (t : Double) => (h.on + h.dir.scale(t) - start).dot(way)
    match h.reach {
      Blind(floor, _) => floors.push(below(floor))
      Through => ()
      Unread(why) => raise NotYet(why)
    }
    for i, wall in h.walls {
      if i == 0 {
        continue
      }
      guard wall.span is Some((a, b)) else { raise NotYet(HOLE_UNREAD) }
      let (a, b) = (below(a), below(b))
      recess.push((wall.radius, fmin(a, b), fmax(a, b)))
    }
  }
  (floors, recess)
}

///|
/// Raises where later features left the hole otherwise than it was drilled: another floor, or
/// another recess. Its lower end may have been opened, and pieces of its wall be gone.
fn CalledHole::kept(
  self : CalledHole,
  start : HoleStart,
) -> Unit raise DrawingError {
  let (floors, recess) = hole_levels(self.mine, start.at, start.dir)
  let (floors_now, recess_now) = hole_levels(self.now, start.now, start.way)
  let as_drilled = floors_now.all(f => floors.any(g => same_length(f, g))) &&
    recess_now.length() == recess.length() &&
    recess_now.all(w => {
      recess.any(v => {
        same_length(w.0, v.0) && same_length(w.1, v.1) && same_length(w.2, v.2)
      })
    })
  if !as_drilled {
    raise NotYet(HOLE_UNREAD)
  }
}

///|
/// How far below the face it starts on the feature drills, when it says so itself.
fn HoleInputs::drilled_depth(self : HoleInputs) -> Double? raise DrawingError {
  let fields = self.fields
  if is_given(fields, "to") ||
    is_given(fields, "to_ref") ||
    fields.get("from_position") is Some(True) {
    return None
  }
  self.size(fields, "depth", Length, 1.0e9)
}

///|
/// What later features left of a hole's space.
priv enum HoleSpace {
  Open
  Shut
  /// Material in a through hole's line, but none as far as its feature drills.
  ShutPastDepth
}

///|
/// Whether a later feature has put material into the hole or into its line. A through hole that
/// has a depth counts as far as that.
fn CalledHole::filled(
  self : CalledHole,
  steps : ArrayView[@build.FeatureResult],
  role : String,
) -> HoleSpace raise DrawingError {
  let mut adds = false
  for k in self.later {
    if !(steps.get(k) is Some({ operation: Some("cut" | "intersect"), .. })) {
      adds = true
    }
  }
  if !adds {
    return Open
  }
  let before = self.step.after
  let was = holed_bodies(before, self.mine)
  let now = holed_bodies(self.bodies, self.now)
  // What a join left beside the hole's body as a piece of its own.
  let made = Set(was.map(b => b.feature))
  let known = Set(before.map(b => b.name))
  for b in self.bodies {
    if made.contains(b.feature) &&
      !known.contains(b.name) &&
      !now.any(n => n.name == b.name) {
      now.push(b)
    }
  }
  let more = (recess : Bool) => {
    let inside = in_hole(now, self.now, recess)
    inside > 0.0 && inside > in_hole(was, self.mine, recess) + 1.0e-6
  }
  if more(true) {
    return Shut
  }
  if !more(false) {
    return Open
  }
  guard self.now.iter().all(h => h.reach is Through) &&
    self.mine.iter().all(h => h.reach is Through) &&
    self.inputs.drilled_depth() is Some(depth) else {
    return Shut
  }
  let start = self.hole_start(role)
  let hole = self.now[0]
  let r = hole.walls[0].radius
  let e = 1.0e-3 * (1.0 + r)
  // From before its mouth to its depth.
  let from = (start.now - hole.on).dot(hole.dir)
  let way = if start.way.dot(hole.dir) >= 0.0 { 1.0 } else { -1.0 }
  let near = material_in(
    now,
    hole,
    r - e,
    from - fmax(0.1 * r, 4.0 * e) * way,
    from + (depth - e) * way,
    1.0e-6 * (1.0 + r * r),
  )
  if near > 0.0 {
    Shut
  } else {
    ShutPastDepth
  }
}

///|
fn holed_bodies(
  bodies : Array[@build.Body],
  holes : Array[SeenHole],
) -> Array[@build.Body] {
  let out = []
  for i, body in bodies {
    if holes.any(h => h.body == i) {
      out.push(body)
    }
  }
  out
}

///|
/// How much of the bodies lies in the hole's bore and its line, or in its recess and before its
/// mouth, a hair inside its own faces.
fn in_hole(
  bodies : Array[@build.Body],
  holes : Array[SeenHole],
  recess : Bool,
) -> Double raise DrawingError {
  let r = holes[0].walls[0].radius
  let e = 1.0e-3 * (1.0 + r)
  let above = fmax(0.1 * r, 4.0 * e)
  let least = 1.0e-6 * (1.0 + r * r)
  if recess {
    guard holes
      .iter()
      .find_first(h => h.start is Some(_) && h.faces.any(f => f.part != Bore))
      is Some(h) &&
      h.start is Some((start, up)) else {
      return 0.0
    }
    let wide = h.walls.fold(init=0.0, (w, one) => fmax(w, one.radius))
    let mut deepest = -e
    for f in h.faces {
      if f.part == Counterbore && f.shape is Some(Floor(d, _)) {
        deepest = fmax(deepest, d - e)
      }
    }
    return material_in(
      bodies,
      h,
      wide - e,
      start - deepest * up,
      start + (above + e) * up,
      least,
    )
  }
  match holes.iter().find_first(h => h.reach is Blind(_, _)) {
    Some({ reach: Blind(floor, start), .. } as lead) => {
      // To the top of the first body it goes through.
      let up = if start >= floor { 1.0 } else { -1.0 }
      let mut top = start * up
      for h in holes {
        for w in h.walls {
          guard w.span is Some((a, b)) else { continue }
          for t in [a, b] {
            top = fmax(
              top,
              (h.on + h.dir.scale(t) - lead.on).dot(lead.dir) * up,
            )
          }
        }
      }
      material_in(
        bodies,
        lead,
        r - e,
        floor + e * up,
        (top + above) * up,
        least,
      )
    }
    _ => {
      let lead = holes[0]
      let mut lo = 0.0
      let mut hi = 0.0
      for b in bodies {
        guard b.shape.brep is Some(brep) else { continue }
        for v in brep.vertices {
          let t = (v.point - lead.on).dot(lead.dir)
          lo = fmin(lo, t)
          hi = fmax(hi, t)
        }
      }
      let more = hi - lo + 10.0 * (1.0 + r)
      material_in(bodies, lead, r - e, lo - more, hi + more, least)
    }
  }
}

///|
/// The volume of the bodies in a cylinder on a hole's axis; 0 up to `least`.
fn material_in(
  bodies : Array[@build.Body],
  hole : SeenHole,
  radius : Double,
  from : Double,
  to : Double,
  least : Double,
) -> Double raise DrawingError {
  let fail = (why : String) => {
    NotYet("telling whether a later feature closed the hole (\{why})")
  }
  let side = if hole.dir.x.abs() < 0.9 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 1.0, 0.0)
  }
  guard (side - hole.dir.scale(side.dot(hole.dir))).normalized() is Some(x) else {
    raise fail("its axis has no direction")
  }
  let plane : @values.Plane = { origin: hole.on, x, y: hole.dir.cross(x), }
  let region : @values.Region2 = {
    outer: @values.Loop2::circle(vec2(0.0, 0.0), radius),
    holes: [],
  }
  let tool = @extrude.extrude_region(
    plane,
    region,
    fmin(from, to),
    fmax(from, to),
  ) catch {
    Invalid(why) | Failed(why) => raise fail(why)
  }
  let mut total = 0.0
  for b in bodies {
    guard b.shape.brep is Some(brep) else { continue }
    let met = @boolean.boolean(brep, tool.brep, Intersection) catch {
      e => raise fail(e.message())
    }
    if met.body is Some(part) {
      let (volume, _) = @boolean.measure(part) catch {
        e => raise fail(e.message())
      }
      total += fmax(volume, 0.0)
    }
  }
  if total <= least {
    0.0
  } else {
    total
  }
}
