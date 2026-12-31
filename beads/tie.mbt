// Where a weld's symbol stands on its joint: the run its arrow slides along and the side its leader
// comes from (`crates/feature-weld/src/weld_symbol_place.rs` and `symbol_place.rs`).

///|
/// Where a weld's joint is now, for its symbol.
#derive(Eq, Debug)
pub(all) struct Tie {
  /// The joint's two ends, twice the same for a point.
  run : (Vec3, Vec3)
  /// The way to the side the leader comes from, of length 1.
  side : Vec3
  /// The way to the plate prepared alone, which a broken arrow line points at.
  prepared : Vec3?
}

///|
/// Where a symbol's arrow lands and its elbow is; no elbow where nobody has placed it.
#derive(Eq, Debug)
pub(all) struct SymbolAt {
  arrow : Vec3
  elbow : Vec3?
}

///|
fn finite(v : Vec3) -> Bool {
  [v.x, v.y, v.z].all(x => !x.is_nan() && !x.is_inf())
}

///|
pub fn Tie::new(run : (Vec3, Vec3), side : Vec3) -> Tie? {
  let n = length(side)
  if n > 1.0e-12 &&
    !n.is_inf() &&
    finite(run.0) &&
    finite(run.1) &&
    finite(run.1 - run.0) {
    Some({ run, side: side.scale(1.0 / n), prepared: None, })
  } else {
    None
  }
}

///|
/// The joint's own directions: along the run, to the leader's side, and across both.
pub fn Tie::frame(self : Tie) -> (Vec3, Vec3, Vec3) {
  let s = self.side
  let d = self.run.1 - self.run.0
  let mut u = d - s.scale(dot(d, s))
  if length(u) <= 1.0e-9 * (1.0 + length(d)) {
    let (x, y, z) = (s.x.abs(), s.y.abs(), s.z.abs())
    let e = if x <= y && x <= z {
      vec3(1.0, 0.0, 0.0)
    } else if y <= z {
      vec3(0.0, 1.0, 0.0)
    } else {
      vec3(0.0, 0.0, 1.0)
    }
    u = e - s.scale(dot(e, s))
  }
  let u = unit(u).unwrap_or(vec3(1.0, 0.0, 0.0))
  (u, s, cross(u, s))
}

///|
/// The point at a share of the run, from 0 to 1.
pub fn Tie::at(self : Tie, t : Double) -> Vec3 {
  let t = if t.is_nan() || t.is_inf() { 0.5 } else { t.max(0.0).min(1.0) }
  self.run.0.scale(1.0 - t) + self.run.1.scale(t)
}

///|
/// The symbol placed as a weld saves it, in the middle of the joint where it says nothing.
pub fn Tie::resolve(self : Tie, place : @weld.Placement) -> SymbolAt {
  let arrow = self.at(place.along.unwrap_or(0.5))
  let (u, s, w) = self.frame()
  let elbow = place.offset.map(o => {
    arrow + u.scale(o.x) + s.scale(o.y) + w.scale(o.z)
  })
  { arrow, elbow, }
}

///|
let up_side : Vec3 = vec3(0.0, 0.0, 1.0)

///|
fn saved_point(pick : @weld.Pick) -> Vec3? {
  let p = match (pick.point, pick.edge, pick.face) {
    (Some(p), _, _) | (None, Some(p), _) | (None, None, Some(p)) => Some(p)
    _ => None
  }
  p.filter(finite)
}

///|
/// The tie at the point a weld was picked at.
fn saved_tie(s : @weld.Settings) -> Tie? {
  let first = (picks : Array[@weld.Pick]) => {
    picks.iter().filter_map(saved_point).head()
  }
  let mut at = first(s.picks.get("point").unwrap_or([]))
  let groups = s.picks.keys().to_array()
  groups.sort()
  for group in groups {
    if at is None && group != "point" {
      at = first(s.picks[group])
    }
  }
  at.bind(p => Tie::new((p, p), up_side))
}

///|
/// The widest gap over a backing strip, where the strip allows more.
fn backed_gap(groove : String, thickness : Double?) -> Double? {
  match (groove, thickness) {
    ("v" | "x", _) => Some(22.0)
    ("bevel" | "hy" | "k", _) => Some(16.0)
    ("square", None) => Some(16.0)
    ("square", Some(t)) =>
      if t <= 10.0 {
        Some(t + 6.0)
      } else if t <= 12.0 {
        Some((t / 2.0).min(5.0))
      } else {
        None
      }
    _ => None
  }
}

///|
/// How far apart the parts of a weld may stand.
fn widest_gap(s : @weld.Settings, thickness : Double?) -> Double {
  let edge = 8.0
  match s.weld_type {
    "fillet" => gap_limit(s, thickness).0
    "edge" => edge
    "butt" if s.groove.has_prefix("flare_") => 3.0
    "butt" => {
      let most = if ["backing_permanent", "backing_removable"].contains(s.root) {
        backed_gap(s.groove, thickness)
      } else {
        None
      }
      match most {
        Some(most) =>
          if s.penetration == "partial" {
            most.max(5.0)
          } else {
            most
          }
        None => root_limit(s, thickness).0
      }
    }
    _ => REACH
  }
}

///|
/// Whether two parts stand farther apart than their weld bridges.
fn too_wide(s : @weld.Settings, a : Part, b : Part) -> Bool raise Refusal {
  let mut thin : Double? = None
  for part in [a, b] {
    if plate_thickness(part) is Some(t) &&
      (thin is None || (thin is Some(least) && t < least)) {
      thin = Some(t)
    }
  }
  let gap = distance_between(a, b)
  !gap.is_inf() && gap > widest_gap(s, thin) + GAP_SLACK
}

///|
/// The joint between the two faces picked, cut to the weld's stretch.
fn joint_between(
  s : @weld.Settings,
  kinds : Array[Kind],
  faces : (Int32, Int32),
  found : Array[Contact],
) -> Contact? {
  let (a, b) = ((0, faces.0), (1, faces.1))
  let runs = found.filter(c => {
    kinds.contains(c.kind) && (c.faces == (a, b) || c.faces == (b, a))
  })
  let one = match (runs, s.contact) {
    ([c], None) => Some(c)
    (_, Some((i, of))) if of == runs.length().to_uint64() && i < of =>
      Some(runs[i.to_int()])
    _ => None
  }
  one.map(c => {
    guard s.stretch is Some((from, to)) else { return c }
    let gap = (t : Double) => c.gap.0 + (c.gap.1 - c.gap.0) * t
    {
      ..c,
      run: (between(c.run.0, c.run.1, from), between(c.run.0, c.run.1, to)),
      gap: (gap(from), gap(to)),
    }
  })
}

///|
/// Two lengths nearer than this are the same.
const SAME_LENGTH = 0.1

///|
/// The seam between two plates whose groove is picked on its walls, in the middle of the gap: the
/// longest, where the groove is widest, on the upper side.
fn groove_seam(found : Array[Contact], from : Vec3, to : Vec3) -> Contact? {
  let runs = found.filter(c => c.kind == Flush)
  let long = (c : Contact) => length(c.run.1 - c.run.0)
  let open = (c : Contact) => (c.gap.0 + c.gap.1) / 2.0
  let longest = runs.fold(init=0.0, (a, c) => a.max(long(c)))
  let runs = runs.filter(c => long(c) >= longest - SAME_LENGTH)
  let widest = runs.fold(init=@double.neg_infinity, (a, c) => a.max(open(c)))
  let mut best : Contact? = None
  for c in runs {
    if open(c) < widest - SAME_LENGTH {
      continue
    }
    guard best is Some(b) else {
      best = Some(c)
      continue
    }
    let (u, v) = (c.air, b.air)
    let mut above = true
    for pair in [(u.z, v.z), (u.x, v.x), (u.y, v.y)] {
      if (pair.0 - pair.1).abs() > SAME_LENGTH {
        above = pair.0 > pair.1
        break
      }
    }
    if above {
      best = Some(c)
    }
  }
  best.map(c => {
    let side = cross(c.run.1 - c.run.0, c.air)
    let toward = dot(to - from, side)
    guard unit(side) is Some(side) && toward.abs() > 1.0e-9 else { return c }
    let half = if toward < 0.0 { -0.5 } else { 0.5 }
    {
      ..c,
      run: (
        c.run.0 + side.scale(half * c.gap.0),
        c.run.1 + side.scale(half * c.gap.1),
      ),
    }
  })
}

///|
fn joint_tie(s : @weld.Settings, parts : Array[Part]) -> Tie? raise Refusal {
  let (group, kinds) = match s.weld_type {
    "fillet" => ("line", [InsideCorner])
    "butt" => ("groove", [Flush])
    "edge" => ("line", [Flush])
    "tack" => ("line", [InsideCorner, Flush])
    "seam" => uncovered("the place of a seam weld's symbol")
    _ => return saved_tie(s)
  }
  let part = (pick : @weld.Pick) => {
    parts.iter().find_first(p => pick.body == Some(p.name))
  }
  let index = (pick : @weld.Pick) => pick.index.map(i => i.to_int())
  let (a, b, faces, from, to) = match s.picks.get(group).unwrap_or([]) {
    [{ face: Some(from), .. } as x, { face: Some(to), .. } as y] => {
      guard part(x) is Some(a) && part(y) is Some(b) else { return None }
      let faces = match (index(x), index(y)) {
        (Some(f), Some(g)) => Some((f, g))
        _ => None
      }
      (a, b, faces, from, to)
    }
    [{ face: Some(from), .. } as x] if s.weld_type == "butt" => {
      guard part(x) is Some(a) else { return None }
      // the other plate is the one its builder takes
      let to = try {
        let groove = picked(s, "groove", parts)
        guard groove is [{ at: Some(q), part: first, .. }, ..] &&
          plate_across(groove, first, parts) is Some(other) else {
          return saved_tie(s)
        }
        let body = parts[other.part]
        let reach = body.distance(q, 1.0e9) + 0.01
        body.on(other.index, q, reach).map(on => (body, on.0))
      } catch {
        _ => None
      }
      guard to is Some((b, to)) else { return saved_tie(s) }
      (a, b, None, from, to)
    }
    _ => return saved_tie(s)
  }
  let wide = widest_gap(s, None).max(REACH)
  let mut found = contacts(a, b, REACH)
  let joint = (found : Array[Contact]) => {
    faces.bind(f => joint_between(s, kinds, f, found))
  }
  let mut one = joint(found)
  let mut wider = None
  if one is None && wide > REACH {
    let more = contacts(a, b, wide)
    one = joint(more)
    wider = Some(more)
  }
  if one is None {
    if too_wide(s, a, b) {
      return None
    }
    if s.weld_type == "butt" && s.contact is None {
      one = groove_seam(found, from, to)
      if one is None && wider is Some(more) {
        found = more
        one = groove_seam(found, from, to)
      }
    }
  }
  guard one is Some(c) else { return saved_tie(s) }
  let across = s.side == "other" && !s.both_sides
  Tie::new(c.run, if across { -c.air } else { c.air })
}

///|
/// The part prepared alone, and the other, of a butt weld whose groove is cut on one plate.
fn prepared_part(
  s : @weld.Settings,
  parts : Array[Part],
) -> (Part, Part)? raise Refusal {
  if s.weld_type != "butt" ||
    !["bevel", "j", "hy", "k", "jj"].contains(s.groove) {
    return None
  }
  let picks = picked(s, "groove", parts).filter(p => p.at is Some(_))
  guard picks is [{ part: a, at: Some(q), .. }, ..] else { return None }
  let mut b = picks.iter().find_first(p => p.part != a).map(p => p.part)
  if b is None {
    let mut least = NEIGHBOUR_REACH
    for i, part in parts {
      if i != a {
        let d = part.distance(q, NEIGHBOUR_REACH)
        if d < least || (d == least && b is None) {
          least = d
          b = Some(i)
        }
      }
    }
  }
  guard b is Some(b) &&
    read_plate(parts[a], parts[b]) is Some(x) &&
    read_plate(parts[b], parts[a]) is Some(y) &&
    arrow_up(x, y, Some(q)) is Some(up) else {
    return None
  }
  let cut = (read : PlateRead) => {
    let (top, _, bottom) = read.levels(up)
    !(top.is_empty() && bottom.is_empty())
  }
  match (cut(x), cut(y)) {
    (true, false) => Some((parts[a], parts[b]))
    (false, true) => Some((parts[b], parts[a]))
    _ => None
  }
}

///|
/// From the joint to the plate prepared alone.
fn prepared_toward(
  s : @weld.Settings,
  parts : Array[Part],
  tie : Tie,
) -> Vec3? raise Refusal {
  guard prepared_part(s, parts) is Some((cut, other)) else { return None }
  let middle = (part : Part) => {
    let (lo, hi) = part.bounds()
    (lo + hi).scale(0.5)
  }
  let to = middle(cut)
  if tie.run.0 == tie.run.1 {
    let d = to - middle(other)
    let flat = d - tie.side.scale(dot(d, tie.side))
    if length(flat) > 1.0e-6 {
      unit(flat)
    } else {
      None
    }
  } else {
    let (_, _, across) = tie.frame()
    let reach = dot(to - tie.at(0.5), across)
    if reach.abs() > 1.0e-6 {
      Some(if reach < 0.0 { -across } else { across })
    } else {
      None
    }
  }
}

///|
/// Where the joint of a weld is between `parts`, for its symbol. `None` where they are farther
/// apart than it bridges, or one of them is gone; the point picked where no joint is read.
pub fn weld_tie(s : @weld.Settings, parts : Array[Part]) -> Tie? raise Refusal {
  guard joint_tie(s, parts) is Some(tie) else { return None }
  let prepared = prepared_toward(s, parts, tie) catch { _ => None }
  Some({ ..tie, prepared, })
}

///|
/// A tie at each spot of a spot weld, in the order picked: at the fixed points, else at the clicks
/// on the part clicked first.
pub fn spot_ties(s : @weld.Settings) -> Array[Tie] {
  if s.weld_type != "spot" {
    return []
  }
  let picks = s.picks.get("point").unwrap_or([])
  let fixed = picks.any(p => p.point is Some(_))
  picks
  .filter(p => if fixed { p.point is Some(_) } else { p.body == picks[0].body })
  .filter_map(saved_point)
  .filter_map(p => Tie::new((p, p), up_side))
}
