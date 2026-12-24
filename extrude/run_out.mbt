// New in this port: a leaning extrusion of straight sides whose section changes on the way
// (`extrude_tapered_between` of crates/kernel-solidcore/src/build.rs): a side runs out, a corner
// comes to another side, the section parts in two or closes before the end. The section is
// followed from one such height to the next, and each side's wall is the plane it sweeps, bounded
// by where its corners went.

///|
/// How near corners and heights are the same.
const SAME_PLACE : Double = 1.0e-8

///|
/// A side of the profile: which way is out, its line at height 0, and what it was drawn as.
priv struct Slope {
  out : Vec2
  offset : Double
  origin : FaceOrigin
}

///|
/// A stretch of side `side` in a section, from its corner with the one before it. The corner
/// stood at `place` at height `z` and moves by `pace` with the height.
priv struct Stretch {
  side : Int32
  place : Vec2
  z : Double
  pace : Vec2
}

///|
fn Stretch::at(self : Stretch, z : Double) -> Vec2 {
  {
    x: self.place.x + self.pace.x * (z - self.z),
    y: self.place.y + self.pace.y * (z - self.z),
  }
}

///|
/// The sections of a leaning body of straight sides, from height `z` on.
priv struct Rising {
  sides : Array[Slope]
  slope : Double
  mut z : Double
  mut loops : Array[Array[Stretch]]
  /// Each side's wall by the edges round it, seen from outside.
  walls : Array[Array[(Vec3, Vec3)]]
}

///|
fn dot2(a : Vec2, b : Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn gap2(a : Vec2, b : Vec2) -> Double {
  fmax((a.x - b.x).abs(), (a.y - b.y).abs())
}

///|
fn raised(p : Vec2, z : Double) -> Vec3 {
  { x: p.x, y: p.y, z, }
}

///|
/// How the corner of sides `a` and `b` moves with the height; `None` where they fold back.
fn Rising::pace(self : Rising, a : Int32, b : Int32) -> Vec2? {
  let (m, n) = (self.sides[a].out, self.sides[b].out)
  let k = 1.0 + dot2(m, n)
  guard k > 1.0e-6 else { return None }
  Some({ x: (m.x + n.x) * self.slope / k, y: (m.y + n.y) * self.slope / k, })
}

///|
/// The next height over `self.z`, at most `end`, at which a side runs out or a corner comes to
/// another side.
fn Rising::next(self : Rising, end : Double) -> Double {
  let mut best = end
  let mut found = false
  let take = (z : Double) => {
    if z > self.z + SAME_PLACE && z < best + SAME_PLACE {
      best = if found { fmin(best, z) } else { fmin(end, z) }
      found = true
    }
  }
  let corners = []
  for row in self.loops {
    for i, s in row {
      let t = row[(i + 1) % row.length()]
      corners.push((s, row[(i + row.length() - 1) % row.length()].side))
      // Along the side, how long it is and how fast that changes.
      let out = self.sides[s.side].out
      let along : Vec2 = { x: -out.y, y: out.x, }
      let (p, q) = (s.at(self.z), t.at(self.z))
      let long = dot2(along, { x: q.x - p.x, y: q.y - p.y, })
      let rate = dot2(along, { x: t.pace.x - s.pace.x, y: t.pace.y - s.pace.y, })
      if rate < 0.0 {
        take(self.z - long / rate)
      }
    }
  }
  for c in corners {
    let (corner, before) = c
    for row in self.loops {
      for i, s in row {
        if s.side == corner.side || s.side == before {
          continue
        }
        let side = self.sides[s.side]
        let p = corner.at(self.z)
        let off = dot2(side.out, p) - side.offset - self.slope * self.z
        let rate = dot2(side.out, corner.pace) - self.slope
        if off.abs() < SAME_PLACE || rate == 0.0 {
          continue
        }
        let z = self.z - off / rate
        guard z > self.z + SAME_PLACE && z < end + SAME_PLACE else { continue }
        let at = corner.at(z)
        let (a, b) = (s.at(z), row[(i + 1) % row.length()].at(z))
        let along : Vec2 = { x: -side.out.y, y: side.out.x, }
        let t = dot2(along, { x: at.x - a.x, y: at.y - a.y, })
        let l = dot2(along, { x: b.x - a.x, y: b.y - a.y, })
        if t > -SAME_PLACE && t < l + SAME_PLACE {
          take(z)
        }
      }
    }
  }
  best
}

///|
/// A piece of a side's line in a section where things meet, between two of its places.
priv struct Link {
  side : Int32
  from : Int32
  to : Int32
  mut used : Bool
}

///|
/// Takes the sections up to height `z`, and past what happens there: sides without length go,
/// sides that lie on one another go, and the loops run on through the rest. `None` where that
/// can't be told.
fn Rising::climb(self : Rising, z : Double) -> Unit? {
  // The places where corners now stand.
  let places : Array[Vec2] = []
  let place_of = (p : Vec2) => {
    for i, q in places {
      if gap2(p, q) < SAME_PLACE * 4.0 {
        return i
      }
    }
    places.push(p)
    places.length() - 1
  }
  let rows = self.loops.map(row => row.map(s => place_of(s.at(z))))
  // Each side cut at the places it runs through.
  let links : Array[Link] = []
  for r, row in self.loops {
    for i, s in row {
      let (from, to) = (rows[r][i], rows[r][(i + 1) % row.length()])
      if from == to {
        continue
      }
      let side = self.sides[s.side]
      let along : Vec2 = { x: -side.out.y, y: side.out.x, }
      let (a, b) = (dot2(along, places[from]), dot2(along, places[to]))
      guard b > a else { return None }
      let on = [(a, from), (b, to)]
      for k, p in places {
        if k == from || k == to {
          continue
        }
        let t = dot2(along, p)
        if (dot2(side.out, p) - side.offset - self.slope * z).abs() <
          SAME_PLACE * 4.0 &&
          t > a &&
          t < b {
          on.push((t, k))
        }
      }
      on.sort_by((x, y) => x.0.compare(y.0))
      for k in 1..<on.length() {
        links.push({
          side: s.side,
          from: on[k - 1].1,
          to: on[k].1,
          used: false,
        })
      }
    }
  }
  // What lies on one another, one there and one back, closes there.
  for i, a in links {
    if a.used {
      continue
    }
    for j in (i + 1)..<links.length() {
      let b = links[j]
      if !b.used && a.from == b.to && a.to == b.from {
        a.used = true
        b.used = true
        for one in [a, b] {
          self.walls[one.side].push(
            (raised(places[one.to], z), raised(places[one.from], z)),
          )
        }
        break
      }
    }
  }
  let left = links.filter(l => !l.used)
  // At each place, which stretch follows which: round the material where it draws in, round
  // what is empty where it spreads.
  let heading = (l : Link, back : Bool) => {
    let (p, q) = (places[l.from], places[l.to])
    if back {
      @det.atan2(p.y - q.y, p.x - q.x)
    } else {
      @det.atan2(q.y - p.y, q.x - p.x)
    }
  }
  let clockwise = self.slope < 0.0
  let follows = Array::make(left.length(), -1)
  let taken = Array::make(left.length(), false)
  for i, l in left {
    let r = heading(l, true)
    let mut best = @double.infinity
    for j, m in left {
      if m.from != l.to {
        continue
      }
      let turn = if clockwise {
        r - heading(m, false)
      } else {
        heading(m, false) - r
      }
      let turn = turn - (turn / (2.0 * PI)).floor() * (2.0 * PI)
      guard turn > 1.0e-9 && turn < 2.0 * PI - 1.0e-9 else { return None }
      if turn < best {
        best = turn
        follows[i] = j
      }
    }
    guard follows[i] >= 0 && !taken[follows[i]] else { return None }
    taken[follows[i]] = true
  }
  let loops : Array[Array[Stretch]] = []
  // The corners that go on as they were: the two sides, where, and since when.
  let goes_on : Array[(Int32, Stretch)] = []
  let ended : Array[(Int32, Stretch, Int32)] = []
  for r, row in self.loops {
    for i, s in row {
      let before = row[(i + row.length() - 1) % row.length()].side
      ended.push((before, s, rows[r][i]))
    }
  }
  let mut loose = left.length()
  for start in left {
    if start.used {
      continue
    }
    let chain = []
    let mut at = start
    while !at.used {
      at.used = true
      chain.push(at)
      loose -= 1
      guard left.search_by(l => physical_equal(l, at)) is Some(k) else {
        return None
      }
      at = left[follows[k]]
    }
    guard physical_equal(at, start) else { return None }
    // Pieces of one side that run on are one stretch again.
    let n = chain.length()
    guard (0)
      .until(n)
      .find_first(k => chain[k].side != chain[(k + n - 1) % n].side)
      is Some(first) else {
      return None
    }
    let row : Array[Stretch] = []
    let kept : Array[(Int32, Int32)] = []
    for k in 0..<n {
      let l = chain[(first + k) % n]
      let before = chain[(first + k + n - 1) % n].side
      if l.side == before {
        continue
      }
      kept.push((before, l.from))
      let mut same : Stretch? = None
      for e in ended {
        if e.0 == before && e.1.side == l.side && e.2 == l.from {
          same = Some(e.1)
        }
      }
      guard self.pace(before, l.side) is Some(pace) else { return None }
      row.push(
        match same {
          Some(s) => {
            goes_on.push((before, s))
            s
          }
          None => { side: l.side, place: places[l.from], z, pace, }
        },
      )
    }
    guard row.length() > 2 else { return None }
    loops.push(row)
  }
  guard loose == 0 else { return None }
  // A corner that others come to stops there, though its two sides go on.
  let busy = Array::make(places.length(), 0)
  for e in ended {
    busy[e.2] += 1
  }
  for row in loops {
    for i, s in row {
      if s.z != z && busy[place_of(s.at(z))] > 1 {
        row[i] = { ..s, place: s.at(z), z, }
      }
    }
  }
  for e in ended {
    let (before, s, _) = e
    if loops.any(row => row.any(t => physical_equal(t, s))) {
      continue
    }
    self.closed(before, s, z)
  }
  self.loops = loops
  self.z = z
  Some(())
}

///|
/// The corner `s` with the side `before` it ends at height `z`: an edge of both walls.
fn Rising::closed(
  self : Rising,
  before : Int32,
  s : Stretch,
  z : Double,
) -> Unit {
  let (low, high) = (raised(s.place, s.z), raised(s.at(z), z))
  if distance(low, high) < SAME_PLACE * 4.0 {
    return
  }
  // Seen from outside the side before ends here and goes up; the side itself comes down.
  self.walls[before].push((low, high))
  self.walls[s.side].push((high, low))
}

///|
/// The loops the edges make, each end the next one's start. `None` where they don't close or
/// more than one goes on from a place.
fn chained(edges : Array[(Vec3, Vec3)]) -> Array[Array[Vec3]]? {
  let used = Array::make(edges.length(), false)
  let out = []
  for i, first in edges {
    if used[i] {
      continue
    }
    used[i] = true
    let row = [first.0]
    let mut at = first.1
    while distance(at, first.0) > SAME_PLACE * 8.0 {
      row.push(at)
      let mut next = -1
      for j, e in edges {
        if !used[j] && distance(e.0, at) <= SAME_PLACE * 8.0 {
          guard next < 0 else { return None }
          next = j
        }
      }
      guard next >= 0 else { return None }
      used[next] = true
      at = edges[next].1
    }
    guard row.length() > 2 else { return None }
    out.push(row)
  }
  Some(out)
}

///|
fn area2(row : Array[Vec2]) -> Double {
  let mut a = 0.0
  for i, p in row {
    let q = row[(i + 1) % row.length()]
    a += p.x * q.y - p.y * q.x
  }
  a / 2.0
}

///|
fn inside2(p : Vec2, row : Array[Vec2]) -> Bool {
  let mut odd = false
  for i, a in row {
    let b = row[(i + 1) % row.length()]
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) {
      odd = !odd
    }
  }
  odd
}

///|
/// The straight-sided section `outline` (counter-clockwise, drawn at height 0) leant by `slope`
/// from `start` to `end`, whatever becomes of its sides. `None` where it can't be followed.
fn run_out(
  outline : Array[(Vec2, FaceOrigin)],
  start : Double,
  end : Double,
  slope : Double,
) -> Extruded? {
  let n = outline.length()
  let sides = outline.mapi((i, o) => {
    let q = outline[(i + 1) % n].0
    let (dx, dy) = (q.x - o.0.x, q.y - o.0.y)
    let l = (dx * dx + dy * dy).sqrt()
    let out : Vec2 = { x: dy / l, y: -dx / l, }
    { out, offset: dot2(out, o.0), origin: o.1, }
  })
  // From the end nearer the drawn section, where all its sides are still there.
  let down = end.abs() < start.abs()
  let (from, to, slope) = if down {
    (-end, -start, -slope)
  } else {
    (start, end, slope)
  }
  let body : Rising = {
    sides,
    slope,
    z: from,
    loops: [],
    walls: sides.map(_ => []),
  }
  let row = []
  for i, o in outline {
    guard body.pace((i + n - 1) % n, i) is Some(pace) else { return None }
    let drawn : Stretch = { side: i, place: o.0, z: 0.0, pace, }
    row.push({ ..drawn, place: drawn.at(from), z: from, })
  }
  let base = row.map(s => s.place)
  for i, p in base {
    let q = base[(i + 1) % n]
    let out = sides[i].out
    guard dot2({ x: -out.y, y: out.x, }, { x: q.x - p.x, y: q.y - p.y, }) >
      LEAST_SIDE else {
      return None
    }
  }
  guard !sides_meet([base]) else { return None }
  body.loops = [row]
  let levels = [base]
  for i, p in base {
    body.walls[i].push((raised(p, from), raised(base[(i + 1) % n], from)))
  }
  for _ in 0..<(8 * n + 8) {
    let z = body.next(to)
    if z < to - SAME_PLACE {
      guard body.climb(z) is Some(_) else { return None }
      if body.loops.is_empty() {
        break
      }
      continue
    }
    // What happens at the very end still does.
    guard body.climb(to) is Some(_) else { return None }
    break
  }
  guard body.loops.is_empty() || body.z == to else { return None }
  let tops = []
  for row in body.loops {
    for i, s in row {
      let next = row[(i + 1) % row.length()]
      body.closed(row[(i + row.length() - 1) % row.length()].side, s, to)
      body.walls[s.side].push((raised(next.at(to), to), raised(s.at(to), to)))
    }
    tops.push(row.map(s => s.at(to)))
  }
  let faces : Array[(FaceOrigin, Array[Array[Vec3]])] = []
  faces.push(
    (
      if down {
        EndCap
      } else {
        StartCap
      },
      [levels[0].rev().map(p => raised(p, from))],
    ),
  )
  for k, edges in body.walls {
    guard chained(edges) is Some(rows) else { return None }
    for row in rows {
      faces.push((sides[k].origin, [row]))
    }
  }
  for i, top in tops {
    if area2(top) <= 0.0 {
      continue
    }
    let loops = [top.map(p => raised(p, to))]
    for j, hole in tops {
      if i != j && area2(hole) < 0.0 && inside2(hole[0], top) {
        // The smallest outline round it has it.
        let owner = tops.filter(o => area2(o) > 0.0 && inside2(hole[0], o))
        if owner.all(o => area2(o) >= area2(top)) {
          loops.push(hole.map(p => raised(p, to)))
        }
      }
    }
    faces.push((if down { StartCap } else { EndCap }, loops))
  }
  let faces = if down {
    // It was followed upside down.
    faces.map(f => {
      (
        f.0,
        f.1.map(row => row.rev().map(p => ({ x: p.x, y: p.y, z: -p.z, } : Vec3))),
      )
    })
  } else {
    faces
  }
  flat_solid(faces)
}

///|
/// The closed solid of flat faces, each by its loops, the outer one first and counter-clockwise
/// seen from outside.
fn flat_solid(faces : Array[(FaceOrigin, Array[Array[Vec3]])]) -> Extruded? {
  let work = Work::new()
  for item in faces {
    let (origin, loops) = item
    let rows : Array[Array[EdgeCurve]] = []
    for polygon in loops {
      let row : Array[EdgeCurve] = []
      for i, start in polygon {
        guard LineCurve::segment(start, polygon[(i + 1) % polygon.length()])
          is Some(line) else {
          return None
        }
        row.push(Straight(line))
      }
      rows.push(row)
    }
    guard cap_plane(rows) is Some(flat) else { return None }
    let surface : FaceSurface = Flat(flat)
    work.add_face(
      origin,
      surface,
      true,
      rows.map(row => row.map(c => (c, true, surface.drop_curve(c)))),
      true,
    )
  }
  work.glue_vertices()
  guard work.glue_edges() is Some(start) &&
    work.edges.all(e => !e.alive || e.uses.length() == 2) else {
    return None
  }
  guard work.record(work.face_order(start)) is Some(out) &&
    out.brep.faces.length() == faces.length() else {
    return None
  }
  Some(out)
}
