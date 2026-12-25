// Whether the walls of a tapped hole take its thread. Ported from `hole_threads` and
// `parallel_tapped_wall` of `crates/doc/src/eval.rs` and `thread_on` of
// `crates/doc/src/eval_thread.rs`.

///|
/// Whether a hole step notes a thread and cuts none.
fn notes_a_thread(f : Feature) -> Bool {
  field(f.fields, "thread") is Some(_) && !is_on(f.fields, "modeled")
}

///|
/// Notes the threads of a tapped hole on its walls, drilled from these starts along `dir`. Refuses
/// one whose thread meets a wall it does not fit, or none: that of an older hole, or of the recess.
/// A copy it isn't possible on is left without (`hole_threads` of eval.rs).
fn Run::check_tapped(
  self : Run,
  f : Feature,
  starts : Array[@values.Vec3],
  dir : @values.Vec3,
  drill : Drill,
  names : Array[String],
  source? : Feature = f,
) -> Unit raise Failure {
  let copy = source.id != f.id
  let made = f
  let f = source
  let unknown = () => {
    self.doubt_threads(
      names, "Which walls \{made.name} puts its thread on isn't known here.",
    )
  }
  guard notes_a_thread(f) && field(f.fields, "thread") is Some(String(text)) else {
    return
  }
  let read = Some(@threads.read(text)) catch { _ => None }
  guard read is Some(thread) && thread.class is None else {
    unknown()
    return
  }
  let given_class = match field(f.fields, "thread_class") {
    Some(String(class)) => Some(class)
    _ => None
  }
  let r = drill.diameter / 2.0
  let deep = if field(f.fields, "thread_depth") is Some(_) {
    self.length_of(f, "thread_depth")
  } else {
    @double.infinity
  }
  let side = @geom.Vec3Geom::any_perp(dir).scale(r)
  for start in starts {
    let walls = self.tapped_walls(
      start,
      dir,
      r,
      drill.depth.unwrap_or(@double.infinity),
    )
    if copy && walls.is_empty() {
      continue
    }
    let found = self.check_threads(
      made, text, thread, start, dir, side, r, deep, walls,
    ) catch {
      NotCovered(_) => {
        unknown()
        continue
      }
      e => {
        if copy {
          continue
        }
        raise e
      }
    }
    for one in found {
      self.note_threads(one.0, [
        { ..one.1, class: given_class, designation: kept_designation(Some(text), thread), },
      ])
    }
  }
}

///|
/// `check_tapped` of one hole with these pieces of its wall: the threads on them, each with its
/// body's place.
fn Run::check_threads(
  self : Run,
  f : Feature,
  text : String,
  thread : @threads.Thread,
  start : @values.Vec3,
  dir : @values.Vec3,
  side : @values.Vec3,
  r : Double,
  deep : Double,
  walls : Array[(Double, Double)],
) -> Array[(Int32, ThreadRecord)] raise Failure {
  guard walls is [first, ..] else {
    guard self.round_wall_at(start + side + dir.scale(r * 0.5), f.component)
      is Some(found) else {
      raise Failure::Invalid(
        "the hole leaves no wall to thread: no Ø\{show_mm(2.0 * r)} mm cylindrical wall is left around it, as when the part is narrower than the drill there",
      )
    }
    return [
      (
        found.0,
        self
        .check_thread_at(f, found, text, thread)
        .stopped(start, dir, deep),
      ),
    ]
  }
  let out = []
  for wall in walls {
    let (lo, hi) = wall
    if first.0 + deep <= lo {
      break
    }
    // The original looks the wall up again at a point half way along it, and fails where something
    // has cut the wall away there.
    let at = start + dir.scale((lo + hi) * 0.5) + side
    guard self.round_wall_at(at, f.component) is Some(found) else {
      raise Failure::Invalid("no cylindrical face there to thread")
    }
    out.push((found.0, self.check_thread_at(f, found, text, thread)))
  }
  // The depth runs from where the first wall starts, through every piece of it that it reaches.
  if out.last() is Some((body, last)) {
    out[out.length() - 1] = (body, last.stopped(start, dir, first.0 + deep))
  }
  out
}

///|
/// The record without what lies further than `most` from `start` along `dir`.
fn ThreadRecord::stopped(
  self : ThreadRecord,
  start : @values.Vec3,
  dir : @values.Vec3,
  most : Double,
) -> ThreadRecord {
  let far = (t : Double) => (self.origin + self.axis.scale(t) - start).dot(dir)
  let past = fmax(far(self.start), far(self.end)) - most
  if !(past > 0.0) {
    self
  } else if dir.dot(self.axis) > 0.0 {
    { ..self, end: self.end - past, }
  } else {
    { ..self, start: self.start + past, }
  }
}

///|
/// The thread on the whole round wall that this face is on. Refuses one whose size isn't one of
/// the wall's.
fn Run::check_thread_at(
  self : Run,
  f : Feature,
  found : (Int32, Int32),
  text : String,
  thread : @threads.Thread,
) -> ThreadRecord raise Failure {
  let (body, face) = found
  guard self.bodies[body].shape.brep is Some(brep) &&
    round_wall(brep, face) is Some((_, _, radius)) &&
    BoneBody::of(brep).forward.get(face) is Some(Some(outward)) else {
    raise NotCovered("the thread of a hole beside another round wall")
  }
  let internal = !outward
  let fits = thread.fits(internal~, 2.0 * radius) catch {
    _ =>
      raise Invalid(
        "whether an \{text} thread fits the \{fixed(2.0 * radius, 2)} mm \{if internal { "hole" } else { "shaft" }} there isn't known",
      )
  }
  if !fits {
    raise no_fit(text, thread, 2.0 * radius, internal)
  }
  guard self.barrel(self.bodies[body].shape, brep, face) is Some(wall) else {
    raise NotCovered("the thread of a hole beside another round wall")
  }
  {
    feature: f.id,
    designation: thread.designation,
    series: thread.series,
    major: thread.major,
    radius: wall.radius,
    pitch: thread.pitch,
    starts: thread.starts,
    class: None,
    hand: if thread.left_hand { LeftHand } else { RightHand },
    internal: wall.internal,
    origin: wall.origin,
    axis: wall.axis,
    start: wall.lo,
    end: wall.hi,
    modeled: false,
  }
}

///|
/// The body and the face of the cylinder at a point (`cylinder_face_at`), the bodies of
/// `component` before the others.
fn Run::round_wall_at(
  self : Run,
  p : @values.Vec3,
  component : UInt64,
) -> (Int32, Int32)? raise Failure {
  for own in [true, false] {
    let mut found : (Double, Int32, Int32)? = None
    for i, body in self.bodies {
      if (body.component == component) != own {
        continue
      }
      guard body.shape.brep is Some(brep) else { continue }
      let size = exact_box(brep).size()
      let away = face_distances(brep, p)
      let nearest = away
        .iter()
        .fold(init=@double.infinity, (m, d) => fmin(m, d))
      if nearest > size * 0.05 {
        continue
      }
      let near = nearest + fmax(size * 1.0e-3, 1.0e-3)
      let eps = fmax(size * 1.0e-12, 1.0e-12)
      let mut flat = @double.infinity
      let mut best : (Double, Int32)? = None
      for k, d in away {
        if d > near {
          continue
        }
        match round_wall(brep, k) {
          Some((origin, axis, radius)) => {
            let v = p - origin
            let along = v.dot(axis)
            let (from, to) = face_extent(brep, k, origin, axis)
            let past = fmax(fmax(from - along, along - to), 0.0)
            let beside = (v - axis.scale(along)).len() - radius
            let off = fmin(d, (beside * beside + past * past).sqrt())
            if !(best is Some(b) && b.0 <= off) {
              best = Some((off, k))
            }
          }
          None => flat = fmin(flat, d)
        }
      }
      // Where a cylinder and another face meet, the distances to them are the same but for how
      // well each is known.
      if best is Some((off, _)) && (off - flat).abs() <= size * 1.0e-4 {
        raise NotCovered("the thread of a hole beside another round wall")
      }
      if best is Some((off, k)) &&
        off <= flat + eps &&
        !(found is Some(f) && f.0 <= off) {
        found = Some((off, i, k))
      }
    }
    if found is Some((_, i, k)) {
      return Some((i, k))
    }
  }
  None
}

///|
/// The cylinder a face lies on: a point of its axis, its axis pointing the one way all have, and
/// its radius.
fn round_wall(
  brep : @brep.Brep,
  face : Int32,
) -> (@values.Vec3, @values.Vec3, Double)? {
  guard brep.faces[face].surface is Cylinder(frame~, radius~) &&
    @geom.directed_unit(frame.x_axis.cross(frame.y_axis)) is Some(axis) else {
    return None
  }
  let back = axis.x + axis.y * 1.0e-3 + axis.z * 1.0e-6 < 0.0
  Some((frame.origin, if back { -axis } else { axis }, radius))
}

///|
/// The pieces of the wall of radius `r` about the line from `entry` along `inward`, those that
/// begin before `reach`: where each starts and ends from there, the nearest first
/// (`parallel_tapped_wall`).
fn Run::tapped_walls(
  self : Run,
  entry : @values.Vec3,
  inward : @values.Vec3,
  r : Double,
  reach : Double,
) -> Array[(Double, Double)] raise Failure {
  let near = fmax(r * 1.0e-6, 1.0e-6)
  let found : Array[(Double, Double)] = []
  for body in self.bodies {
    guard body.shape.brep is Some(brep) else { continue }
    let mut facing : BoneBody? = None
    for k in 0..<brep.faces.length() {
      guard round_wall(brep, k) is Some((origin, axis, radius)) &&
        (radius - r).abs() <= near else {
        continue
      }
      let off = entry - origin
      if axis.dot(inward).abs() < 1.0 - 1.0e-8 ||
        (off - axis.scale(off.dot(axis))).len() > near {
        continue
      }
      let sides = match facing {
        Some(sides) => sides
        None => {
          let sides = BoneBody::of(brep)
          facing = Some(sides)
          sides
        }
      }
      // The wall of a hole, not of a pin.
      guard sides.forward[k] is Some(false) else { continue }
      let span = face_extent(brep, k, origin, axis)
      let at = (t : Double) => (origin + axis.scale(t) - entry).dot(inward)
      let (a, b) = (at(span.0), at(span.1))
      let lo = fmax(fmin(a, b), 0.0)
      let hi = fmax(a, b)
      let mid = (lo + hi) * 0.5
      if hi > lo + 1.0e-9 &&
        lo < reach - 1.0e-6 &&
        !found.any(w => w.0 <= mid && mid <= w.1) {
        found.push((lo, hi))
      }
    }
  }
  stable_sort(found, (a, b) => a.0.compare(b.0))
  found
}

///|
/// The bodies of these names, and those split off them.
fn Run::pieces_of(self : Run, names : Array[String]) -> Array[String] {
  self.bodies
  .filter(b => {
    names.contains(b.name) ||
    (b.split_from is Some(whole) && names.contains(whole))
  })
  .map(b => b.name)
}
