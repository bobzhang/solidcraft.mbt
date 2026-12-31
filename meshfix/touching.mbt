// Ported from solidcore-faceted's faceted_exchange/repair.rs (`shells_sharing_edges`,
// `pinched_edges`): why a mesh whose edges have four triangles can't be closed.

///|
/// Whether the mesh is closed shells that share edges.
fn share_edges(points : Array[Vec3], triangles : Array[Tri]) -> Bool {
  let uses = edge_counts(triangles)
  if !uses.values().all(n => n == 2 || n == 4) {
    return false
  }
  let groups = pieces(triangles, e => uses.get_or_default(e, 0) == 2)
  let contacts : Map[Int64, Array[Int32]] = Map([])
  for i, t in triangles {
    for s in sides(t) {
      let e = edge(s.0, s.1)
      if uses.get_or_default(e, 0) == 4 {
        add(contacts, e, groups[i])
      }
    }
  }
  if contacts.is_empty() {
    return false
  }
  // Where two of an edge's four triangles are in one part, the other two belong together.
  let joins = []
  for _, list in contacts {
    list.sort()
    guard! list is [a, b, c, d]
    if a == b && b != c && c == d {
      continue
    } else if a == b && b != c {
      joins.push((c, d))
    } else if a != b && b == c && c != d {
      joins.push((a, d))
    } else if a != b && b != c && c == d {
      joins.push((a, b))
    } else {
      return false
    }
  }
  for pair in joins {
    let x = root(groups, pair.0)
    groups[x] = root(groups, pair.1)
  }
  let known : Map[Tri, Unit] = Map([])
  let open : Map[(Int64, Int32), Int32] = Map([])
  for i, t in triangles {
    let key = sorted(t)
    guard area(points, t).len() > 0.0 && !known.contains(key) else {
      return false
    }
    known[key] = ()
    let group = root(groups, i)
    for s in sides(t) {
      let key = (edge(s.0, s.1), group)
      let way = if s.0 < s.1 { 1 } else { -1 }
      match open.get(key) {
        None => open[key] = way
        Some(before) => {
          guard before == -way else { return false }
          open[key] = 0
        }
      }
    }
  }
  open.values().all(left => left == 0)
}

///|
fn before(a : Vec3, b : Vec3) -> Bool {
  a.x < b.x || (a.x == b.x && (a.y < b.y || (a.y == b.y && a.z < b.z)))
}

///|
/// The edges along which one closed surface touches itself, each with four triangles: how many,
/// and the ends of the first.
fn pinched(
  points : Array[Vec3],
  triangles : Array[Tri],
) -> (Int32, Vec3, Vec3)? {
  let counts : Map[Int64, (Int32, Int32)] = Map([])
  let known : Map[Tri, Unit] = Map([])
  for t in triangles {
    let key = sorted(t)
    guard area(points, t).len() > 0.0 && !known.contains(key) else {
      return None
    }
    known[key] = ()
    for s in sides(t) {
      let e = edge(s.0, s.1)
      let (forth, back) = counts.get_or_default(e, (0, 0))
      counts[e] = if s.0 < s.1 { (forth + 1, back) } else { (forth, back + 1) }
    }
  }
  let mut first : (Vec3, Vec3)? = None
  let mut count = 0
  for e, n in counts {
    match n {
      (1, 1) => ()
      (2, 2) => {
        count += 1
        let p = points[(e >> 32).to_int()]
        let q = points[(e & 0xFFFFFFFFL).to_int()]
        let (p, q) = if before(q, p) { (q, p) } else { (p, q) }
        if first is Some((a, b)) && !before(p, a) && (p != a || !before(q, b)) {
          continue
        }
        first = Some((p, q))
      }
      _ => return None
    }
  }
  guard first is Some((p, q)) else { return None }
  let of = pieces(triangles, e => counts.get(e) is Some((1, 1)))
  guard of.all(i => i == of[0]) else { return None }
  Some((count, p, q))
}
