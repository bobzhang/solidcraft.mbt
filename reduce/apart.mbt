// New: how far two meshes are from each other at most.

///|
/// The point of a triangle nearest to `p`, squared distance.
fn off_squared(p : Vec3, at : FixedArray[Vec3]) -> Double {
  let (a, b, c) = (at[0], at[1], at[2])
  let ab = b - a
  let ac = c - a
  let ap = p - a
  let (d1, d2) = (ab.dot(ap), ac.dot(ap))
  let from = (q : Vec3) => {
    let d = p - q
    d.dot(d)
  }
  if d1 <= 0.0 && d2 <= 0.0 {
    return ap.dot(ap)
  }
  let bp = p - b
  let (d3, d4) = (ab.dot(bp), ac.dot(bp))
  if d3 >= 0.0 && d4 <= d3 {
    return bp.dot(bp)
  }
  let vc = d1 * d4 - d3 * d2
  if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
    return from(a + ab.scale(d1 / (d1 - d3)))
  }
  let cp = p - c
  let (d5, d6) = (ab.dot(cp), ac.dot(cp))
  if d6 >= 0.0 && d5 <= d6 {
    return cp.dot(cp)
  }
  let vb = d5 * d2 - d1 * d6
  if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
    return from(a + ac.scale(d2 / (d2 - d6)))
  }
  let va = d3 * d6 - d5 * d4
  if va <= 0.0 && d4 - d3 >= 0.0 && d5 - d6 >= 0.0 {
    return from(b + (c - b).scale((d4 - d3) / (d4 - d3 + (d5 - d6))))
  }
  let sum = va + vb + vc
  from(a + ab.scale(vb / sum) + ac.scale(vc / sum))
}

///|
fn Box::off_squared(self : Box, p : Vec3) -> Double {
  let gap = (x : Double, lo : Double, hi : Double) => {
    (lo - x).fmax(x - hi).fmax(0.0)
  }
  let x = gap(p.x, self.lo.x, self.hi.x)
  let y = gap(p.y, self.lo.y, self.hi.y)
  let z = gap(p.z, self.lo.z, self.hi.z)
  x * x + y * y + z * z
}

///|
/// A mesh in which the triangle nearest to a point can be found.
priv struct Surface {
  at : (Int32) -> FixedArray[Vec3]
  boxes : Boxes
  /// For each triangle the first one of the flat part of the mesh it belongs to.
  part : FixedArray[Int32]
  /// The normals of those first ones.
  way : Map[Int32, Vec3]
  /// How far a flat part leaves the plane of its first triangle at most.
  uneven : Double
  /// The edges about parts of several triangles, each with its part.
  rims : Array[(Vec3, Vec3, Int32)]
  rim_boxes : Boxes
}

///|
fn Surface::new(
  points : ArrayView[Vec3],
  triangles : ArrayView[Corners],
  uneven : Double,
) -> Surface raise Refused {
  let at = (i : Int32) => {
    let t = triangles[i]
    ([points[t.0], points[t.1], points[t.2]] : FixedArray[Vec3])
  }
  let count = triangles.length()
  // The triangles beside each, or -1.
  let beside = FixedArray::make(3 * count, -1)
  let edges = Edges::new(points.length(), Array::makei(count, i => i), i => {
    triangles[i]
  })
  let side = (i : Int32, a : Int32, b : Int32) => {
    let t = triangles[i]
    for k, s in sides_of(i, t) {
      if s.0 == a && vertex_of(s.1) == b {
        return 3 * i + k
      }
    }
    3 * i
  }
  edges.each((a, b, from, to) => {
    if to - from == 2 {
      let i = triangle_of(edges.uses[from])
      let j = triangle_of(edges.uses[from + 1])
      beside[side(i, a, b)] = j
      beside[side(j, a, b)] = i
    }
  })
  let part = FixedArray::make(count, -1)
  let way : Map[Int32, Vec3] = Map([])
  let rims = []
  let members = []
  for first in 0..<count {
    if part[first] >= 0 {
      continue
    }
    part[first] = first
    guard normal_of(at(first)) is Some(n) else { continue }
    way[first] = n
    let from = at(first)[0]
    members.clear()
    members.push(first)
    for head = 0; head < members.length(); head = head + 1 {
      for k in 0..<3 {
        let j = beside[3 * members[head] + k]
        if j >= 0 && part[j] < 0 {
          let next = at(j)
          if next.iter().all(p => (p - from).dot(n).abs() <= uneven) &&
            normal_of(next) is Some(m) &&
            m.dot(n) > 0.99 {
            part[j] = first
            members.push(j)
          }
        }
      }
    }
    if members.length() > 1 {
      for i in members {
        let t = at(i)
        for k in 0..<3 {
          let j = beside[3 * i + k]
          if j < 0 || part[j] != first {
            rims.push((t[k], t[(k + 1) % 3], first))
          }
        }
      }
    }
  }
  let rim_boxes = Boxes::new(rims.length(), i => {
    [rims[i].0, rims[i].1, rims[i].1]
  })
  { at, boxes: Boxes::new(count, at), part, way, uneven, rims, rim_boxes, }
}

///|
/// How far any point of a flat convex shape is at most from the flat part of the mesh that
/// triangle `near`, the one nearest to its middle, belongs to; if all of the shape lies over that
/// part. `slack` more doesn't matter.
fn Surface::over_part(
  self : Surface,
  shape : Array[Vec3],
  middle : Vec3,
  near : Int32,
  slack : Double,
) -> Double? {
  let first = self.part[near]
  guard self.way.get(first) is Some(n) &&
    normal_of(corners_of(shape)) is Some(m) else {
    return None
  }
  let lean = n.dot(m).abs()
  if lean < 0.9 {
    return None
  }
  let from = (self.at)(first)[0]
  let mut far = 0.0
  let mut wide = 0.0
  for p in shape {
    far = far.fmax((p - from).dot(n).abs())
    wide = wide.fmax((p - middle).len())
  }
  // The sides, each with the way in.
  let sides = []
  let mut deep = 1.0 / 0.0
  for k, p in shape {
    let along = shape[(k + 1) % shape.length()] - p
    let into = m.cross(along)
    let length = into.len()
    if !(length > 0.0) {
      continue
    }
    let into = into.scale(1.0 / length)
    let into = if (middle - p).dot(into) < 0.0 { -into } else { into }
    deep = deep.fmin((middle - p).dot(into))
    sides.push((p, into))
  }
  // The shape a little smaller, about its middle: no point is farther than `slack` from that.
  let less = slack * deep / wide
  if !(less > 1.0e-13 * size_of([from, middle, middle])) {
    return None
  }
  // The middle is over the triangle itself.
  let t = (self.at)(near)
  let foot = middle - m.scale((middle - t[0]).dot(n) / n.dot(m))
  if off_squared(foot, t).sqrt() > self.uneven + less {
    return None
  }
  let reach = far / lean + self.uneven / lean + slack
  let crossed = self.rim_boxes.any(box_of(shape), reach, (i, _) => {
    let (a, b, own) = self.rims[i]
    if own != first {
      return false
    }
    let mut lo = 0.0
    let mut hi = 1.0
    for s in sides {
      let u = (a - s.0).dot(s.1) - less
      let v = (b - s.0).dot(s.1) - less
      if u <= 0.0 && v <= 0.0 {
        return false
      }
      if u < 0.0 {
        lo = lo.fmax(u / (u - v))
      } else if v < 0.0 {
        hi = hi.fmin(u / (u - v))
      }
    }
    lo < hi
  })
  if crossed {
    None
  } else {
    Some(reach)
  }
}

///|
/// Three corners of a flat convex shape that aren't in one line, if there are such.
fn corners_of(shape : Array[Vec3]) -> FixedArray[Vec3] {
  let a = shape[0]
  let mut best = 0.0
  let mut out : FixedArray[Vec3] = [a, a, a]
  for i in 1..<(shape.length() - 1) {
    let b = shape[i]
    let c = shape[i + 1]
    let size = (b - a).cross(c - a).len()
    if size > best {
      best = size
      out = [a, b, c]
    }
  }
  out
}

///|
/// The triangle nearest to a point and how far it is, squared. `guess` is one to begin with.
fn Surface::nearest(self : Surface, p : Vec3, guess : Int32) -> (Int32, Double) {
  let mut best = guess
  let mut least = off_squared(p, (self.at)(guess))
  let stack = [(1, 0.0)]
  while stack.pop() is Some((n, off)) {
    if off >= least {
      continue
    }
    if n >= self.boxes.leaves {
      let i = self.boxes.triangle[n - self.boxes.leaves]
      let d = off_squared(p, (self.at)(i))
      if d < least {
        least = d
        best = i
      }
      continue
    }
    let off_child = (k : Int32) => {
      match self.boxes.nodes[k] {
        Some(b) => b.off_squared(p)
        None => 1.0 / 0.0
      }
    }
    let (l, r) = (off_child(2 * n), off_child(2 * n + 1))
    if l < r {
      stack.push((2 * n + 1, r))
      stack.push((2 * n, l))
    } else {
      stack.push((2 * n, l))
      stack.push((2 * n + 1, r))
    }
  }
  (best, least)
}

///|
/// Cuts a flat convex shape where `off` changes its sign: what is above, and the rest. Slivers
/// thinner than `least` are left out.
fn cut(
  shape : Array[Vec3],
  off : (Vec3) -> Double,
  least : Double,
) -> (Array[Vec3], Array[Vec3]) {
  let sides = shape.map(off)
  let mut high = 0.0
  let mut low = 0.0
  for x in sides {
    high = high.fmax(x)
    low = low.fmin(x)
  }
  if high <= least {
    return ([], shape)
  }
  if low >= -least {
    return (shape, [])
  }
  let above = []
  let below = []
  for i, p in shape {
    let j = (i + 1) % shape.length()
    let (s, t) = (sides[i], sides[j])
    if s >= 0.0 {
      above.push(p)
    }
    if s <= 0.0 {
      below.push(p)
    }
    if (s > 0.0 && t < 0.0) || (s < 0.0 && t > 0.0) {
      let q = p + (shape[j] - p).scale(s / (s - t))
      above.push(q)
      below.push(q)
    }
  }
  (above, below)
}

///|
/// The two halves of a flat convex shape, cut across its longest way between two corners.
fn halves(shape : Array[Vec3], least : Double) -> (Array[Vec3], Array[Vec3]) {
  let mut way = @values.vec3(0.0, 0.0, 0.0)
  let mut from = way
  let mut longest = 0.0
  for i, p in shape {
    for j in 0..<i {
      let d = shape[j] - p
      if d.dot(d) > longest {
        longest = d.dot(d)
        way = d
        from = p
      }
    }
  }
  let length = longest.sqrt()
  if !(length > 0.0) {
    return ([], [])
  }
  cut(shape, p => (p - from).dot(way) / length - length * 0.5, least)
}

///|
/// How far a mesh is from another at most: no point of it is farther than this from the other, and
/// one is as far, but for a hundredth or `fine`. `farthest` is what is known already.
///
/// The way to one triangle is longest from a corner, so all of a flat piece is as near the other
/// mesh as its corners are to one triangle of it. Where that says too little and the piece isn't
/// over a flat part of the mesh either, it is cut where that triangle ends, or else in two.
fn Surface::farthest_from(
  self : Surface,
  points : ArrayView[Vec3],
  triangles : ArrayView[Corners],
  fine : Double,
  farthest : Double,
) -> Double {
  // What is found, and what can't be told finer.
  let mut found = farthest
  let mut most = 0.0
  let mut near = 0
  let probe = (p : Vec3) => {
    let (i, off) = self.nearest(p, near)
    near = i
    found = found.fmax(off.sqrt())
  }
  let known = FixedArray::make(points.length(), false)
  for t in triangles {
    for v in [t.0, t.1, t.2] {
      if !known[v] {
        known[v] = true
        probe(points[v])
      }
    }
  }
  let least = fine * 1.0e-3
  // How many pieces may be looked at.
  let mut pieces = 20 * triangles.length() + 200_000
  let stack = []
  for t in triangles {
    stack.push([points[t.0], points[t.1], points[t.2]])
    while stack.pop() is Some(shape) {
      if shape.length() < 3 {
        continue
      }
      pieces -= 1
      let middle = shape
        .fold(init=@values.vec3(0.0, 0.0, 0.0), (sum, p) => sum + p)
        .scale(1.0 / shape.length().to_double())
      probe(middle)
      let at = (self.at)(near)
      let bound = (shape : Array[Vec3]) => {
        shape.fold(init=0.0, (sum, p) => sum.fmax(off_squared(p, at))).sqrt()
      }
      let enough = () => found + (found * 0.01).fmax(fine)
      let all = bound(shape)
      if all <= enough() {
        continue
      }
      if self.over_part(shape, middle, near, 0.1 * fine) is Some(off) &&
        off <= enough() {
        continue
      }
      if pieces <= 0 {
        most = most.fmax(all)
        continue
      }
      let mut rest = shape
      let mut whole = true
      if normal_of(at) is Some(n) {
        for k in 0..<3 {
          let side = at[(k + 1) % 3] - at[k]
          let out = side.cross(n)
          let length = out.dot(out).sqrt()
          if !(length > 0.0) {
            continue
          }
          let from = at[k]
          let (beyond, within) = cut(
            rest,
            p => (p - from).dot(out) / length,
            least,
          )
          if within.is_empty() {
            // All of what is left is beyond this side.
            break
          }
          if !beyond.is_empty() {
            stack.push(beyond)
            rest = within
            whole = false
          }
        }
      }
      if bound(rest) > enough() {
        for p in rest {
          probe(p)
        }
        if whole {
          let (a, b) = halves(rest, least)
          stack.push(a)
          stack.push(b)
        } else {
          stack.push(rest)
        }
      }
    }
  }
  most.fmax(found + (found * 0.01).fmax(fine)) + 2.0 * least
}

///|
/// How far any point of either mesh is from the other at most, up to a hundredth of it or a
/// millionth of the size too much.
pub fn Reduced::off(
  self : Reduced,
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
) -> Double raise Refused {
  if self.triangles.is_empty() || triangles.is_empty() {
    return 0.0
  }
  let mut all = box_of([points[0]])
  for p in points {
    all = all.with_box({ lo: p, hi: p, })
  }
  let fine = (all.hi - all.lo).len() * 1.0e-6
  let first = Surface::new(points, triangles, 0.1 * fine)
  let made = Surface::new(self.points, self.triangles, 0.1 * fine)
  let far = first.farthest_from(self.points, self.triangles, fine, 0.0)
  far.fmax(made.farthest_from(points, triangles, fine, (far - fine) / 1.01))
}
