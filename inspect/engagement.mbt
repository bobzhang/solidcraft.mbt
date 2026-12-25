// A threaded part in a tapped hole of its own thread shares the thread's volume with the hole's
// wall, as it should: `inspect.interference` and `inspect.clearance` tell such a pair from a real
// collision. Ported from crates/engine/src/cmd/thread_engagement.rs and `coaxial_overlap` of the
// original's kernel.

///|
/// How far two threads' axes may lie apart, in mm, and turn from each other, in radians.
const ONE_AXIS : Double = 0.01

///|
const ONE_WAY : Double = 1.0e-4

///|
/// Diameters and pitches nearer than this are the same.
const ONE_SIZE : Double = 1.0e-3

///|
/// Threads that run together for no longer than this don't engage.
const LEAST_ENGAGED : Double = 1.0e-6

///|
/// How much wider than its thread's drill a plain hole may be.
const DRILL_SLACK : Double = 0.1

///|
const QUARTER_PI : Double = 0.7853981633974483

///|
/// How the pairs that a thread explains are treated.
pub(all) struct ThreadRules {
  /// Leaves them out of the overlaps and of the bodies near each other.
  ignore : Bool
  /// Takes a plain hole that a screw's thread could be tapped in for tapped.
  from_drill : Bool
}

///|
pub fn ThreadRules::plain() -> ThreadRules {
  { ignore: false, from_drill: false, }
}

///|
/// A screw in a hole tapped with its thread.
pub struct Engaged {
  screw : String
  hole : String
  designation : String
  /// How far the two threads run together.
  length : Double
}

///|
/// A screw on the axis of a hole tapped with its thread but of the other hand.
pub struct WrongHand {
  screw : String
  hole : String
  designation : String
  screw_hand : @build.Hand
  hole_hand : @build.Hand
  length : Double
}

///|
/// A screw in a plain hole that its thread could be tapped in: a guess, as no thread is noted there.
pub struct AssumedThread {
  screw : String
  hole : String
  designation : String
  diameter : Double
  /// The drills the thread is tapped in, from the narrowest to the widest.
  drills : (Double, Double)
  length : Double
  volume : Double
}

///|
/// What the threads on the bodies say of the pairs that were found.
pub struct Threading {
  engaged : Array[Engaged]
  wrong_hand : Array[WrongHand]
  assumed : Array[AssumedThread]
  /// The pairs that a thread not known here may explain, and why.
  unsure : Array[(String, String, String)]
}

///|
fn axial_overlap(
  a : (@values.Vec3, @values.Vec3, (Double, Double)),
  b : (@values.Vec3, @values.Vec3, (Double, Double)),
) -> Double {
  guard a.1.normalized() is Some(u) &&
    b.1.normalized() is Some(v) &&
    u.cross(v).len() <= ONE_WAY else {
    return 0.0
  }
  let off = (o : @values.Vec3, d : @values.Vec3, p : @values.Vec3) => {
    let w = p - o
    (w - d.scale(w.dot(d))).len()
  }
  if off(a.0, u, b.0) > ONE_AXIS || off(b.0, v, a.0) > ONE_AXIS {
    return 0.0
  }
  let on = (t : Double) => (b.0 + v.scale(t) - a.0).dot(u)
  let least = (x : Double, y : Double) => if x < y { x } else { y }
  let (p, q) = (on(b.2.0), on(b.2.1))
  let lo = least(a.2.0, a.2.1).fmax(least(p, q))
  let hi = least(a.2.0.fmax(a.2.1), p.fmax(q))
  if hi - lo > 0.0 {
    hi - lo
  } else {
    0.0
  }
}

///|
fn runs_with(a : @build.NotedThread, b : @build.NotedThread) -> Double {
  axial_overlap(
    (a.origin, a.axis, (a.start, a.end)),
    (b.origin, b.axis, (b.start, b.end)),
  )
}

///|
fn one_size(a : @build.NotedThread, b : @build.NotedThread) -> Bool {
  a.series == b.series &&
  a.starts == b.starts &&
  (a.major - b.major).abs() <= ONE_SIZE &&
  (a.pitch - b.pitch).abs() <= ONE_SIZE
}

///|
/// The threads of the bodies shown, by title.
priv struct Threaded {
  bodies : Map[String, @build.Shown]
  rules : ThreadRules
  found : Threading
}

///|
fn Threaded::of(model : @build.Model, rules : ThreadRules) -> Threaded {
  let bodies = Map([])
  for b in model.bodies() {
    if !b.threads.is_empty() || b.threads_doubt is Some(_) || rules.from_drill {
      bodies[b.title] = b
    }
  }
  {
    bodies,
    rules,
    found: { engaged: [], wrong_hand: [], assumed: [], unsure: [], },
  }
}

///|
/// The engagement found between two bodies, as the reason of their overlap.
fn Threaded::reason(self : Threaded, a : String, b : String) -> String? {
  for e in self.found.engaged {
    if (e.screw == a && e.hole == b) || (e.screw == b && e.hole == a) {
      return Some("thread engagement (\{e.designation})")
    }
  }
  None
}

///|
/// Each thread of a screw on one of two bodies with each of a hole on the other.
fn Threaded::facing(
  self : Threaded,
  a : String,
  b : String,
) -> Array[(String, String, @build.NotedThread, @build.NotedThread)] {
  let out = []
  for way in [(a, b), (b, a)] {
    guard self.bodies.get(way.0) is Some(outer) &&
      self.bodies.get(way.1) is Some(inner) else {
      continue
    }
    for screw in outer.threads {
      if !screw.internal {
        for hole in inner.threads {
          if hole.internal {
            out.push((way.0, way.1, screw, hole))
          }
        }
      }
    }
  }
  out
}

///|
/// Whether a pair that was found stays among the findings: it does not where a thread explains it
/// and that was asked for. What the threads say of it is kept. `volume` is what the two share.
fn Threaded::stays(
  self : Threaded,
  a : String,
  b : String,
  volume : Double?,
) -> Bool {
  if self.bodies.is_empty() {
    return true
  }
  let facing = self.facing(a, b)
  let mut best : Engaged? = None
  let mut wrong : WrongHand? = None
  for one in facing {
    let (screw, hole, outer, inner) = one
    guard one_size(outer, inner) else { continue }
    let length = runs_with(outer, inner)
    guard length > LEAST_ENGAGED else { continue }
    if outer.hand == inner.hand {
      if !(best is Some(e) && length <= e.length) {
        best = Some({ screw, hole, designation: outer.designation, length, })
      }
    } else if !(wrong is Some(w) && length <= w.length) {
      wrong = Some({
        screw,
        hole,
        designation: outer.designation,
        screw_hand: outer.hand,
        hole_hand: inner.hand,
        length,
      })
    }
  }
  if best is Some(engaged) {
    self.found.engaged.push(engaged)
    return !self.rules.ignore
  }
  if self.rules.from_drill && volume is Some(volume) {
    match self.guess(a, b, volume) {
      Some(guess) => {
        self.found.assumed.push(guess)
        return false
      }
      None =>
        if self.guess(b, a, volume) is Some(guess) {
          self.found.assumed.push(guess)
          return false
        }
    }
  }
  if wrong is Some(wrong) {
    self.found.wrong_hand.push(wrong)
  }
  for name in [a, b] {
    if self.bodies.get(name) is Some({ threads_doubt: Some(why), .. }) {
      self.found.unsure.push((a, b, why))
    }
  }
  true
}

///|
/// The thread of `outer` that a plain hole of `inner` on its axis could be tapped with, where
/// that explains the volume they share.
fn Threaded::guess(
  self : Threaded,
  outer : String,
  inner : String,
  volume : Double,
) -> AssumedThread? {
  guard self.bodies.get(outer) is Some(screws) &&
    self.bodies.get(inner) is Some(body) &&
    body.brep is Some(brep) else {
    return None
  }
  for screw in screws.threads {
    // One noted there says itself what it is.
    if screw.internal ||
      body.threads
      .iter()
      .any(t => t.internal && runs_with(screw, t) > LEAST_ENGAGED) {
      continue
    }
    let read = Some(@threads.read(screw.designation)) catch { _ => None }
    guard read is Some(thread) else { continue }
    guard thread.drill_range() is Some((least, most)) else {
      self.found.unsure.push(
        (
          outer,
          inner,
          "Which drill the thread \{screw.designation} takes isn't known here.",
        ),
      )
      continue
    }
    let mut best : (Double, Double)? = None
    let sides : Map[Int32, Bool] = Map([])
    for shell in brep.shells {
      if shell is Faces(faces~, ..) {
        for one in faces {
          sides[one.face] = one.forward
        }
      }
    }
    for k, face in brep.faces {
      guard face.surface is Cylinder(frame~, radius~) &&
        2.0 * radius >= least - ONE_SIZE &&
        2.0 * radius <= most + DRILL_SLACK &&
        frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
        sides.get(k) is Some(forward) &&
        hollow(face, forward, frame.origin, axis) &&
        heights(brep, k, frame.origin, axis) is Some(span) else {
        continue
      }
      let length = axial_overlap(
        (screw.origin, screw.axis, (screw.start, screw.end)),
        (frame.origin, axis, span),
      )
      if length > LEAST_ENGAGED && !(best is Some(b) && length < b.1) {
        best = Some((2.0 * radius, length))
      }
    }
    guard best is Some((diameter, length)) else { continue }
    // The most that the thread's ring can share with the wall over that length.
    let ring = QUARTER_PI *
      (screw.major * screw.major - diameter * diameter).fmax(0.0) *
      length
    if volume <= ring * 1.01 + 0.01 {
      return Some({
        screw: outer,
        hole: inner,
        designation: screw.designation,
        diameter,
        drills: (least, most),
        length,
        volume,
      })
    }
  }
  None
}
