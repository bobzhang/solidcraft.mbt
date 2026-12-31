// New in this port, not ported: the corner where two rounds of a rim meet over the edge between
// two walls, when one of the walls is drafted. Its round is rolled again and touches it at another
// height than the round beside touches the other wall, so the corner of four faces becomes two,
// with an edge between them on one of the walls. The original takes the rounds off, drafts the
// walls and puts the rounds back (`move_draft_onto` in solidcore's offset_faces.rs).

///|
/// Splits those corners, both parts still in one place, and says whether there were any; and gives
/// the pairs of a round and the wall across such a corner, split or not, which only meet there.
fn Model::split_mitres(
  self : Model,
  movers : Map[Int32, Mover],
) -> (Bool, Array[(Int32, Int32)]) raise FacesError {
  let small = 1.0e-7 * fmax(self.size, 1.0)
  let place = (f : Int32) => {
    match movers.get(f) {
      Some(m) => (m.sup)(1.0)
      None => Some(self.face(f).sup)
    }
  }
  let mut split = false
  let across = []
  let mitred : Array[(Int32, Int32)] = []
  for v in 0..<self.vertices.length() {
    let users = self.users()
    let here : Array[Int32] = []
    for k, e in self.edges {
      if !at(users, k).is_empty() && (e.ends.0 == v || e.ends.1 == v) {
        here.push(k)
      }
    }
    guard here.length() == 4 && here.iter().all(k => users[k].length() == 2) else {
      continue
    }
    // the edge between the walls, from each wall the one to its round, and that between the rounds
    let flat = (f : Int32) => self.faces[f] is Some({ sup: Plane(_, _), .. })
    let round = (f : Int32) => self.faces[f] is Some({ sup: Cyl(_, _, _), .. })
    guard here.filter(k => users[k].iter().all(flat)) is [post] &&
      here.filter(k => users[k].iter().all(round)) is [mitre] &&
      users[post] is [x, y] else {
      continue
    }
    let rolled = (wall : Int32) => {
      let mut found : (Int32, Int32)? = None
      for k in here {
        if k != post && k != mitre && users[k].contains(wall) {
          let g = if users[k][0] == wall { users[k][1] } else { users[k][0] }
          found = Some((k, g))
        }
      }
      found
    }
    guard rolled(x) is Some((ex, gx)) &&
      rolled(y) is Some((ey, gy)) &&
      gx != gy &&
      round(gx) &&
      round(gy) &&
      users[mitre].contains(gx) &&
      users[mitre].contains(gy) &&
      (movers.contains(gx) || movers.contains(gy)) &&
      self.smooth(ex, x, gx) &&
      self.smooth(ey, y, gy) else {
      continue
    }
    across.push((gx, y))
    across.push((gy, x))
    mitred.push((gx, gy))
    guard place(x) is Some(sx) &&
      place(y) is Some(sy) &&
      place(gx) is Some(cx) &&
      place(gy) is Some(cy) &&
      touching(sx, cx) is Some((ax, bx)) &&
      touching(sy, cy) is Some((ay, by)) else {
      continue
    }
    let from = self.point(v)
    // where the first wall's line with its round comes to end on the other wall
    guard meeting([ax, bx, sy], from, self.size) is Some(p) &&
      meeting([ay, by, sx], from, self.size) is Some(q) else {
      continue
    }
    let e = self.edge(post)
    let low = self.point(if e.ends.0 == v { e.ends.1 } else { e.ends.0 })
    let way = unit_or(low - from)
    let gap = (p - q).dot(way)
    if gap.abs() <= small {
      continue
    }
    // the lower of the two rounds runs out onto the other's wall
    let (own, rest, g, wall) = if gap > 0.0 {
      (ex, ey, gx, y)
    } else {
      (ey, ex, gy, x)
    }
    let w = self.add_vertex(from)
    self.end_at(rest, v, w)
    self.end_at(mitre, v, w)
    let new = self.add_edge(line_path(from, from - way.scale(gap.abs())), v, w)
    self.put_between(g, own, mitre, new)
    self.put_between(wall, post, rest, new)
    split = true
  }
  if between_two(mitred, movers) {
    raise Unsupported("drafted walls at both ends of a round that stays")
  }
  (split, across)
}

///|
/// Whether a round that stays is mitred at its two ends with rounds that move and aren't joined to
/// each other by others that move. The app refuses all of these (packs 454200 and 454600): "the
/// drafted faces could not be moved with their blends taken off".
fn between_two(
  mitred : Array[(Int32, Int32)],
  movers : Map[Int32, Mover],
) -> Bool {
  let beside = (g : Int32) => {
    let out : Array[Int32] = []
    for m in mitred {
      if m.0 == g && movers.contains(m.1) {
        out.push(m.1)
      } else if m.1 == g && movers.contains(m.0) {
        out.push(m.0)
      }
    }
    out
  }
  for m in mitred {
    for g in [m.0, m.1] {
      if movers.contains(g) {
        continue
      }
      let ends = beside(g)
      guard ends is [first, ..] else { continue }
      let joined = [first]
      for i = 0; i < joined.length(); i = i + 1 {
        for h in beside(joined[i]) {
          if !joined.contains(h) {
            joined.push(h)
          }
        }
      }
      if !ends.iter().all(h => joined.contains(h)) {
        return true
      }
    }
  }
  false
}
