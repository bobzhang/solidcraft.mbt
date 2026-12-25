// Ported from crates/feature-holes/src/hole_stacks.rs, ops/hole_stacks.rs and
// crates/engine/src/cmd/hole_stacks.rs (`inspect.hole_stacks`): the holes that line up through
// touching bodies, where a bolt, rivet or pin can go.

///|
/// The most comparisons made, and the most holes.
const MOST_CROSSES : Int32 = 4000000

///|
const MOST_HOLES : Int32 = 100000

///|
/// Which holes count and what still lines up.
pub(all) struct StackRules {
  /// The largest gap between two layers.
  touching : Double
  /// The largest offset between two axes.
  offset : Double
  slots : Bool
  /// The diameters that count, each from and to; none: every one.
  diameters : Array[(Double, Double)]
}

///|
pub fn StackRules::usual() -> StackRules {
  { touching: 0.05, offset: 0.1, slots: true, diameters: [], }
}

///|
/// The holes of one body that run together.
pub struct Layer {
  /// The body's place in the list asked about.
  body : Int32
  /// The narrowest diameter, and that hole's slot.
  mut d : Double
  /// From the start of the stack.
  mut t : (Double, Double)
  mut slot : Slot?
}

///|
/// Holes that line up through two or more touching bodies.
pub struct Stack {
  /// From the start into the stack: down, for one that stands.
  axis : @values.Vec3
  start : @values.Vec3
  end : @values.Vec3
  /// How thick it is.
  grip : Double
  layers : Array[Layer]
}

///|
/// A hole in no stack.
pub struct LoneHole {
  body : Int32
  at : @values.Vec3
  axis : @values.Vec3
  d : Double
  depth : Double
  slot : Slot?
}

///|
/// An axis and the holes on it.
priv struct Line {
  point : @values.Vec3
  axis : @values.Vec3
  members : Array[Int32]
}

///|
/// The stacks through the bodies whose holes `bodies` holds, and the holes in none.
pub fn hole_stacks(
  bodies : Array[Array[Bore]],
  rules~ : StackRules = StackRules::usual(),
) -> (Array[Stack], Array[LoneHole]) raise Refused {
  guard rules.touching >= 0.0 &&
    rules.touching.is_finite() &&
    rules.offset >= 0.0 &&
    rules.offset.is_finite() else {
    raise Refused("a gap and an offset must be numbers from 0")
  }
  let holes : Array[(Int32, Bore)] = []
  for body, bores in bodies {
    for b in bores {
      if (rules.slots || b.slot is None) &&
        (
          rules.diameters.is_empty() ||
          rules.diameters.iter().any(r => b.d >= r.0 && b.d <= r.1)
        ) {
        holes.push((body, b))
      }
    }
  }
  if holes.length() > MOST_HOLES {
    raise Refused(
      "more than \{MOST_HOLES} holes: name fewer bodies or diameters",
    )
  }
  let lines = lines_of(holes, rules)
  let taken = Array::make(holes.length(), false)
  let stacks = []
  for line in lines {
    line.stack(holes, rules.touching, taken, stacks)
  }
  stacks.sort_by((a, b) => {
    match a.start.x.compare(b.start.x) {
      0 =>
        match a.start.y.compare(b.start.y) {
          0 => a.start.z.compare(b.start.z)
          c => c
        }
      c => c
    }
  })
  let lone = []
  for i, hole in holes {
    if !taken[i] {
      let (body, h) = hole
      let axis = downward(h.axis)
      let (t0, t1) = if axis.dot(h.axis) >= 0.0 {
        h.t
      } else {
        (-h.t.1, -h.t.0)
      }
      lone.push({
        body,
        at: h.point + axis.scale(t0),
        axis,
        d: h.d,
        depth: t1 - t0,
        slot: h.slot,
      })
    }
  }
  (stacks, lone)
}

///|
/// The axes the holes lie on.
fn lines_of(
  holes : Array[(Int32, Bore)],
  rules : StackRules,
) -> Array[Line] raise Refused {
  let mut crosses = 0
  let count = (n : Int32) => {
    if n > MOST_CROSSES - crosses {
      raise Refused(
        "too many holes nearly on one axis: name fewer bodies or diameters",
      )
    }
    crosses += n
  }
  let rounds = []
  let slots = []
  for i, hole in holes {
    if hole.1.slot is None {
      rounds.push(i)
    } else {
      slots.push(i)
    }
  }
  let parent = Array::makei(holes.length(), i => i)
  // Axes within the offset pass the origin in the same bucket or the next.
  let cell = rules.offset.fmax(1.0e-9)
  let cells : Map[(Int64, Int64, Int64), Array[Int32]] = Map([])
  for i in rounds {
    let b = holes[i].1
    let foot = b.point - b.axis.scale(b.point.dot(b.axis))
    let place = (x : Double) => (x / cell).floor().to_int64()
    let here = (place(foot.x), place(foot.y), place(foot.z))
    for dx in -1L..<=1 {
      for dy in -1L..<=1 {
        for dz in -1L..<=1 {
          if cells.get((here.0 + dx, here.1 + dy, here.2 + dz)) is Some(others) {
            count(others.length())
            for j in others {
              let a = holes[j].1
              if a.axis.dot(b.axis).abs() > PARALLEL &&
                apart(a, b) <= rules.offset {
                @union_find.union(parent, i, j)
              }
            }
          }
        }
      }
    }
    cells.get_or_init(here, () => []).push(i)
  }
  let threaded = Array::make(holes.length(), false)
  let lines : Array[Line] = []
  for members in groups(parent, rounds) {
    let first = holes[members[0]].1
    let line : Line = {
      point: first.point,
      axis: downward(first.axis),
      members,
    }
    count(slots.length())
    line.take_slots(holes, slots, threaded, rules)
    lines.push(line)
  }
  let free = slots.filter(i => !threaded[i])
  for k, i in free {
    count(free.length() - k - 1)
    for j in free[k + 1:] {
      if one_slot_line(holes[i].1, holes[j].1, rules.offset) {
        @union_find.union(parent, i, j)
      }
    }
  }
  for members in groups(parent, free) {
    let first = holes[members[0]].1
    guard first.slot is Some(shape) else { continue }
    // A chain of slots can run past its own start: it is cut where no axis runs through all.
    let spans = members.map(i => {
      let h = holes[i].1
      let half = h.half()
      let at = (h.point - first.point).dot(shape.along)
      (at, half, i)
    })
    spans.sort_by((a, b) => {
      match a.0.compare(b.0) {
        0 => a.2.compare(b.2)
        c => c
      }
    })
    let mut run : Array[Int32] = []
    let mut lo = -1.0 / 0.0
    let mut hi = 1.0 / 0.0
    let close = () => {
      lines.push({
        point: first.point + shape.along.scale(0.5 * lo + 0.5 * hi),
        axis: downward(first.axis),
        members: run,
      })
    }
    for span in spans {
      let (at, half, i) = span
      if !run.is_empty() && lo.fmax(at - half) > hi.fmin(at + half) {
        close()
        run = []
        lo = -1.0 / 0.0
        hi = 1.0 / 0.0
      }
      run.push(i)
      lo = lo.fmax(at - half)
      hi = hi.fmin(at + half)
    }
    close()
  }
  lines
}

///|
/// The sets of `ids`, each in the order of `ids`.
fn groups(parent : Array[Int32], ids : Array[Int32]) -> Array[Array[Int32]] {
  let sets : Map[Int32, Array[Int32]] = Map([])
  for i in ids {
    sets.get_or_init(@union_find.find(parent, i), () => []).push(i)
  }
  sets.values().collect()
}

///|
/// How far from its middle an axis through the slot can lie.
fn Bore::half(self : Bore) -> Double {
  match self.slot {
    Some(s) => (0.5 * (s.length - self.d)).fmax(0.0)
    None => 0.0
  }
}

///|
/// Where the hole begins and ends along the axis through `p`.
fn Bore::extent(
  self : Bore,
  p : @values.Vec3,
  axis : @values.Vec3,
) -> (Double, Double) {
  let base = (self.point - p).dot(axis)
  let d = self.axis.dot(axis)
  let (t0, t1) = (self.t.0 * d.abs(), self.t.1 * d.abs())
  if d >= 0.0 {
    (base + t0, base + t1)
  } else {
    (base - t1, base - t0)
  }
}

///|
/// The most the two axes are apart where either hole is.
fn apart(a : Bore, b : Bore) -> Double {
  let (b0, b1) = b.extent(a.point, a.axis)
  let mut most = 0.0
  for s in [a.t.0, a.t.1, b0, b1] {
    let w = a.point + a.axis.scale(s) - b.point
    most = most.fmax((w - b.axis.scale(w.dot(b.axis))).len())
  }
  most
}

///|
/// Add the slots the axis runs through that touch a hole of the line, or another such slot.
fn Line::take_slots(
  self : Line,
  holes : Array[(Int32, Bore)],
  slots : Array[Int32],
  threaded : Array[Bool],
  rules : StackRules,
) -> Unit {
  let through = slots.filter(i => {
    let h = holes[i].1
    guard h.slot is Some(slot) && h.axis.dot(self.axis).abs() > PARALLEL else {
      return false
    }
    let w = h.point - self.point
    let w = w - self.axis.scale(w.dot(self.axis))
    let half = h.half()
    let along = w.dot(slot.along).fmax(-half).fmin(half)
    (w - slot.along.scale(along)).len() <= rules.offset
  })
  if through.is_empty() {
    return
  }
  let joined = []
  for run in self.runs(holes, [..self.members, ..through], rules.touching) {
    if run.iter().any(piece => holes[piece.2].1.slot is None) {
      for piece in run {
        if holes[piece.2].1.slot is Some(_) {
          joined.push(piece.2)
        }
      }
    }
  }
  joined.sort()
  for i in joined {
    threaded[i] = true
    self.members.push(i)
  }
}

///|
/// The holes along the axis, each with its extent, cut where nothing is near.
fn Line::runs(
  self : Line,
  holes : Array[(Int32, Bore)],
  members : Array[Int32],
  touching : Double,
) -> Array[Array[(Double, Double, Int32)]] {
  let pieces = members.mapi((order, i) => {
    let (t0, t1) = holes[i].1.extent(self.point, self.axis)
    ((t0, t1, i), order)
  })
  pieces.sort_by((a, b) => {
    match (a.0.0.compare(b.0.0), a.0.1.compare(b.0.1)) {
      (0, 0) => a.1.compare(b.1)
      (0, c) => c
      (c, _) => c
    }
  })
  let runs : Array[Array[(Double, Double, Int32)]] = []
  let mut reach = -1.0 / 0.0
  for each in pieces {
    let piece = each.0
    if runs.last() is Some(run) && piece.0 <= reach + touching {
      run.push(piece)
      reach = reach.fmax(piece.1)
    } else {
      runs.push([piece])
      reach = piece.1
    }
  }
  runs
}

///|
/// Add the stacks on the line, and say in `taken` which holes are in them.
fn Line::stack(
  self : Line,
  holes : Array[(Int32, Bore)],
  touching : Double,
  taken : Array[Bool],
  out : Array[Stack],
) -> Unit {
  for run in self.runs(holes, self.members, touching) {
    let layers : Array[Layer] = []
    let mut t0 = 1.0 / 0.0
    let mut t1 = -1.0 / 0.0
    for piece in run {
      let (a, b, i) = piece
      let (body, h) = holes[i]
      t0 = t0.fmin(a)
      t1 = t1.fmax(b)
      match layers.last() {
        Some(l) if l.body == body => {
          l.t = (l.t.0.fmin(a), l.t.1.fmax(b))
          if h.d < l.d {
            l.d = h.d
            l.slot = h.slot
          }
        }
        _ => layers.push({ body, d: h.d, t: (a, b), slot: h.slot, })
      }
    }
    if layers.length() < 2 {
      continue
    }
    for piece in run {
      taken[piece.2] = true
    }
    for l in layers {
      l.t = (l.t.0 - t0, l.t.1 - t0)
    }
    out.push({
      axis: self.axis,
      start: self.point + self.axis.scale(t0),
      end: self.point + self.axis.scale(t1),
      grip: t1 - t0,
      layers,
    })
  }
}

///|
/// Whether one axis can run through both slots, which lie the same way.
fn one_slot_line(a : Bore, b : Bore, offset : Double) -> Bool {
  guard a.slot is Some(sa) &&
    b.slot is Some(sb) &&
    a.axis.dot(b.axis).abs() > PARALLEL &&
    sa.along.dot(sb.along).abs() >= 1.0 - 1.0e-4 else {
    return false
  }
  let w = b.point - a.point
  let flat = w - a.axis.scale(w.dot(a.axis))
  let along = flat.dot(sa.along)
  (flat - sa.along.scale(along)).len() <= offset &&
  along.abs() <= a.half() + b.half() + offset
}

///|
/// The axis turned so that its largest part is negative.
fn downward(a : @values.Vec3) -> @values.Vec3 {
  let big = if a.x.abs() >= a.y.abs() && a.x.abs() >= a.z.abs() {
    a.x
  } else if a.y.abs() >= a.z.abs() {
    a.y
  } else {
    a.z
  }
  if big > 0.0 {
    -a
  } else {
    a
  }
}

///|
/// The stacks through the bodies of a design.
pub struct Stacks {
  /// The bodies looked at; the numbers in the rest are places in it.
  titles : Array[String]
  stacks : Array[Stack]
  lone : Array[LoneHole]
  /// What hole steps left that is no whole hole and is in none of these.
  broken : Array[BrokenHole]
  /// The bodies whose holes can't be read, and why.
  unchecked : Array[(String, String)]
}

///|
/// The stacks through the bodies with the titles `names`, or through all but placed standard
/// parts.
pub fn stacks_among(
  model : @build.Model,
  names~ : Array[String] = [],
  rules~ : StackRules = StackRules::usual(),
) -> Stacks raise Refused {
  let bodies = model.bodies()
  let parts : Map[String, Json] = match written(model).get("parts") {
    Some(Object(parts)) => parts
    _ => Map([])
  }
  let titles = []
  let holes = []
  let broken = []
  let sources = Sources::of(model)
  let unchecked = []
  for i in chosen(bodies, names) {
    let b = bodies[i]
    if names.is_empty() && parts.contains(b.component.to_string()) {
      continue
    }
    guard b.brep is Some(brep) else {
      unchecked.push((b.title, "its shape isn't known here"))
      continue
    }
    if b.holes is Some(_) {
      unchecked.push((b.title, PERFORATED))
      continue
    }
    let book = FaceBook::of(brep, b.faces)
    let own = whole_bores(book, b.threads) catch {
      Refused(why) => {
        unchecked.push((b.title, why))
        continue
      }
    }
    let read = own.iter().flat_map(bore => bore.faces.iter()).collect()
    broken.append(broken_holes(b, book, sources, read))
    titles.push(b.title)
    holes.push(own)
  }
  let (stacks, lone) = hole_stacks(holes, rules~)
  { titles, stacks, lone, broken, unchecked, }
}
