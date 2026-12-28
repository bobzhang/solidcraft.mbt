// After solidcore-faceted's faceted_exchange/repair.rs (`by_nesting`): which way each closed shell
// faces. Where a shell lies is told here by the solid angle of the others at points of it, not by
// exact arithmetic: a shell that lies on another within rounding keeps the way it was given.

///|
/// The way each shell was given: more than nothing where most of its triangles, as given, run the
/// way it does now. A triangle that the repair split or moved counts by what became of it.
fn votes(
  triangles : Array[Tri],
  shell : Array[Int32],
  given : Array[Tri],
  made : Array[(Tri, Tri)],
) -> Array[Int32] {
  let present : Map[Tri, (Int32, Bool)] = Map([])
  for i, t in triangles {
    present[sorted(t)] = (shell[i], forward(t))
  }
  let into : Map[Tri, Array[(Tri, Tri)]] = Map([])
  for pair in made {
    add(into, sorted(pair.0), pair)
  }
  let votes = Array::make(triangles.length(), 0)
  for key, count in balance(given) {
    guard count != 0 else { continue }
    // The triangle as it runs round its sorted corners, then what became of it.
    let todo = [key]
    let seen : Map[(Tri, Bool), Unit] = Map([])
    let mut way : (Int32, Bool)? = None
    let mut agree = true
    while todo.pop() is Some(t) {
      let key = sorted(t)
      guard !seen.contains((key, forward(t))) else { continue }
      seen[(key, forward(t))] = ()
      if into.get(key) is Some(list) {
        for pair in list {
          todo.push(
            if forward(pair.0) == forward(t) {
              pair.1
            } else {
              turned(pair.1)
            },
          )
        }
      } else if present.get(key) is Some((of, runs)) {
        let now = (of, runs == forward(t))
        match way {
          Some(first) => agree = agree && first == now
          None => way = Some(now)
        }
      }
    }
    if agree && way is Some((of, same)) {
      votes[of] += if same { count } else { -count }
    }
  }
  votes
}

///|
/// How often some triangles go round a point: 1 inside, 0 outside, and nothing for a point on one
/// of them.
fn winding(
  points : Array[Vec3],
  triangles : Array[Tri],
  list : Array[Int32],
  q : Vec3,
) -> Double? {
  let mut angle = 0.0
  for i in list {
    let t = triangles[i]
    let (a, b, c) = (points[t.0] - q, points[t.1] - q, points[t.2] - q)
    let (la, lb, lc) = (a.len(), b.len(), c.len())
    let over = a.dot(b.cross(c))
    let size = la * lb * lc
    let under = size + a.dot(b) * lc + b.dot(c) * la + c.dot(a) * lb
    if under <= 1.0e-9 * size && over.abs() <= 1.0e-9 * size {
      return None
    }
    angle += 2.0 * @det.atan2(over, under)
  }
  Some(angle / (4.0 * PI))
}

///|
/// The closed shells of a mesh.
priv struct Shells {
  points : Array[Vec3]
  triangles : Array[Tri]
  members : Map[Int32, Array[Int32]]
  boxes : Map[Int32, (Vec3, Vec3)]
  work : Work
}

///|
/// Whether a point lies in a shell, where that can be told.
fn Shells::holds(
  self : Shells,
  shell : Int32,
  at : Vec3,
) -> Bool? raise Refused {
  let list = self.members[shell]
  self.work.take(list.length().to_int64() * 8L)
  match winding(self.points, self.triangles, list, at) {
    Some(w) if (w - 0.5).abs() > 0.25 => Some(w > 0.5)
    _ => None
  }
}

///|
/// Whether a shell lies in another, where that can be told: by the middles of its triangles, then
/// its corners, then points a little way into its material.
fn Shells::inside(
  self : Shells,
  me : Int32,
  other : Int32,
) -> Bool? raise Refused {
  let mine = self.members[me]
  let points = self.points
  let middle = (t : Tri) => {
    (points[t.0] + points[t.1] + points[t.2]).scale(1.0 / 3.0)
  }
  for i in mine {
    if self.holds(other, middle(self.triangles[i])) is Some(answer) {
      return Some(answer)
    }
  }
  let seen : Map[Int32, Unit] = Map([])
  for i in mine {
    for c in corners(self.triangles[i]) {
      guard !seen.contains(c) else { continue }
      seen[c] = ()
      if self.holds(other, points[c]) is Some(answer) {
        return Some(answer)
      }
    }
  }
  let (lo, hi) = self.boxes[me]
  let thin = (hi.x - lo.x).fmin(hi.y - lo.y).fmin(hi.z - lo.z)
  for i in mine {
    let doubled = area(points, self.triangles[i])
    guard direction(doubled) is Some(n) else { continue }
    let step = (1.0e-6 * doubled.len().sqrt()).fmin(1.0e-3 * thin)
    let at = middle(self.triangles[i]) - n.scale(step)
    if self.holds(me, at) is Some(true) && self.holds(other, at) is Some(answer) {
      return Some(answer)
    }
  }
  None
}

///|
/// The shells that one lies in, where that can be told.
fn Shells::round(self : Shells, me : Int32) -> Array[Int32]? raise Refused {
  self.work.take(self.members.length().to_int64())
  let (alo, ahi) = self.boxes[me]
  let found = []
  for other, box in self.boxes {
    let (blo, bhi) = box
    guard other != me &&
      blo.x <= alo.x &&
      blo.y <= alo.y &&
      blo.z <= alo.z &&
      ahi.x <= bhi.x &&
      ahi.y <= bhi.y &&
      ahi.z <= bhi.z else {
      continue
    }
    match self.inside(me, other) {
      Some(true) => found.push(other)
      Some(false) => ()
      None => return None
    }
  }
  Some(found)
}

///|
/// How often the material that a shell lies in goes round it, from the shells round it, or the one
/// of them to be placed first.
fn around_it(
  round : Array[Int32]?,
  votes : Array[Int32],
  placed : Map[Int32, (Int32?, Bool)],
  waiting : Map[Int32, Unit],
) -> Result[Int32?, Int32] {
  guard round is Some(list) else { return Ok(None) }
  let mut sum = 0
  let mut told = true
  for h in list {
    if votes[h] > 0 {
      sum += 1
      continue
    }
    match placed.get(h) {
      Some((Some(_), out)) => sum += if out { 1 } else { -1 }
      Some((None, _)) => told = false
      None => {
        guard waiting.contains(h) else { return Err(h) }
        told = false
      }
    }
  }
  Ok(if told { Some(sum) } else { None })
}

///|
/// Closed shells turned by where they lie: one given facing out stays so, and any other faces into
/// itself where it lies in material, as the wall of a hollow does, and out where it doesn't.
fn by_nesting(
  points : Array[Vec3],
  triangles : Array[Tri],
  given : Array[Tri],
  made : Array[(Tri, Tri)],
  work : Work,
) -> Unit raise Refused {
  orient(points, triangles)
  let shell = pieces(triangles, _ => true)
  let members : Map[Int32, Array[Int32]] = Map([])
  for i, of in shell {
    add(members, of, i)
  }
  guard members.length() > 1 else { return }
  let votes = votes(triangles, shell, given, made)
  guard members.keys().any(of => votes[of] <= 0) else { return }
  let boxes : Map[Int32, (Vec3, Vec3)] = Map([])
  for of, list in members {
    let mut lo = points[triangles[list[0]].0]
    let mut hi = lo
    for i in list {
      for c in corners(triangles[i]) {
        let p = points[c]
        lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
        hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
      }
    }
    boxes[of] = (lo, hi)
  }
  let shells : Shells = { points, triangles, members, boxes, work, }
  let rounds : Map[Int32, Array[Int32]?] = Map([])
  // How often material goes round each shell, where that can be told, and whether it faces out.
  let placed : Map[Int32, (Int32?, Bool)] = Map([])
  let names = members.keys().collect()
  for me in names {
    guard votes[me] <= 0 else { continue }
    // Those round it come first.
    let pending = [me]
    let waiting : Map[Int32, Unit] = Map([])
    waiting[me] = ()
    while pending.last() is Some(at) {
      if placed.contains(at) {
        pending.pop() |> ignore
        waiting.remove(at)
        continue
      }
      if !rounds.contains(at) {
        rounds[at] = shells.round(at)
      }
      match around_it(rounds[at], votes, placed, waiting) {
        Err(next) => {
          pending.push(next)
          waiting[next] = ()
        }
        Ok(wind) => {
          let out = match wind {
            Some(n) => n <= 0
            None => votes[at] == 0
          }
          placed[at] = (wind, out)
        }
      }
    }
  }
  for i, of in shell {
    if placed.get(of) is Some((_, false)) {
      triangles[i] = turned(triangles[i])
    }
  }
}
