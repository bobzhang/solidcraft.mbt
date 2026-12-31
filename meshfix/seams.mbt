// Ported from solidcore-faceted's faceted_exchange/repair.rs (`split_at_corners`, `untangle`):
// edges of one face that run along several of another, and edges of more than two triangles.

///|
/// Corners nearer than this are one: far below what a printer or a mill makes, and above the
/// rounding of the numbers in an STL file.
const SAME_CORNER : Double = 1.0e-3

///|
const MOST_SPLIT_ROUNDS : Int32 = 3

///|
/// The most cells of the grid that one edge is looked up in.
const MOST_CELLS : Double = 4096.0

///|
/// The corners of open edges, in cells as wide as an open edge is long.
priv struct Open {
  corners : Map[Int32, Unit]
  uses : Map[Int64, Int32]
  cell : Double
  grid : Map[(Int64, Int64, Int64), Array[Int32]]
}

///|
fn Open::of(points : Array[Vec3], triangles : Array[Tri]) -> Open {
  let uses = edge_counts(triangles)
  let corners : Map[Int32, Unit] = Map([])
  let mut lengths = 0.0
  let mut count = 0
  for t in triangles {
    for s in sides(t) {
      if uses.get_or_default(edge(s.0, s.1), 0) == 1 {
        corners[s.0] = ()
        corners[s.1] = ()
        lengths += (points[s.1] - points[s.0]).len()
        count += 1
      }
    }
  }
  let cell = (lengths / count.max(1).to_double()).fmax(SAME_CORNER * 4.0)
  let open = { corners, uses, cell, grid: Map([]), }
  for c, _ in corners {
    let p = points[c]
    add(open.grid, (open.place(p.x), open.place(p.y), open.place(p.z)), c)
  }
  open
}

///|
fn Open::place(self : Open, x : Double) -> Int64 {
  (x / self.cell).floor().to_int64()
}

///|
/// The open corners on an edge, between its ends, by how far along it they are.
fn Open::on(
  self : Open,
  points : Array[Vec3],
  s : (Int32, Int32),
  apex : Int32,
  work : Work,
) -> Array[Int32] raise Refused {
  let (p, q) = (points[s.0], points[s.1])
  let d = q - p
  let length2 = d.dot(d)
  guard length2 > 0.0 else { return [] }
  let margin = SAME_CORNER / length2.sqrt()
  let found : Array[(Double, Int32)] = []
  let look = (c : Int32) => {
    guard c != s.0 && c != s.1 && c != apex else { return }
    let r = points[c] - p
    let t = r.dot(d) / length2
    let off = r - d.scale(t)
    if t > margin &&
      t < 1.0 - margin &&
      off.dot(off) <= SAME_CORNER * SAME_CORNER {
      found.push((t, c))
    }
  }
  let range = (a : Double, b : Double) => {
    (self.place(a.fmin(b) - SAME_CORNER), self.place(a.fmax(b) + SAME_CORNER))
  }
  let (x, y, z) = (range(p.x, q.x), range(p.y, q.y), range(p.z, q.z))
  let cells = (x.1 - x.0 + 1L).to_double() *
    (y.1 - y.0 + 1L).to_double() *
    (z.1 - z.0 + 1L).to_double()
  if cells > MOST_CELLS {
    work.take(self.corners.length().to_int64())
    for c, _ in self.corners {
      look(c)
    }
  } else {
    work.take(cells.to_int64())
    for i = x.0; i <= x.1; i = i + 1L {
      for j = y.0; j <= y.1; j = j + 1L {
        for k = z.0; k <= z.1; k = k + 1L {
          guard self.grid.get((i, j, k)) is Some(list) else { continue }
          work.take(list.length().to_int64())
          for c in list {
            look(c)
          }
        }
      }
    }
  }
  found.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      order => order
    }
  })
  found.map(f => f.1)
}

///|
/// The first side of a triangle to be split, from corner to corner, and the corner across from it.
fn Open::cut(
  self : Open,
  points : Array[Vec3],
  t : Tri,
  work : Work,
) -> (Array[Int32], Int32)? raise Refused {
  for i, s in sides(t) {
    guard self.uses.get_or_default(edge(s.0, s.1), 0) == 1 else { continue }
    let apex = corners(t)[(i + 2) % 3]
    let on = self.on(points, s, apex, work)
    guard !on.is_empty() else { continue }
    // Between these corners the other face has open edges, or none where a hole is beside it; an
    // edge with two triangles would get a third.
    let chain = [s.0, ..on, s.1]
    let mut meets = false
    let mut taken = false
    for k in 1..<chain.length() {
      match self.uses.get_or_default(edge(chain[k - 1], chain[k]), 0) {
        0 => ()
        1 => meets = true
        _ => taken = true
      }
    }
    if meets && !taken {
      return Some((chain, apex))
    }
  }
  None
}

///|
/// Open edges are split where open corners of another face lie on them. Each part is put in
/// `made` after the triangle it is of. Gives how many edges were split.
fn split_at_corners(
  points : Array[Vec3],
  triangles : Array[Tri],
  work : Work,
  made : Array[(Tri, Tri)],
) -> Int32 raise Refused {
  let mut split = 0
  for _ in 0..<MOST_SPLIT_ROUNDS {
    let open = Open::of(points, triangles)
    if open.corners.is_empty() {
      break
    }
    let next = []
    let known = split
    for t in triangles {
      match open.cut(points, t, work) {
        Some((chain, apex)) => {
          for k in 1..<chain.length() {
            let part = (chain[k - 1], chain[k], apex)
            next.push(part)
            made.push((t, part))
          }
          split += 1
        }
        None => next.push(t)
      }
    }
    if split == known {
      break
    }
    triangles.clear()
    triangles.append(next)
  }
  split
}

///|
/// An edge of more than two triangles keeps the two, one each way along it, that have the most
/// edges of two triangles, and of those the two that bend least from one to the other. Gives how
/// many went.
fn untangle(
  points : Array[Vec3],
  triangles : Array[Tri],
  work : Work,
) -> Int32 raise Refused {
  let on : Map[Int64, Array[Int32]] = Map([])
  for i, t in triangles {
    for s in sides(t) {
      add(on, edge(s.0, s.1), i)
    }
  }
  let crowded = []
  for e, list in on {
    if list.length() > 2 {
      crowded.push(e)
    }
  }
  if crowded.is_empty() {
    return 0
  }
  crowded.sort()
  let ordinary = (i : Int32) => {
    let mut n = 0
    for s in sides(triangles[i]) {
      if on.get(edge(s.0, s.1)) is Some([_, _]) {
        n += 1
      }
    }
    n
  }
  // Those with the most edges of two.
  let held = (list : Array[Int32]) => {
    let scores = list.map(ordinary)
    let mut top = 0
    for n in scores {
      top = top.max(n)
    }
    let best = []
    for k, i in list {
      if scores[k] == top {
        best.push(i)
      }
    }
    best
  }
  let gone = Array::make(triangles.length(), false)
  let mut count = 0
  for e in crowded {
    let live = on[e].filter(i => !gone[i])
    guard live.length() > 2 else { continue }
    let side = ((e >> 32).to_int(), (e & 0xFFFFFFFFL).to_int())
    let forth = live.filter(i => runs(triangles[i], side))
    let back = live.filter(i => !runs(triangles[i], side))
    let mut one = -1
    let mut two = -1
    if forth.is_empty() || back.is_empty() {
      one = held(live)[0]
    } else {
      let (forth, back) = (held(forth), held(back))
      work.take(forth.length().to_int64() * back.length().to_int64())
      let normals = back.map(i => direction(area(points, triangles[i])))
      let mut best = -2.0
      for f in forth {
        let a = direction(area(points, triangles[f]))
        for k, g in back {
          let cosine = match (a, normals[k]) {
            (Some(a), Some(b)) => a.dot(b).fmax(-1.0).fmin(1.0)
            _ => 1.0
          }
          if cosine > best {
            best = cosine
            one = f
            two = g
          }
        }
      }
    }
    for i in live {
      if i != one && i != two {
        gone[i] = true
        count += 1
      }
    }
  }
  keep(triangles, i => !gone[i])
  count
}
