// Ported from crates/engine/src/cmd/sweep_clearance.rs: what a placed component meets on its way
// along a line, or as one of its joints is driven.

///|
/// The most places on the way that are tried.
pub const MOST_PLACES : Int32 = 1000

///|
/// The most pairs, and the most times that pairs are measured.
const MOST_MEETING : Int32 = 10000

///|
const MOST_MEASURED : Int32 = 200000

///|
/// The most halvings between a clear place and one in contact.
const MOST_HALVINGS : Int32 = 60

///|
/// Boxes this near may hold bodies that touch.
const BOX_SLACK : Double = 1.0e-6

///|
/// Smaller overlaps, in mm³, are none, as in `clearance`.
const LEAST_OVERLAP : Double = 0.01

///|
/// How a component moves: along a direction, by so many mm, or as the first value of a joint
/// goes from one number to another.
pub(all) enum Travel {
  Slide(@values.Vec3)
  Drive(UInt64)
}

///|
/// What a component is moved for: `from`, `from` ± `step`, … and `to` are tried.
pub(all) struct Trip {
  /// The placed component that moves.
  occurrence : UInt64
  travel : Travel
  from : Double
  to : Double
  step : Double
  /// Those of its bodies that are looked at; empty for all.
  bodies : Array[String]
  /// The bodies they are compared with; none for all others.
  against : Array[String]?
  /// What is nearer than this is in contact; with 0 only what overlaps.
  gap : Double
  /// Between the last clear place and the first in contact it is looked closer, to this.
  tolerance : Double?
  /// Pairs of these are let go after their first contact.
  let_go : Array[LetGo]
}

///|
/// Bodies any pair of which is let go, or the pairs between two groups of bodies.
pub(all) enum LetGo {
  Bodies(Array[String])
  Between(Array[String], Array[String])
}

///|
/// One pair of bodies on the way.
pub struct Passing {
  /// The body that moves, and the other.
  a : String
  b : String
  /// The least distance, 0 where they overlap or touch, and the first place it is reached at.
  least : (Double, Double)?
  /// Where they are nearest there: on `a`, on `b`. None where they overlap.
  points : (@values.Vec3, @values.Vec3)?
  /// The first and last of the places in contact that follow each other.
  runs : Array[(Double, Double)]
  first : Double?
  /// At how many places it can't be told.
  unchecked : Int32
}

///|
pub struct Trek {
  /// The nearest first.
  pairs : Array[Passing]
  /// The pairs that are meant to meet, and why. They aren't measured.
  intended : Array[(String, String, String)]
  /// The bodies of the component that weren't asked for.
  not_checked : Array[String]
  /// The bodies whose shape can't be read, and why.
  unread : Array[(String, String)]
  /// The bodies measured that are surfaces, not solids.
  surfaces : Array[String]
  places : Int32
  /// The pairs whose boxes stay apart on the whole way.
  apart : Int32
  measured : Int32
  /// It wasn't looked closer everywhere: that would have taken too long.
  cut_short : Bool
}

///|
/// What a pair comes to at one place.
priv enum Seen {
  Over
  Off(Double, (@values.Vec3, @values.Vec3)?)
  Unknown
}

///|
fn Seen::touches(self : Seen, gap : Double) -> Bool? {
  match self {
    Over => Some(true)
    Off(d, _) => Some(d < gap)
    Unknown => None
  }
}

///|
/// Whether two bodies share far more than `LEAST_OVERLAP`, told without making what they share:
/// from points in both, more than can lie in the thin layers between the bodies and their meshes.
fn surely_over(a : Part, b : Part) -> Bool {
  guard !a.perforated && !b.perforated else { return false }
  let (points, side) = common_points(a, b, 512)
  guard side.x > 0.0 && side.y > 0.0 && side.z > 0.0 else { return false }
  let both = points
    .iter()
    .filter(p => a.solid().has(p) && b.solid().has(p))
    .count()
  guard both >= 8 else { return false }
  let volume = side.x * side.y * side.z * both.to_double() / 512.0
  let skin = (@tess.measure(a.brep).area + @tess.measure(b.brep).area) catch {
    _ => return false
  }
  volume > 100.0 * LEAST_OVERLAP &&
  volume > 4.0 * skin * a.solid().slack(b.solid())
}

///|
fn seen(a : Part, b : Part) -> Seen {
  let off = (within : Double) => {
    match a.nearest_soon(b, within) {
      Some((d, p, q, exact)) =>
        if d < 1.0e-6 {
          Some((0.0, p, q, exact))
        } else {
          Some((d, p, q, exact))
        }
      None => None
    }
  }
  if may_overlap(a, b) {
    if a.sheet || b.sheet {
      guard off(a.solid().slack(b.solid())) is Some((d, p, q, true)) && d > 0.0 else {
        return Seen::Unknown
      }
      return Off(d, Some((p, q)))
    }
    if surely_over(a, b) {
      return Over
    }
    match shared(a, b) {
      Err(_) => return Unknown
      Ok(Some(overlap)) =>
        if overlap.volume >= LEAST_OVERLAP {
          return Over
        } else if overlap.volume > 0.0 {
          return Off(0.0, Some((overlap.centre, overlap.centre)))
        }
      Ok(None) => ()
    }
  }
  match off(1.0e6) {
    Some((d, p, q, _)) => Off(d, Some((p, q)))
    None => Unknown
  }
}

///|
/// A pair as it is followed.
priv struct Followed {
  a : Int32
  b : Int32
  let_go : Bool
  mut least : (Double, Double)?
  mut points : (@values.Vec3, @values.Vec3)?
  runs : Array[(Double, Double)]
  mut run : (Double, Double)?
  /// The first place in contact, and the clear one right before.
  mut first : (Double, Double?)?
  mut clear : Double?
  mut unchecked : Int32
  mut done : Bool
}

///|
fn Followed::close(self : Followed) -> Unit {
  if self.run is Some(run) {
    self.runs.push(run)
    self.run = None
  }
}

///|
fn Followed::take(
  self : Followed,
  x : Double,
  seen : Seen,
  gap : Double,
) -> Unit {
  let (d, points) = match seen {
    Over => (0.0, None)
    Off(d, points) => (d, points)
    Unknown => {
      self.unchecked += 1
      self.close()
      self.clear = None
      return
    }
  }
  if !(self.least is Some((least, _)) && least <= d) {
    self.least = Some((d, x))
    self.points = points
  }
  if seen.touches(gap) is Some(true) {
    self.run = Some(
      match self.run {
        Some((from, _)) => (from, x)
        None => (x, x)
      },
    )
    if self.first is None {
      self.first = Some((x, self.clear))
      if self.let_go {
        self.close()
        self.done = true
      }
    }
  } else {
    self.close()
    self.clear = Some(x)
  }
}

///|
/// The design with the component at `x` of its way, on a copy; `unit` is that of `x`.
fn posed(
  model : @build.Model,
  trip : Trip,
  x : Double,
  unit : String,
) -> @build.Model raise Refused {
  let trial = model.trial() catch { e => raise Refused(e.to_string()) }
  match trip.travel {
    Slide(way) =>
      if x != 0.0 {
        let by = way.scale(x)
        let motion : @components.Motion = {
          by: (by.x, by.y, by.z),
          origin: (0.0, 0.0, 0.0),
          axis: (0.0, 0.0, 1.0),
          angle: 0.0,
        }
        @components.move_occurrence(
          trial,
          trip.occurrence,
          motion,
          world=true,
          move_grounded=true,
        ) catch {
          @timeline.Refused(why) =>
            raise Refused("The component can't be moved by \{x} mm: \{why}")
        }
      }
    Drive(id) => {
      no_contacts(trial) catch {
        e => raise Refused(e.to_string())
      }
      let moved = trial.drive_joint(id, Index(0, "\{x} \{unit}")) catch {
        e => raise Refused("The joint can't be driven to \{x}: \{e.message()}")
      }
      if moved.held.get(0) is Some(held) {
        raise Refused("The joint can't be driven to \{x}: \{held.why}")
      }
      if moved.stopped_by_loop is Some(_) {
        raise Refused(
          "The joint can't be driven to \{x}: a closed loop stops it.",
        )
      }
    }
  }
  trial
}

///|
/// Contact sets would stop a joint short of the place asked for.
fn no_contacts(trial : @build.Model) -> Unit raise @design.DesignError {
  if trial.design.root().get("assembly") is Some(Object(assembly)) &&
    assembly.contains("contact_enabled") {
    let assembly = assembly.copy()
    assembly.remove("contact_enabled")
    trial.design.place_occurrences([], assembly=Some(Json::object(assembly)))
    trial.update()
  }
}

///|
/// The places from `from` to `to`, which is the last.
fn places(trip : Trip) -> Array[Double] raise Refused {
  let { from, to, step, .. } = trip
  if !(from.abs() <= 1.0e6 && to.abs() <= 1.0e6) {
    raise Refused("The way must run between numbers of at most 1000000.")
  }
  if !(step > 0.0 && step <= 1.0e6) {
    raise Refused("The step must be more than 0.")
  }
  let whole = ((to - from).abs() / step).floor()
  let many = "At most \{MOST_PLACES} places can be tried: take a larger step."
  if whole >= MOST_PLACES.to_double() {
    raise Refused(many)
  }
  let sign = if to >= from { 1.0 } else { -1.0 }
  let out = Array::makei(whole.to_int() + 1, k => {
    from + sign * step * k.to_double()
  })
  if (to - out[out.length() - 1]).abs() > 1.0e-9 {
    out.push(to)
  }
  if out.length() > MOST_PLACES {
    raise Refused(many)
  }
  out
}

///|
/// A body at one place, as far as it has been read.
priv struct Stand {
  shown : @build.Shown
  box : Box3
  mut part : Part?
}

///|
fn Stand::of(shown : @build.Shown) -> Stand? {
  guard shown.bounds() is Some((lo, hi)) else { return None }
  Some({ shown, box: { lo, hi, }, part: None, })
}

///|
fn Stand::part(self : Stand, readings : Readings) -> Part? {
  if self.part is None && self.shown.brep is Some(brep) {
    self.part = Some(readings.part(self.shown, brep)) catch { _ => None }
  }
  self.part
}

///|
fn Box3::apart(a : Box3, b : Box3) -> Double {
  let gap = (alo : Double, ahi : Double, blo : Double, bhi : Double) => {
    (blo - ahi).fmax(alo - bhi).fmax(0.0)
  }
  @values.vec3(
    gap(a.lo.x, a.hi.x, b.lo.x, b.hi.x),
    gap(a.lo.y, a.hi.y, b.lo.y, b.hi.y),
    gap(a.lo.z, a.hi.z, b.lo.z, b.hi.z),
  ).len()
}

///|
/// What the bodies of a placed component come to on its way. The design is only read.
pub fn travel(model : @build.Model, trip : Trip) -> Trek raise Refused {
  let steps = places(trip)
  if !(trip.gap >= 0.0 && trip.gap <= 1.0e6) {
    raise Refused("The clearance must be a number from 0 to 1000000.")
  }
  if trip.tolerance is Some(t) && !(t > 0.0 && t <= 1.0e6) {
    raise Refused("The tolerance must be a number above 0.")
  }
  let trip = match trip.travel {
    Slide(way) => {
      guard way.is_finite() && way.normalized() is Some(way) else {
        raise Refused("The direction must not be zero.")
      }
      { ..trip, travel: Slide(way), }
    }
    Drive(_) => trip
  }
  let unit = match trip.travel {
    Slide(_) => "mm"
    Drive(id) => {
      let assembly = model.joints() catch { e => raise Refused(e.message()) }
      guard assembly.joints.iter().find_first(j => j.id == id) is Some(joint) else {
        raise Refused("There is no joint \{id}.")
      }
      if joint.kind.is_angle(0) {
        "deg"
      } else {
        "mm"
      }
    }
  }
  let shown = model.bodies()
  let whole = shown.filter(b => b.path.contains(trip.occurrence))
  if whole.is_empty() {
    raise Refused("The component holds no body to move.")
  }
  chosen(shown, trip.against.unwrap_or([])) |> ignore
  let of_it = chosen(whole, trip.bodies).map(i => whole[i].title)
  let envelopes = Envelopes::of(model, shown)
  let others = shown
    .filter(b => {
      !b.path.contains(trip.occurrence) &&
      (match trip.against {
        Some(list) => list.contains(b.title)
        None => envelopes.usual(b.title, false)
      })
    })
    .map(b => b.title)
  let not_checked = whole.map(b => b.title).filter(t => !of_it.contains(t))
  let titles = [..of_it, ..others]
  let at : Map[String, Int32] = Map([])
  for i, t in titles {
    at[t] = i
  }
  let unread = []
  let known = Array::make(titles.length(), true)
  for b in shown {
    guard at.get(b.title) is Some(i) else { continue }
    if b.brep is None {
      known[i] = false
      unread.push((b.title, "its shape isn't known here"))
    } else if b.holes is Some(_) {
      known[i] = false
      unread.push((b.title, PERFORATED))
    } else if b.bounds() is None {
      known[i] = false
      unread.push((b.title, "how far it reaches can't be told"))
    }
  }
  // A body that stays where it is, is read once.
  let still : Map[Int32, Stand] = Map([])
  let stands = (x : Double) => {
    let out : Array[Stand?] = Array::make(titles.length(), None)
    for b in posed(model, trip, x, unit).bodies() {
      guard at.get(b.title) is Some(i) && known[i] else { continue }
      out[i] = match still.get(i) {
        Some(s) if s.shown.place == b.place => Some(s)
        _ => {
          let s = Stand::of(b)
          if s is Some(s) {
            still[i] = s
          }
          s
        }
      }
    }
    out
  }
  let reach = Array::make(titles.length(), no_box)
  for x in steps {
    for i, s in stands(x) {
      if s is Some(s) {
        reach[i] = reach[i].join(s.box.lo, s.box.hi)
      }
    }
  }
  let scene = Scene::of(model, {
    bodies: titles.filter(t => known[at[t]]),
    against: None,
    skip_within: None,
  })
  let parts : Map[String, Part] = Map([])
  for p in scene.parts {
    parts[p.title] = p
  }
  let followed : Array[Followed] = []
  let intended = []
  let mut apart = 0
  for a in 0..<of_it.length() {
    for b in of_it.length()..<titles.length() {
      guard known[a] && known[b] else { continue }
      if reach[a].apart(reach[b]) > trip.gap + BOX_SLACK {
        apart += 1
        continue
      }
      let (x, y) = (titles[a], titles[b])
      if parts.get(x) is Some(p) &&
        parts.get(y) is Some(q) &&
        scene.meant(p, q) is Some(why) {
        intended.push((x, y, why))
        continue
      }
      let let_go = trip.let_go
        .iter()
        .any(l => {
          match l {
            Bodies(list) => list.contains(x) || list.contains(y)
            Between(p, q) =>
              (p.contains(x) && q.contains(y)) ||
              (p.contains(y) && q.contains(x))
          }
        })
      followed.push({
        a,
        b,
        let_go,
        least: None,
        points: None,
        runs: [],
        run: None,
        first: None,
        clear: None,
        unchecked: 0,
        done: false,
      })
    }
  }
  if followed.length() > MOST_MEETING ||
    followed.length().to_int64() * steps.length().to_int64() >
    MOST_MEASURED.to_int64() {
    raise Refused(
      "\{followed.length()} pairs at \{steps.length()} places are too many: take a larger step or fewer bodies.",
    )
  }
  let mut measured = 0
  let readings = Readings::new()
  let look = (at : Array[Stand?], f : Followed) => {
    measured += 1
    guard at[f.a] is Some(a) &&
      at[f.b] is Some(b) &&
      a.part(readings) is Some(p) &&
      b.part(readings) is Some(q) else {
      return Seen::Unknown
    }
    seen(p, q)
  }
  for x in steps {
    let live = followed.filter(f => !f.done)
    if live.is_empty() {
      break
    }
    let here = stands(x)
    for f in live {
      f.take(x, look(here, f), trip.gap)
    }
  }
  let mut cut_short = false
  let firsts = followed.map(f => {
    f.close()
    f.first.map(first => first.0)
  })
  if trip.tolerance is Some(tolerance) {
    for i, f in followed {
      guard f.first is Some((high, Some(low))) else { continue }
      let mut low = low
      let mut high = high
      for _ in 0..<MOST_HALVINGS {
        if (high - low).abs() <= tolerance {
          break
        }
        if measured >= MOST_MEASURED {
          cut_short = true
          break
        }
        let middle = 0.5 * (low + high)
        match look(stands(middle), f).touches(trip.gap) {
          Some(true) => high = middle
          Some(false) => low = middle
          None => break
        }
      }
      firsts[i] = Some(0.5 * (low + high))
    }
  }
  let pairs : Array[Passing] = followed.mapi((i, f) => {
    a: titles[f.a],
    b: titles[f.b],
    least: f.least,
    points: f.points,
    runs: f.runs,
    first: firsts[i],
    unchecked: f.unchecked,
  })
  pairs.sort_by((p, q) => {
    match (p.least, q.least) {
      (Some(x), Some(y)) if x.0 != y.0 => x.0.compare(y.0)
      (Some(_), None) => -1
      (None, Some(_)) => 1
      _ => (p.a, p.b).compare((q.a, q.b))
    }
  })
  {
    pairs,
    intended,
    not_checked,
    unread,
    surfaces: scene.parts.filter(p => p.sheet).map(p => p.title),
    places: steps.length(),
    apart,
    measured,
    cut_short,
  }
}
