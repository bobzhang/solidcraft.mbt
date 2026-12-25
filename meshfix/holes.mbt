// Ported from solidcore-faceted's faceted_exchange/repair.rs (`fill_holes`, `loops`,
// `least_bending`, `by_ears`): new triangles over the holes of a mesh.

///|
/// The most edges of a hole that is filled with the triangles that bend least together, which
/// takes the cube of their number; a larger one is filled ear by ear.
const MOST_OPTIMAL : Int32 = 300

///|
/// How far from flat a hole may be, as a part of its size, for its fill to be looked at for
/// triangles outside it.
const FLAT_RIM : Double = 1.0e-3

///|
const PI : Double = 3.141592653589793

///|
/// Two bends no further apart than this are the same.
const SAME_BEND : Double = 1.0e-9

///|
/// What a side along an edge that the mesh has counts as: more than any triangle can bend.
const CROSSING : Double = 6.283185307179586

///|
/// The holes of a mesh whose sheets run one way, each filled with triangles of its own.
fn fill_holes(
  points : Array[Vec3],
  triangles : Array[Tri],
  work : Work,
) -> Array[Array[Tri]] raise Refused {
  let uses = edge_counts(triangles)
  // The open edges as a fill runs along them, with the normal of the triangle there.
  let onward : Map[Int32, Array[Int32]] = Map([])
  let rim : Map[(Int32, Int32), Vec3] = Map([])
  for t in triangles {
    for s in sides(t) {
      if uses.get_or_default(edge(s.0, s.1), 0) == 1 {
        add(onward, s.1, s.0)
        if direction(area(points, t)) is Some(n) {
          rim[(s.1, s.0)] = n
        }
      }
    }
  }
  if onward.is_empty() {
    return []
  }
  let existing : Map[Tri, Unit] = Map([])
  for t in triangles {
    existing[sorted(t)] = ()
  }
  let filled = []
  for hole in loops(onward) {
    let n = hole.length()
    guard n > 2 else { continue }
    let fill = if n == 3 {
      [(hole[0], hole[1], hole[2])]
    } else if n <= MOST_OPTIMAL {
      let fill = least_bending(points, hole, rim, uses, work)
      if folds_over(points, hole, fill) {
        by_ears(points, hole, uses, work)
      } else {
        fill
      }
    } else {
      by_ears(points, hole, uses, work)
    }
    // A fill that lays triangles on those of the mesh only doubles a sheet, and one that gives an
    // edge a third triangle closes nothing.
    guard !fill.is_empty() && !fill.any(t => existing.contains(sorted(t))) else {
      continue
    }
    let added = edge_counts(fill)
    let mut crowds = false
    for e, n in added {
      if uses.get_or_default(e, 0) + n > 2 {
        crowds = true
      }
    }
    guard !crowds else { continue }
    for e, n in added {
      uses[e] = uses.get_or_default(e, 0) + n
    }
    filled.push(fill)
  }
  filled
}

///|
/// The loops that some edges make, each through a corner once. Edges that lead nowhere are left
/// out.
fn loops(onward : Map[Int32, Array[Int32]]) -> Array[Array[Int32]] {
  let starts = onward.keys().collect()
  starts.sort()
  let found = []
  for start in starts {
    while onward.get(start) is Some(ends) && !ends.is_empty() {
      let path = [start]
      let at : Map[Int32, Int32] = Map([])
      at[start] = 0
      while onward.get(path[path.length() - 1]) is Some(list) &&
            list.pop() is Some(next) {
        match at.get(next) {
          Some(from) => {
            let loop_ = path[from:].to_owned()
            for i in 1..<loop_.length() {
              at.remove(loop_[i])
            }
            found.push(loop_)
            path.truncate(from + 1)
          }
          None => {
            at[next] = path.length()
            path.push(next)
          }
        }
      }
    }
  }
  found
}

///|
/// Twice the area of a triangle in a plane, less than nothing for one that runs clockwise.
fn twice(
  a : (Double, Double),
  b : (Double, Double),
  c : (Double, Double),
) -> Double {
  (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
}

///|
/// Two directions across a normal, the way round that it sees anticlockwise.
fn across(n : Vec3) -> (Vec3, Vec3)? {
  let axis = if n.x.abs() < 0.6 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 1.0, 0.0)
  }
  match direction(axis.cross(n)) {
    Some(u) => Some((u, n.cross(u)))
    None => None
  }
}

///|
/// A loop's corners from its first one, and its normal.
fn seen(points : Array[Vec3], hole : Array[Int32]) -> (Array[Vec3], Vec3?) {
  let base = points[hole[0]]
  let at = hole.map(c => points[c] - base)
  let mut total = @values.vec3(0.0, 0.0, 0.0)
  for i, p in at {
    total = total + p.cross(at[(i + 1) % at.length()])
  }
  (at, direction(total))
}

///|
/// Whether a fill has triangles outside a hole that is all but flat and doesn't cross itself.
fn folds_over(
  points : Array[Vec3],
  hole : Array[Int32],
  fill : Array[Tri],
) -> Bool {
  let (at, n) = seen(points, hole)
  guard n is Some(n) && across(n) is Some((u, v)) else { return false }
  let mut size = 0.0
  for p in at {
    size = size.fmax(p.len())
  }
  if at.any(p => p.dot(n).abs() > FLAT_RIM * size) {
    return false
  }
  let flat = at.map(p => (p.dot(u), p.dot(v)))
  let count = flat.length()
  for i in 0..<count {
    for j in (i + 2)..<count {
      if i == 0 && j + 1 == count {
        continue
      }
      let (a, b) = (flat[i], flat[(i + 1) % count])
      let (c, d) = (flat[j], flat[(j + 1) % count])
      if twice(a, b, c) * twice(a, b, d) < 0.0 &&
        twice(c, d, a) * twice(c, d, b) < 0.0 {
        return false
      }
    }
  }
  fill.any(t => area(points, t).dot(n) <= 0.0)
}

///|
/// The angle between two normals. A triangle of no area bends against nothing.
fn bend(a : Vec3?, b : Vec3?) -> Double {
  match (a, b) {
    (Some(a), Some(b)) => @det.acos(a.dot(b).fmax(-1.0).fmin(1.0))
    _ => 0.0
  }
}

///|
/// The fill whose largest bend is least, and of those the one of least area (P. Liepa, "Filling
/// Holes in Meshes", 2003).
fn least_bending(
  points : Array[Vec3],
  hole : Array[Int32],
  rim : Map[(Int32, Int32), Vec3],
  edges : Map[Int64, Int32],
  work : Work,
) -> Array[Tri] raise Refused {
  let n = hole.length()
  let steps = n.to_int64()
  work.take(steps * steps * steps / 6L)
  let bends = Array::make(n * n, 0.0)
  let areas = Array::make(n * n, 0.0)
  let best = Array::make(n * n, -1)
  let normals : Array[Vec3?] = Array::make(n * n, None)
  let taken = Array::make(n * n, false)
  for i in 0..<n {
    if i + 1 < n {
      normals[i * n + i + 1] = rim.get((hole[i], hole[i + 1]))
    }
    for k in (i + 2)..<n {
      taken[i * n + k] = edges.contains(edge(hole[i], hole[k]))
    }
  }
  let last = rim.get((hole[n - 1], hole[0]))
  for span in 2..<n {
    for i in 0..<(n - span) {
      let k = i + span
      let all = span == n - 1
      let mut least = 0.0
      let mut size = 0.0
      let mut at = -1
      let mut normal : Vec3? = None
      for m in (i + 1)..<k {
        let (left, right) = (i * n + m, m * n + k)
        let doubled = area(points, (hole[i], hole[m], hole[k]))
        let own = direction(doubled)
        let mut bent = if taken[left] ||
          taken[right] ||
          (!all && taken[i * n + k]) {
          CROSSING
        } else if own is None {
          PI
        } else {
          bend(own, normals[left]).fmax(bend(own, normals[right]))
        }
        if all {
          bent = bent.fmax(bend(own, last))
        }
        bent = bent.fmax(bends[left]).fmax(bends[right])
        let total = areas[left] + areas[right] + doubled.len() / 2.0
        let less = if (bent - least).abs() > SAME_BEND {
          bent < least
        } else {
          total < size
        }
        if at < 0 || less {
          least = bent
          size = total
          at = m
          normal = own
        }
      }
      bends[i * n + k] = least
      areas[i * n + k] = size
      best[i * n + k] = at
      normals[i * n + k] = normal
    }
  }
  if bends[n - 1] >= CROSSING - SAME_BEND {
    return []
  }
  let fill = []
  let spans = [(0, n - 1)]
  while spans.pop() is Some((i, k)) {
    guard k >= i + 2 else { continue }
    let m = best[i * n + k]
    fill.push((hole[i], hole[m], hole[k]))
    spans.push((i, m))
    spans.push((m, k))
  }
  fill
}

///|
/// A hole as it is filled one corner at a time.
priv struct Ring {
  hole : Array[Int32]
  at : Array[Vec3]
  flat : Array[(Double, Double)]
  /// A corner that turns by less is straight.
  tiny : Double
  before : Array[Int32]
  after : Array[Int32]
  /// The corners that don't turn inwards: only they can lie in an ear.
  back : Map[Int32, Unit]
}

///|
fn Ring::look(self : Ring, i : Int32) -> Unit {
  let turn = twice(
    self.flat[self.before[i]],
    self.flat[i],
    self.flat[self.after[i]],
  )
  if turn <= self.tiny {
    self.back[i] = ()
  } else {
    self.back.remove(i)
  }
}

///|
/// The angle of a corner that can be cut off.
fn Ring::ear(
  self : Ring,
  i : Int32,
  edges : Map[Int64, Int32],
  work : Work,
) -> Double? raise Refused {
  let (b, a) = (self.before[i], self.after[i])
  let (pb, pi, pa) = (self.flat[b], self.flat[i], self.flat[a])
  guard twice(pb, pi, pa) > self.tiny &&
    !edges.contains(edge(self.hole[b], self.hole[a])) else {
    return None
  }
  work.take(self.back.length().to_int64() + 1L)
  for m, _ in self.back {
    let p = self.flat[m]
    if m != b &&
      m != a &&
      m != i &&
      twice(pb, pi, p) >= 0.0 &&
      twice(pi, pa, p) >= 0.0 &&
      twice(pa, pb, p) >= 0.0 {
      return None
    }
  }
  let (u, v) = (self.at[b] - self.at[i], self.at[a] - self.at[i])
  let lengths = (u.dot(u) * v.dot(v)).sqrt()
  Some(
    if lengths > 0.0 {
      @det.acos((u.dot(v) / lengths).fmax(-1.0).fmin(1.0))
    } else {
      PI
    },
  )
}

///|
/// A hole filled one corner at a time, the sharpest first of those that hold no other corner.
/// Nothing when it runs out of them.
fn by_ears(
  points : Array[Vec3],
  hole : Array[Int32],
  edges : Map[Int64, Int32],
  work : Work,
) -> Array[Tri] raise Refused {
  let n = hole.length()
  let (at, normal) = seen(points, hole)
  guard normal is Some(normal) && across(normal) is Some((u, v)) else {
    return []
  }
  let flat = at.map(p => (p.dot(u), p.dot(v)))
  let mut lo = flat[0]
  let mut hi = flat[0]
  for p in flat {
    lo = (lo.0.fmin(p.0), lo.1.fmin(p.1))
    hi = (hi.0.fmax(p.0), hi.1.fmax(p.1))
  }
  let size = (hi.0 - lo.0).fmax(hi.1 - lo.1)
  let ring : Ring = {
    hole,
    at,
    flat,
    tiny: (size * size * 1.0e-12).fmax(2.2250738585072014e-308),
    before: Array::makei(n, i => (i + n - 1) % n),
    after: Array::makei(n, i => (i + 1) % n),
    back: Map([]),
  }
  for i in 0..<n {
    ring.look(i)
  }
  // The ears by how sharp they are, then by number, each with how often its corner had changed.
  let changes = Array::make(n, 0)
  let ears : Heap = { list: [], }
  for i in 0..<n {
    if ring.ear(i, edges, work) is Some(angle) {
      ears.push((angle, i, 0))
    }
  }
  let mut on_ring = 0
  let fill = []
  while fill.length() < n - 3 {
    guard ears.pop() is Some((_, tip, when)) else { return [] }
    guard changes[tip] == when else { continue }
    let (b, a) = (ring.before[tip], ring.after[tip])
    fill.push((hole[b], hole[tip], hole[a]))
    on_ring = b
    changes[tip] = -1
    ring.back.remove(tip)
    ring.after[b] = a
    ring.before[a] = b
    for c in [b, a] {
      ring.look(c)
      changes[c] += 1
      if ring.ear(c, edges, work) is Some(angle) {
        ears.push((angle, c, changes[c]))
      }
    }
  }
  let (x, z) = (ring.before[on_ring], ring.after[on_ring])
  guard twice(flat[x], flat[on_ring], flat[z]) > ring.tiny else { return [] }
  fill.push((hole[x], hole[on_ring], hole[z]))
  fill
}

///|
/// Ears in the order they are to be cut, the first on top.
priv struct Heap {
  list : Array[(Double, Int32, Int32)]
}

///|
fn sooner(a : (Double, Int32, Int32), b : (Double, Int32, Int32)) -> Bool {
  a.0 < b.0 || (a.0 == b.0 && a.1 < b.1)
}

///|
fn Heap::push(self : Heap, item : (Double, Int32, Int32)) -> Unit {
  let list = self.list
  list.push(item)
  let mut i = list.length() - 1
  while i > 0 && sooner(list[i], list[(i - 1) / 2]) {
    list.swap(i, (i - 1) / 2)
    i = (i - 1) / 2
  }
}

///|
fn Heap::pop(self : Heap) -> (Double, Int32, Int32)? {
  let list = self.list
  guard !list.is_empty() else { return None }
  list.swap(0, list.length() - 1)
  let top = list.pop()
  let mut i = 0
  for ;; {
    let mut least = i
    for child in [2 * i + 1, 2 * i + 2] {
      if child < list.length() && sooner(list[child], list[least]) {
        least = child
      }
    }
    if least == i {
      break
    }
    list.swap(i, least)
    i = least
  }
  top
}
