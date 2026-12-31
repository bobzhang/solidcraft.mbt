// The length of a screw from the holes it goes through, and which screws could be one length
// with others. Ported from crates/engine/src/cmd/fastener_stack.rs and fastener_rationalize.rs.

///|
/// How far off a line of holes a seat may be and still be in it.
const OFF_AXIS = 0.25

///|
/// How far before its first hole a seat may be: the thickness of a washer that is in place.
const WASHER = 6.0

///|
/// How much a length may be off: 5 + 3 + 12 is 20 whatever it is rounded to.
const LENGTH_NEAR = 1.0e-6

///|
/// How far a screw stays off the floor of a blind tapped hole, in pitches.
const BOTTOMING = 2.0

///|
/// How a length is to be found.
priv struct LengthRules {
  /// How far the thread goes in, in diameters.
  engagement : Double
  /// Washers under the head that aren't in the design.
  washer : Double
  /// Where nothing is tapped: room for a nut and two pitches past it.
  through : Bool
}

///|
/// What `auto_length` and what goes with it ask for; `None` without it.
fn length_rules(
  asked : Map[String, Json],
) -> LengthRules? raise @timeline.Refused {
  let flag = (key : String) => {
    match given(asked, key) {
      None => false
      Some(True) => true
      Some(False) => false
      Some(_) => refuse("`\{key}` must be true or false")
    }
  }
  if !flag("auto_length") {
    return None
  }
  let amount = (key : String, usual : Double, above : Bool, limit : Double) => {
    match given(asked, key) {
      None => usual
      Some(Number(x, ..)) if x <= limit &&
        (if above { x > 0.0 } else { x >= 0.0 }) => x
      Some(_) => {
        let from = if above { "above" } else { "from" }
        refuse("`\{key}` must be a number \{from} 0 to \{limit}")
      }
    }
  }
  Some({
    engagement: amount("min_engagement_d", 1.5, true, 10.0),
    washer: amount("washer_thickness_mm", 0.0, false, 100.0),
    through: flag("through_bolt"),
  })
}

///|
/// A hole as a line of holes has it: from and to along the line, and its narrowest diameter.
priv struct Reach {
  from : Double
  to : Double
  d : Double
}

///|
/// Holes that line up through bodies that touch, or one by itself.
priv struct Bores {
  axis : @values.Vec3
  start : @values.Vec3
  layers : Array[Reach]
}

///|
/// The holes of a design and the bodies around them, without its standard parts.
priv struct Holes {
  solids : Array[@brep.Brep]
  lines : Array[Bores]
}

///|
fn Holes::of(model : @build.Model) -> Holes raise @timeline.Refused {
  let found = @inspect.stacks_among(model) catch { e => raise failed(e) }
  if found.unchecked is [(title, why), ..] {
    refuse("the holes of `\{title}` can't be read: \{why}")
  }
  let lines = []
  for stack in found.stacks {
    let layers : Array[Reach] = stack.layers.map(l => {
      from: l.t.0,
      to: l.t.1,
      d: l.d,
    })
    layers.sort_by((a, b) => a.from.compare(b.from))
    lines.push({ axis: stack.axis, start: stack.start, layers, })
  }
  for hole in found.lone {
    lines.push({
      axis: hole.axis,
      start: hole.at,
      layers: [{ from: 0.0, to: hole.depth, d: hole.d, }],
    })
  }
  let parts = table_of(model.design.root(), "parts") catch {
    e => raise failed(e)
  }
  let solids = []
  for b in model.bodies() {
    if b.brep is Some(brep) && !b.sheet && !parts.contains("\{b.component}") {
      solids.push(brep)
    }
  }
  { solids, lines, }
}

///|
/// Whether every one of the points is in the air.
fn Holes::free(self : Holes, points : Array[@values.Vec3]) -> Bool {
  for solid in self.solids {
    let inside = @boolean.contains(solid, points) catch { _ => return false }
    if inside.contains(true) {
      return false
    }
  }
  true
}

///|
/// Whether a screw of diameter `d` has room from `a` to `b` along `way`.
fn Holes::free_along(
  self : Holes,
  from : @values.Vec3,
  way : @values.Vec3,
  a : Double,
  b : Double,
  d : Double,
) -> Bool {
  let (x, y, _) = @geom.z_frame(way, None) catch { _ => return false }
  let steps = most(most(b - a, 0.0).ceil(), 1.0).to_int()
  let at = Array::makei(steps, i => {
    a + (b - a) * (i.to_double() + 0.5) / steps.to_double()
  })
  at.push(b - 0.01)
  let r = d / 2.0
  let points = []
  for t in at {
    let c = from + way.scale(t)
    points.append([
      c,
      c + x.scale(r),
      c - x.scale(r),
      c + y.scale(r),
      c - y.scale(r),
    ])
  }
  self.free(points)
}

///|
/// What a screw goes through, from its seat on.
priv struct Fit {
  /// How much is clamped: up to the first tapped hole, or everything.
  grip : Double
  tapped : Bool
  /// How far the floor is, where the last hole has one.
  floor : Double?
  /// Where the last hole ends.
  end : Double
  /// Where the tapped hole ends, or the last one.
  tapped_end : Double
  /// How far the seat is before the first hole: the thickness of a washer that is in place.
  gap : Double
}

///|
/// What holes, nearest first, are to a screw of diameter `d`: the first that is narrower than the
/// thread is the tapped one.
fn Fit::of(layers : Array[Reach], d : Double, floor : Double?) -> Fit {
  let end = layers.last().map_or(0.0, l => l.to)
  let gap = layers.get(0).map_or(0.0, l => l.from)
  match layers.iter().find_first(l => l.d < d - 1.0e-3) {
    Some(l) =>
      { grip: l.from, tapped: true, floor, end, tapped_end: l.to, gap, }
    None => { grip: end, tapped: false, floor, end, tapped_end: end, gap, }
  }
}

///|
/// What is under a seat for a screw of diameter `d` whose shank goes along `way`; `None` where no
/// hole is.
fn Holes::fit(
  self : Holes,
  seat : @values.Vec3,
  way : @values.Vec3,
  d : Double,
) -> Fit? {
  // The line the seat is in, before one it is only ahead of; then the nearer one.
  let mut best : (Bool, Double, Double, Bores, Bool, Double)? = None
  for line in self.lines {
    let cos = line.axis.dot(way)
    if cos.abs() < 1.0 - 1.0e-4 {
      continue
    }
    let v = seat - line.start
    let t = v.dot(line.axis)
    let off = (v - line.axis.scale(t)).len()
    let low = line.layers.fold(init=@double.infinity, (a, l) => least(a, l.from))
    let high = line.layers.fold(init=@double.neg_infinity, (a, l) => {
      most(a, l.to)
    })
    let forward = cos > 0.0
    let there = if forward {
      t >= low - WASHER && t <= high - 1.0e-3
    } else {
      t <= high + WASHER && t >= low + 1.0e-3
    }
    if off > OFF_AXIS || !there {
      continue
    }
    let gap = if forward { most(low - t, 0.0) } else { most(t - high, 0.0) }
    let ahead = gap > 1.0e-3
    let better = match best {
      None => true
      Some((was_ahead, had, had_off, _, _, _)) =>
        (!ahead && was_ahead) ||
        (
          ahead == was_ahead &&
          (gap < had - 1.0e-6 || (gap <= had + 1.0e-6 && off < had_off))
        )
    }
    if better {
      best = Some((ahead, gap, off, line, forward, t))
    }
  }
  guard best is Some((_, _, _, line, forward, t)) else { return None }
  let layers : Array[Reach] = []
  if forward {
    for l in line.layers {
      if l.to > t + 1.0e-6 {
        layers.push({ from: most(l.from - t, 0.0), to: l.to - t, d: l.d, })
      }
    }
  } else {
    for l in line.layers.rev_iter() {
      if l.from < t - 1.0e-6 {
        layers.push({ from: most(t - l.to, 0.0), to: t - l.from, d: l.d, })
      }
    }
  }
  guard layers.last() is Some(last) else { return None }
  let on = if forward { line.axis } else { line.axis.scale(-1.0) }
  let far = line.start +
    line.axis.scale(if forward { t + last.to } else { t - last.to })
  // Just past its end, for a flat floor however thin, and on to a diameter past it, for the point
  // of a drill.
  let open = self.free(
    [0.0, 0.25, 0.5, 0.75, 1.0].map(f => far + on.scale(0.05 + last.d * f)),
  )
  Some(Fit::of(layers, d, if open { None } else { Some(last.to) }))
}

///|
/// What a screw's length has to be.
priv struct Need {
  low : Double
  /// The longest that fits, over a floor.
  high : Double?
  grip : Double
}

///|
/// How far the thread is to go in: no further than there is a tapped hole.
fn Fit::engaged(self : Fit, d : Double, rules : LengthRules) -> Double {
  let wanted = rules.engagement * d
  let held = self.tapped_end - self.grip
  if held > LENGTH_NEAR {
    least(wanted, held)
  } else {
    wanted
  }
}

///|
/// `lead` is the length above the seat, of a countersunk head; `nut` the height of a nut. Or why
/// there is no such length.
fn Fit::need(
  self : Fit,
  lead : Double,
  d : Double,
  pitch : Double,
  nut : Double?,
  rules : LengthRules,
) -> Result[Need, String] {
  let head = lead + rules.washer
  if self.tapped {
    return Ok({
      grip: self.grip + head,
      low: self.grip + head + self.engaged(d, rules),
      high: self.floor.map(f => f + head - BOTTOMING * pitch),
    })
  }
  if self.floor is Some(_) {
    return Err("the stack ends in a blind hole with no thread to hold a screw")
  }
  if !rules.through {
    return Err(
      "the stack has no tapped layer: pass `through_bolt: true` to size the screw for a nut",
    )
  }
  guard nut is Some(nut) else {
    return Err("no nut of this size to size the screw for")
  }
  let grip = self.grip + head
  Ok({ grip, low: grip + nut + 2.0 * pitch, high: None, })
}

///|
/// Which of the lengths that are made serves.
priv enum Choice {
  /// The shortest that is long enough.
  Fits(Double)
  /// The longest over a floor, too short to hold as asked.
  Short(Double)
  /// The longest there is, too short.
  Long(Double)
  Nothing
}

///|
fn choose(
  lengths : Array[Double],
  low : Double,
  high : Double?,
  grip : Double,
) -> Choice {
  let fits = (l : Double) => {
    match high {
      Some(high) => l <= high + LENGTH_NEAR
      None => true
    }
  }
  match lengths.iter().find_first(l => l >= low - LENGTH_NEAR) {
    Some(l) if fits(l) => Fits(l)
    Some(_) =>
      match
        lengths.rev_iter().find_first(l => fits(l) && l > grip + LENGTH_NEAR) {
        Some(l) => Short(l)
        None => Nothing
      }
    None =>
      match lengths.last() {
        Some(l) if fits(l) => Long(l)
        _ => Nothing
      }
  }
}

///|
/// A length to 0.01 mm, without zeros at its end.
fn mm(v : Double) -> String {
  let text = two_places(v)
  let mut end = text.length()
  while end > 0 && text[end - 1] == '0' {
    end -= 1
  }
  if end > 0 && text[end - 1] == '.' {
    end -= 1
  }
  text.unsafe_substring(start=0, end~)
}

///|
/// The pitch of a screw's thread, or as good as one for a screw without.
fn pitch_of(size : String, d : Double, pitch : Double?) -> Double {
  match pitch {
    Some(pitch) => pitch
    None =>
      match unified(size) {
        Some((_, thread)) => thread.pitch
        None => 0.15 * d
      }
  }
}

///|
/// How high the nut is that goes on a screw.
fn nut_height(family : String, size : String) -> Double? {
  let nut = match family {
    "hex_bolt_gost" | "socket_head_cap_screw_gost" => "hex_nut_gost"
    "hex_cap_screw_inch" => "hex_nut_inch"
    _ => "hex_nut"
  }
  let shape = shape(nut, size, None) catch { _ => return None }
  match shape {
    Nut(m~, ..) => Some(m)
    _ => None
  }
}

///|
/// The length for a screw seated at each of `walls`, one for all of them, and what to say of it.
/// Without one it stays as it is.
fn length_for(
  model : @build.Model,
  rules : LengthRules,
  family : String,
  size : String,
  shape : Shape,
  walls : Array[HoleWall],
) -> (Double?, Array[String]) {
  guard shape is Screw(d~, pitch~, head~, ..) else {
    return (
      None,
      [
        "auto_length: a \{family}'s length is not chosen from the stack (screws and bolts only)",
      ],
    )
  }
  guard family_lengths(family) is Some(lengths) else {
    return (None, ["auto_length: \{family} has no catalog of lengths"])
  }
  lengths.sort()
  if walls.is_empty() {
    return (
      None,
      ["auto_length: pass `at` (a hole's rim) to measure its stack"],
    )
  }
  let holes = Holes::of(model) catch {
    e =>
      return (
        None,
        ["auto_length: the stacks could not be measured: \{@timeline.said(e)}"],
      )
  }
  let pitch = pitch_of(size, d, pitch)
  let nut = nut_height(family, size)
  let notes = []
  let needs : Array[Need] = []
  for i, wall in walls {
    let pick = "auto_length: pick \{i + 1}"
    guard wall.axis is Some(axis) && wall.ends is Some((e0, e1)) else {
      notes.push("\{pick} is not on a hole")
      continue
    }
    if !wall.open {
      notes.push("\{pick} is on a hole's floor: pick its open rim")
      continue
    }
    // The head is at the end that the pick is nearest to.
    let off = (e : @values.Vec3) => (wall.at - e).dot(axis).abs()
    let (near, far) = if off(e0) <= off(e1) { (e0, e1) } else { (e1, e0) }
    let way = if (far - near).dot(axis) >= 0.0 {
      axis
    } else {
      axis.scale(-1.0)
    }
    guard holes.fit(near, way, d) is Some(fit) else {
      notes.push("auto_length: no hole stack found at pick \{i + 1}")
      continue
    }
    let lead = if head is Countersunk(..) {
      -countersunk_seat(shape, wall.radius)
    } else {
      0.0
    }
    let here = if fit.gap > 1.0e-3 && rules.washer > 0.0 {
      notes.push("\{pick}: washer already placed, washer_thickness_mm ignored")
      { ..rules, washer: 0.0, }
    } else {
      rules
    }
    let need = fit.need(lead, d, pitch, nut, here)
    // One too short because of a floor is told of below.
    let floored = need is Ok({ high: Some(high), low, .. }) &&
      high < low - LENGTH_NEAR
    let engaged = fit.engaged(d, here)
    let wanted = here.engagement * d
    if fit.tapped && !floored && engaged < wanted - LENGTH_NEAR {
      notes.push(
        "\{pick}: the tapped layer leaves \{mm(fit.tapped_end - fit.grip)} mm of thread, short of the \{mm(wanted)} mm of engagement asked: sized for the \{mm(engaged)} mm it holds",
      )
    }
    match need {
      Ok(need) => needs.push(need)
      Err(why) => notes.push("\{pick}: \{why}")
    }
  }
  if needs.is_empty() {
    notes.push("auto_length: the length is the default")
    return (None, notes)
  }
  let mut low = 0.0
  let mut grip = 0.0
  let mut high : Double? = None
  for need in needs {
    low = most(low, need.low)
    grip = most(grip, need.grip)
    if need.high is Some(h) {
      high = Some(high.map_or(h, was => least(was, h)))
    }
  }
  match choose(lengths, low, high, grip) {
    Fits(l) => (Some(l), notes)
    Short(l) => {
      notes.push(
        "auto_length: a blind hole's floor (less the bottoming clearance of two pitches) allows \{mm(high.unwrap_or(l))} mm at most, short of the \{mm(low)} mm that gives the engagement: \{mm(l)} mm engages \{mm(low - l)} mm less than asked",
      )
      (Some(l), notes)
    }
    Long(l) => {
      notes.push(
        "auto_length: \{mm(low)} mm is longer than the longest standard length (\{mm(l)} mm): using \{mm(l)} mm",
      )
      (Some(l), notes)
    }
    Nothing => {
      notes.push(
        "auto_length: no standard length gives \{mm(low)} mm within the hole's \{high.map_or("reach", mm)} mm: the length is the default",
      )
      (None, notes)
    }
  }
}

///|
/// Screws, bolts and pins of one family, size, length and thread.
pub struct Sku {
  family : String
  size : String
  length : Double
  modeled : Bool
  occurrences : Array[UInt64]
}

///|
/// A rare length that a common one could take the place of.
pub struct Fold {
  from : String
  to : String
  occurrences : Array[UInt64]
  longer : Double
  why : String
  /// Every one of them is in a hole that takes the longer one.
  safe : Bool
}

///|
/// The standard parts with a length that a design has.
pub struct Fasteners {
  skus : Array[Sku]
  folds : Array[Fold]
}

///|
fn Sku::label(self : Sku) -> String {
  let text = "\{self.family} \{with_length(self.family, self.size, self.length)}"
  if self.modeled {
    text + " (modeled)"
  } else {
    text
  }
}

///|
/// The screws, bolts and pins of the design by what they are, and those of which there are no more
/// than `rare` that could be as long as others: up to `longer` mm more, where the hole they are in
/// has room (`inspect.fastener_rationalize`).
pub fn fasteners(
  model : @build.Model,
  rare~ : Int32 = 2,
  longer~ : Double = 5.0,
) -> Fasteners raise @timeline.Refused {
  if rare < 0 || rare > 100000 {
    refuse("`max_orphan_count` must be a whole number from 0 to 100000")
  }
  if !(longer >= 0.0 && longer <= 1000.0) {
    refuse("`max_extension_mm` must be a number from 0 to 1000")
  }
  let root = model.design.root() catch { e => raise failed(e) }
  let occurrences : Map[UInt64, Array[UInt64]] = Map([])
  if root.get("occurrences") is Some(Array(items)) {
    for item in items {
      if item is Object(item) {
        let of = whole_id(item.get("component"))
        occurrences.get_or_init(of, () => []).push(whole_id(item.get("id")))
      }
    }
  }
  let skus : Array[Sku] = []
  for id, part in table_of(root, "parts") {
    guard part
      is Object(
        {
          "family": String(family),
          "size": String(size),
          "length": Number(length, ..),
          ..
        } as part,
      ) else {
      continue
    }
    let modeled = part.get("thread") is Some(String("modeled"))
    let of = @string.parse_uint64(id) catch { _ => continue }
    let placed = occurrences.get(of).unwrap_or([])
    if placed.is_empty() {
      continue
    }
    match
      skus
      .iter()
      .find_first(s => {
        s.family == family &&
        s.size == size &&
        s.modeled == modeled &&
        (s.length - length).abs() < 0.5e-6
      }) {
      Some(sku) => sku.occurrences.append(placed)
      None =>
        skus.push({ family, size, length, modeled, occurrences: placed.copy(), })
    }
  }
  skus.sort_by((a, b) => {
    for
      order in [
        a.family.lexical_compare(b.family),
        a.size.lexical_compare(b.size),
        a.length.compare(b.length),
        a.modeled.compare(b.modeled),
      ] {
      if order != 0 {
        return order
      }
    }
    0
  })
  for sku in skus {
    sku.occurrences.sort()
  }
  let folds = []
  let mut holes : Result[Holes, String]? = None
  for from in skus {
    let count = from.occurrences.length()
    if count > rare {
      continue
    }
    let shape = shape(from.family, from.size, Some(from.length)) catch {
      _ => continue
    }
    guard shape is Screw(d~, pitch~, ..) else { continue }
    // The most common one, then the least longer.
    let mut to : Sku? = None
    for sku in skus {
      if sku.family == from.family &&
        sku.size == from.size &&
        sku.modeled == from.modeled &&
        sku.length > from.length + LENGTH_NEAR &&
        sku.length - from.length <= longer + LENGTH_NEAR &&
        sku.occurrences.length() > rare {
        let better = match to {
          None => true
          Some(had) =>
            sku.occurrences.length() > had.occurrences.length() ||
            (
              sku.occurrences.length() == had.occurrences.length() &&
              sku.length < had.length
            )
        }
        if better {
          to = Some(sku)
        }
      }
    }
    guard to is Some(to) else { continue }
    let there = match holes {
      Some(there) => there
      None => {
        let there = Ok(Holes::of(model)) catch { e => Err(@timeline.said(e)) }
        holes = Some(there)
        there
      }
    }
    let setting = model.joint_setting() catch { e => refuse(e.message()) }
    let pitch = pitch_of(from.size, d, pitch)
    let mut blocked = false
    let mut unfound = 0
    let mut unread : String? = None
    for id in from.occurrences {
      match there {
        Err(why) => unread = Some(why)
        Ok(holes) => {
          let world = setting.world(id)
          let seat = world.point(@values.vec3(0, 0, 0))
          let way = world.vector(@values.vec3_z).scale(-1.0)
          match holes.fit(seat, way, d) {
            Some({ floor: Some(floor), tapped, .. }) => {
              let off = if tapped { BOTTOMING * pitch } else { 0.0 }
              if to.length > floor - off + LENGTH_NEAR {
                blocked = true
              }
            }
            Some(fit) =>
              if to.length > fit.end + LENGTH_NEAR &&
                !holes.free_along(
                  seat,
                  way,
                  most(from.length, fit.end),
                  to.length,
                  d,
                ) {
                blocked = true
              }
            None =>
              if holes.free_along(seat, way, from.length, to.length, d) {
                unfound += 1
              } else {
                blocked = true
              }
          }
        }
      }
    }
    if blocked {
      continue
    }
    let more = ((to.length - from.length) * 1.0e6).round() / 1.0e6
    let start = "\{count} fastener(s) of a rare SKU, \{to.occurrences.length()} in the common one; "
    let why = match unread {
      Some(why) =>
        "the hole stacks could not be measured (\{why}), so nothing was verified"
      None if unfound == 0 =>
        "each sits in a hole that takes the \{more} mm longer screw (blind floors, less two pitches in a tapped hole, and free space checked)"
      None =>
        "\{unfound} not found in a hole stack, so only the free space along their axis was checked"
    }
    folds.push({
      from: from.label(),
      to: to.label(),
      occurrences: from.occurrences.copy(),
      longer: more,
      why: start + why,
      safe: unfound == 0 && unread is None,
    })
  }
  { skus, folds, }
}
