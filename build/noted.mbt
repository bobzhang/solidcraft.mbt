// The threads on a body, noted or cut: where each is, carried along as the body is changed, moved
// and copied. Ported from `ThreadInfo` of `crates/doc/src/eval_thread.rs` and from
// `hole_threads`, `parallel_tapped_wall`, `copied_thread`, `scale_keeps_thread`,
// `drop_scaled_threads`, `dedup_threads` and `joined_threads` of `crates/doc/src/eval.rs`.

///|
/// Which way a thread turns.
#derive(Eq, Debug)
pub(all) enum Hand {
  RightHand
  LeftHand
  /// Noted for both.
  BothHands
}

///|
/// A thread on a wall of a body, in its component's frame.
pub struct NotedThread {
  /// The step that made it, or the copy it is on.
  feature : UInt64
  /// Its size, with its class and hand where they were written with it: `M8`, `M8-6g`.
  designation : String
  series : @threads.Series
  /// The nominal diameter.
  major : Double
  pitch : Double
  starts : Int32
  class : String?
  hand : Hand
  internal : Bool
  /// It runs along `axis` from `start` to `end`, counted from `origin`.
  origin : @values.Vec3
  axis : @values.Vec3
  start : Double
  end : Double
  /// The radius of its wall.
  crest : Double
  /// The radius it is cut to: the outside of a tapped hole's, the core of a screw's.
  root : Double
  /// Cut into the body, not only noted.
  modeled : Bool
}

///|
/// Why the threads of a body aren't all known.
const THREADS_LOST : String = "where its noted threads are now can't be told"

///|
/// The body with this thread too.
fn Run::note_thread(self : Run, body : String, thread : NotedThread) -> Unit {
  if self.find(body) is Some(i) {
    let b = self.bodies[i]
    self.bodies[i] = { ..b, threads: [..b.threads, thread], }
    self.touch(body)
  }
}

///|
/// Says of a body that not all its threads are known.
fn Run::doubt_threads(self : Run, body : String, why : String) -> Unit {
  if self.find(body) is Some(i) && self.bodies[i].threads_doubt is None {
    self.bodies[i] = { ..self.bodies[i], threads_doubt: Some(why), }
    self.touch(body)
  }
}

///|
fn NotedThread::of(
  thread : @threads.Thread,
  feature : UInt64,
  internal : Bool,
  origin : @values.Vec3,
  axis : @values.Vec3,
  span : (Double, Double),
  crest : Double,
) -> NotedThread {
  {
    feature,
    designation: thread.designation,
    series: thread.series,
    major: thread.major,
    pitch: thread.pitch,
    starts: thread.starts,
    class: thread.class,
    hand: if thread.left_hand {
      LeftHand
    } else {
      RightHand
    },
    internal,
    origin,
    axis,
    start: span.0,
    end: span.1,
    crest,
    root: if internal {
      thread.major / 2.0
    } else {
      thread.groove(internal=false).root_r
    },
    modeled: false,
  }
}

///|
/// The thread carried by a motion of its body.
pub fn NotedThread::moved(self : NotedThread, by : Placement) -> NotedThread? {
  let origin = by.point(self.origin)
  guard origin.is_finite() && by.vector(self.axis).normalized() is Some(axis) else {
    return None
  }
  Some({ ..self, origin, axis, })
}

///|
/// The thread on a copy that `feature` makes: a mirror turns its hand.
fn NotedThread::copied(
  self : NotedThread,
  by : Placement,
  feature : UInt64,
) -> NotedThread raise Failure {
  guard self.moved(by) is Some(copy) else {
    raise Invalid("a copied thread's axis cannot be placed")
  }
  let hand = match copy.hand {
    RightHand if by.determinant() < 0.0 => LeftHand
    LeftHand if by.determinant() < 0.0 => RightHand
    hand => hand
  }
  { ..copy, feature, hand, }
}

///|
fn NotedThread::same(self : NotedThread, other : NotedThread) -> Bool {
  let near = (x : Double, y : Double) => (x - y).abs() <= 1.0e-8
  self.designation == other.designation &&
  self.internal == other.internal &&
  self.series == other.series &&
  self.class == other.class &&
  self.hand == other.hand &&
  self.starts == other.starts &&
  self.modeled == other.modeled &&
  near(self.major, other.major) &&
  near(self.crest, other.crest) &&
  near(self.pitch, other.pitch) &&
  (self.origin - other.origin).len() <= 1.0e-8 &&
  (self.axis - other.axis).len() <= 1.0e-8 &&
  near(self.start, other.start) &&
  near(self.end, other.end)
}

///|
/// The designation a thread keeps: a Unified one and one that gives its lead as written, else
/// the size with its class and hand after it.
fn kept_designation(given : String?, thread : @threads.Thread) -> String {
  let given = given.map(text => {
    text
    .split(" ")
    .filter(part => !part.trim().is_empty())
    .map(part => part.trim().to_owned())
    .to_array()
    .join(" ")
  })
  match given {
    Some(given) if !thread.series.is_metric() => given.to_upper()
    Some(given) if thread.starts > 1 => given
    _ => {
      let class = thread.class.map_or("", c => "-\{c}")
      let hand = if thread.left_hand { "-LH" } else { "" }
      "\{thread.designation}\{class}\{hand}"
    }
  }
}

///|
/// Body `i` carried by a motion, with its threads. One the motion can't place stays.
fn Run::move_threads(self : Run, i : Int32, by : Placement) -> Unit {
  let body = self.bodies[i]
  if !body.threads.is_empty() {
    self.bodies[i] = {
      ..body,
      threads: body.threads.map(t => t.moved(by).unwrap_or(t)),
    }
  }
}

///|
/// Gives the body `name`, a copy of `source`, the threads of that one. The original gives the
/// copies of a Move none.
fn Run::copy_threads(
  self : Run,
  f : Feature,
  source : Body,
  name : String,
  by : Placement,
) -> Unit raise Failure {
  if f.kind == "move" {
    if !source.threads.is_empty() {
      self.doubt_threads(
        name, "a copy made by a Move doesn't take the threads along",
      )
    }
  } else {
    for t in source.threads {
      self.note_thread(name, t.copied(by, f.id))
    }
  }
  if source.threads_doubt is Some(why) {
    self.doubt_threads(name, why)
  }
}

///|
/// Gives the threads of bodies joined into one, whose pieces are the bodies `outputs`, to the
/// piece each is nearest to.
fn Run::share_threads(
  self : Run,
  threads : Array[NotedThread],
  doubt : String?,
  outputs : Array[String],
) -> Unit raise Failure {
  let at = outputs.filter_map(name => self.find(name))
  for i in at {
    self.bodies[i] = { ..self.bodies[i], threads: [], threads_doubt: doubt, }
  }
  for t in threads {
    let p = t.origin + t.axis.scale((t.start + t.end) * 0.5)
    let mut best : (Double, Int32)? = None
    for i in at {
      let far = if at.length() == 1 {
        0.0
      } else {
        guard self.bodies[i].shape.brep is Some(brep) else { continue }
        face_distances(brep, p).fold(init=@double.infinity, fmin)
      }
      if !(best is Some((d, _)) && d <= far) {
        best = Some((far, i))
      }
    }
    guard best is Some((_, i)) else {
      raise Invalid("a joined thread has no output body")
    }
    self.note_thread(self.bodies[i].name, t)
  }
}

///|
/// Leaves out the threads of a body that are there already.
fn Run::merge_threads(self : Run, name : String) -> Unit {
  guard self.find(name) is Some(i) else { return }
  let body = self.bodies[i]
  let kept : Array[NotedThread] = []
  for t in body.threads {
    if !kept.any(old => old.same(t)) {
      kept.push(t)
    }
  }
  if kept.length() < body.threads.length() {
    self.bodies[i] = { ..body, threads: kept, }
  }
}

///|
/// Whether a scaling this near to none leaves the thread where and as it is.
fn NotedThread::outlives(
  self : NotedThread,
  origin : @values.Vec3,
  by : @values.Vec3,
) -> Bool {
  let d = by - @values.vec3(1.0, 1.0, 1.0)
  let most = fmax(d.x.abs(), fmax(d.y.abs(), d.z.abs()))
  let size = fmax(self.crest.abs(), self.major.abs())
  if !(most <= 1.0e-12 && size * most <= 1.0e-9) {
    return false
  }
  [0.0, self.start, self.end]
  .iter()
  .all(t => {
    let p = self.origin + self.axis.scale(t) - origin
    @values.vec3(p.x * d.x, p.y * d.y, p.z * d.z).len() <= 1.0e-9
  })
}

///|
/// Drops the threads of scaled bodies, which are no standard ones any more, and says so.
fn Run::drop_scaled(
  self : Run,
  names : Array[String],
  origin : @values.Vec3,
  by : @values.Vec3,
) -> Unit {
  if by == @values.vec3(1.0, 1.0, 1.0) {
    return
  }
  for name in names {
    guard self.find(name) is Some(i) else { continue }
    let body = self.bodies[i]
    let gone = body.threads.filter(t => !t.outlives(origin, by))
    if gone.is_empty() {
      continue
    }
    self.bodies[i] = {
      ..body,
      threads: body.threads.filter(t => t.outlives(origin, by)),
    }
    // Those noted are named before those cut.
    let list = [..gone.filter(t => !t.modeled), ..gone.filter(t => t.modeled)].map(t => {
        t.designation
      },
    )
    self.notes.push(
      match list {
        [one] =>
          "scaling `\{name}` dropped thread record \{one} (a scaled body no longer carries that standard thread)"
        _ =>
          "scaling `\{name}` dropped thread records \{list.join(", ")} (a scaled body no longer carries those standard threads)"
      },
    )
  }
}

///|
/// After a step: the threads of the bodies it took away or made anew. `before` holds the bodies as
/// they were.
fn Run::follow_threads(
  self : Run,
  f : Feature,
  before : Array[Body],
) -> Unit raise Failure {
  // These have seen to the threads themselves.
  if f.kind is ("move" | "scale" | "align" | "body_transfer") ||
    (
      f.kind is ("mirror" | "pattern") &&
      list_in(f.fields, "features").is_empty()
    ) {
    return
  }
  // Of the pieces of a body, the one that keeps its name keeps its threads.
  for i, now in self.bodies {
    if now.threads.is_empty() || before.any(old => old.name == now.name) {
      continue
    }
    let threads = now.threads.filter(t => {
      !before.any(old => {
        self.find(old.name) is Some(_) &&
        old.threads.any(o => physical_equal(o, t))
      })
    })
    if threads.length() < now.threads.length() {
      self.bodies[i] = { ..now, threads, }
    }
  }
  for old in before {
    if old.threads.is_empty() && old.threads_doubt is None {
      continue
    }
    let touched = self.touched.contains(old.name)
    match self.find(old.name) {
      Some(i) => {
        let now = self.bodies[i]
        if physical_equal(now, old) {
          continue
        }
        if touched &&
          f.kind is ("mirror" | "pattern") &&
          !f.names("bodies").is_empty() {
          self.doubt_threads(old.name, THREADS_LOST)
          continue
        }
        // Any other step leaves them where they were.
        let lost = old.threads.filter(t => {
          !now.threads.any(n => physical_equal(n, t))
        })
        if !lost.is_empty() ||
          (now.threads_doubt, old.threads_doubt) is (None, Some(_)) {
          self.bodies[i] = {
            ..now,
            threads: [..lost, ..now.threads],
            threads_doubt: old.threads_doubt,
          }
        }
      }
      None => {
        // Given another name, it took them along.
        if self.bodies.any(b => {
            b.threads.any(t => old.threads.any(o => physical_equal(o, t)))
          }) {
          continue
        }
        // The original leaves those of a Combine's tools behind.
        if f.kind == "combine" && f.text("operation", "") == "join" {
          if f.text("target", "") is name && name != "" {
            self.doubt_threads(
              name,
              "the threads of `\{old.name}`, combined with it, aren't followed",
            )
          }
          continue
        }
        let joins = f.kind is ("mirror" | "pattern") ||
          (f.text("operation", "") == "join" && f.kind != "combine")
        if !joins {
          continue
        }
        // Joined to another body, which has them from now on.
        let into = self.touched.filter(name => self.find(name) is Some(_))
        match into {
          [one] if f.text("operation", "") == "join" => {
            for t in old.threads {
              // Those cut into it are not followed further.
              if !t.modeled {
                self.note_thread(one, t)
              }
            }
            if old.threads_doubt is Some(why) {
              self.doubt_threads(one, why)
            }
          }
          _ =>
            for name in into {
              self.doubt_threads(name, THREADS_LOST)
            }
        }
      }
    }
  }
}

///|
/// Whether a hole step notes a thread and cuts none.
fn notes_a_thread(f : Feature) -> Bool {
  field(f.fields, "thread") is Some(_) && !is_on(f.fields, "modeled")
}

///|
/// Notes the threads of holes drilled from these starts along these directions, `f` being the hole with the thread.
/// `missed` when the drill may have met nothing: a start whose wall can't take it has no thread
/// then, instead of failing the step. `before` holds the bodies as they were before the drill.
/// Returns what the step has to say of them.
fn Run::note_hole_threads(
  self : Run,
  f : Feature,
  starts : Array[(@values.Vec3, @values.Vec3)],
  drill : Drill,
  missed : Bool,
  before : Array[Body],
  copied~ : Bool = false,
) -> Array[String] raise Failure {
  if !notes_a_thread(f) {
    return []
  }
  let doubt = (why : String) => {
    for name in self.touched.copy() {
      self.doubt_threads(name, why)
    }
  }
  guard field(f.fields, "thread") is Some(String(text)) else { return [] }
  let read = Some(@threads.read(text)) catch { _ => None }
  guard read is Some(thread) else {
    doubt("the thread \{text} isn't known")
    return []
  }
  let r = drill.diameter / 2.0
  let deep = if field(f.fields, "thread_depth") is Some(_) {
    let d = self.length_of(f, "thread_depth")
    if !(@values.is_finite(d) && d > 0.0) {
      raise Invalid("thread depth must be finite and positive")
    }
    Some(d)
  } else {
    None
  }
  let reach = drill.depth.unwrap_or(@double.infinity)
  let mut bare = 0
  let mut short : String? = None
  for one in starts {
    let (start, dir) = one
    let walls = self.tapped_walls(start, dir, r, reach)
    if walls.is_empty() && missed {
      continue
    }
    let threads = self.threads_on(f, text, thread, start, dir, r, deep, walls) catch {
      NotCovered(why) => {
        doubt("\{why} isn't known")
        continue
      }
      e => {
        if !missed {
          raise e
        }
        bare += 1
        continue
      }
    }
    if deep is Some(d) &&
      walls is [first, ..] &&
      threads.last() is Some((_, last)) {
      let along = (t : Double) => {
        (last.origin + last.axis.scale(t) - start).dot(dir)
      }
      let end = first.0 + (fmax(along(last.start), along(last.end)) - first.0)
      let wall = end - first.0
      let gap = walls.any(w => w.0 > end + 1.0e-9 && w.0 < reach)
      if d > wall + 1.0e-9 &&
        (gap || (reach <= end + 1.0e-6 && !leaves(before, start, dir, reach))) {
        short = Some(
          "thread depth \{show_mm(d)} mm is longer than the \{show_mm(wall)} mm wall; threaded along the whole wall",
        )
      }
    }
    for one in threads {
      self.note_thread(one.0, {
        ..one.1,
        feature: self.document.features[self.at].id,
        designation: kept_designation(Some(text), thread),
        class: match field(f.fields, "thread_class") {
          Some(String(class)) => Some(class)
          _ => thread.class
        },
      })
    }
  }
  let notes = []
  if !copied && short is Some(note) {
    notes.push(note)
  }
  if bare > 0 && !copied {
    notes.push(
      if starts.length() <= 1 {
        "the hole is not threaded: its wall cannot take the thread"
      } else {
        "\{bare} of \{starts.length()} holes are not threaded: their walls cannot take the thread"
      },
    )
  }
  if bare > 0 && copied {
    notes.push(
      "\{bare} hole copies are not threaded: their walls cannot take the thread",
    )
  }
  if copied && short is Some(note) {
    notes.push(note)
  }
  notes
}

///|
/// Whether a hole ends on the face it leaves by: material just above its bottom, air just past it.
fn leaves(
  bodies : Array[Body],
  start : @values.Vec3,
  dir : @values.Vec3,
  depth : Double,
) -> Bool {
  let mut above = false
  for body in bodies {
    guard body.shape.brep is Some(brep) else { continue }
    let eps = 1.0e-4
    let holds = @boolean.contains(brep, [
      start + dir.scale(depth - eps),
      start + dir.scale(depth + eps),
    ]) catch {
      _ => return true
    }
    if holds is [_, true, ..] {
      return false
    }
    above = above || holds is [true, ..]
  }
  above
}

///|
/// The threads of one tapped hole and the bodies they are on: one on each piece of its wall, `deep`
/// from where the first begins.
fn Run::threads_on(
  self : Run,
  f : Feature,
  text : String,
  thread : @threads.Thread,
  start : @values.Vec3,
  dir : @values.Vec3,
  r : Double,
  deep : Double?,
  walls : Array[(Double, Double)],
) -> Array[(String, NotedThread)] raise Failure {
  let side = @geom.Vec3Geom::any_perp(dir).scale(r)
  guard walls is [first, ..] else {
    let at = start + side + dir.scale(r * 0.5)
    guard self.round_wall_at(at, f.component) is Some(found) else {
      raise Failure::Invalid(
        "the hole leaves no wall to thread: no Ø\{show_mm(2.0 * r)} mm cylindrical wall is left around it, as when the part is narrower than the drill there",
      )
    }
    // Another round wall is there, as of an older hole or the recess: the thread is tried on it.
    let one = self.thread_at(found, text, thread)
    return [cut_short(one, start, dir, deep)]
  }
  let stop = deep.map(d => first.0 + d)
  let threads = []
  for wall in walls {
    let (lo, hi) = wall
    if stop is Some(s) && s <= lo {
      break
    }
    // The original looks the wall up again at a point half way along it, and fails where something
    // has cut the wall away there.
    let at = start + dir.scale((lo + hi) * 0.5) + side
    guard self.round_wall_at(at, f.component) is Some(found) else {
      raise Failure::Invalid("no cylindrical face there to thread")
    }
    threads.push(self.thread_at(found, text, thread))
  }
  // The last piece ends with the thread.
  if threads.last() is Some(last) {
    threads[threads.length() - 1] = cut_short(last, start, dir, stop)
  }
  threads
}

///|
/// The thread on a round wall, refused where its size isn't one of that wall's.
fn Run::thread_at(
  self : Run,
  found : (Int32, Int32),
  text : String,
  thread : @threads.Thread,
) -> (String, NotedThread) raise Failure {
  let (body, face) = found
  guard self.bodies[body].shape.brep is Some(brep) &&
    round_wall(brep, face) is Some((origin, axis, radius)) &&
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
  let span = face_extent(brep, face, origin, axis)
  (
    self.bodies[body].name,
    NotedThread::of(thread, 0, internal, origin, axis, span, radius),
  )
}

///|
/// A thread that ends at most `stop` along `dir` from `start`.
fn cut_short(
  one : (String, NotedThread),
  start : @values.Vec3,
  dir : @values.Vec3,
  stop : Double?,
) -> (String, NotedThread) {
  guard stop is Some(s) else { return one }
  let (body, t) = one
  let along = (d : Double) => (t.origin + t.axis.scale(d) - start).dot(dir)
  let past = fmax(along(t.start), along(t.end)) - s
  if !(past > 0.0) {
    one
  } else if dir.dot(t.axis) > 0.0 {
    (body, { ..t, end: t.end - past, })
  } else {
    (body, { ..t, start: t.start + past, })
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
