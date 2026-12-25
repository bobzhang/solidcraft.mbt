// The threads each body has, noted or cut: a Thread's, a tapped hole's, and those of copies.
// Ported from `ThreadInfo` of `crates/doc/src/eval_thread.rs` and `move_threads`,
// `copied_thread`, `joined_threads`, `dedup_threads` and `drop_scaled_threads` of
// `crates/doc/src/eval.rs`.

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
pub struct ThreadRecord {
  /// The step that made it, or the copy it is on.
  feature : UInt64
  designation : String
  series : @threads.Series
  /// The nominal diameter.
  major : Double
  /// The radius of the wall it was put on.
  radius : Double
  pitch : Double
  starts : Int32
  class : String?
  hand : Hand
  /// In a hole.
  internal : Bool
  origin : @values.Vec3
  axis : @values.Vec3
  /// Where it runs along the axis from the origin.
  start : Double
  end : Double
  /// Cut into the body, not only noted.
  modeled : Bool
}

///|
/// The record carried by a motion of its body.
pub fn ThreadRecord::moved(
  self : ThreadRecord,
  by : Placement,
) -> ThreadRecord? {
  let origin = by.point(self.origin)
  guard origin.is_finite() && by.vector(self.axis).normalized() is Some(axis) else {
    return None
  }
  Some({ ..self, origin, axis, })
}

///|
/// The record on a copy that `feature` makes: a mirror turns its hand.
fn ThreadRecord::copied(
  self : ThreadRecord,
  by : Placement,
  feature : UInt64,
) -> ThreadRecord raise Failure {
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
fn ThreadRecord::same(self : ThreadRecord, other : ThreadRecord) -> Bool {
  let near = (x : Double, y : Double) => (x - y).abs() <= 1.0e-8
  self.designation == other.designation &&
  self.internal == other.internal &&
  self.series == other.series &&
  self.class == other.class &&
  self.hand == other.hand &&
  self.starts == other.starts &&
  self.modeled == other.modeled &&
  near(self.major, other.major) &&
  near(self.radius, other.radius) &&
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
    text.split(" ").filter(part => !part.trim().is_empty()).map(part => {
      part.trim().to_owned()
    }).to_array().join(" ")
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
/// Adds to the threads of body `i`.
fn Run::note_threads(
  self : Run,
  i : Int32,
  records : Array[ThreadRecord],
) -> Unit {
  if !records.is_empty() {
    let body = self.bodies[i]
    self.bodies[i] = { ..body, threads: [..body.threads, ..records], }
  }
}

///|
/// Notes on the bodies `names` that the threads a step puts on them aren't known.
fn Run::doubt_threads(self : Run, names : Array[String], why : String) -> Unit {
  for i, body in self.bodies {
    if names.contains(body.name) && !body.thread_doubts.contains(why) {
      self.bodies[i] = {
        ..body,
        thread_doubts: [..body.thread_doubts, why],
      }
    }
  }
}

///|
/// The threads a Thread step puts on its walls.
fn Run::record_threads(
  self : Run,
  f : Feature,
  on : Array[ThreadOn],
  ask : ThreadAsk,
) -> Unit {
  for one in on {
    let wall = one.wall
    self.note_threads(one.body, [
      {
        feature: f.id,
        designation: kept_designation(ask.designation, one.thread),
        series: one.thread.series,
        major: one.thread.major,
        radius: wall.radius,
        pitch: one.thread.pitch,
        starts: one.starts,
        class: one.class,
        hand: if ask.hand == "both" {
          BothHands
        } else if one.left {
          LeftHand
        } else {
          RightHand
        },
        internal: wall.internal,
        origin: wall.origin,
        axis: wall.axis,
        start: one.start,
        end: one.end,
        modeled: ask.modeled,
      },
    ])
  }
}

///|
/// Body `i` carried by a motion, with its threads. A step the motion can't place leaves them.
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
/// The last body, made as a copy of `source`, with the threads of that one.
fn Run::copy_threads(
  self : Run,
  f : Feature,
  source : Body,
  by : Placement,
) -> Unit raise Failure {
  let last = self.bodies.length() - 1
  self.bodies[last] = {
    ..self.bodies[last],
    threads: source.threads.map(t => t.copied(by, f.id)),
    thread_doubts: source.thread_doubts,
  }
}

///|
/// Gives the threads of bodies joined into one, whose pieces are the bodies `outputs`, to the
/// piece each is nearest to.
fn Run::share_threads(
  self : Run,
  threads : Array[ThreadRecord],
  doubts : Array[String],
  outputs : Array[String],
) -> Unit raise Failure {
  let at = outputs.filter_map(name => self.find(name))
  for i in at {
    self.bodies[i] = { ..self.bodies[i], threads: [], thread_doubts: doubts, }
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
    self.note_threads(i, [t])
  }
}

///|
/// Leaves out the threads of a body that are there already.
fn Run::merge_threads(self : Run, name : String) -> Unit {
  guard self.find(name) is Some(i) else { return }
  let body = self.bodies[i]
  let kept : Array[ThreadRecord] = []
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
fn ThreadRecord::outlives(
  self : ThreadRecord,
  origin : @values.Vec3,
  by : @values.Vec3,
) -> Bool {
  let d = by - @values.vec3(1.0, 1.0, 1.0)
  let most = fmax(d.x.abs(), fmax(d.y.abs(), d.z.abs()))
  let size = fmax(self.radius.abs(), self.major.abs())
  if !(most <= 1.0e-12 && size * most <= 1.0e-9) {
    return false
  }
  [0.0, self.start, self.end].iter().all(t => {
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
    let list = [
        ..gone.filter(t => !t.modeled),
        ..gone.filter(t => t.modeled),
      ].map(t => t.designation)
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
