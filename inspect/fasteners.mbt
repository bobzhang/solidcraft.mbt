// The standard screws of a design by kind, and the rare ones that a longer screw of a common kind
// can stand in for. Ported from crates/engine/src/cmd/fastener_rationalize.rs and
// fastener_stack.rs.

///|
/// One kind of standard part with a length: all of one size, length and thread.
#derive(Eq, Debug)
pub(all) struct Kind {
  family : String
  size : String
  /// In mm.
  length : Double
  /// `modeled` where its thread is cut, else `cosmetic`.
  thread : String
  /// Where it is placed, in order.
  occurrences : Array[UInt64]
}

///|
/// A rare kind that could be a common one.
#derive(Eq, Debug)
pub(all) struct Fold {
  from : Kind
  to : Kind
  /// How much longer the common one is.
  longer : Double
  /// Every screw sits in a hole that takes the longer one.
  safe : Bool
  /// How many were found in no hole: only the space ahead of them was looked at.
  not_in_holes : Int32
  /// Why some hole could not be measured.
  unmeasured : String?
}

///|
pub(all) struct Fasteners {
  kinds : Array[Kind]
  folds : Array[Fold]
}

///|
/// How far off a line of holes, and how far ahead of its first (a washer), a screw may sit.
const OFF_LINE : Double = 0.25

///|
const WASHER : Double = 6.0

///|
/// Lengths that differ by less are equal.
const SAME_LENGTH : Double = 1.0e-6

///|
/// Kinds that `rare` or fewer placed parts have, which one that more have could replace by being
/// longer by up to `most` mm.
pub fn fasteners(
  model : @build.Model,
  rare~ : Int32 = 2,
  most~ : Double = 5.0,
) -> Fasteners raise Refused {
  if rare < 0 || rare > 100_000 {
    raise Refused("The number of rare parts must be from 0 to 100000.")
  }
  if !(most >= 0.0 && most <= 1000.0) {
    raise Refused("The extra length must be a number from 0 to 1000.")
  }
  guard written(model).get("parts") is Some(Object(parts)) && !parts.is_empty() else {
    return { kinds: [], folds: [], }
  }
  let setting = model.joint_setting() catch { e => raise Refused(e.message()) }
  let kinds : Array[Kind] = []
  for component, part in parts {
    guard part
      is Object(
        {
          "family": String(family),
          "size": String(size),
          "length": Number(length, ..),
          ..
        } as fields,
      ) else {
      continue
    }
    let thread = match fields.get("thread") {
      Some(String(text)) => text
      _ => "cosmetic"
    }
    let placed = setting.parts
      .iter()
      .filter(p => p.component.to_string() == component)
      .map(p => p.id)
      .collect()
    let same = kinds
      .iter()
      .find_first(k => {
        k.family == family &&
        k.size == size &&
        k.thread == thread &&
        (k.length * 1.0e6).round() == (length * 1.0e6).round()
      })
    match same {
      Some(kind) => kind.occurrences.append(placed)
      None => kinds.push({ family, size, length, thread, occurrences: placed, })
    }
  }
  let kinds = kinds.filter(k => !k.occurrences.is_empty())
  for k in kinds {
    k.occurrences.sort()
  }
  kinds.sort_by((a, b) => {
    match in_order(a.family, b.family) {
      0 =>
        match in_order(a.size, b.size) {
          0 =>
            match a.length.compare(b.length) {
              0 => in_order(a.thread, b.thread)
              n => n
            }
          n => n
        }
      n => n
    }
  })
  let mut lines : Lines? = None
  let folds = []
  for from in kinds {
    guard from.occurrences.length() <= rare &&
      screw_size(from.family, from.size) is Some((d, pitch)) else {
      continue
    }
    // The most common, then the least longer.
    let mut best : Kind? = None
    for k in kinds {
      if k.family == from.family &&
        k.size == from.size &&
        k.thread == from.thread &&
        k.length > from.length + SAME_LENGTH &&
        k.length - from.length <= most + SAME_LENGTH &&
        k.occurrences.length() > rare &&
        !(best is Some(b) && b.occurrences.length() >= k.occurrences.length()) {
        best = Some(k)
      }
    }
    guard best is Some(to) else { continue }
    let holes = match lines {
      Some(holes) => holes
      None => {
        let holes = Lines::of(model)
        lines = Some(holes)
        holes
      }
    }
    let mut not_in_holes = 0
    let mut fits = true
    for id in from.occurrences {
      let place = setting.world(id)
      let seat = place.point(@values.vec3(0.0, 0.0, 0.0))
      guard place.vector(@values.vec3(0.0, 0.0, -1.0)).normalized()
        is Some(shank) else {
        fits = false
        break
      }
      match holes.takes(seat, shank, d, pitch, from.length, to.length) {
        Some(true) => ()
        Some(false) => {
          fits = false
          break
        }
        None => not_in_holes += 1
      }
    }
    if fits {
      folds.push({
        from,
        to,
        longer: ((to.length - from.length) * 1.0e6).round() / 1.0e6,
        safe: not_in_holes == 0 && holes.unread is None,
        not_in_holes,
        unmeasured: holes.unread,
      })
    }
  }
  { kinds, folds, }
}

///|
/// Which of two texts comes first, letter by letter.
fn in_order(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    if a[i] != b[i] {
      return a[i].to_int() - b[i].to_int()
    }
  }
  a.length() - b.length()
}

///|
/// The diameter of a screw's thread, and its pitch; none of a pin or another part.
fn screw_size(family : String, size : String) -> (Double, Double)? {
  match family {
    "socket_head_cap_screw"
    | "button_head_cap_screw"
    | "countersunk_socket_screw"
    | "pan_head_screw"
    | "hex_bolt"
    | "hex_bolt_gost"
    | "socket_head_cap_screw_gost"
    | "hex_cap_screw_inch" => {
      let thread = @threads.read(size) catch { _ => return None }
      Some((thread.major, thread.pitch))
    }
    "wood_screw" => {
      let d = @string.parse_double(size) catch { _ => return None }
      if d > 0.0 && d.is_finite() {
        Some((d, 0.15 * d))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// The lines of holes of a design without its standard parts.
priv struct Lines {
  /// The axis, a point on it, and from there each hole's start, end and least diameter.
  runs : Array[(@values.Vec3, @values.Vec3, Array[(Double, Double, Double)])]
  bodies : Array[@brep.Brep]
  /// Why some hole or body is not in it.
  unread : String?
}

///|
fn Lines::of(model : @build.Model) -> Lines raise Refused {
  let found = stacks_among(model)
  let runs = []
  for s in found.stacks {
    let holes = s.layers.map(l => (l.t.0, l.t.1, l.d))
    holes.sort_by((a, b) => a.0.compare(b.0))
    runs.push((s.axis, s.start, holes))
  }
  for h in found.lone {
    runs.push((h.axis, h.at, [(0.0, h.depth, h.d)]))
  }
  let parts : Map[String, Json] = match written(model).get("parts") {
    Some(Object(parts)) => parts
    _ => Map([])
  }
  let bodies = []
  for b in model.bodies() {
    if b.brep is Some(brep) && !parts.contains(b.component.to_string()) {
      bodies.push(brep)
    }
  }
  let unread = found.unchecked.get(0).map(u => "\{u.0}: \{u.1}")
  { runs, bodies, unread, }
}

///|
/// Whether a screw of diameter `d` with its head's seat at `seat`, going along `shank`, can be of
/// length `to` instead of `from`; none where it is in no hole and the space ahead is free.
fn Lines::takes(
  self : Lines,
  seat : @values.Vec3,
  shank : @values.Vec3,
  d : Double,
  pitch : Double,
  from : Double,
  to : Double,
) -> Bool? {
  guard self.under(seat, shank) is Some((holes, far)) &&
    holes.last() is Some(last) else {
    return if self.free_span(seat, shank, from, to, d) {
      None
    } else {
      Some(false)
    }
  }
  // Past the wall's end, and on to where a drill's point can reach.
  let ahead = [0.0, 0.25, 0.5, 0.75, 1.0].map(f => {
    far + shank.scale(0.05 + last.2 * f)
  })
  if !self.free(ahead) {
    // A thread leaves two pitches at the floor.
    let tapped = holes.iter().any(h => h.2 < d - 1.0e-3)
    let spare = if tapped { 2.0 * pitch } else { 0.0 }
    return Some(to <= last.1 - spare + SAME_LENGTH)
  }
  Some(
    to <= last.1 + SAME_LENGTH ||
    self.free_span(seat, shank, from.fmax(last.1), to, d),
  )
}

///|
/// The holes a shank from `seat` goes through, nearest first, by their starts and ends from
/// there, and where the last one ends.
fn Lines::under(
  self : Lines,
  seat : @values.Vec3,
  shank : @values.Vec3,
) -> (Array[(Double, Double, Double)], @values.Vec3)? {
  let mut best : (Bool, Double, Double)? = None
  let mut found = None
  for run in self.runs {
    let (axis, start, holes) = run
    let along = axis.dot(shank)
    if along.abs() < 1.0 - 1.0e-4 {
      continue
    }
    let t = (seat - start).dot(axis)
    let off = (seat - start - axis.scale(t)).len()
    let mut lo = 1.0 / 0.0
    let mut hi = -1.0 / 0.0
    for h in holes {
      lo = lo.fmin(h.0)
      hi = hi.fmax(h.1)
    }
    let forward = along > 0.0
    let (in_it, gap) = if forward {
      (t >= lo - WASHER && t <= hi - 1.0e-3, (lo - t).fmax(0.0))
    } else {
      (t <= hi + WASHER && t >= lo + 1.0e-3, (t - hi).fmax(0.0))
    }
    if off > OFF_LINE || !in_it {
      continue
    }
    // The one the seat is in, then the nearest, then the best in line.
    let ahead = gap > 1.0e-3
    if best is Some((was_ahead, was_gap, was_off)) &&
      !(!ahead && was_ahead) &&
      !(ahead == was_ahead &&
      (gap < was_gap - 1.0e-6 || (gap <= was_gap + 1.0e-6 && off < was_off))) {
      continue
    }
    best = Some((ahead, gap, off))
    let met = if forward {
      holes
      .filter(h => h.1 > t + 1.0e-6)
      .map(h => ((h.0 - t).fmax(0.0), h.1 - t, h.2))
    } else {
      holes
      .rev()
      .filter(h => h.0 < t - 1.0e-6)
      .map(h => ((t - h.1).fmax(0.0), t - h.0, h.2))
    }
    let end = match met.last() {
      Some(last) => if forward { t + last.1 } else { t - last.1 }
      None => t
    }
    found = Some((met, start + axis.scale(end)))
  }
  found
}

///|
/// Whether all the points are outside all bodies.
fn Lines::free(self : Lines, points : Array[@values.Vec3]) -> Bool {
  self.bodies.iter().all(b => filled(b, points) is Some(false))
}

///|
/// Whether a shank of diameter `d` is in the open from `a` to `b` mm ahead of `seat`.
fn Lines::free_span(
  self : Lines,
  seat : @values.Vec3,
  shank : @values.Vec3,
  a : Double,
  b : Double,
  d : Double,
) -> Bool {
  let x = square_to(shank)
  let y = shank.cross(x)
  let steps = (b - a).fmax(0.0).ceil().fmax(1.0).to_int()
  let points = []
  for i in 0..<=steps {
    let t = if i < steps {
      a + (b - a) * (i.to_double() + 0.5) / steps.to_double()
    } else {
      b - 0.01
    }
    let c = seat + shank.scale(t)
    points.push(c)
    for side in [x, -x, y, -y] {
      points.push(c + side.scale(0.5 * d))
    }
  }
  self.free(points)
}
