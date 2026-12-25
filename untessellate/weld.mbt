// Ported from untessellator-rs v0.4.0 (commit 5934bc11), brep.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// The mesh's facets made a closed surface: corners that are one, slivers in long edges split
// away, every edge with its two facets, and every body turned outward.

///|
/// Facets as three corners each, and the mesh's facet each came from.
priv struct Welded {
  points : Array[Vec3]
  facets : Array[FixedArray[Int32]]
  from : Array[Int32]
}

///|
fn Mesh::weld(self : Mesh) -> Welded {
  let grid = 1.0e-6 * most(self.diagonal, 1.0e-300)
  let ids : Map[(Int64, Int64, Int64), Int32] = Map([])
  let w = { points: [], facets: [], from: [], }
  let cell = (x : Double) => (x / grid + 0.5).floor().to_int64()
  for t in 0..<self.count {
    let v = FixedArray::makei(3, k => {
      let p = self.corner(t, k)
      let key = (cell(p.x), cell(p.y), cell(p.z))
      match ids.get(key) {
        Some(id) => id
        None => {
          let id = w.points.length()
          ids[key] = id
          w.points.push(p)
          id
        }
      }
    })
    if v[0] != v[1] && v[1] != v[2] && v[0] != v[2] {
      w.facets.push(v)
      w.from.push(t)
    }
  }
  if w.split_slivers(grid) {
    { points: w.points, facets: [], from: [], }
  } else {
    w
  }
}

///|
/// Takes out facets with a corner on their longest edge, as STL files have where facets meet in
/// the middle of an edge, and splits the facet across that edge there. Whether all are such.
fn Welded::split_slivers(self : Welded, flat : Double) -> Bool {
  let p = (i : Int32) => self.points[i]
  // Which edge of a sliver is its longest.
  let sliver = (t : FixedArray[Int32]) => {
    let mut k = 0
    let mut length = -1.0
    for i in 0..<3 {
      let l = norm(p(t[(i + 1) % 3]) - p(t[i]))
      if l >= length {
        k = i
        length = l
      }
    }
    let a = p(t[k])
    let e = p(t[(k + 1) % 3]) - a
    if norm(cross(p(t[(k + 2) % 3]) - a, e)) <= flat * norm(e) {
      Some(k)
    } else {
      None
    }
  }
  for _ in 0..<100 {
    let slivers = []
    for t, v in self.facets {
      if sliver(v) is Some(k) {
        slivers.push((t, k))
      }
    }
    if slivers.is_empty() {
      return false
    }
    if slivers.length() == self.facets.length() {
      return true
    }
    let by_edge : Map[(Int32, Int32), Array[Int32]] = Map([])
    for t, v in self.facets {
      for k in 0..<3 {
        add_to(by_edge, (v[k], v[(k + 1) % 3]), t)
      }
    }
    let dead = Array::make(self.facets.length(), false)
    let touched = Array::make(self.facets.length(), false)
    let made : Set[(Int32, Int32)] = Set([])
    let mut split = false
    for one in slivers {
      let (t, k) = one
      let v = self.facets[t]
      let a = v[k]
      let b = v[(k + 1) % 3]
      let c = v[(k + 2) % 3]
      guard by_edge.get((b, a)) is Some([n]) &&
        !touched[t] &&
        !touched[n] &&
        !dead[n] else {
        continue
      }
      // The facet across runs b, a, d: it becomes b, c, d and c, a, d.
      let w = self.facets[n]
      let mut j = -1
      for i in 0..<3 {
        if j < 0 && w[i] == b && w[(i + 1) % 3] == a {
          j = i
        }
      }
      if j < 0 {
        continue
      }
      let d = w[(j + 2) % 3]
      // Two slivers on each other, or a thin face of a real solid.
      if d == c ||
        by_edge.contains((c, d)) ||
        by_edge.contains((d, c)) ||
        made.contains(ordered(c, d)) {
        continue
      }
      made.insert(ordered(c, d))
      dead[t] = true
      touched[t] = true
      touched[n] = true
      self.facets[n] = [b, c, d]
      self.facets.push([c, a, d])
      self.from.push(self.from[n])
      dead.push(false)
      touched.push(true)
      split = true
    }
    let mut i = 0
    self.facets.retain(_ => {
      i += 1
      !dead[i - 1]
    })
    i = 0
    self.from.retain(_ => {
      i += 1
      !dead[i - 1]
    })
    if !split {
      return false
    }
  }
  false
}

///|
fn ordered(a : Int32, b : Int32) -> (Int32, Int32) {
  if a < b {
    (a, b)
  } else {
    (b, a)
  }
}

///|
fn[K : Hash + Eq] add_to(
  lists : Map[K, Array[Int32]],
  key : K,
  x : Int32,
) -> Unit {
  match lists.get(key) {
    Some(list) => list.push(x)
    None => lists[key] = [x]
  }
}

///|
/// The point a side starts from; side `3 * t + k` runs from corner `k` of facet `t` to the next.
fn Welded::start(self : Welded, h : Int32) -> Int32 {
  self.facets[h / 3][h % 3]
}

///|
fn Welded::end(self : Welded, h : Int32) -> Int32 {
  self.facets[h / 3][(h % 3 + 1) % 3]
}

///|
fn Welded::corners(
  self : Welded,
  t : Int32,
  at : Array[Vec3],
) -> (Vec3, Vec3, Vec3) {
  let v = self.facets[t]
  (at[v[0]], at[v[1]], at[v[2]])
}

///|
/// The sides along each edge.
fn Welded::sides(self : Welded) -> Map[(Int32, Int32), Array[Int32]] {
  let by_edge : Map[(Int32, Int32), Array[Int32]] = Map(
    [],
    capacity=self.facets.length() * 3 / 2,
  )
  for h in 0..<(self.facets.length() * 3) {
    add_to(by_edge, ordered(self.start(h), self.end(h)), h)
  }
  by_edge
}

///|
/// The side across from each. Where bodies touch along an edge, each side goes with the next one
/// round the edge through its own material, so that the bodies come apart.
fn Welded::twins(self : Welded) -> FixedArray[Int32] raise Refused {
  let twin = FixedArray::make(self.facets.length() * 3, -1)
  let mut open = 0
  for edge, sides in self.sides() {
    let (a, b) = edge
    let mut there = 0
    for h in sides {
      if self.start(h) == a {
        there += 1
      }
    }
    if there * 2 != sides.length() {
      if sides.length() == 1 {
        open += 1
        continue
      }
      raise Refused(
        "the mesh is not manifold or not consistently oriented (an edge is used twice the same way)",
      )
    }
    if there == 1 {
      twin[sides[0]] = sides[1]
      twin[sides[1]] = sides[0]
      continue
    }
    let pa = self.points[a]
    let e = normalize(self.points[b] - pa)
    let x = perp(e)
    let y = cross(e, x)
    let fan = sides.map(h => {
      let w = radial(self.points[self.facets[h / 3][(h % 3 + 2) % 3]], pa, e)
      let w = normalize(w)
      let (p, q, r) = self.corners(h / 3, self.points)
      (
        h,
        @det.atan2(dot(w, y), dot(w, x)),
        cross(e, w),
        normalize(cross(q - p, r - p)),
      )
    })
    for one in fan {
      let (h, angle, turn, normal) = one
      let sense = if dot(normal, turn) > 0.0 { -1.0 } else { 1.0 }
      let mut next = -1
      let mut nearest = @double.infinity
      for other in fan {
        let (g, at, way, n) = other
        if g == h ||
          (self.start(g) == a) == (self.start(h) == a) ||
          !(dot(n, way) * sense > 0.0) {
          continue
        }
        let mut into = (at - angle) * sense
        into = into - 2.0 * PI * (into / (2.0 * PI)).floor()
        // A facet lying on this one is a whole turn away.
        if into <= 1.0e-12 {
          into = 2.0 * PI
        }
        if into < nearest {
          nearest = into
          next = g
        }
      }
      if next < 0 {
        raise Refused("the mesh is not manifold (an edge's facets do not pair)")
      }
      twin[h] = next
    }
    if fan.any(one => twin[twin[one.0]] != one.0) {
      raise Refused(
        "the mesh is not manifold (facets touching along an edge overlap)",
      )
    }
  }
  if open > 0 {
    raise Refused(
      "the mesh is not closed: \{open} edges have one facet (holes, or T-junctions where facets meet mid-edge)",
    )
  }
  twin
}

///|
/// The body of each facet and the side across from each, all bodies turned outward.
fn Welded::orient(
  self : Welded,
) -> (FixedArray[Int32], FixedArray[Int32]) raise Refused {
  let plain = FixedArray::make(self.facets.length() * 3, -1)
  for _, sides in self.sides() {
    if sides is [h, g] {
      plain[h] = g
      plain[g] = h
    }
  }
  self.turn_outward(plain) |> ignore
  for _ in 0..<4 {
    let twin = self.twins()
    let (body, turned) = self.turn_outward(twin)
    if !turned {
      return (body, twin)
    }
  }
  raise Refused(
    "the mesh's bodies cannot be turned outward (facets touching along an edge overlap)",
  )
}

///|
/// The connected part of each facet, all turned outward; and whether one was not.
fn Welded::turn_outward(
  self : Welded,
  twin : FixedArray[Int32],
) -> (FixedArray[Int32], Bool) {
  let body = FixedArray::make(self.facets.length(), -1)
  let mut bodies = 0
  let mut turned = false
  for s in 0..<self.facets.length() {
    if body[s] >= 0 {
      continue
    }
    let stack = [s]
    let members = []
    body[s] = bodies
    while stack.pop() is Some(t) {
      members.push(t)
      for k in 0..<3 {
        let h = twin[t * 3 + k]
        if h >= 0 && body[h / 3] < 0 {
          body[h / 3] = bodies
          stack.push(h / 3)
        }
      }
    }
    if self.volume(members) < 0.0 {
      for t in members {
        let v = self.facets[t]
        self.facets[t] = [v[0], v[2], v[1]]
      }
      turned = true
    }
    bodies += 1
  }
  (body, turned)
}

///|
/// Six times the volume that the facets enclose.
fn Welded::volume(self : Welded, facets : Array[Int32]) -> Double {
  let o = self.points[self.facets[facets[0]][0]]
  let mut sum = 0.0
  for t in facets {
    let (a, b, c) = self.corners(t, self.points)
    sum += dot(a - o, cross(b - o, c - o))
  }
  sum
}
