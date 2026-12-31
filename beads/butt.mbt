// A butt weld between two flat plates that run straight along their joint.

///|
/// How far from flat a smooth join may be: the cosine of about 1°.
const SMOOTH_JOIN = 0.9998

///|
/// How high a bead's face stands where the weld doesn't say.
const FACE_HEIGHT = 1.0

///|
/// How far below the plates a melt-through root stands; a backing run twice that.
const ROOT_BEAD = 1.0

///|
fn build_butt(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  if s.groove.has_prefix("flare") {
    uncovered("a weld in a flare groove")
  }
  if s.extent is Some(_) || s.spans is Some(_) || s.stretch is Some(_) {
    uncovered("a butt weld along a part of its joint")
  }
  if s.add_fillet {
    uncovered("a butt weld with a fillet over it")
  }
  if s.root.has_prefix("backing_") && s.root != "backing_run" {
    uncovered("a butt weld on a backing strip")
  }
  if s.picks.get("backing") is Some([_, ..]) {
    uncovered("a butt weld on a backing strip")
  }
  let made = if s.both_sides {
    let through = if s.penetration != "partial" {
      Some(butt_from(s, parts, false, true)) catch {
        Refused(_) | TooLarge(..) => None
        e => raise e
      }
    } else {
      None
    }
    match through {
      Some(made) => made
      None => {
        let made = butt_from(s, parts, false, false)
        add_other_side(made, () => butt_from(s, parts, true, false), true)
        made
      }
    }
  } else {
    butt_from(s, parts, s.side == "other", false)
  }
  if bead_run(made.beads) is Some(length) {
    made.notices.push(PathLength(length))
  }
  made
}

///|
/// How long beads are along their longest straight edge. `None` where another long edge runs
/// another way.
fn bead_run(beads : Array[Part]) -> Double? raise Refusal {
  let straight : Array[(Vec3, Vec3, Double)] = []
  let points = []
  for bead in beads {
    for e in bead.edges() {
      if e.1 is [a, .., b] {
        let long = length(b - a)
        let off = p => length(p - on_segment(p, a, b))
        if long > 1.0e-6 && e.1.all(p => off(p) <= 1.0e-6 * long.max(1.0)) {
          straight.push((a, b, long))
        }
      }
      points.append(e.1)
    }
  }
  let mut best = -1
  for i, one in straight {
    if best < 0 || one.2 >= straight[best].2 {
      best = i
    }
  }
  if best < 0 {
    return None
  }
  let (a, b, longest) = straight[best]
  guard unit(b - a) is Some(way) else { return None }
  for one in straight {
    if one.2 > 0.5 * longest &&
      !(unit(one.1 - one.0) is Some(u) && dot(u, way).abs() > 1.0 - 1.0e-9) {
      return None
    }
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for p in points {
    lo = lo.min(dot(p - a, way))
    hi = hi.max(dot(p - a, way))
  }
  Some(hi - lo)
}

///|
fn groove_called(groove : String) -> String {
  match groove {
    "square" => "a square butt weld"
    "v" => "a single-V butt weld"
    "bevel" => "a single-bevel butt weld"
    "u" => "a single-U butt weld"
    "j" => "a single-J butt weld"
    "y" => "a single-V butt weld with a broad root face"
    "hy" => "a single-bevel butt weld with a broad root face"
    "x" => "a double-V butt weld"
    "k" => "a double-bevel butt weld"
    "uu" => "a double-U butt weld"
    "jj" => "a double-J butt weld"
    _ => "this butt weld"
  }
}

///|
/// The widest gap at the root of a groove between plates this thick, and who says so.
fn root_limit(s : @weld.Settings, thickness : Double?) -> (Double, String) {
  let (most, source) = groove_limit(s.groove, s.both_sides, thickness)
  if s.penetration == "partial" && most < 5.0 {
    (
      5.0, "AWS D1.1:2000 5.22.2, partial joint penetration groove weld assembly",
    )
  } else {
    (most, source)
  }
}

///|
fn groove_limit(
  groove : String,
  both_sides : Bool,
  thickness : Double?,
) -> (Double, String) {
  let up_to = (t : Double) => {
    thickness is None || (thickness is Some(th) && th <= t)
  }
  if both_sides || ["x", "k", "uu", "jj"].contains(groove) {
    return match groove {
      "square" =>
        if up_to(10.0) {
          (5.0, "AWS D1.1:2000 Figure 3.4, B-L1b-GF (R = 0 to 3, as fit-up +2)")
        } else if up_to(16.0) {
          (2.0, "AWS D1.1:2000 Figure 3.4, B-L1a-S (R = 0, as fit-up +2)")
        } else {
          (
            0.0, "ISO 9692-1:2004, Table 2, ref. 2.1; AWS D1.1:2000 Figure 3.4 (none over 16 mm thick)",
          )
        }
      "v" | "y" =>
        (5.0, "AWS D1.1:2000 Figure 3.4, B-U2(-GF) (R = 0 to 3, as fit-up +2)")
      "u" => (5.0, "AWS D1.1:2000 Figure 3.4, B-U6 (R = 0 to 3, as fit-up +2)")
      "j" => (6.0, "AWS D1.1:2000 Figure 3.4, B-U8-S (R = 0, as fit-up +6)")
      "x" => (5.0, "AWS D1.1:2000 Figure 3.4, B-U3b (R = 0 to 3, as fit-up +2)")
      "k" => (5.0, "AWS D1.1:2000 Figure 3.4, B-U5a (R = 0 to 3, as fit-up +2)")
      "uu" => (5.0, "AWS D1.1:2000 Figure 3.4, B-U7 (R = 0 to 3, as fit-up +2)")
      "jj" => (5.0, "AWS D1.1:2000 Figure 3.4, B-U9 (R = 0 to 3, as fit-up +2)")
      _ => (6.0, "AWS D1.1:2000 Figure 3.4, B-U4b-S (R = 0, as fit-up +6)")
    }
  }
  match groove {
    "square" =>
      match thickness {
        Some(t) if t <= 3.0 =>
          (t, "ISO 9692-1:2004, Table 1, ref. 1.2.1 (b ≈ t)")
        Some(t) if t > 8.0 =>
          (1.0, "ISO 9692-1:2004, Table 1, ref. 1.2.2 (over 8 mm thick)")
        _ => (8.0, "ISO 9692-1:2004, Table 1, ref. 1.2.2")
      }
    "v" => (4.0, "ISO 9692-1:2004, Table 1, ref. 1.3")
    "y" => (4.0, "ISO 9692-1:2004, Table 1, ref. 1.5")
    "u" => (4.0, "ISO 9692-1:2004, Table 1, ref. 1.8")
    "j" => (4.0, "ISO 9692-1:2004, Table 1, ref. 1.11")
    _ => (4.0, "ISO 9692-1:2004, Table 1, ref. 1.9")
  }
}

///|
/// The plate across the gap where the picks name one part only: the nearest of those the picked
/// face looks at, else the nearest.
fn plate_across(
  groove : Array[Picked],
  first : Int32,
  parts : Array[Part],
) -> Picked? raise Refusal {
  guard first_point(groove) is Some(q) else { return None }
  let looked = match groove.iter().find_first(p => !p.edge && p.at is Some(_)) {
    Some({ part, index, at: Some(at), .. }) => parts[part].on(index, at, 0.1)
    _ => None
  }
  let mut best : (Bool, Double, Int32)? = None
  for i, part in parts {
    if i == first {
      continue
    }
    let d = part.distance(q, GROOVE_REACH)
    if d > GROOVE_REACH {
      continue
    }
    let mut facing = false
    if looked is Some((v, n)) {
      let far = part.distance(v, 1.0e9)
      if far > TOUCH &&
        part.face_within(v, far + 0.01) is Some(f) &&
        part.on(f, v, far + 0.01) is Some((w, _)) &&
        unit(w - v) is Some(way) {
        facing = dot(n, way) > 0.05
      }
    }
    let better = match best {
      None => true
      Some((had, least, _)) => if facing == had { d < least } else { facing }
    }
    if better {
      best = Some((facing, d, i))
    }
  }
  guard best is Some((_, _, part)) &&
    parts[part].face_within(q, GROOVE_REACH) is Some(index) else {
    return None
  }
  Some({ part, index, at: None, edge: false, })
}

///|
fn mean_distance(other : Part, points : Array[Vec3]) -> Double raise Refusal {
  if points.is_empty() {
    return @double.infinity
  }
  let mut sum = 0.0
  for p in points {
    sum += other.distance(p, 1.0e9)
  }
  sum / points.length().to_double()
}

///|
fn Part::beside(self : Part, face : Int32) -> Array[Int32] raise Refusal {
  let out = []
  for e in self.edges() {
    if e.0.contains(face) {
      for g in e.0 {
        if g != face && !out.contains(g) {
          out.push(g)
        }
      }
    }
  }
  out
}

///|
/// A plate's outer face and groove faces as its picks say. `outer`: the face picked for the arrow
/// side, if one is.
fn plate_picked(
  body : Part,
  picks : Array[Picked],
  outer : Int32?,
  other : Part,
  other_side : Bool,
) -> GrooveSide raise Refusal {
  let edges = body.edges()
  let faces : Array[Int32] = []
  for p in picks {
    for f in (if p.edge { edges[p.index].0 } else { [p.index] }) {
      if !(outer is Some(o) && o == f) && !faces.contains(f) {
        faces.push(f)
      }
    }
  }
  if outer is Some(outer) {
    return { outer, faces, }
  }
  if faces.is_empty() {
    picks_refused("a butt weld needs a face or an edge picked on each plate")
  }
  let points = (f : Int32) => {
    let out = []
    for e in edges {
      if e.0.contains(f) {
        out.append(sampled(e.1))
      }
    }
    out
  }
  // the other plate stands on the one face picked
  if faces is [f] && body.two_largest().contains(f) {
    let over = []
    for e in other.edges() {
      for v in sampled(e.1) {
        if body.on(f, v, 20.0 + TOUCH) is Some((w, n)) {
          let off = dot(v - w, n)
          let aside = length(v - w - n.scale(off))
          if off > -TOUCH && aside < TOUCH {
            over.push((off, w, n))
          }
        }
      }
    }
    let lowest = over.fold(init=@double.infinity, (a, t) => a.min(t.0))
    for t in over {
      if t.0 < lowest + TOUCH {
        let p = t.1 + t.2.scale(t.0 + 1.0)
        if other.distance(p, 1.0) < 0.5 {
          uncovered("a butt weld of a T joint")
        }
      }
    }
  }
  let far = (f : Int32) => mean_distance(other, points(f))
  let shared_far = (f : Int32, g : Int32) => {
    let out = []
    for e in edges {
      if e.0.contains(f) && e.0.contains(g) {
        out.append(sampled(e.1))
      }
    }
    mean_distance(other, out)
  }
  let faces_other = (f : Int32) => {
    guard mean(points(f)) is Some(o) &&
      body.on(f, o, GROOVE_REACH) is Some((v, n)) else {
      return false
    }
    (other.distance(v + n, 1.0e9) - other.distance(v - n, 1.0e9)).abs() > 0.5
  }
  let no_neighbour = "the face picked in the gap has no neighbour"
  match faces {
    [f] if faces_other(f) => {
      let mut least = @double.infinity
      let mut most = @double.neg_infinity
      let mut near = -1
      let mut distant = -1
      for g in body.beside(f) {
        let d = shared_far(f, g)
        if d == @double.infinity {
          continue
        }
        if d < least {
          least = d
          near = g
        }
        if d >= most {
          most = d
          distant = g
        }
      }
      if distant < 0 {
        picks_refused(no_neighbour)
      }
      let outer = if most - least > 0.1 {
        if other_side {
          near
        } else {
          distant
        }
      } else {
        square_side(body, f, other_side)
      }
      { outer, faces, }
    }
    [f] => {
      let mine = far(f)
      let mut nearer = false
      for g in body.beside(f) {
        nearer = nearer || far(g) < mine
      }
      if !nearer {
        return { outer: square_side(body, f, other_side), faces, }
      }
      // a side of the plate: its groove face is across the edge nearest the other one
      let mut best : (Double, Array[Int32])? = None
      for e in edges {
        if e.0.contains(f) && !e.1.is_empty() {
          let d = mean_distance(other, sampled(e.1))
          if best is None || (best is Some(b) && d < b.0) {
            best = Some((d, e.0.filter(g => g != f)))
          }
        }
      }
      match best {
        Some((_, [_, ..] as faces)) => { outer: f, faces, }
        _ =>
          picks_refused(
            "no groove face found on a plate: pick its face in the gap too",
          )
      }
    }
    _ => {
      let mut outer = faces[0]
      let mut most = @double.neg_infinity
      for f in faces {
        let d = far(f)
        if d >= most {
          most = d
          outer = f
        }
      }
      { outer, faces: faces.filter(f => f != outer), }
    }
  }
}

///|
/// The side of a plate beside its square end `f`: of its two large ones the upper, or the lower
/// for the other side.
fn square_side(
  body : Part,
  f : Int32,
  other_side : Bool,
) -> Int32 raise Refusal {
  let areas = body.areas()
  let near = body.beside(f)
  if near.is_empty() {
    picks_refused("the face picked in the gap has no neighbour")
  }
  let largest = near.fold(init=0.0, (a, g) => a.max(areas[g]))
  let normal = (g : Int32) => {
    if body.flat(g) && body.points_of(g) is [p, ..] {
      Some(body.normal(g, p))
    } else {
      None
    }
  }
  let mut large = near.filter(g => areas[g] >= 0.99 * largest)
  if large is [one] {
    let side = normal(one)
    large = near.filter(g => {
      areas[g] >= 0.99 * largest ||
      (side is Some(a) && normal(g) is Some(b) && dot(a, b).abs() > 0.999)
    })
  }
  let middles = []
  for g in large {
    let points = []
    for e in body.edges() {
      if e.0.contains(g) {
        points.append(sampled(e.1))
      }
    }
    middles.push(mean(points).unwrap_or(vec3(0.0, 0.0, 0.0)))
  }
  let ways : Array[(Vec3) -> Double] = [p => p.z, p => p.x, p => p.y]
  let mut height = ways[0]
  for way in ways {
    let lo = middles.fold(init=@double.infinity, (a, m) => a.min(way(m)))
    let hi = middles.fold(init=@double.neg_infinity, (a, m) => a.max(way(m)))
    if hi - lo > 0.1 {
      height = way
      break
    }
  }
  let mut best = 0
  for i, m in middles {
    let (a, b) = (height(m), height(middles[best]))
    if (if other_side { a < b } else { a >= b }) {
      best = i
    }
  }
  large[best]
}

///|
/// Plates that bend, slots and mitres are read otherwise: not here.
fn plain_ends(
  a : (Part, GrooveSide),
  b : (Part, GrooveSide),
  through : Bool,
) -> Unit raise Refusal {
  for one in [a, b] {
    let (body, side) = one
    for e in body.edges() {
      if e.0 is [f, g] && e.1.length() > 1 {
        for turn in [(f, g), (g, f)] {
          let (outer, round) = turn
          if outer == side.outer &&
            !side.faces.contains(round) &&
            !body.flat(round) &&
            body.beside(round).iter().any(h => side.faces.contains(h)) {
            let p = e.1[e.1.length() / 2]
            if dot(body.normal(outer, p), body.normal(round, p)) > SMOOTH_JOIN {
              uncovered("a butt weld of bent plates")
            }
          }
        }
      }
    }
    for f in side.faces {
      for k, face in body.brep.faces {
        if face.loops.length() < 2 || k == f {
          continue
        }
        let outline = body.outline(k)
        for i, one in face.loops {
          if i != outline &&
            one is Edges(edges~) &&
            edges.any(e => body.edges()[e.edge].0.contains(f)) {
            uncovered("a butt weld in a slot")
          }
        }
      }
    }
  }
  if through {
    return
  }
  if a.1.faces is [f] &&
    b.1.faces is [g] &&
    a.0.flat(f) &&
    b.0.flat(g) &&
    a.0.points_of(f) is [p, ..] &&
    b.0.points_of(g) is [q, ..] {
    let (n, m) = (a.0.normal(f, p), b.0.normal(g, q))
    let gap = dot(q - p, n)
    if dot(n, m) < -1.0 + 1.0e-6 && gap > -TOUCH && gap <= 10.0 {
      let mut sharp = false
      let mut blunt = false
      for e in a.0.edges() {
        if e.0.contains(f) &&
          e.0.iter().find_first(h => h != f) is Some(skin) &&
          !e.1.is_empty() {
          let lean = dot(a.0.normal(skin, e.1[e.1.length() / 2]), n)
          sharp = sharp || lean < -0.05
          blunt = blunt || lean > 0.05
        }
      }
      if sharp && blunt {
        uncovered("a butt weld on a mitre")
      }
    }
  }
}

///|
/// The bead from one side; `through`: from the arrow side through every groove face, closed on
/// the other side, too.
fn butt_from(
  s : @weld.Settings,
  parts : Array[Part],
  other_side : Bool,
  through : Bool,
) -> Making raise Refusal {
  let groove = picked(s, "groove", parts)
  let area = picked(s, "area", parts)
  let order : Array[Int32] = []
  for p in groove {
    if !order.contains(p.part) {
      order.push(p.part)
    }
  }
  if order is [first] {
    match plate_across(groove, first, parts) {
      Some(p) => {
        groove.push(p)
        order.push(p.part)
      }
      None => uncovered("a butt weld on a seam of one part")
    }
  }
  guard order is [a, b] else {
    picks_refused("a butt weld needs faces or edges of two plates in `groove`")
  }
  let (pa, pb) = (parts[a], parts[b])
  let thickness = match (plate_thickness(pa), plate_thickness(pb)) {
    (Some(x), Some(y)) => Some(x.min(y))
    (x, None) => x
    (None, y) => y
  }
  let limit = root_limit(s, thickness)
  let gap = distance_between(pa, pb)
  if gap < 1.0e300 && gap > limit.0 + GAP_SLACK {
    refuse(
      "the parts are \{fixed(gap, 1)} mm apart; \{groove_called(s.groove)} allows at most \{fixed(limit.0, 1)} mm (\{limit.1})",
    )
  }
  let read = if area.is_empty() {
    groove_sides(pa, pb, first_point(groove))
  } else {
    None
  }
  let of_picks = (i : Int32, body : Part, other : Part) => {
    let outer = area.filter(p => p.part == i).map(p => p.index)
    if outer.length() > 1 {
      uncovered("a butt weld with several faces on its arrow side")
    }
    plate_picked(
      body,
      groove.filter(p => p.part == i),
      outer.get(0),
      other,
      other_side,
    )
  }
  let (sa, sb) = if through {
    let whole = (sides : (GrooveSide?, GrooveSide?)) => {
      sides.0.map(arrow => {
        let faces = arrow.faces.copy()
        if sides.1 is Some(rest) {
          for f in rest.faces {
            if !faces.contains(f) {
              faces.push(f)
            }
          }
        }
        ({ outer: arrow.outer, faces, } : GrooveSide)
      })
    }
    match read {
      Some((x, y)) if whole(x) is Some(x) && whole(y) is Some(y) => (x, y)
      _ => picks_refused("this groove is not read through from side to side")
    }
  } else {
    let one = (sides : (GrooveSide?, GrooveSide?)) => {
      if other_side {
        sides.1
      } else {
        sides.0
      }
    }
    match read {
      Some((x, y)) if one(x) is Some(x) && one(y) is Some(y) => (x, y)
      Some(_) if other_side =>
        picks_refused("this groove is not open on the other side")
      _ => (of_picks(a, pa, pb), of_picks(b, pb, pa))
    }
  }
  plain_ends((pa, sa), (pb, sb), through)
  let depth = if s.penetration == "partial" {
    match s.size.get("s") {
      Some(s) => Some(s)
      None => refuse("the weld has no size s")
    }
  } else {
    None
  }
  let height = s.size.get("h").unwrap_or(FACE_HEIGHT)
  let face : @channel.Contour = if s.blend_toes {
    ConvexBlended(height~, overlap=s.overlap.unwrap_or(BLEND_OVERLAP))
  } else {
    match s.face {
      "convex" => Convex(height)
      "concave" => Concave(height)
      _ => Flat
    }
  }
  let build = fn(second_face : @channel.Contour?) -> Making raise Refusal {
    let left = { part: pa, faces: sa.faces, outer: sa.outer, called: "Left", }
    let right = { part: pb, faces: sb.faces, outer: sb.outer, called: "Right", }
    match
      fill_groove(
        left,
        right,
        { face, second_face, depth, run_out: None, },
        s.root_gap,
      ) {
      Filled(bead, notices, frame) => {
        let number = if other_side { 2 } else { 1 }
        { beads: lay_groove(s, bead, frame, number, notices), notices, }
      }
      Closed(frame~, along~, arrow~, other~, notes~) => {
        let beads = [seam_mark(frame, along, arrow)]
        if other is Some(other) {
          let mark = seam_mark(frame, along, other)
          let mut covered = false
          for i, part in parts {
            if i != a &&
              i != b &&
              boxes_cross(mark, part) &&
              combined(mark, part, Intersection) is Some(_) {
              covered = true
              break
            }
          }
          if !covered {
            beads.push(mark)
          }
        }
        if s.passes_shown {
          notes.push(PassesNotShown)
        }
        { beads, notices: notes, }
      }
    }
  }
  if through {
    return build(Some(face))
  }
  let root = if s.both_sides || depth is Some(_) {
    None
  } else {
    match s.root {
      "melt_through" => Some(ROOT_BEAD)
      "backing_run" => Some(2.0 * ROOT_BEAD)
      _ => None
    }
  }
  guard root is Some(root) else { return build(None) }
  // as high as asked, else lower until it fits
  let tried = (k : Double) => {
    Some(build(Some(Convex(root * k)))) catch {
      Refused(_) | TooLarge(..) => None
      e => raise e
    }
  }
  if tried(1.0) is Some(made) {
    return made
  }
  let plain = build(None)
  for k in [0.6, 0.35, 0.2] {
    if tried(k) is Some(made) {
      made.notices.push(RootBead(Some(root * k)))
      return made
    }
  }
  plain.notices.push(RootBead(None))
  plain
}
