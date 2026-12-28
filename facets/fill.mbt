// The area within some outlines as triangles between their corners. New; the original asks the
// crate spade.

///|
fn turn(a : Vec2, b : Vec2, c : Vec2) -> Double {
  (b - a).cross(c - a)
}

///|
/// Whether two lines between corners cross or touch away from their ends.
fn cross_over(a : Vec2, b : Vec2, c : Vec2, d : Vec2) -> Bool {
  let (p, q) = (turn(a, b, c), turn(a, b, d))
  let (r, s) = (turn(c, d, a), turn(c, d, b))
  if p == 0.0 && q == 0.0 {
    // In one line.
    let way = b - a
    let (x, y) = ((c - a).dot(way), (d - a).dot(way))
    return x.fmax(y) > 0.0 && x.fmin(y) < way.dot(way)
  }
  p * q <= 0.0 && r * s <= 0.0 && !(a == c || a == d || b == c || b == d)
}

///|
/// The corners of the triangles within the outlines, each all the way round to the left. Every
/// side of an outline is one of a triangle. None where that can't be done.
fn filled(
  corners : Array[Vec2],
  outlines : Array[Array[Int32]],
) -> Array[(Int32, Int32, Int32)]? {
  let loops = outlines.map(ids => Loop2::polygon(ids.map(i => corners[i])))
  let outer = []
  let inner = []
  for i, ids in outlines {
    let mut owners = 0
    for j, other in loops {
      if j != i && other.contains(corners[ids[0]]) {
        owners += 1
      }
    }
    let area = loops[i].signed_area()
    let ids = if (area > 0.0) == (owners % 2 == 0) { ids } else { ids.rev() }
    if owners % 2 == 0 {
      outer.push((area.abs(), i, ids, []))
    } else {
      inner.push(ids)
    }
  }
  outer.sort_by((a, b) => a.0.compare(b.0))
  for hole in inner {
    guard outer.iter().find_first(o => loops[o.1].contains(corners[hole[0]]))
      is Some(owner) else {
      return None
    }
    owner.3.push(hole)
  }
  let out = []
  for region in outer {
    guard bridged(corners, region.2, region.3) is Some(ring) &&
      clipped(corners, ring, out) else {
      return None
    }
  }
  Some(out)
}

///|
/// One line round a region, there and back again between its outline and its holes.
fn bridged(
  corners : Array[Vec2],
  outline : Array[Int32],
  holes : Array[Array[Int32]],
) -> Array[Int32]? {
  let mut ring = outline
  // From the right, so that the way out of a hole is not through one still to come.
  let holes = holes.map(ids => {
    let mut first = 0
    for i, v in ids {
      if corners[v].x > corners[ids[first]].x {
        first = i
      }
    }
    Array::makei(ids.length() + 1, i => ids[(first + i) % ids.length()])
  })
  holes.sort_by((a, b) => corners[b[0]].x.compare(corners[a[0]].x))
  for k, hole in holes {
    let later = holes[k:]
    let from = corners[hole[0]]
    let order = Array::makei(ring.length(), i => i)
    order.sort_by((a, b) => {
      corners[ring[a]].dist(from).compare(corners[ring[b]].dist(from))
    })
    let clear = (to : Vec2, ids : Array[Int32], closed : Bool) => {
      let n = if closed { ids.length() } else { ids.length() - 1 }
      for i in 0..<n {
        let (a, b) = (corners[ids[i]], corners[ids[(i + 1) % ids.length()]])
        if cross_over(from, to, a, b) {
          return false
        }
      }
      true
    }
    guard order
      .iter()
      .find_first(i => {
        let to = corners[ring[i]]
        within_corner(corners, ring, i, from) &&
        clear(to, ring, true) &&
        later.iter().all(ids => clear(to, ids, false))
      })
      is Some(at) else {
      return None
    }
    ring = [..ring[:at + 1], ..hole, ..ring[at:]]
  }
  Some(ring)
}

///|
/// Whether the way from a corner of the ring to `to` starts inside it.
fn within_corner(
  corners : Array[Vec2],
  ring : Array[Int32],
  i : Int32,
  to : Vec2,
) -> Bool {
  let n = ring.length()
  let p = corners[ring[i]]
  let before = corners[ring[(i + n - 1) % n]]
  let after = corners[ring[(i + 1) % n]]
  if turn(before, p, after) > 0.0 {
    turn(before, p, to) > 0.0 && turn(p, after, to) > 0.0
  } else {
    turn(before, p, to) > 0.0 || turn(p, after, to) > 0.0
  }
}

///|
/// Cuts one triangle after another off the ring.
fn clipped(
  corners : Array[Vec2],
  ring : Array[Int32],
  out : Array[(Int32, Int32, Int32)],
) -> Bool {
  let ring = ring.copy()
  let mut i = 0
  let mut idle = 0
  while ring.length() > 3 {
    let n = ring.length()
    if idle >= n {
      return false
    }
    i = i % n
    let (u, v, w) = (ring[(i + n - 1) % n], ring[i], ring[(i + 1) % n])
    let (a, b, c) = (corners[u], corners[v], corners[w])
    let ear = turn(a, b, c) > 0.0 &&
      ring
      .iter()
      .all(other => {
        let p = corners[other]
        p == a ||
        p == b ||
        p == c ||
        turn(a, b, p) < 0.0 ||
        turn(b, c, p) < 0.0 ||
        turn(c, a, p) < 0.0
      })
    if ear {
      out.push((u, v, w))
      ring.remove(i) |> ignore
      idle = 0
    } else {
      i += 1
      idle += 1
    }
  }
  let (u, v, w) = (ring[0], ring[1], ring[2])
  if turn(corners[u], corners[v], corners[w]) > 0.0 {
    out.push((u, v, w))
    true
  } else {
    false
  }
}
