// How the two flanges at a corner meet: `set_corner_join` of
// crates/doc/src/sheet_surface_features.rs, and `Lap` of crates/feature-sheet-metal/src/data.rs.

///|
/// What a rip cuts back of the two panels it parts.
priv enum Lap {
  /// Each kept half the gap off the surface halfway between them.
  Mitre(Double)
  /// One panel covers the other's thickness, all of it where no amount is given.
  Overlap(covering_a~ : Bool, amount~ : Double?, gap~ : Double)
}

///|
/// What each panel is cut back from the edge, square to it on its own surface, where the sheet
/// turns by `turn` across it: below 0 the panel runs on past the edge.
fn Lap::cuts(self : Lap, turn : Double, thickness : Double) -> (Double, Double) {
  match self {
    Mitre(gap) => mitre_cuts(turn~, thickness~, gap~)
    Overlap(covering_a~, amount~, gap~) => {
      let (sin, cos) = @det.sin_cos(turn)
      let face = if turn > 0.0 { thickness } else { 0.0 }
      let sign = if turn < 0.0 { -1.0 } else { 1.0 }
      let slope = fmin(sign * thickness * cos, 0.0)
      let amount = amount.unwrap_or(thickness)
      let across = sin.abs()
      let covering = (face - slope - amount) / across
      let covered = if cos > 1.0e-9 && across > 1.0e-9 {
        let beyond = fmax(thickness * cos - amount, 0.0)
        let offset = fmin(beyond, gap * across)
        let inward = (beyond - offset) / cos
        let depth = if turn > 0.0 { thickness - inward } else { inward }
        let k = offset / gap
        let reach = gap * fmax(1.0 - k * k, 0.0).sqrt()
        -covering * cos + depth * sin + reach
      } else {
        (face - slope + gap) / across
      }
      if covering_a {
        (covering, covered)
      } else {
        (covered, covering)
      }
    }
  }
}

///|
/// What a mitre keeps between its panels.
fn Lap::between(self : Lap) -> Double {
  match self {
    Mitre(gap) => gap
    Overlap(..) => 0.0
  }
}

///|
/// How the two flanges at a corner meet.
pub(all) enum Join {
  /// Both end the same distance back from the corner's diagonal.
  Rip
  /// One covers part of the other's thickness.
  Partial(Double?)
  /// One covers the other's whole thickness.
  Full
}

///|
/// The bend whose flange `faces` belong to, one of its cap and one of its inside, by the names
/// they had when the sheet was last built.
pub fn Sheet::bend_between(
  self : Sheet,
  faces : (Array[String], Array[String]),
) -> Int32? {
  let caps = []
  let bends = []
  for x in [faces.0, faces.1] {
    for k in self.known {
      if x.contains(k.1) {
        match k.0 {
          Face(p, _) => caps.push(p)
          Curve(p, false) => bends.push(p)
          _ => ()
        }
      }
    }
  }
  guard (caps.get(0), bends.get(0)) is (Some(p), Some(q)) &&
    p == q &&
    caps.all(c => c == p) &&
    bends.all(c => c == p) else {
    return None
  }
  self.bend_to(p)
}

///|
/// The one bend that ends on panel `p`.
fn Sheet::bend_to(self : Sheet, p : Int32) -> Int32? {
  let mut found = None
  for i, j in self.joints {
    if j.kind is Bent(_) && j.b.panel == p {
      if found is Some(_) {
        return None
      }
      found = Some(i)
    }
  }
  found
}

///|
/// The sheet with the corner two bends share meeting as `join` says, the flange of the bend
/// `covering` over the other's; `gap` is the rule's where none is given.
pub fn Sheet::corner_join(
  self : Sheet,
  covering : Int32,
  covered : Int32,
  join : Join,
  gap : Double?,
  feature~ : String,
) -> Made raise SheetError {
  self.refuse_wound()
  self.with_corner(covering, covered, join, gap).built(feature, [])
}

///|
/// The panels at the corner of two bends: the panel each bends to. Where no rip parts those two,
/// and one bend ends on the panel the other starts from, that one counts from the panel it starts
/// from.
fn Sheet::corner_panels(
  self : Sheet,
  first : Int32,
  second : Int32,
) -> (Int32, Int32)? {
  guard self.joints.get(first) is Some(f) &&
    f.kind is Bent(_) &&
    self.joints.get(second) is Some(s) &&
    s.kind is Bent(_) else {
    return None
  }
  let ripped = (p : Int32, q : Int32) => {
    self.joints.any(j => {
      j.kind is Ripped(_) &&
      ((j.a.panel == p && j.b.panel == q) || (j.a.panel == q && j.b.panel == p))
    })
  }
  if !ripped(f.b.panel, s.b.panel) {
    if f.b.panel == s.a.panel && ripped(f.a.panel, s.b.panel) {
      return Some((f.a.panel, s.b.panel))
    }
    if s.b.panel == f.a.panel && ripped(f.b.panel, s.a.panel) {
      return Some((f.b.panel, s.a.panel))
    }
  }
  Some((f.b.panel, s.b.panel))
}

///|
fn Sheet::with_corner(
  self : Sheet,
  covering : Int32,
  covered : Int32,
  join : Join,
  gap : Double?,
) -> Sheet raise SheetError {
  if covering == covered {
    raise Refused("the corner join needs two different bend joints")
  }
  guard self.corner_panels(covering, covered) is Some((p, q)) else {
    raise Refused("the corner join needs two existing bend joints")
  }
  let meeting = []
  for i, j in self.joints {
    if j.kind is Ripped(rip) &&
      ((j.a.panel == p && j.b.panel == q) || (j.a.panel == q && j.b.panel == p)) {
      meeting.push((i, j, rip))
    }
  }
  let (joint, j, rip) = match meeting {
    [] => raise Refused("these bend joints do not share a closed corner")
    [x] => x
    _ => raise Refused("these bend joints have more than one corner join")
  }
  if j.a.panel == j.b.panel ||
    !(rip.turn.abs() > 1.0e-9 && rip.turn.abs() < PI - 1.0e-9) {
    raise Refused(
      "the corner join needs two planar panels meeting between 0 and 180 degrees",
    )
  }
  let covering_a = p == j.a.panel
  let gap = gap.unwrap_or(self.rule.gap)
  guard gap.is_finite() && gap >= 0.01 else {
    raise Refused("the corner gap must be at least 0.01 mm")
  }
  let t = self.rule.thickness
  let lap = match join {
    Rip => Mitre(gap)
    Partial(None) => raise Refused("partial overlap needs an overlap length")
    Partial(Some(x)) => {
      guard x.is_finite() && x > 0.0 && x <= t else {
        raise Refused(
          "partial overlap must be greater than 0 and at most \{t} mm (sheet thickness); entered \{x} mm",
        )
      }
      Overlap(covering_a~, amount=Some(x), gap~)
    }
    Full => Overlap(covering_a~, amount=None, gap~)
  }
  let old = rip.lap.cuts(rip.turn, t)
  let new = lap.cuts(rip.turn, t)
  guard new.0.is_finite() && new.1.is_finite() else {
    raise NotCovered("a corner this sharp")
  }
  let out = self.copy()
  for x in [(j.a.panel, rip.a, old.0, new.0), (j.b.panel, rip.b, old.1, new.1)] {
    let (panel, edge, was, now) = x
    if was == now {
      continue
    }
    let own = if panel == p { covering } else { covered }
    guard self.bend(own) is Some((b, bend)) else {
      raise Refused("the corner's bend is no longer present")
    }
    // The bend's line on this panel: both anchors are the same line on the sheet.
    let anchor = if b.b.panel == panel { b.b } else { b.a }
    out.set_region(
      panel,
      retarget_tail(
        at(out.panels, panel).region,
        edge,
        anchor.origin,
        anchor.dir,
        bend.length,
        was,
        now,
      ),
    )
  }
  put(out.joints, joint, { ..j, kind: Ripped({ ..rip, lap, }), })
  self.clear_of_others(out, (j.a.panel, j.b.panel))
  out
}

///|
/// Folded, the two panels of the corner `after` changed may run into no other panel they were
/// clear of (`check_corner_neighbours`).
fn Sheet::clear_of_others(
  self : Sheet,
  after : Sheet,
  joined : (Int32, Int32),
) -> Unit raise SheetError {
  if self.unfolded || self.panels.length() <= 2 {
    return
  }
  let lumps = (s : Sheet) => {
    let flat = s.flat()
    let places = s.places()
    let out = []
    for p in flat.pieces() {
      if p.0 is (OfPanel(k) | TabOf(panel=k, ..)) {
        let lay = Level(at(flat.places, k).inverse(), at(places, k))
        out.push((k, Lump::of(p.1, lay, s.rule)))
      }
    }
    out
  }
  let by = 1.0e-6
  let clash = (all : Array[(Int32, Lump)], a : Int32, b : Int32) => {
    all.any(x => {
      x.0 == a &&
      all.any(y => {
        y.0 == b &&
        (x.1.runs_into(y.1, self.rule, by) || y.1.runs_into(x.1, self.rule, by))
      })
    })
  }
  let now = lumps(after)
  let mut then : Array[(Int32, Lump)]? = None
  for a in [joined.0, joined.1] {
    for b in 0..<after.panels.length() {
      if b == joined.0 || b == joined.1 || !clash(now, a, b) {
        continue
      }
      let before = match then {
        Some(x) => x
        None => {
          let x = lumps(self)
          then = Some(x)
          x
        }
      }
      if clash(before, a, b) {
        raise NotCovered("a corner beside panels that run into each other")
      }
      let name = at(after.panels, b).name
      raise Refused("the corner join interferes with panel \{name.0}\{name.1}")
    }
  }
}

///|
/// Whether bend `i` was made since the sheet was `before`.
pub fn Sheet::is_newer(self : Sheet, i : Int32, before : Sheet) -> Bool {
  self.joints.get(i) is Some(j) && j.b.panel >= before.panels.length()
}
