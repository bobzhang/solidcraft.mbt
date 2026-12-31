// Stud welds: the collar round a stud's foot. Ported from `crates/feature-weld/src/weld_stud.rs`
// and `stud` of `weld_build.rs`.

///|
/// How far under a stud's foot the part it stands on may lie, where that isn't picked.
const BELOW_REACH = 2.0

///|
/// A collar on the face, by its outer diameter and its height up the stud.
priv struct Collar {
  outer : Double
  height : Double
}

///|
/// Stud diameters with their collars' outer diameters and heights (ISO 13918:2017, table 7).
let collars : ReadOnlyArray[(Double, Double, Double)] = [
  (6.0, 8.5, 4.0),
  (8.0, 11.0, 4.0),
  (10.0, 13.0, 4.0),
  (12.0, 16.0, 5.0),
  (14.6, 18.5, 6.0),
  (16.0, 21.0, 7.0),
]

///|
/// The collar on a stud of diameter `d` by a process: drawn arc, short cycle (784, 785) or tip
/// ignition (786).
fn Collar::of(d : Double, process : String?) -> Collar {
  let p = process.unwrap_or("")
  if p.has_prefix("784") || p.has_prefix("785") {
    return { outer: 1.15 * d, height: 0.15 * d, }
  }
  if p.has_prefix("786") {
    return { outer: 1.05 * d, height: 0.05 * d, }
  }
  let scaled = (row : (Double, Double, Double)) => {
    ({ outer: row.1 * d / row.0, height: row.2 * d / row.0, } : Collar)
  }
  if d <= collars[0].0 {
    return scaled(collars[0])
  }
  for i in 1..<collars.length() {
    let (a, b) = (collars[i - 1], collars[i])
    if d <= b.0 && d < 16.0 {
      let f = (d - a.0) / (b.0 - a.0)
      return { outer: a.1 + f * (b.1 - a.1), height: a.2 + f * (b.2 - a.2), }
    }
  }
  scaled(collars[collars.length() - 1])
}

///|
/// The ring from a stud's side out to the collar's toe, its outside a round arc that meets the face
/// square or, where it is wider than high, is centred on the stud's side.
fn collar_ring(
  at : Vec3,
  axis : Vec3,
  d : Double,
  collar : Collar,
) -> Part raise Refusal {
  let (r, ro, h) = (d / 2.0, collar.outer / 2.0, collar.height)
  let sound = (x : Double) => x.is_finite() && x > 0.0
  if !(sound(r) && sound(h) && ro.is_finite() && ro > r) {
    refuse(
      "a stud diameter or collar that is not finite and positive, or a collar no wider than the stud",
    )
  }
  let reach = at.x.abs().max(at.y.abs()).max(at.z.abs()) + ro + h
  if !(reach <= FARTHEST) {
    refuse("a stud so large that it passes the model's size limit")
  }
  let w = ro - r
  let centre : Vec2 = if w < h {
    { x: (ro * ro - r * r - h * h) / (2.0 * w), y: 0.0, }
  } else {
    { x: r, y: (h * h - w * w) / (2.0 * h), }
  }
  let start = @det.atan2(-centre.y, ro - centre.x)
  let end = @det.atan2(h - centre.y, r - centre.x)
  turned_round(at, axis, [
    Line(a={ x: r, y: 0.0, }, b={ x: ro, y: 0.0, }),
    Arc(
      center=centre,
      radius=if w < h { ro - centre.x } else { h - centre.y },
      start~,
      sweep=end - start,
    ),
    Line(a={ x: r, y: h, }, b={ x: r, y: 0.0, }),
  ])
}

///|
/// The collar of a stud of diameter `d` with its foot's middle at `at`, on `face` of a part.
fn stud_on_face(
  s : @weld.Settings,
  base : Part,
  face : Int32,
  at : Vec3,
  axis : Vec3,
  d : Double,
) -> Making raise Refusal {
  if !(d.is_finite() && d > 0.0) {
    refuse("a stud diameter that is not finite and positive")
  }
  if !base.flat(face) {
    refuse(
      "the face the stud stands on is not flat: stud welds on curved faces are not built yet",
    )
  }
  let collar = Collar::of(d, s.process)
  let sizes = @weld.Sizes::new(d, reach=collar.height)
  let silent = (of : @weld.Deviation) => {
    match s.tolerance(Stud, of, sizes, s.level()) {
      Some(band) => band.silent
      None => 0.0
    }
  }
  let n = base.normal(face, at)
  let up = dot(base.points_of(face)[0] - at, n)
  let gap = -up
  if gap >= collar.height {
    refuse(
      "the stud's foot stands \{shown(gap)} off the face, more than the collar bridges: move it down by at least \{shown(gap - collar.height + ZONE)}",
    )
  }
  let notices : Array[Notice] = []
  if gap > silent(Gap).max(ZONE) {
    notices.push(StudGap(gap))
  }
  if up > silent(Overlap).max(ZONE) {
    notices.push(StudSunk(up))
  }
  guard unit(axis) is Some(a) else {
    refuse("a stud point or axis that is not finite, or a zero axis")
  }
  let along = dot(a, n)
  let a = if along < 0.0 { -a } else { a }
  let lean = @det.acos(along.abs().min(1.0)) * 180.0 / PI
  if lean > silent(Tilt) {
    notices.push(StudTilted(lean))
  }
  let foot = at + n.scale(up)
  if !(base.hits_from(foot + n.scale(10.0 * ZONE), -n) is [first, ..] &&
    first.face == face) {
    refuse("the stud's foot lies outside the face: pick the face it stands on")
  }
  let room = base.line_to_rim(face, foot, n)
  if collar.outer / 2.0 > room + silent(Toe).max(ZONE) {
    refuse(
      "the collar reaches past the face's edge: an outer diameter of at most \{shown(2.0 * room)} fits",
    )
  }
  { beads: [collar_ring(foot, a, d, collar)], notices, }
}

///|
/// The foot of a stud given by its round side: that side's end nearest the face.
fn stud_foot(
  stud : Part,
  side : Int32,
  base : Part,
  face : Int32,
) -> (Vec3, Vec3, Double) raise Refusal {
  let not_round = () => {
    refuse(
      "the picked side face is not the round foot of a stud: pick its foot edge or its round side",
    )
  }
  guard stud.brep.faces[side].surface is Cylinder(frame~, radius~) else {
    not_round()
  }
  let axis = cross(frame.x_axis, frame.y_axis)
  let mut best : (Double, Vec3)? = None
  for e in stud.brep.edges {
    guard e.uses.filter(u => u.face == side).length() == 1 &&
      e.curve is Circle(frame=end, ..) else {
      continue
    }
    if !base.flat(face) ||
      length(cross(base.normal(face, end.origin), axis)) > 1.0e-7 {
      refuse("the stud is not square to the face: pick its foot edge instead")
    }
    let off = dot(
      base.points_of(face)[0] - end.origin,
      base.normal(face, end.origin),
    ).abs()
    if best is None || (best is Some(b) && off < b.0) {
      best = Some((off, end.origin))
    }
  }
  match best {
    Some((_, foot)) => (foot, axis, 2.0 * radius)
    None => not_round()
  }
}

///|
/// The face of any part but `but` nearest to one of these points, within reach of a foot.
fn face_under(
  points : Array[Vec3],
  but : Int32,
  parts : Array[Part],
) -> Picked? raise Refusal {
  let mut best : (Double, Picked)? = None
  for q in points {
    for part, body in parts {
      if part == but || body.beyond(q, BELOW_REACH) {
        continue
      }
      for index, d in body.distances(q) {
        if d <= BELOW_REACH && !(best is Some(b) && b.0 <= d) {
          best = Some((d, { part, index, at: Some(q), edge: false, }))
        }
      }
    }
  }
  best.map(b => b.1)
}

///|
/// Several studs, picked one by one or by a point each, each as if it were picked alone.
fn build_studs(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  let rings = s.picks.get("ring").unwrap_or([])
  let points = s.picks.get("point").unwrap_or([])
  let mut own = true
  for i, p in rings {
    if p.body is None || rings[:i].any(q => q.body == p.body) {
      own = false
    }
  }
  let (group, each) = if rings.length() > 1 && own {
    ("ring", rings)
  } else if rings.is_empty() {
    ("point", points.filter(p => p.point is Some(_)))
  } else {
    ("ring", [])
  }
  if each.length() <= 1 {
    return build_stud(s, parts)
  }
  let made : Making = { beads: [], notices: [], }
  for pick in each {
    let picks = s.picks.copy()
    picks[group] = if group == "point" {
      [..points.filter(p => p.point is None), pick]
    } else {
      [pick]
    }
    let one = build_stud({ ..s, picks, }, parts)
    made.beads.append(one.beads)
    made.notices.append(one.notices)
  }
  made
}

///|
/// One stud: by its foot's edge, its round side, or a place and a diameter.
fn build_stud(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  let mut ring = picked(s, "ring", parts)
  let mut base = [..picked(s, "point", parts), ..picked(s, "area", parts)]
    .iter()
    .find_first(p => !p.edge && ring.all(r => r.part != p.part))
  // a flat face clicked and nothing else is where a stud stands
  if base is None && ring is [r] && !r.edge && parts[r.part].flat(r.index) {
    base = Some(r)
    ring = []
  }
  if base is None && ring.is_empty() {
    let fixed = s.picks.get("point").unwrap_or([]).filter_map(p => p.point)
    if fixed is [q, ..] {
      for part, body in parts {
        if body.distance(q, TOUCH) <= TOUCH {
          base = body
            .face_within(q, TOUCH)
            .map(index => { part, index, at: Some(q), edge: false, })
          break
        }
      }
    }
  }
  if base is None && ring is [{ part, at: Some(q), .. }, ..] {
    base = face_under([q], part, parts)
  }
  // its side picked far up, or its foot sunk into the face: under the ends of its side
  if base is None && ring is [{ part, index, edge: false, .. }, ..] {
    let ends = []
    for edge in parts[part].edges() {
      if edge.0.contains(index) {
        ends.append(edge.1)
      }
    }
    base = face_under(ends, part, parts)
  }
  guard base is Some(on) else {
    if ring is [{ part, at: Some(q), .. }, ..] {
      let mut gap = @double.infinity
      for i, body in parts {
        if i != part {
          gap = gap.min(body.distance(q, NEIGHBOUR_REACH))
        }
      }
      if gap <= NEIGHBOUR_REACH {
        refuse(
          "the parts are \{fixed(gap, 1)} mm apart; a stud weld allows at most \{fixed(BELOW_REACH, 1)} mm (the stud's foot stands on the part's face: no standard bridges a gap under it)",
        )
      }
    }
    picks_refused(
      "a stud weld needs the face it stands on in `point` or `area`",
    )
  }
  let plate = parts[on.part]
  match ring {
    [r] if r.edge => {
      guard parts[r.part].brep.edges[r.index].curve is Circle(frame~, radius~) else {
        refuse(
          "the picked edge is not the round foot of a stud: pick its foot edge or its round side",
        )
      }
      let axis = cross(frame.x_axis, frame.y_axis)
      stud_on_face(s, plate, on.index, frame.origin, axis, 2.0 * radius)
    }
    [r] => {
      let (foot, axis, d) = stud_foot(parts[r.part], r.index, plate, on.index)
      stud_on_face(s, plate, on.index, foot, axis, d)
    }
    [] => {
      let at = picked_at(on)
      let d = size_named(s, "d")
      let axis = if plate.flat(on.index) {
        plate.normal(on.index, at)
      } else {
        vec3(0.0, 0.0, 1.0)
      }
      stud_on_face(s, plate, on.index, at, axis, d)
    }
    _ => picks_refused("a stud weld takes one pick of its stud in `ring`")
  }
}
