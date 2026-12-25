// Two flat parts where they stand: whether they share volume, and how far apart they are
// (`pair.rs` of `crates/feature-contact`).

///|
/// How deep a boundary has to go into the other part to be an overlap (mm): parts placed touching,
/// a rounding error into each other, stay touching.
const DEPTH : Double = 2.0e-5

///|
/// Pairs with more sides to compare are left to the solids.
const MAX_COMPARED = 1048576

///|
/// Which layers of two parts overlap: the outlines the two were read along, by their places in
/// their bodies', and the layers' places. No layers are of parts clear of each other.
struct Met {
  along : (Int32, Int32)
  layers : Array[(Int32, Int32)]
}

///|
pub fn Met::nothing() -> Met {
  { along: (0, 0), layers: [], }
}

///|
pub fn Met::is_empty(self : Met) -> Bool {
  self.layers.is_empty()
}

///|
/// Two flat parts where they stand, in the plane of the first.
struct Flats {
  along : (Int32, Int32)
  /// Which way up the second stands on the first's plane, and how far along its normal.
  facing : Double
  shift : Double
  a : Array[Layer]
  b : Array[Layer]
  /// The layers of the two as they are between the levels they share, where holes across one are known
  /// exactly and the other is the same all through.
  narrowed : (Array[Layer], Array[Layer])?
}

///|
/// The bodies with outlines `a` and `b` where `at_a` and `at_b` place them. None when the two are
/// not flat along one direction there, a placement is not a rigid motion, or the two have too many
/// sides or are too far apart to be compared.
pub fn Flats::of(
  a : Array[Outline],
  at_a : @joints.Mat,
  b : Array[Outline],
  at_b : @joints.Mat,
) -> Flats? {
  guard is_rigid(at_a) && is_rigid(at_b) else { return None }
  let mut found = None
  for ia, oa in a {
    let n = at_a.vector(oa.plane.normal())
    if b.search_by(ob => parallel(n, at_b.vector(ob.plane.normal())))
      is Some(ib) {
      found = Some((ia, ib))
      break
    }
  }
  guard found is Some((ia, ib)) else { return None }
  let (a, b) = (a[ia], b[ib])
  // `b` is placed as if square to `a`'s plane: off by the turn between the two, times how far it
  // reaches.
  let (na, nb) = (at_a.vector(a.plane.normal()), at_b.vector(b.plane.normal()))
  if na.cross(nb).len() * b.reach > READ {
    return None
  }
  let count = (o : Outline) => {
    o.layers.fold(init=0, (n, l) => {
      n +
      l.sides.length() +
      (match l.least {
        Some(l) => l.sides.length()
        None => 0
      })
    })
  }
  if count(a) * count(b) > MAX_COMPARED {
    return None
  }
  guard at_a.inverse() is Some(into_a) else { return None }
  let b_to_a = into_a.times(at_b)
  let place = (p : @values.Vec2) => {
    a.plane.to_local(b_to_a.point(b.plane.to_world(p)))
  }
  let arcs = @profile.ArcMap::rigid(place)
  let facing = if a.plane.normal().dot(b_to_a.vector(b.plane.normal())) < 0.0 {
    -1.0
  } else {
    1.0
  }
  let shift = a.plane.height(b_to_a.point(@values.vec3(0.0, 0.0, 0.0)))
  let moved = (l : Layer, lo : Double, hi : Double) => {
    let loops = l.loops.map(segs => {
      let moved = segs.map(s => s.mapped(place, arcs))
      if arcs.mirrored {
        let back = moved.map(s => s.reversed())
        back.rev_in_place()
        back
      } else {
        moved
      }
    })
    Layer::new(lo, hi, loops)
  }
  let placed = (l : Layer, lo : Double, hi : Double) => {
    ..moved(l, lo, hi),
    least: l.least.map(l => moved(l, lo, hi)),
  }
  let layers = b.layers.map(l => {
    let (p, q) = (shift + facing * l.lo, shift + facing * l.hi)
    placed(l, least(p, q), most(p, q))
  })
  // Against a part the same all through, a layer with holes across is what it has between the levels
  // the two share.
  let alone = (o : Outline) => {
    match o.layers {
      [l] if l.least is None => Some((l.lo, l.hi))
      _ => None
    }
  }
  let mut any = false
  let mut own = a.layers
  let mut theirs = layers
  if alone(a) is Some((x, y)) {
    let (p, q) = (facing * (x - shift), facing * (y - shift))
    theirs = layers.mapi((i, l) => {
      match b.narrowed(i, least(p, q), most(p, q)) {
        Some(narrowed) => {
          any = true
          placed(narrowed, l.lo, l.hi)
        }
        None => l
      }
    })
  }
  if layers is [one] && alone(b) is Some(_) {
    own = a.layers.mapi((i, l) => {
      match a.narrowed(i, one.lo, one.hi) {
        Some(narrowed) => {
          any = true
          narrowed
        }
        None => l
      }
    })
  }
  guard layers.all(l => l.is_usable()) && theirs.all(l => l.is_usable()) else {
    return None
  }
  Some({
    along: (ia, ib),
    facing,
    shift,
    a: a.layers,
    b: layers,
    narrowed: if any {
      Some((own, theirs))
    } else {
      None
    },
  })
}

///|
/// Whether the two stand as they do `there` between the levels they share here: a move between the two
/// in which they stay parallel keeps them in the same layers, each with the same section.
pub fn Flats::keeps_levels(self : Flats, there : Flats) -> Bool {
  self.along == there.along &&
  self.facing == there.facing &&
  (self.shift - there.shift).abs() <= NARROW_LEVELS
}

///|
/// Whether a layer is taken as it is between the levels the two share: `gap` then depends on whether a
/// move keeps them.
pub fn Flats::is_narrowed(self : Flats) -> Bool {
  self.narrowed is Some(_)
}

///|
/// The layers of the two, as they are between the levels they share where `kept`, else as read.
fn Flats::layers(self : Flats, kept : Bool) -> (Array[Layer], Array[Layer]) {
  match self.narrowed {
    Some(both) if kept => both
    _ => (self.a, self.b)
  }
}

///|
/// Whether a placement is a rigid motion; a mirror is not.
fn is_rigid(m : @joints.Mat) -> Bool {
  let (x, y, z) = (m.axis(0), m.axis(1), m.axis(2))
  (x.len() - 1.0).abs() <= PARALLEL &&
  (y.len() - 1.0).abs() <= PARALLEL &&
  square(x, y) &&
  x.cross(y).dist(z) <= PARALLEL
}

///|
/// The layers that share volume: none when the two parts share none. Outlines more than `touch`
/// (mm) apart settle it by their distance. None: undecided.
pub fn Flats::overlap(self : Flats, touch : Double) -> Met? {
  let layers = []
  let mut undecided = false
  let (own, theirs) = self.layers(true)
  for i, a in own {
    for j, b in theirs {
      match holed_overlap(a, b, touch) {
        Some(true) => layers.push((i, j))
        Some(false) => ()
        None => undecided = true
      }
    }
  }
  if layers.is_empty() && undecided {
    None
  } else {
    Some({ along: self.along, layers, })
  }
}

///|
/// The distance between the two parts where they are clear of each other. With layers found
/// overlapping where a move leads, the distance between those: a part that rests on one layer of
/// another is no distance from it, and still has a way to go to the next. Where holes pass across, the
/// parts are no nearer than the most there can be of them and no further than the least there is: None
/// where the two differ. With `kept`, for moves that keep the levels the two share, it is the distance
/// in the plane to the hole's wall as it is there: a move that keeps them comes no nearer than that,
/// another may.
pub fn Flats::gap(self : Flats, met : Met, kept : Bool) -> Double? {
  let all = met.is_empty() || met.along != self.along
  let mut nearest = @double.infinity
  let mut furthest = @double.infinity
  let (own, theirs) = self.layers(kept)
  for i, a in own {
    for j, b in theirs {
      if all || met.layers.contains((i, j)) {
        let apart = gap(a, b)
        nearest = least(nearest, apart)
        furthest = least(
          furthest,
          if a.least is None && b.least is None {
            apart
          } else {
            gap(a.at_least(), b.at_least())
          },
        )
      }
    }
  }
  if furthest <= nearest * (1.0 + 1.0e-12) + 1.0e-12 {
    Some(nearest)
  } else {
    None
  }
}

///|
/// Whether no layers but those of `met` can meet on the way from here to `there`, where they are
/// clear too, when no point comes further than `travel` nearer the other part.
pub fn Flats::apart_until(
  self : Flats,
  there : Flats,
  met : Met,
  travel : Double,
) -> Bool {
  let over = (top : Layer, bottom : Layer) => top.lo >= bottom.hi - DEPTH
  if self.along != there.along {
    return false
  }
  let kept = self.keeps_levels(there)
  let (own, theirs) = self.layers(kept)
  let (own_there, theirs_there) = there.layers(kept)
  for i, a in own {
    for j, b in theirs {
      let (c, d) = (own_there[i], theirs_there[j])
      if (met.along == self.along && met.layers.contains((i, j))) ||
        (over(a, b) && over(c, d)) ||
        (over(b, a) && over(d, c)) ||
        gap(a, b) + gap(c, d) > travel {
        continue
      }
      return false
    }
  }
  true
}

///|
/// How far the thicknesses of two layers overlap; less than 0 is the gap between them.
fn thickness(a : Layer, b : Layer) -> Double {
  least(a.hi, b.hi) - most(a.lo, b.lo)
}

///|
/// The least there is of a layer: the layer itself where no hole passes.
fn Layer::at_least(self : Layer) -> Layer {
  self.least.unwrap_or(self)
}

///|
/// Whether two layers share volume: they don't where the most there can be of each doesn't, and do
/// where the least there is of each does. None: undecided.
fn holed_overlap(a : Layer, b : Layer, touch : Double) -> Bool? {
  let whole = overlap(a, b, touch)
  if whole != Some(true) || (a.least is None && b.least is None) {
    return whole
  }
  if overlap(a.at_least(), b.at_least(), touch) is Some(true) {
    Some(true)
  } else {
    None
  }
}

///|
/// Whether two layers share volume, as their sections have them. None: undecided.
fn overlap(a : Layer, b : Layer, touch : Double) -> Bool? {
  if thickness(a, b) <= DEPTH {
    return Some(false)
  }
  let apart = boundary_distance(a, b)
  if apart > touch {
    // A boundary inside the other part, all of it more than `DEPTH` in, is an overlap; one that
    // may be less deep is looked at as one that meets the other boundary.
    let within = one_in_other(a, b)
    if !within || apart > DEPTH {
      return Some(within)
    }
  }
  // The boundary of a shared region is made of pieces of the two boundaries, each between two
  // points where they meet and inside the other outline or along its boundary.
  let beside = most(touch, 3.0 * DEPTH)
  match (enters(a.sides, b.sides, beside), enters(b.sides, a.sides, beside)) {
    (Some(true), _) | (_, Some(true)) => Some(true)
    (Some(false), Some(false)) => Some(false)
    _ => None
  }
}

///|
/// The distance between two layers that are clear of each other.
fn gap(a : Layer, b : Layer) -> Double {
  // One over the other, however far it is to the edge.
  let across = if one_in_other(a, b) { 0.0 } else { boundary_distance(a, b) }
  @values.vec2(across, least(thickness(a, b), 0.0)).len()
}

///|
/// The least distance between the two outlines' boundaries, 0 where they meet.
fn boundary_distance(a : Layer, b : Layer) -> Double {
  let mut best = @double.infinity
  for s in a.sides {
    for t in b.sides {
      if box_gap(s.box, t.box) < best {
        best = least(best, distance(s.seg, t.seg))
      }
    }
  }
  best
}

///|
/// Whether a boundary of one outline lies in the other's material, for boundaries that don't meet.
fn one_in_other(a : Layer, b : Layer) -> Bool {
  let any = (of : Layer, into : Layer) => {
    of.loops.any(l => inside(l[0].start(), into.sides))
  }
  any(a, b) || any(b, a)
}

///|
/// Whether a piece of the boundary `from`, cut where it meets `into`, shows that the two share
/// area: it runs inside the other part, or along its boundary on the same side; or a corner of
/// `from` lies more than `DEPTH` inside the other part. `beside` is how far into its own part a
/// piece that runs along the other boundary is looked at. None: unsure.
fn enters(from : Array[Side], into : Array[Side], beside : Double) -> Bool? {
  let mut unsure = false
  for side in from {
    let s = side.seg
    // A corner further in than a touch: the pieces either side of it may be too short to show it.
    let corner = s.start()
    if clearance(corner, into) > DEPTH && inside(corner, into) {
      return Some(true)
    }
    let cuts = [0.0, 1.0]
    for other in into {
      if box_gap(side.box, other.box) <= MEET {
        for p in meetings(s, other.seg) {
          cuts.push(s.closest_param(p))
        }
      }
    }
    cuts.sort()
    for k in 1..<cuts.length() {
      let long = (cuts[k] - cuts[k - 1]) * s.length()
      if long <= MEET {
        continue
      }
      let middle = 0.5 * (cuts[k - 1] + cuts[k])
      let p = s.point_at(middle)
      if clearance(p, into) > DEPTH {
        if inside(p, into) {
          return Some(true)
        }
        continue
      }
      // Along the other boundary: a point beside it, in its own part, that is also in the other
      // one shows that they lie on the same side.
      guard s.derivative(middle).normalized() is Some(along) else { continue }
      let q = p + along.perp().scale(beside)
      let deep = (part : Array[Side]) => {
        if clearance(q, part) > DEPTH {
          Some(inside(q, part))
        } else {
          None
        }
      }
      match (deep(from), deep(into)) {
        (Some(true), Some(true)) => return Some(true)
        (Some(true), Some(false)) => ()
        // The sliver of an edge past a corner it barely passes has no room beside it, and bounds
        // no overlap by itself.
        _ => if long > beside { unsure = true }
      }
    }
  }
  if unsure {
    None
  } else {
    Some(false)
  }
}
