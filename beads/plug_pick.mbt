// Which hole a plug weld's picks name. Ported from `plug` and `plug_site` in
// `crates/feature-weld/src/weld_build.rs`.

///|
/// A hole to fill: the part it is in, the part below, and a face of the hole.
#derive(Eq)
priv struct PlugSite {
  top : Int32
  below : Int32
  wall : Int32
}

///|
/// What `f` finds; nothing where the original's words refuse it.
fn[T] or_none(f : () -> T? raise Refusal) -> T? raise Refusal {
  f() catch {
    NotCovered(_) as e => raise e
    _ => None
  }
}

///|
/// How much wider than allowed a gap may be read.
const PLUG_GAP_SLACK = 0.01

///|
fn too_far_below(gap : Double) -> Unit raise Refusal {
  if gap > PLUG_GAP + PLUG_GAP_SLACK {
    refuse(
      "the parts are \{fixed(gap, 1)} mm apart; a plug or slot weld allows at most \{fixed(PLUG_GAP, 1)} mm (\{PLUG_GAP_SOURCE})",
    )
  }
}

///|
fn build_plug(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  let hole = picked(s, "hole", parts)
  let area = picked(s, "area", parts)
  let size = s.size.get("h").unwrap_or(PLUG_CROWN)
  let face : PlugFace = match s.face {
    "convex" => { rise: size, }
    "concave" => { rise: -size, }
    _ => { rise: 0.0, }
  }
  if s.face is ("convex" | "concave") && !(size.is_finite() && size > 0.0) {
    refuse("a size that is not finite and positive")
  }
  let made : Making = { beads: [], notices: [], }
  let one = (site : PlugSite) => {
    let { top, below, wall, } = site
    let (body, gap) = match plug_weld(parts[top], parts[below], wall, face) {
      Fill(body~, gap~) => (body, gap)
      // the floor is the next plate's own hole: through the stack
      Short(why) =>
        match plug_through(parts, site, face) {
          Some(filled) => filled
          None => refuse(why)
        }
    }
    if gap is Some(gap) {
      too_far_below(gap)
    }
    made.beads.push(body)
    if gap is Some(gap) && !made.notices.contains(PlugGap(gap)) {
      made.notices.push(PlugGap(gap))
    }
  }
  // several holes, each picked by its own wall or rim
  let sites : Array[PlugSite] = []
  for p in hole {
    guard or_none(() => plug_site([p], area, parts)) is Some(site) else {
      continue
    }
    let own = named_faces(p, parts)
    let of_hole = p.part == site.top &&
      or_none(() => Some(holes_over(parts[site.top], parts[site.below], None)))
      .unwrap_or([])
      .any(h => h.faces.contains(site.wall) && own.any(f => h.faces.contains(f)))
    if of_hole && !sites.contains(site) {
      sites.push(site)
    }
  }
  // the plate's face clicked near each hole in turn
  if sites.length() < 2 && hole.length() > 1 {
    sites.clear()
    for p in hole {
      let alone = hole.filter(q => q.part != p.part)
      alone.push(p)
      if or_none(() => plug_site(alone, area, parts)) is Some(site) &&
        !sites.any(t => t.top == site.top && t.wall == site.wall) {
        sites.push(site)
      }
    }
  }
  if sites.length() > 1 {
    for site in sites {
      one(site)
    }
    return made
  }
  one(
    match plug_site(hole, area, parts) {
      Some(site) => site
      None => plug_as_picked(hole, area, parts)
    },
  )
  made
}

///|
/// The faces a pick names: its own, or those beside its edge.
fn named_faces(p : Picked, parts : Array[Part]) -> Array[Int32] raise Refusal {
  if p.edge {
    parts[p.part].edges()[p.index].0
  } else {
    [p.index]
  }
}

///|
/// How far `p` is from the nearest of these faces.
fn Part::from_faces(
  self : Part,
  faces : Array[Int32],
  p : Vec3,
) -> Double? raise Refusal {
  let all = self.distances(p)
  let mut least = None
  for f in faces {
    if least is None || (least is Some(d) && all[f] < d) {
      least = Some(all[f])
    }
  }
  least
}

///|
/// A plug through a stack of plates: the plates whose holes lie over one another taken as one, and
/// their hole filled down to the nearest other part under it. `None` where no part is.
fn plug_through(
  parts : Array[Part],
  site : PlugSite,
  face : PlugFace,
) -> (Part, Double?)? raise Refusal {
  let { top, below, wall, } = site
  guard holes_over(parts[top], parts[below], None)
    .iter()
    .find_first(h => h.faces.contains(wall))
    is Some(first) else {
    return None
  }
  let rim = first.at
  guard combined(parts[top], parts[below], Union) is Some(joined) else {
    return None
  }
  let mut plate = joined
  let used = [top, below]
  for ;; {
    let mut nearest : (Double, Int32, Int32)? = None
    for i, part in parts {
      if used.contains(i) {
        continue
      }
      let holes = or_none(() => Some(holes_over(plate, part, None))).unwrap_or([])
      let mut held = None
      for h in holes {
        if plate.from_faces(h.faces, rim) is Some(d) && d <= TOUCH {
          held = Some(h)
          break
        }
      }
      guard held is Some({ faces: [wall, ..], .. }) else { continue }
      if or_none(() => gap_below(plate, part, wall)) is Some(gap) &&
        gap <= BELOW_REACH &&
        (nearest is None || (nearest is Some(n) && gap < n.0)) {
        nearest = Some((gap, i, wall))
      }
    }
    guard nearest is Some((_, under, wall)) else { return None }
    match plug_weld(plate, parts[under], wall, face) {
      Fill(body~, gap~) => return Some((body, gap))
      Short(_) => {
        guard combined(plate, parts[under], Union) is Some(joined) else {
          return None
        }
        plate = joined
        used.push(under)
      }
    }
  }
}

///|
/// How far under the hole of `top` with the face `wall` the part below lies; `None` where it does
/// not.
fn gap_below(top : Part, below : Part, wall : Int32) -> Double? raise Refusal {
  let holes = holes_over(top, below, Some(wall)) catch {
    Refused(why) if why.has_prefix("no hole at the pick") => return None
    e => raise e
  }
  guard holes is [hole, ..] else { return None }
  match below.hits_below(hole.at, hole.up) {
    [first, ..] => Some(first.distance)
    [] => None
  }
}

///|
/// The parts these picks are on, each once, in order.
fn parts_in(picks : Array[Picked]) -> Array[Int32] {
  let out = []
  for p in picks {
    if !out.contains(p.part) {
      out.push(p.part)
    }
  }
  out
}

///|
/// The hole named by its wall or a step in it, by its rim, or by the face of the plate it opens
/// onto, alone or with a face of the part below; with no part below picked, the part nearest under
/// it. `None` where the picks name no hole so.
fn plug_site(
  hole : Array[Picked],
  area : Array[Picked],
  parts : Array[Part],
) -> PlugSite? raise Refusal {
  let all = hole.copy()
  all.append(area)
  let named = parts_in(all)
  for top in parts_in(hole) {
    let body = parts[top]
    let own = []
    for p in hole {
      if p.part == top {
        own.push((named_faces(p, parts), p))
      }
    }
    let others = named.filter(i => i != top)
    let picked_below = !others.is_empty()
    let candidates = if picked_below {
      others
    } else {
      Array::makei(parts.length(), i => i).filter(i => i != top)
    }
    let mut best : (Double, PlugSite)? = None
    for below in candidates {
      let holes = or_none(() => Some(holes_over(body, parts[below], None)))
      guard holes is Some(holes) else { continue }
      let through = all.filter(p => p.part == below).filter_map(p => p.at)
      guard hole_named(body, holes, own, through) is Some(k) else { continue }
      guard holes[k].faces is [wall, ..] else { continue }
      let gap = if picked_below {
        0.0
      } else {
        parts[below].distance(holes[k].at, BELOW_REACH)
      }
      if gap <= BELOW_REACH && (best is None || (best is Some(b) && gap < b.0)) {
        best = Some((gap, { top, below, wall, }))
      }
    }
    if best is Some((_, site)) {
      return Some(site)
    }
  }
  // the part below alone, clicked through the hole: the hole of another part straight above the
  // click, which is nearer its walls than the plate's sides
  for p in all {
    guard p.at is Some(q) else { continue }
    for top, body in parts {
      if top == p.part {
        continue
      }
      let holes = or_none(() => Some(holes_over(body, parts[p.part], None)))
      guard holes is Some(holes) else { continue }
      let mut best : (Double, Int32)? = None
      for h in holes {
        let rest = Array::makei(body.brep.faces.length(), f => f).filter(f => {
          !h.faces.contains(f) && f != h.top && f != h.bottom
        })
        if body.hits(q, h.up).is_empty() &&
          body.from_faces(h.faces, q) is Some(d) &&
          (match body.from_faces(rest, q) {
            Some(r) => d < r
            None => true
          }) &&
          (best is None || (best is Some(b) && d < b.0)) {
          best = Some((d, h.faces[0]))
        }
      }
      if best is Some((_, wall)) {
        return Some({ top, below: p.part, wall, })
      }
    }
  }
  None
}

///|
/// Which of the holes of `body` the picks name: a face of a hole names it, a face of the plate the
/// one hole there; of several, the one nearest a point picked below and seen through it, else
/// nearest a point picked on the plate.
fn hole_named(
  body : Part,
  holes : Array[Hole],
  own : Array[(Array[Int32], Picked)],
  through : Array[Vec3],
) -> Int32? raise Refusal {
  for one in own {
    for k, h in holes {
      if one.0.any(f => h.faces.contains(f)) {
        return Some(k)
      }
    }
  }
  let on_plate = (k : Int32, faces : Array[Int32]) => {
    faces.any(f => f == holes[k].top || f == holes[k].bottom)
  }
  let onto = []
  for k in 0..<holes.length() {
    if own.any(one => on_plate(k, one.0)) {
      onto.push(k)
    }
  }
  match onto {
    [] => return None
    [k] => return Some(k)
    _ => ()
  }
  let mut best : (Double, Int32)? = None
  let nearer = (k : Int32, q : Vec3) => {
    if body.from_faces(holes[k].faces, q) is Some(d) &&
      (best is None || (best is Some(b) && d < b.0)) {
      best = Some((d, k))
    }
  }
  for k in onto {
    for q in through {
      if body.hits(q, holes[k].up).is_empty() {
        nearer(k, q)
      }
    }
  }
  if best is None {
    for k in onto {
      for one in own {
        if on_plate(k, one.0) && one.1.at is Some(q) {
          nearer(k, q)
        }
      }
    }
  }
  match best {
    Some((_, k)) => Some(k)
    None =>
      picks_refused(
        "the plate has several holes: click the wall or the rim of the one to fill",
      )
  }
}

///|
/// The picks as they are, where no hole is found from them: the first curved face, else the first
/// one, over the other part picked, else over the part nearest under its hole. The builder says
/// what keeps the face from being a hole's.
fn plug_as_picked(
  hole : Array[Picked],
  area : Array[Picked],
  parts : Array[Part],
) -> PlugSite raise Refusal {
  let no_hole = "no hole found at the picks: click the hole's wall or its rim, or the face of the plate round the hole"
  let mut wall : Picked? = None
  for p in hole {
    if p.edge {
      continue
    }
    if !parts[p.part].flat(p.index) {
      wall = Some(p)
      break
    }
    if wall is None {
      wall = Some(p)
    }
  }
  guard wall is Some(wall) else { picks_refused(no_hole) }
  for p in [..hole, ..area] {
    if p.part != wall.part {
      return { top: wall.part, below: p.part, wall: wall.index, }
    }
  }
  let mut nearest : (Double, Int32)? = None
  for i, part in parts {
    if i != wall.part &&
      or_none(() => gap_below(parts[wall.part], part, wall.index)) is Some(gap) &&
      gap <= NEIGHBOUR_REACH &&
      (nearest is None || (nearest is Some(n) && gap < n.0)) {
      nearest = Some((gap, i))
    }
  }
  guard nearest is Some((gap, below)) else { picks_refused(no_hole) }
  if gap > BELOW_REACH {
    too_far_below(gap)
  }
  { top: wall.part, below, wall: wall.index, }
}
