// Ported from solidcore-faceted's mesh_reduce/collision.rs (`conflicts`): whether two triangles of
// a mesh meet anywhere but in the corners and edges they share.

///|
/// The axis along which a triangle isn't seen as a line.
fn seen_along(at : FixedArray[Vec3]) -> Int32 raise Unsure {
  for axis in 0..<3 {
    if turn(at[0], at[1], at[2], axis) != 0 {
      return axis
    }
  }
  raise Unsure
}

///|
fn Tri::axis(self : Tri) -> Int32 raise Unsure {
  if self.seen < 0 {
    self.seen = seen_along(self.at)
  }
  self.seen
}

///|
/// Whether there aren't both signs.
fn one_side(a : Int32, b : Int32, c : Int32) -> Bool {
  !((a == 1 || b == 1 || c == 1) && (a == -1 || b == -1 || c == -1))
}

///|
fn inside(p : Vec3, at : FixedArray[Vec3], axis : Int32) -> Bool raise Unsure {
  one_side(
    turn(at[0], at[1], p, axis),
    turn(at[1], at[2], p, axis),
    turn(at[2], at[0], p, axis),
  )
}

///|
/// Whether two edges in one plane meet anywhere but in the corner or as the edge they share.
fn edges_meet(
  a : Tri,
  i : Int32,
  b : Tri,
  j : Int32,
  axis : Int32,
) -> Bool raise Unsure {
  let (i1, j1) = ((i + 1) % 3, (j + 1) % 3)
  let (p, q, r, s) = (a.at[i], a.at[i1], b.at[j], b.at[j1])
  let (t0, t1) = (turn(p, q, r, axis), turn(p, q, s, axis))
  let (t2, t3) = (turn(r, s, p, axis), turn(r, s, q, axis))
  if t0 * t1 > 0 || t2 * t3 > 0 {
    return false
  }
  let shares = (id : Int32) => id == b.ids[j] || id == b.ids[j1]
  let first = shares(a.ids[i])
  let second = shares(a.ids[i1])
  if t0 == 0 && t1 == 0 && t2 == 0 && t3 == 0 {
    // In one line.
    let (x, y) = others(axis)
    let dim = if along(p, x) != along(q, x) {
      x
    } else if along(p, y) != along(q, y) {
      y
    } else {
      raise Unsure
    }
    let (a0, a1) = (along(p, dim), along(q, dim))
    let (b0, b1) = (along(r, dim), along(s, dim))
    let lo = a0.fmin(a1).fmax(b0.fmin(b1))
    let hi = a0.fmax(a1).fmin(b0.fmax(b1))
    if lo > hi || (first && second) {
      return false
    }
    if first != second && lo == hi {
      return (if second { a1 } else { a0 }) != lo
    }
    return true
  }
  first == second
}

///|
/// As `edge_meets`, for an edge in the plane of the triangle.
fn flat_edge_meets(
  a : Tri,
  i : Int32,
  b : Tri,
  axis : Int32,
) -> Bool raise Unsure {
  for k in [i, (i + 1) % 3] {
    if !b.has(a.ids[k]) && inside(a.at[k], b.at, axis) {
      return true
    }
  }
  for j in 0..<3 {
    if edges_meet(a, i, b, j, axis) {
      return true
    }
  }
  false
}

///|
/// Whether an edge of one triangle meets the other, given which side of it each corner is on.
fn edge_meets(
  a : Tri,
  i : Int32,
  b : Tri,
  axis : Int32,
  sides : FixedArray[Int32],
) -> Bool raise Unsure {
  let j = (i + 1) % 3
  let (s, t) = (sides[i], sides[j])
  if s * t > 0 {
    return false
  }
  if s == 0 && t == 0 {
    return flat_edge_meets(a, i, b, axis)
  }
  if s == 0 || t == 0 {
    let k = if s != 0 { j } else { i }
    return !b.has(a.ids[k]) && inside(a.at[k], b.at, axis)
  }
  let (p, q) = (a.at[i], a.at[j])
  one_side(
    side(p, q, b.at[0], b.at[1]),
    side(p, q, b.at[1], b.at[2]),
    side(p, q, b.at[2], b.at[0]),
  )
}

///|
/// Whether one of the two edges at the one corner they share clearly has `t` on one side and
/// `other` on the other, seen along the axis: then they meet in that corner only.
fn split_at_corner(t : Tri, other : Tri, axis : Int32) -> Bool {
  let i = if other.has(t.ids[0]) {
    0
  } else if other.has(t.ids[1]) {
    1
  } else {
    2
  }
  let j = other.corner(t.ids[i])
  let from = t.at[i]
  let (q, r) = (t.at[(i + 1) % 3], t.at[(i + 2) % 3])
  let (u, v) = (other.at[(j + 1) % 3], other.at[(j + 2) % 3])
  let own = clear_turn(from, q, r, axis)
  if own == 0 {
    return false
  }
  (clear_turn(from, q, u, axis) == -own && clear_turn(from, q, v, axis) == -own) ||
  (clear_turn(from, r, u, axis) == own && clear_turn(from, r, v, axis) == own)
}

///|
/// Whether an edge of either has the other triangle on its far side. If they only touch it there,
/// it must be with a corner that is the edge's own.
fn split_by_edge(a : Tri, b : Tri, axis : Int32) -> Bool raise Unsure {
  for pair in [(a, b), (b, a)] {
    let (t, other) = pair
    for i in 0..<3 {
      let j = (i + 1) % 3
      let own = turn(t.at[i], t.at[j], t.at[(i + 2) % 3], axis)
      if own == 0 {
        raise Unsure
      }
      let mut apart = true
      for k in 0..<3 {
        let s = turn(t.at[i], t.at[j], other.at[k], axis)
        if s == own ||
          (s == 0 && other.ids[k] != t.ids[i] && other.ids[k] != t.ids[j]) {
          apart = false
          break
        }
      }
      if apart {
        return true
      }
    }
  }
  false
}

///|
/// Whether two triangles meet where they shouldn't, or can't be told not to.
fn conflicts(a : Tri, b : Tri) -> Bool {
  meet(a, b) catch {
    Unsure => true
  }
}

///|
fn meet(a : Tri, b : Tri) -> Bool raise Unsure {
  let mut shared = 0
  for i in 0..<3 {
    if !a.at[i].is_finite() || !b.at[i].is_finite() {
      raise Unsure
    }
    for j in 0..<3 {
      if a.ids[i] == b.ids[j] {
        if a.at[i] != b.at[j] {
          raise Unsure
        }
        shared += 1
      }
    }
  }
  for t in [a, b] {
    if t.ids[0] == t.ids[1] || t.ids[1] == t.ids[2] || t.ids[2] == t.ids[0] {
      raise Unsure
    }
  }
  let axis_a = a.axis()
  let axis_b = b.axis()
  if shared == 3 {
    return true
  }
  if shared == 2 {
    // In two planes they meet in the edge only; in one, if they lie on the same side of it.
    let mut i = 0
    let mut j = 0
    for k in 0..<3 {
      if !b.has(a.ids[k]) {
        i = k
      }
      if !a.has(b.ids[k]) {
        j = k
      }
    }
    if side(a.at[0], a.at[1], a.at[2], b.at[j]) != 0 {
      return false
    }
    let (p, q) = (a.at[(i + 1) % 3], a.at[(i + 2) % 3])
    let s = turn(p, q, a.at[i], axis_a)
    let t = turn(p, q, b.at[j], axis_a)
    if s == 0 || t == 0 {
      raise Unsure
    }
    return s == t
  }
  if shared == 1 &&
    (split_at_corner(a, b, axis_a) || split_at_corner(b, a, axis_b)) {
    return false
  }
  // A corner they share is in both planes. With all others strictly on one side they meet in no
  // more than it.
  let sides = (of : Tri, from : Tri) => {
    let out = FixedArray::make(3, 0)
    for k in 0..<3 {
      if !from.has(of.ids[k]) {
        out[k] = side(from.at[0], from.at[1], from.at[2], of.at[k])
      }
    }
    out
  }
  let apart = (s : FixedArray[Int32]) => {
    let mut on = 0
    for x in s {
      if x == 0 {
        on += 1
      }
    }
    on == shared && one_side(s[0], s[1], s[2])
  }
  let sides_a = sides(a, b)
  if apart(sides_a) {
    return false
  }
  let sides_b = sides(b, a)
  if apart(sides_b) {
    return false
  }
  let flat = (s : FixedArray[Int32]) => s[0] == 0 && s[1] == 0 && s[2] == 0
  if flat(sides_a) &&
    flat(sides_b) &&
    a.at.all(tame) &&
    b.at.all(tame) &&
    split_by_edge(a, b, axis_a) {
    return false
  }
  for i in 0..<3 {
    if edge_meets(a, i, b, axis_b, sides_a) ||
      edge_meets(b, i, a, axis_a, sides_b) {
      return true
    }
  }
  false
}
