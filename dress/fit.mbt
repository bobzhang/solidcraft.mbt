// The step of the search is `fit_step` of solidcore-blend's blend/fit_search.rs. The search
// itself is new in this port, not ported: where every size under a limit builds, as here, the
// original's ends on the size that bisection finds, and this is that bisection. The warning is
// that of crates/doc/src/eval.rs.

///|
/// Three significant digits of `size`.
fn fit_step(size : Double) -> Double {
  @det.powf(10.0, @det.log10(size).floor() - 3.0)
}

///|
/// The least radius that leaves nothing of a face between the rounds of `edges`, and whether the
/// rounds may be that large: a polygon rounded all round comes to a point or a ridge, which the
/// original doesn't build; two rounds that meet along the middle of a face, the faces beyond it
/// parallel, are one full round. None where no face limits them so.
fn room_between(
  draft : Draft,
  edges : Array[(Int32, Int32)],
) -> (Double, Bool)? raise DressError {
  let strips : Array[Strip] = []
  for e in edges {
    let s = strip_of(draft, e.0, e.1, Round(1.0), None)
    if s.concave || s.arc is Some(_) || s.bent is Some(_) {
      return None
    }
    strips.push(s)
  }
  let picked = strips.map(s => s.edge)
  let mut found : (Double, Bool)? = None
  let least = (r : Double, closed : Bool) => {
    match found {
      Some((q, both)) if (q - r).abs() <= 1.0e-7 =>
        found = Some((fmin(q, r), both && closed))
      Some((q, _)) if q < r => ()
      _ => found = Some((r, closed))
    }
  }
  for i, a in strips {
    for j in (i + 1)..<strips.length() {
      let b = at(strips, j)
      if a.d.cross(b.d).len() > 1.0e-9 {
        continue
      }
      for face in [a.faces.0, a.faces.1] {
        if face != b.faces.0 && face != b.faces.1 {
          continue
        }
        let out = (s : Strip) => {
          if s.faces.0 == face {
            s.normals.1
          } else {
            s.normals.0
          }
        }
        let gap = line_distance(a.start, a.d, b.start, b.d)
        if out(a).cross(out(b)).len() <= 1.0e-9 && gap > 1.0e-6 {
          least(gap / (a.reach() + b.reach()), true)
        }
      }
    }
  }
  for face, f in draft.faces {
    if f.loops.length() != 1 || !f.all_picked(picked) {
      continue
    }
    // half planes that close in as the radius grows: where the last three meet
    let sides : Array[(@values.Vec3, @values.Vec3, Double)] = []
    for s in strips {
      if s.faces.0 == face {
        sides.push((s.start, s.into.0, s.reach()))
      } else if s.faces.1 == face {
        sides.push((s.start, s.into.1, s.reach()))
      }
    }
    let n = sides.length()
    let mut top = 0.0
    let (_, normal) = draft.flat_face(face)
    let x = at(sides, 0).1
    let y = normal.cross(x)
    let row = (k : Int32) => {
      let (p, m, w) = sides[k]
      (v3(m.dot(x), m.dot(y), -w), p.dot(m))
    }
    for i in 0..<n {
      for j in (i + 1)..<n {
        for k in (j + 1)..<n {
          let (a, p) = row(i)
          let (b, q) = row(j)
          let (c, r) = row(k)
          let det = a.dot(b.cross(c))
          if det.abs() <= 1.0e-9 {
            continue
          }
          let at_ = (b.cross(c).scale(p) +
          c.cross(a).scale(q) +
          a.cross(b).scale(r)).scale(1.0 / det)
          let mut inside = true
          for l in 0..<n {
            let (m, o) = row(l)
            inside = inside && m.dot(at_) >= o - 1.0e-7
          }
          if inside {
            top = fmax(top, at_.z)
          }
        }
      }
    }
    if top > 1.0e-6 {
      least(top, false)
    }
  }
  found
}

///|
/// Whether every two of the edges touch a face or a vertex in common, directly or through
/// others of them: only then have all one radius.
fn Draft::one_group(
  self : Draft,
  edges : Array[(Int32, Int32)],
) -> Bool raise DressError {
  let sets : Array[((Int32, Int32), (Int32, Int32))] = []
  for e in edges {
    sets.push((self.edge_faces(e.1), at(self.edges, e.1).ends))
  }
  let share = (a : (Int32, Int32), b : (Int32, Int32)) => {
    a.0 == b.0 || a.0 == b.1 || a.1 == b.0 || a.1 == b.1
  }
  let reached = [0]
  let mut next = 0
  while reached.get(next) is Some(i) {
    next += 1
    for j, b in sets {
      let a = at(sets, i)
      if !reached.contains(j) && (share(a.0, b.0) || share(a.1, b.1)) {
        reached.push(j)
      }
    }
  }
  reached.length() == edges.length()
}

///|
/// `fillet`, and where `radius` doesn't fit, the largest radius that does, to three significant
/// digits of the one asked for, with the original's warning (`fit: "reduce"`). Two reasons not
/// to fit are known: a hole or a cavity behind the faces, for a round of one edge, and rounds
/// that leave nothing of a face between them (`room_between`). Where a round is refused for
/// another, the original may build it larger than this package can, and nothing is guessed.
pub fn fillet_to_fit(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  fitted_round(body, picks, radius, face_names~, allow_nearest~, tangent_chain~).0
}

///|
/// `fillet_to_fit`, with the radius it took.
fn fitted_round(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> (Dressed, Double) raise DressError {
  // None: no room
  let made = (r : Double) => {
    Some(fillet(body, picks, r, face_names~, allow_nearest~, tangent_chain~)) catch {
      NotCovered(why) if why.contains(HIDDEN) => None
      e => raise e
    }
  }
  let step = fit_step(radius)
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(draft, picks, face_names, allow_nearest)
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  let room = if draft.one_group(edges) {
    let flat = room_between(draft, edges) catch { _ => None }
    match flat {
      Some(_) => flat
      None => draft.room_around(edges) catch { _ => None }
    }
  } else {
    None
  }
  let limit = match room {
    Some((room, true)) if radius > room + 1.0e-7 =>
      (room / step * (1.0 + 1.0e-9)).floor() * step
    // a strip no wider than the edges' tolerance is none
    Some((room, false)) if radius > room - 2.0e-5 =>
      (room / step * (1.0 - 1.0e-9)).floor() * step
    _ => radius
  }
  guard limit > 0.0 else {
    raise NotCovered("a radius to be reduced to next to nothing")
  }
  let whole = made(limit)
  let noted = (d : Dressed, size : Double) => {
    let note = "the radius is reduced to \{shown_mm(size)} mm, the largest that fits these edges"
    let warning = if d.warning == "" { note } else { d.warning + "; " + note }
    ({ ..d, warning, }, size)
  }
  if whole is Some(whole) {
    // Over a sliver earlier versions of the original found only a much smaller round, and a design
    // saved with that keeps it.
    let run = edges.map(e => (e.0, e.1, Cut::Round(radius)))
    let sliver = draft.sliver(run) catch { _ => None }
    if sliver is Some(s) && !whole.faces.contains(Operand(s.face)) {
      raise NotCovered(
        "a round that was made smaller to fit, whose kept size isn't read yet",
      )
    }
    return if limit < radius { noted(whole, limit) } else { (whole, radius) }
  }
  let mut high = (limit / step).ceil().to_int()
  let mut low : Int32 = 0
  let mut best : Dressed? = None
  while high - low > 1 {
    let middle = low + (high - low) / 2
    match made(middle.to_double() * step) {
      Some(d) => {
        low = middle
        best = Some(d)
      }
      None => high = middle
    }
  }
  guard best is Some(best) &&
    best.faces.iter().filter(f => f is Blend(_)).count() == 1 else {
    raise NotCovered("a radius to be reduced to fit on several edges")
  }
  // where the limit is itself one of the sizes, a blend of that size touches the hole: the
  // original takes the one below
  if made(low.to_double() * step * (1.0 + 1.0e-5)) is Some(_) {
    return noted(best, low.to_double() * step)
  }
  guard low > 1 && made((low - 1).to_double() * step) is Some(d) else {
    raise NotCovered("a radius to be reduced to next to nothing")
  }
  noted(d, (low - 1).to_double() * step)
}
