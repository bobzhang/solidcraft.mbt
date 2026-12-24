// Where the tabs and slots of a Tab and Slot go, in the plane one plate stands on. Ported from
// `crates/feature-fabrication/src/tab_slot.rs` (the tabs along a stretch, the outlines and their
// reliefs), the planar half of `plate_contact.rs` beside it (the strip and its stretches) and what
// the two ask of `solidcore/crates/solidcore-kernel/src/prism/{placement,profile}.rs`. As there,
// only lines and arcs are placed against each other.

///|
/// How the tabs are laid along a stretch.
priv enum TabLayout {
  Auto
  Count(Int32)
  Spacing(Double)
}

///|
priv struct SlotRelief {
  bone : BoneOptions
  roots : Bool
}

///|
/// The settings of one pair of plates (`TabSlotSpec`).
priv struct TabSpec {
  layout : TabLayout
  width : Double
  end_distance : Double
  clearance : Double
  across : Double
  protrusion : Double
  overshoot : Double
  seed : UInt64
  jitter : Double
  chamfer : Double
  relief : SlotRelief?
}

///|
/// Something left out: why, by the original's name for it, and in words.
priv struct TabSkip {
  id : String
  words : String
}

///|
/// The least land beside a slot.
const MIN_LAND : Double = 0.5

///|
/// How near is touching, for the joints.
const JOINT_NEAR : Double = 1.0e-3

///|
fn[T] tab_invalid(why : String) -> T raise Failure {
  raise Kernel("tab and slot: tab_slot: \{why}")
}

///|
/// `x` with so many digits after the point, rounded from its exact value, a tie to the even one.
fn fixed(x : Double, digits : Int32) -> String {
  if x.is_nan() || x.is_inf() {
    return shown(x)
  }
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1075)
  }
  let mut unit = 1N
  for _ in 0..<digits {
    unit = unit * 10N
  }
  let scaled = @bigint.BigInt::from_uint64(mantissa) * unit
  let whole = if power >= 0 {
    scaled << power
  } else {
    let down = scaled >> -power
    let order = (scaled - (down << -power)).compare(1N << (-power - 1))
    if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
      down + 1N
    } else {
      down
    }
  }
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  "\{sign}\{whole / unit}.\{(whole % unit).to_string().pad_start(digits, '0')}"
}

///|
fn splitmix(x : UInt64) -> UInt64 {
  let z = x + 0x9E3779B97F4A7C15UL
  let z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  let z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
fn stretch_seed(seed : UInt64, index : UInt64) -> UInt64 {
  splitmix(seed ^ splitmix(index ^ 0xA5A55A5A12345678UL))
}

///|
/// Whole tabs in `x`.
fn whole_tabs(x : Double) -> Int32 {
  if x > 0.0 {
    fmin(x.floor(), 1.0e9).to_int()
  } else {
    0
  }
}

///|
/// Where the tabs of a stretch start (`place`).
fn TabSpec::place(
  self : TabSpec,
  stretch : (Double, Double),
  gap : Double,
) -> Result[Array[Double], TabSkip] raise Failure {
  let (a, b) = stretch
  let w = self.width
  let length = b - a
  let usable = length - 2.0 * self.end_distance
  let most = if usable < w {
    0
  } else {
    let n = whole_tabs((usable + gap) / (w + gap))
    if n < 1 {
      1
    } else {
      n
    }
  }
  let at = "the stretch from \{fixed(a, 1)} to \{fixed(b, 1)} mm"
  let short = (need : Double) => {
    let needs = "\{fixed(length, 1)} mm, needs \{fixed(need, 1)} mm"
    let words = if most == 0 {
      "\{at} is too short for a tab (\{needs})"
    } else {
      "\{at} is too short for the tabs asked (\{needs}, \{most} tab\{plural(most)} would fit)"
    }
    Err({ id: "too_short", words, })
  }
  let least = w + 2.0 * self.end_distance
  let spread = (n : Int32) => {
    if n == 1 {
      return [a + (length - w) / 2.0]
    }
    let space = (usable - n.to_double() * w) / (n.to_double() - 1.0)
    let start = a + self.end_distance
    Array::makei(n, k => start + k.to_double() * (w + space))
  }
  let starts = match self.layout {
    Count(n) => {
      if usable < w {
        return short(least)
      }
      let k = n.to_double()
      if n > 1 && (usable - k * w) / (k - 1.0) < gap {
        return short((k - 1.0) * gap + k * w + 2.0 * self.end_distance)
      }
      spread(n)
    }
    Auto => {
      if usable < w {
        return short(least)
      }
      let wanted = whole_tabs(((usable + 3.0 * w) / (4.0 * w)).round())
      let n = if wanted < most { wanted } else { most }
      few_tabs(n)
      spread(if n < 1 { 1 } else { n })
    }
    Spacing(q) => {
      if q - w < gap {
        return Err({
          id: "spacing_too_small",
          words: "\{at}: the spacing leaves \{fixed(q - w, 2)} mm between tabs, less than \{fixed(gap, 2)} mm",
        })
      }
      if usable < w {
        return short(least)
      }
      let room = usable - w
      if room / q > 100_000.0 {
        tab_invalid("more tabs on one stretch than MAX_TABS")
      }
      let fits = (m : Int32) => {
        let span = m.to_double() * q
        span <= room + 1.0e-9 * fmax(room, span)
      }
      let mut gaps = whole_tabs(room / q)
      while gaps > 0 && !fits(gaps) {
        gaps -= 1
      }
      while fits(gaps + 1) {
        gaps += 1
      }
      few_tabs(gaps + 1)
      let group = gaps.to_double() * q + w
      let start = a + self.end_distance + (usable - group) / 2.0
      Array::makei(gaps + 1, k => start + k.to_double() * q)
    }
  }
  Ok(starts)
}

///|
fn few_tabs(n : Int32) -> Unit raise Failure {
  if n > 100_000 {
    tab_invalid("more tabs on one stretch than MAX_TABS")
  }
}

///|
fn plural(n : Int32) -> String {
  if n == 1 {
    ""
  } else {
    "s"
  }
}

///|
/// The tabs with their widths, varied where that is asked for (`vary`).
fn TabSpec::vary(
  self : TabSpec,
  stretch : (Double, Double),
  starts : Array[Double],
  gap : Double,
  seed : UInt64,
) -> Array[(Double, Double)] {
  let w = self.width
  if self.jitter == 0.0 {
    return starts.map(u => (u, w))
  }
  let mut state = seed
  starts.mapi((k, start) => {
    state = splitmix(state)
    let u = (state >> 11).to_double() / 9007199254740992.0 * 2.0 - 1.0
    let wanted = fmax(w + u * self.jitter, 0.1 * w)
    let lo = if k == 0 {
      stretch.0 + self.end_distance
    } else {
      start - fmax(start - (starts[k - 1] + w) - gap, 0.0) / 2.0
    }
    let hi = if k + 1 == starts.length() {
      stretch.1 - self.end_distance
    } else {
      start + w + fmax(starts[k + 1] - (start + w) - gap, 0.0) / 2.0
    }
    let lo = fmin(lo, start)
    let hi = fmax(hi, start + w)
    let wide = fmin(wanted, hi - lo)
    let centre = start + w / 2.0
    (fmax(fmin(centre - wide / 2.0, hi - wide), lo), wide)
  })
}

///|
/// The land on either side of each tab of a stretch (`tab_lands`).
fn tab_lands(
  stretch : (Double, Double),
  tabs : Array[(Double, Double)],
) -> Array[(Double, Double)] {
  tabs.mapi((k, tab) => {
    let before = if k == 0 { stretch.0 } else { tabs[k - 1].0 + tabs[k - 1].1 }
    let after = if k + 1 == tabs.length() { stretch.1 } else { tabs[k + 1].0 }
    (fmax(tab.0 - before, 0.0), fmax(after - (tab.0 + tab.1), 0.0))
  })
}

///|
fn one_loop(segs : Array[@values.Seg2]) -> @values.Region2 {
  { outer: { segs, }, holes: [], }
}

///|
fn rectangle(lo : (Double, Double), hi : (Double, Double)) -> @values.Region2 {
  {
    outer: @values.Loop2::polygon([
      @values.vec2(lo.0, lo.1),
      @values.vec2(hi.0, lo.1),
      @values.vec2(hi.0, hi.1),
      @values.vec2(lo.0, hi.1),
    ]),
    holes: [],
  }
}

///|
/// A tab seen along the plate's thickness, from its tip up to `level`
/// (`tab_outline_chamfered`).
fn TabSpec::tab(
  self : TabSpec,
  start : Double,
  width : Double,
  thickness : Double?,
  level : Double,
) -> Result[@values.Region2, TabSkip] raise Failure {
  guard thickness is Some(t) else {
    tab_invalid("the slot plate has no face below P")
  }
  let length = t + self.protrusion
  if length <= 0.0 {
    return Err({
      id: "tab_too_short",
      words: "it would be \{fixed(length, 2)} mm long, too short to make",
    })
  }
  let c = self.chamfer
  if c == 0.0 {
    return Ok(rectangle((start, -length), (start + width, level)))
  }
  if c >= width / 2.0 || c >= length {
    tab_invalid(
      "the tip chamfer must be less than half the tab width and less than the tab's length",
    )
  }
  let (x0, x1, z) = (start, start + width, -length)
  Ok({
    outer: @values.Loop2::polygon([
      @values.vec2(x0 + c, z),
      @values.vec2(x1 - c, z),
      @values.vec2(x1, z + c),
      @values.vec2(x1, level),
      @values.vec2(x0, level),
      @values.vec2(x0, z + c),
    ]),
    holes: [],
  })
}

///|
/// The slot's outline along x, without reliefs (`slot_outline_split`).
fn TabSpec::square(
  self : TabSpec,
  start : Double,
  width : Double,
  faces : (Double, Double),
) -> @values.Region2 {
  let (c, t) = (self.clearance, self.across)
  rectangle((start - c, faces.0 - t), (start + width + c, faces.1 + t))
}

///|
/// The way and the distance from one corner to the next.
fn slot_wall(p : @values.Vec2, q : @values.Vec2) -> (@values.Vec3, Double) {
  let d = q - p
  let l = @det.hypot(d.x, d.y)
  (@values.vec3(d.x / l, d.y / l, 0.0), l)
}

///|
/// The relief's centre at each corner of an outline, from the corner, with its two walls.
fn SlotRelief::corners(
  self : SlotRelief,
  outline : @values.Region2,
) -> Array[
  (@values.Vec2, @values.Vec3, (@values.Vec3, Double), (@values.Vec3, Double)),
] raise Failure {
  let corners = outline.outer.segs.map(s => s.start())
  let n = corners.length()
  corners.mapi((i, p) => {
    let a = slot_wall(p, corners[(i + 1) % n])
    let b = slot_wall(p, corners[(i + n - 1) % n])
    guard self.bone.centre(a.0, b.0, @values.vec3_z, a.1, b.1) is Ok(centre) else {
      raise Failure::Kernel(
        "tab and slot: tab_slot: a slot corner the relief options do not relieve",
      )
    }
    (p, centre, a, b)
  })
}

///|
/// The slot's outline with its corners relieved (`relieved_slot_outline`).
fn TabSpec::relieved(
  self : TabSpec,
  relief : SlotRelief,
  start : Double,
  width : Double,
  faces : (Double, Double),
) -> Result[@values.Region2, TabSkip] raise Failure {
  let square = self.square(start, width, faces)
  let r = relief.bone.radius
  let corners = square.outer.segs.map(s => s.start())
  let n = corners.length()
  let mut shortest = @double.infinity
  for i, p in corners {
    shortest = fmin(shortest, slot_wall(p, corners[(i + 1) % n]).1)
  }
  if 2.0 * r > shortest {
    return Err({
      id: "bit_too_wide",
      words: "the router bit is wider than its slot",
    })
  }
  let arcs = relief
    .corners(square)
    .map(corner => {
      let (p, centre, (a, la), (b, _)) = corner
      guard wall_chord(centre, a, r) is Some((_, far_a)) &&
        wall_chord(centre, b, r) is Some((_, far_b)) &&
        far_a + far_b > 0.0 else {
        raise Failure::Kernel(
          "tab and slot: tab_slot: a slot relief misses its corner's walls",
        )
      }
      let at = (d : @values.Vec3, far : Double) => {
        @det.atan2(d.y * far - centre.y, d.x * far - centre.x)
      }
      let from = at(b, far_b)
      let sweep = rem_euclid(at(a, far_a) - from, @values.TAU)
      let arc = @values.Seg2::Arc(
        center=@values.vec2(p.x + centre.x, p.y + centre.y),
        radius=r,
        start=from,
        sweep~,
      )
      (arc, far_a, far_b, la)
    })
  let segs = []
  for i, arc in arcs {
    let next = arcs[(i + 1) % n]
    if arc.3 - arc.1 - next.2 <= 1.0e-9 * arc.3 {
      return Err({
        id: "reliefs_meet",
        words: "its slot's corner reliefs would meet; try a smaller bit or the T-bones on the other sides",
      })
    }
    segs.push(arc.0)
    segs.push(Line(a=arc.0.end(), b=next.0.start()))
  }
  Ok(one_loop(segs))
}

///|
/// How far a slot's reliefs reach past its ends (`relief_reach`).
fn TabSpec::reach(
  self : TabSpec,
  relief : SlotRelief,
  width : Double,
  faces : (Double, Double),
) -> Double raise Failure {
  let mut reach = 0.0
  for corner in relief.corners(self.square(0.0, width, faces)) {
    let (_, centre, (a, _), (b, _)) = corner
    let along = if a.x.abs() >= b.x.abs() { a } else { b }
    reach = fmax(reach, relief.bone.radius - centre.dot(along))
  }
  reach
}

///|
/// The least space between tabs (`laser_g_min`, `router_g_min` with `varied_relief_reach`).
fn TabSpec::least_space(
  self : TabSpec,
  faces : (Double, Double),
) -> Double raise Failure {
  guard self.relief is Some(relief) else {
    return 2.0 * self.clearance + MIN_LAND
  }
  let mut reach = self.reach(relief, self.width, faces)
  if self.jitter != 0.0 {
    let narrow = fmax(self.width - self.jitter, 0.1 * self.width)
    for w in [narrow, self.width + self.jitter] {
      reach = fmax(reach, self.reach(relief, w, faces)) catch { _ => reach }
    }
  }
  2.0 * (self.clearance + reach) + MIN_LAND
}

///|
/// The outline turned to run along `d` (`turn_along`).
fn turn_along(region : @values.Region2, d : @values.Vec2) -> @values.Region2 {
  let turn = (p : @values.Vec2) => {
    @values.vec2(p.x * d.x - p.y * d.y, p.x * d.y + p.y * d.x)
  }
  let angle = @det.atan2(d.y, d.x)
  one_loop(
    region.outer.segs.map(s => {
      match s {
        Line(a~, b~) => @values.Seg2::Line(a=turn(a), b=turn(b))
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center=turn(center), radius~, start=start + angle, sweep~)
        s => s
      }
    }),
  )
}

///|
/// The circles that relieve the two corners where a tab leaves its plate, `tall` over its tip
/// (`root_reliefs`).
fn SlotRelief::root_circles(
  self : SlotRelief,
  tab : (Double, Double),
  tall : Double,
  level : Double,
  lands : (Double, Double),
) -> Array[@values.Vec2] raise Failure {
  let side = tall + level
  let down = @values.vec3(0.0, -1.0, 0.0)
  [
    (tab.0, @values.vec3(-1.0, 0.0, 0.0), lands.0),
    (tab.0 + tab.1, @values.vec3(1.0, 0.0, 0.0), lands.1),
  ].map(end => {
    let (u, along, land) = end
    guard self.bone.centre(along, down, @values.vec3_z, land, side)
      is Ok(centre) else {
      raise Failure::Kernel(
        "tab and slot: tab_slot: a tab root the relief options do not relieve",
      )
    }
    @values.vec2(u + centre.x, level + centre.y)
  })
}

///|
/// Whether the two circles would cut the tab off (`roots_skip`).
fn roots_meet(
  tab : (Double, Double),
  circles : Array[@values.Vec2],
  r : Double,
) -> Bool {
  circles.any(c => c.x - r <= tab.0 && c.x + r >= tab.0 + tab.1) ||
  (circles is [a, b] && @det.hypot(b.x - a.x, b.y - a.y) <= 2.0 * r)
}

///|
/// How far a region reaches along `d`: of lines and arcs.
fn extent_along(
  segs : Array[@values.Seg2],
  d : @values.Vec2,
) -> (Double, Double) {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let add = (p : @values.Vec2) => {
    let u = p.dot(d)
    lo = fmin(lo, u)
    hi = fmax(hi, u)
  }
  for s in segs {
    add(s.start())
    add(s.end())
    if s is Arc(center~, radius~, start~, sweep~) {
      for d in [d, -d] {
        if on_arc(start, sweep, @det.atan2(d.y, d.x)) is Some(_) {
          add(center + d.scale(radius))
        }
      }
    }
  }
  (lo, hi)
}

///|
/// How far two lines or arcs are from each other.
fn seg_gap(s : @values.Seg2, t : @values.Seg2) -> Double {
  let tiny = 1.0e-9
  for p in carriers_meet(s, t) {
    if place_on(s, p, tiny) is Some(_) && place_on(t, p, tiny) is Some(_) {
      return 0.0
    }
  }
  let mut near = fmin(
    fmin(seg_far(t, s.start()), seg_far(t, s.end())),
    fmin(seg_far(s, t.start()), seg_far(s, t.end())),
  )
  // The nearest points inside both lie on the line through the centres, square to a line.
  let spots = match (s, t) {
    (Line(a~, b~), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a~, b~)) => {
      let d = b - a
      let foot = a + d.scale((center - a).dot(d) / d.dot(d))
      match (foot - center).normalized() {
        Some(u) => [center + u.scale(radius)]
        None => []
      }
    }
    (Arc(center=c, radius=r, ..), Arc(center=e, radius=q, ..)) =>
      match (e - c).normalized() {
        Some(u) =>
          [c + u.scale(r), c - u.scale(r), e + u.scale(q), e - u.scale(q)]
        None => []
      }
    _ => []
  }
  for p in spots {
    if place_on(s, p, tiny) is Some(_) {
      near = fmin(near, seg_far(t, p))
    }
    if place_on(t, p, tiny) is Some(_) {
      near = fmin(near, seg_far(s, p))
    }
  }
  near
}

///|
/// How far a point is from a line or an arc.
fn seg_far(s : @values.Seg2, p : @values.Vec2) -> Double {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let l = d.dot(d)
      let t = if l > 0.0 {
        fmin(fmax((p - a).dot(d) / l, 0.0), 1.0)
      } else {
        0.0
      }
      p.dist(a + d.scale(t))
    }
    Arc(center~, radius~, start~, sweep~) => {
      let d = p - center
      if on_arc(start, sweep, @det.atan2(d.y, d.x)) is Some(_) {
        (d.len() - radius).abs()
      } else {
        fmin(p.dist(s.start()), p.dist(s.end()))
      }
    }
    _ => fmin(p.dist(s.start()), p.dist(s.end()))
  }
}

///|
fn loops_gap(a : @values.Loop2, b : @values.Loop2) -> Double {
  let mut near = @double.infinity
  for s in a.segs {
    for t in b.segs {
      near = fmin(near, seg_gap(s, t))
    }
  }
  near
}

///|
fn loop_holds(l : @values.Loop2, p : @values.Vec2) -> Bool {
  winds(l.segs, p) != 0
}

///|
fn region_holds(r : @values.Region2, p : @values.Vec2) -> Bool {
  loop_holds(r.outer, p) && !r.holes.any(h => loop_holds(h, p))
}

///|
/// Where a loop lies against another.
priv enum LoopPlace {
  Within
  Outside
  Crossing
}

///|
fn loop_place(a : @values.Loop2, b : @values.Loop2) -> LoopPlace {
  if loops_gap(a, b) <= JOINT_NEAR {
    Crossing
  } else if loop_holds(b, a.segs[0].start()) {
    Within
  } else {
    Outside
  }
}

///|
/// Whether the slot has a place on the plate's face, or what is in its way (`check_slot`).
fn check_slot(slot : @values.Region2, face : @values.Region2) -> TabSkip? {
  if !(loop_place(slot.outer, face.outer) is Within) {
    return Some({
      id: "at_edge",
      words: "its slot would open the slot plate's edge",
    })
  }
  for hole in face.holes {
    let web = loops_gap(slot.outer, hole)
    let held = web > JOINT_NEAR &&
      (
        loop_holds(slot.outer, hole.segs[0].start()) ||
        loop_holds(hole, slot.outer.segs[0].start())
      )
    if held || web < MIN_LAND - JOINT_NEAR {
      let web = if held { 0.0 } else { web }
      return Some({
        id: "over_hole",
        words: "its slot comes \{fixed(web, 2)} mm from a hole of the slot plate",
      })
    }
  }
  None
}

///|
/// Whether two outlines keep the land between them (`apart`).
fn outlines_apart(a : @values.Loop2, b : @values.Loop2) -> Bool {
  loop_place(a, b) is Outside &&
  loop_place(b, a) is Outside &&
  loops_gap(a, b) >= MIN_LAND - JOINT_NEAR
}

///|
/// The segment in pieces between the other region's sides.
fn pieces_by(s : @values.Seg2, other : @values.Region2) -> Array[@values.Seg2] {
  let cuts = [0.0, 1.0]
  for l in other.loops() {
    for t in l.segs {
      for p in carriers_meet(s, t) {
        if place_on(s, p, 1.0e-9) is Some(at) {
          cuts.push(at)
        }
      }
    }
  }
  cuts.sort()
  let kept = [cuts[0]]
  for c in cuts {
    if c > kept[kept.length() - 1] {
      kept.push(c)
    }
  }
  seg_parts(s, kept)
}

///|
/// Whether two regions share an area (`regions_overlap`).
fn regions_share(a : @values.Region2, b : @values.Region2) -> Bool {
  let near = JOINT_NEAR
  for pair in [(a, b), (b, a)] {
    let (own, other) = pair
    for l in own.loops() {
      for s in l.segs {
        for piece in pieces_by(s, other) {
          for t in [0.5, 0.25, 0.75, 0.1, 0.9] {
            let p = piece.point_at(t)
            let off = other
              .loops()
              .iter()
              .all(o => o.segs.iter().all(q => seg_far(q, p) > near))
            if off {
              if region_holds(other, p) {
                return true
              }
            } else {
              // Along the other's side: they share what lies beside it in both.
              let along = piece.point_at(t + 1.0e-3) -
                piece.point_at(t - 1.0e-3)
              if along.normalized() is Some(u) {
                for side in [2.0 * near, -2.0 * near] {
                  let q = p + u.perp().scale(side)
                  if region_holds(own, q) && region_holds(other, q) {
                    return true
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  false
}

///|
/// How far a point is from what two regions share (`clipped_distance`).
fn shared_far(
  a : @values.Region2,
  b : @values.Region2,
  p : @values.Vec2,
) -> Double {
  let on = (r : @values.Region2, q : @values.Vec2) => {
    region_holds(r, q) ||
    r.loops().iter().any(l => l.segs.iter().any(s => seg_far(s, q) <= 1.0e-9))
  }
  if on(a, p) && on(b, p) {
    return 0.0
  }
  let mut best = @double.infinity
  for pair in [(a, b), (b, a)] {
    for l in pair.0.loops() {
      for s in l.segs {
        for piece in pieces_by(s, pair.1) {
          if on(pair.1, piece.point_at(0.5)) {
            best = fmin(best, seg_far(piece, p))
          }
        }
      }
    }
  }
  best
}

///|
/// The stretches of a strip running along `d` that tabs can stand on: all of it but its holes,
/// notches and slanted ends (`strip_defects`, `stretches`).
fn stretches_of(
  strip : @values.Region2,
  d : @values.Vec2,
) -> Array[(Double, Double)] {
  let near = JOINT_NEAR
  let w = d.perp()
  let segs = strip.outer.segs
  let band = extent_along(segs, d)
  let across = extent_along(segs, w)
  let cuts = []
  for h in strip.holes {
    let (a, b) = extent_along(h.segs, w)
    if b - a > near {
      cuts.push(extent_along(h.segs, d))
    }
  }
  let reaches = segs.map(s => (extent_along([s], d), extent_along([s], w)))
  let by = (span : (Double, Double), to : Double) => {
    (span.0 - to).abs() <= near && (span.1 - to).abs() <= near
  }
  let on_side = reaches.map(r => {
    by(r.0, band.0) || by(r.0, band.1) || by(r.1, across.0) || by(r.1, across.1)
  })
  let n = segs.length()
  let hull = (a : (Double, Double), b : (Double, Double)) => {
    (fmin(a.0, b.0), fmax(a.1, b.1))
  }
  if on_side.search(true) is Some(first) {
    let mut run : ((Double, Double), (Double, Double))? = None
    for k in 1..<=n {
      let i = (first + k) % n
      if !on_side[i] {
        let (u, v) = reaches[i]
        run = Some(
          match run {
            Some((a, b)) => (hull(a, u), hull(b, v))
            None => (u, v)
          },
        )
      } else if run is Some((u, (lo, hi))) {
        if hi - lo > near {
          cuts.push(u)
        }
        run = None
      }
    }
  }
  cuts.sort_by((a, b) => total_cmp(a.0, b.0))
  let out = []
  let mut from = band.0
  for cut in cuts {
    let to = fmin(cut.0, band.1)
    if to - from > near {
      out.push((from, to))
    }
    from = fmax(from, cut.1)
  }
  if band.1 - from > near {
    out.push((from, band.1))
  }
  out
}
