// Ported from solidcore-faceted's mesh_reduce.rs: a triangle mesh with fewer triangles. One corner
// after another goes onto one beside it, where that changes the shape least. The border, sharp
// edges and the shading's seams stay, and no triangle comes to cross another.

///|
/// The most triangles a corner that goes may have.
const MAX_STAR : Int32 = 128

///|
/// A triangle may turn by about 18 degrees at most.
const LEAST_DOT : Double = 0.95

///|
/// The most triangles of a mesh.
pub const MAX_TRIANGLES : Int32 = 2_000_000

///|
/// How many pairs of triangles are compared at most. A corner with thousands of triangles about it
/// has them all compared for each that goes.
const MOST_PAIRS : Int32 = 150_000_000

///|
/// 64 roundings of 1.
const SLACK : Double = 1.4210854715202004e-14

///|
/// A mesh with fewer triangles.
#derive(Eq, @debug.Debug)
pub(all) struct Reduced {
  points : Array[Vec3]
  triangles : Array[(Int32, Int32, Int32)]
  /// The shading at each triangle's corners, if some was given.
  normals : Array[FixedArray[Vec3]]?
  /// How many triangles there were, and how many of them were there twice or had no area.
  given : Int32
  twice : Int32
  flat : Int32
  closed : Bool
  /// Whether more could have gone, but it would have taken too long.
  stopped : Bool
}

///|
/// What is about a vertex: the corner after it of each triangle, in order.
priv struct Star {
  from : FixedArray[Int32]
  /// On the border the last corner, else -1.
  last : Int32
}

///|
fn Star::find(self : Star, vertex : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = self.from.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if self.from[mid] < vertex {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < self.from.length() && self.from[lo] == vertex {
    lo
  } else {
    -1
  }
}

///|
/// How many vertices are beside both.
fn Star::common(self : Star, other : Star) -> Int32 {
  let mut a = 0
  let mut b = 0
  let mut count = 0
  while a < self.from.length() && b < other.from.length() {
    let (u, v) = (self.from[a], other.from[b])
    if u == v {
      count += 1
    }
    if u <= v {
      a += 1
    }
    if v <= u {
      b += 1
    }
  }
  if other.last >= 0 && self.find(other.last) >= 0 {
    count += 1
  }
  count
}

///|
priv struct Mesh {
  points : ArrayView[Vec3]
  faces : FixedArray[Tri?]
  normals : FixedArray[FixedArray[Vec3]]?
  /// The triangles at each vertex.
  about : FixedArray[Array[Int32]]
  boxes : Boxes
  /// Triangles known not to cross another.
  clear : FixedArray[Bool]
  /// How many pairs have been compared.
  mut pairs : Int32
}

///|
/// A triangle as it would be.
priv struct Change {
  tri : Tri
  box : Box
}

///|
/// The triangles about a vertex, if they go round it once, or `within` false, along the border.
fn Mesh::star(self : Mesh, vertex : Int32, within~ : Bool) -> Star? {
  let ids = self.about[vertex]
  let n = ids.length()
  if n < 1 || n > MAX_STAR || (within && n < 3) {
    return None
  }
  let from = FixedArray::make(n, 0)
  let to = FixedArray::make(n, 0)
  for k, id in ids {
    guard self.faces[id] is Some(t) else { return None }
    let i = t.corner(vertex)
    let (u, v) = (t.ids[(i + 1) % 3], t.ids[(i + 2) % 3])
    let mut j = k
    while j > 0 && from[j - 1] >= u {
      if from[j - 1] == u {
        return None
      }
      from[j] = from[j - 1]
      to[j] = to[j - 1]
      j -= 1
    }
    from[j] = u
    to[j] = v
  }
  let closed : Star = { from, last: -1, }
  let mut start = from[0]
  let mut open_ = false
  if !within {
    for u in from {
      if !to.contains(u) {
        if open_ {
          return None
        }
        start = u
        open_ = true
      }
    }
  }
  let mut next = start
  for step in 1..<=n {
    let i = closed.find(next)
    if i < 0 {
      return None
    }
    next = to[i]
    if next == start {
      return if !open_ && step == n { Some(closed) } else { None }
    }
    if open_ && step == n && closed.find(next) < 0 {
      return Some({ from, last: next, })
    }
  }
  None
}

///|
fn size_of(at : FixedArray[Vec3]) -> Double {
  let mut size = 1.0
  for p in at {
    size = size.fmax(p.x.abs()).fmax(p.y.abs()).fmax(p.z.abs())
  }
  size
}

///|
/// The shading at a vertex, if all its triangles have the same there.
fn Mesh::shading(
  self : Mesh,
  normals : FixedArray[FixedArray[Vec3]],
  vertex : Int32,
) -> Vec3? {
  let mut shared : Vec3? = None
  for id in self.about[vertex] {
    guard self.faces[id] is Some(t) else { return None }
    let n = normals[id][t.corner(vertex)]
    if shared is Some(old) && !same_way(old, n) {
      return None
    }
    shared = Some(n)
  }
  shared
}

///|
/// The triangles about `from` as they are once it is at `to`, if the surface stays one and none
/// turns too far.
fn Mesh::moved(
  self : Mesh,
  from : Int32,
  to : Int32,
  star : Star,
) -> Array[Change]? {
  guard self.star(to, within=false) is Some(other) && star.common(other) == 2 else {
    return None
  }
  let mut both = 0
  for id in self.about[from] {
    if self.about[to].contains(id) {
      both += 1
    }
  }
  if both != 2 {
    return None
  }
  if self.normals is Some(normals) &&
    (self.shading(normals, from) is None || self.shading(normals, to) is None) {
    return None
  }
  let changes = []
  for id in self.about[from] {
    guard self.faces[id] is Some(t) else { return None }
    if t.has(to) {
      continue
    }
    let i = t.corner(from)
    let ids = t.ids.copy()
    let at = t.at.copy()
    ids[i] = to
    at[i] = self.points[to]
    guard normal_of(t.at) is Some(was) &&
      normal_of(at) is Some(is_) &&
      was.dot(is_) > LEAST_DOT else {
      return None
    }
    changes.push({ tri: { ids, at, seen: -1, }, box: box_of(at), })
  }
  Some(changes)
}

///|
fn Mesh::conflicts(self : Mesh, a : Tri, b : Tri) -> Bool {
  self.pairs += 1
  conflicts(a, b)
}

///|
/// Whether the changed triangles, and those they come from, cross no other.
fn Mesh::free(self : Mesh, from : Int32, changes : Array[Change]) -> Bool {
  guard changes is [first, .. rest] else { return false }
  let own = self.about[from]
  let mut box = first.box
  for c in rest {
    box = box.with_box(c.box)
  }
  let mut size = 1.0
  for c in changes {
    size = size.fmax(size_of(c.tri.at))
  }
  let by = size * SLACK
  if self.boxes.any(box, by, (id, about) => {
      if own.contains(id) {
        return false
      }
      for c in changes {
        if c.box.meets(about, by) &&
          self.faces[id] is Some(t) &&
          self.conflicts(c.tri, t) {
          return true
        }
      }
      false
    }) {
    return false
  }
  for i, a in changes {
    for j in 0..<i {
      let b = changes[j]
      if a.box.meets(b.box, by) && self.conflicts(a.tri, b.tri) {
        return false
      }
    }
  }
  // What crosses already stays as it is.
  for id in own {
    if self.clear[id] {
      continue
    }
    guard self.faces[id] is Some(t) else { return false }
    if self.boxes.any(box_of(t.at), size_of(t.at) * SLACK, (other, _) => {
        other != id && self.faces[other] is Some(o) && self.conflicts(t, o)
      }) {
      return false
    }
    self.clear[id] = true
  }
  true
}

///|
/// The vertices still to be looked at: those with the least cost first, and of these the one that
/// has waited longest.
priv struct Queue {
  heap : Array[Int64]
  /// The vertex of each ticket.
  who : Array[Int32]
  /// 0 for vertices that aren't in it, 1 for those that are, 2 for those to go behind the others
  /// once more.
  state : FixedArray[Int32]
}

///|
/// The cost, roughly: the same for all within a quarter of a power of two.
fn band(cost : Double) -> Int32 {
  (cost.reinterpret_as_uint64() >> 50).to_int()
}

///|
fn Queue::push(self : Queue, vertex : Int32, band : Int32) -> Unit {
  if self.state[vertex] != 0 {
    return
  }
  self.state[vertex] = 1
  let key = (band.to_int64() << 40) | self.who.length().to_int64()
  self.who.push(vertex)
  let heap = self.heap
  heap.push(key)
  let mut i = heap.length() - 1
  while i > 0 && heap[(i - 1) / 2] > key {
    heap[i] = heap[(i - 1) / 2]
    i = (i - 1) / 2
  }
  heap[i] = key
}

///|
/// The next vertex with its band.
fn Queue::pop(self : Queue) -> (Int32, Int32)? {
  let heap = self.heap
  guard heap.get(0) is Some(top) && heap.pop() is Some(last) else {
    return None
  }
  let n = heap.length()
  if n > 0 {
    let mut i = 0
    for ;; {
      let mut child = 2 * i + 1
      if child >= n {
        break
      }
      if child + 1 < n && heap[child + 1] < heap[child] {
        child += 1
      }
      if heap[child] >= last {
        break
      }
      heap[i] = heap[child]
      i = child
    }
    heap[i] = last
  }
  Some((self.who[(top & 0xFF_FFFF_FFFFL).to_int()], (top >> 40).to_int()))
}

///|
/// A way a vertex can go.
priv struct Way {
  cost : Double
  length : Double
  to : Int32
}

///|
fn Way::before(self : Way, other : Way) -> Bool {
  if self.cost != other.cost {
    self.cost < other.cost
  } else if self.length != other.length {
    self.length < other.length
  } else {
    self.to < other.to
  }
}

///|
/// The mesh with `target` triangles or fewer, or as few as it can have. `normals` are the shading
/// at each triangle's corners.
pub fn reduce(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  target : Int32,
  normals? : ArrayView[FixedArray[Vec3]],
) -> Reduced raise Refused {
  guard triangles.length() <= MAX_TRIANGLES &&
    points.length() <= 3 * MAX_TRIANGLES else {
    raise Refused(
      "the mesh has \{triangles.length()} triangles, more than the \{MAX_TRIANGLES} this can take",
    )
  }
  for p in points {
    guard p.is_finite() else {
      raise Refused("a corner of the mesh isn't anywhere")
    }
  }
  if normals is Some(list) {
    guard list.length() == triangles.length() &&
      list
      .iter()
      .all(n => {
        n.length() == 3 &&
        n[0].is_finite() &&
        n[1].is_finite() &&
        n[2].is_finite()
      }) else {
      raise Refused("the shading doesn't fit the mesh")
    }
  }
  let found = topology(points, triangles, normals)
  let { work, fixed, before, after, closed, .. } = found
  let live = Array::makei(triangles.length(), i => i).filter(i => work.kept[i])
  let origin = if points is [first, ..] {
    first
  } else {
    @values.vec3(0.0, 0.0, 0.0)
  }
  let quadrics = FixedArray::make(points.length(), no_quadric())
  let about : FixedArray[Array[Int32]] = FixedArray::makei(points.length(), _ => {
    []
  })
  let faces : FixedArray[Tri?] = FixedArray::make(live.length(), None)
  for id, i in live {
    let t = work.triangles[i]
    let at = work.at(t)
    let far = () => {
      Refused("the triangle at \{shown(at[0])} is too large or too small")
    }
    guard quadric(at[0] - origin, at[1] - origin, at[2] - origin) is Some(q) else {
      raise far()
    }
    for v in [t.0, t.1, t.2] {
      guard sum_of(quadrics[v], q) is Some(sum) else { raise far() }
      quadrics[v] = sum
      about[v].push(id)
    }
    faces[id] = Some({ ids: [t.0, t.1, t.2], at, seen: -1, })
  }
  let mesh : Mesh = {
    points,
    faces,
    normals: work.normals.map(list => {
      FixedArray::makei(live.length(), id => list[live[id]])
    }),
    about,
    boxes: Boxes::new(live.length(), id => work.at(work.triangles[live[id]])),
    clear: FixedArray::make(live.length(), false),
    pairs: 0,
  }
  let mut left = live.length()
  let queue : Queue = {
    heap: [],
    who: [],
    state: FixedArray::make(points.length(), 0),
  }
  // The ways a vertex may go.
  let ways = (from : Int32, star : Star) => {
    let out : Array[Way] = []
    let on_edge = before[from] >= 0
    for to in star.from {
      if on_edge && to != before[from] && to != after[from] {
        continue
      }
      let cost = cost_at(quadrics[from], quadrics[to], points[to] - origin)
      if cost < 0.0 {
        continue
      }
      let step = points[to] - points[from]
      let way = { cost, length: step.dot(step), to, }
      let mut k = out.length()
      out.push(way)
      while k > 0 && way.before(out[k - 1]) {
        out[k] = out[k - 1]
        k -= 1
      }
      out[k] = way
    }
    out
  }
  if left > target {
    for v in 0..<points.length() {
      if !fixed[v] &&
        mesh.star(v, within=true) is Some(star) &&
        ways(v, star) is [first, ..] {
        queue.push(v, band(first.cost))
      }
    }
  }
  // A sharp edge has closed onto itself where both ends are one.
  let relink = (v : Int32, old : Int32, new : Int32) => {
    if before[v] < 0 {
      return
    }
    if before[v] == old {
      before[v] = new
    }
    if after[v] == old {
      after[v] = new
    }
    if before[v] == after[v] || before[v] == v || after[v] == v {
      before[v] = -1
      after[v] = -1
      fixed[v] = true
    }
  }
  while left > target && left >= 2 && mesh.pairs < MOST_PAIRS {
    guard queue.pop() is Some((from, level)) else { break }
    let state = queue.state[from]
    queue.state[from] = 0
    if level == 0 && state == 2 {
      queue.push(from, level)
      continue
    }
    guard mesh.star(from, within=true) is Some(star) else { continue }
    let on_edge = before[from] >= 0
    for way in ways(from, star) {
      let next = band(way.cost)
      if next > level {
        queue.push(from, next)
        break
      }
      let to = way.to
      let other = if before[from] == to { after[from] } else { before[from] }
      if on_edge && !straight(points[other], points[from], points[to]) {
        continue
      }
      guard sum_of(quadrics[from], quadrics[to]) is Some(sum) &&
        mesh.moved(from, to, star) is Some(changes) &&
        mesh.free(from, changes) else {
        continue
      }
      let shade = mesh.normals.bind(normals => mesh.shading(normals, to))
      quadrics[to] = sum
      if on_edge {
        relink(to, from, other)
        relink(other, from, to)
      }
      let affected = about[from]
      about[from] = []
      let mut k = 0
      for id in affected {
        guard faces[id] is Some(old) else { continue }
        for v in old.ids {
          if v == from {
            continue
          }
          let ids = about[v]
          if ids.search(id) is Some(i) {
            ids.swap(i, ids.length() - 1)
            ids.pop() |> ignore
          }
          if !fixed[v] {
            // Where all is flat every way costs nothing: those not yet touched come first, or one
            // vertex would gather them all.
            if level == 0 && queue.state[v] == 1 {
              queue.state[v] = 2
            }
            queue.push(v, level)
          }
        }
        if old.has(to) {
          left -= 1
          faces[id] = None
          mesh.boxes.update(id, None)
          continue
        }
        let change = changes[k]
        k += 1
        faces[id] = Some(change.tri)
        if mesh.normals is Some(normals) && shade is Some(n) {
          let list = normals[id].copy()
          list[change.tri.corner(to)] = n
          normals[id] = list
        }
        for v in change.tri.ids {
          about[v].push(id)
        }
        mesh.boxes.update(id, Some(change.box))
        mesh.clear[id] = true
      }
      break
    }
  }
  let number = FixedArray::make(points.length(), -1)
  let out_points = []
  for v, ids in about {
    if !ids.is_empty() {
      number[v] = out_points.length()
      out_points.push(points[v])
    }
  }
  let out = []
  let out_normals = []
  for id, face in faces {
    guard face is Some(t) else { continue }
    out.push((number[t.ids[0]], number[t.ids[1]], number[t.ids[2]]))
    if mesh.normals is Some(list) {
      out_normals.push(list[id])
    }
  }
  let made : Reduced = {
    points: out_points,
    triangles: out,
    normals: mesh.normals.map(_ => out_normals),
    given: triangles.length(),
    twice: found.twice,
    flat: found.flat,
    closed,
    stopped: left > target && mesh.pairs >= MOST_PAIRS,
  }
  made
}

///|
/// Whether a sharp edge runs nearly straight on at its middle point.
fn straight(a : Vec3, b : Vec3, c : Vec3) -> Bool {
  let way = (d : Vec3) => {
    let length = d.dot(d).sqrt()
    if @values.is_finite(length) && length > 0.0 {
      Some(@values.vec3(d.x / length, d.y / length, d.z / length))
    } else {
      None
    }
  }
  way(b - a) is Some(u) && way(c - b) is Some(v) && u.dot(v) > LEAST_DOT
}

///|
/// The mesh turned outward if that isn't sure any more: when triangles went first and it is closed.
pub fn Reduced::outward(self : Reduced) -> Reduced raise Refused {
  if (self.twice == 0 && self.flat == 0) || !self.closed {
    return self
  }
  guard self.points is [origin, ..] else { return self }
  let ivl = (x : Double, from : Double) => {
    @geom.Ivl::point(x).sub_ulp(@geom.Ivl::point(from))
  }
  let from = (v : Int32) => {
    let p = self.points[v]
    (ivl(p.x, origin.x), ivl(p.y, origin.y), ivl(p.z, origin.z))
  }
  let mut sum = @geom.Ivl::point(0.0)
  for t in self.triangles {
    let (ax, ay, az) = from(t.0)
    let (bx, by, bz) = from(t.1)
    let (cx, cy, cz) = from(t.2)
    let x = by.mul_ulp(cz).sub_ulp(bz.mul_ulp(cy))
    let y = bz.mul_ulp(cx).sub_ulp(bx.mul_ulp(cz))
    let z = bx.mul_ulp(cy).sub_ulp(by.mul_ulp(cx))
    sum = sum.add_ulp(
      ax.mul_ulp(x).add_ulp(ay.mul_ulp(y)).add_ulp(az.mul_ulp(z)),
    )
  }
  if sum.is_finite() && sum.lo > 0.0 {
    return self
  }
  guard sum.is_finite() && sum.hi < 0.0 else {
    raise Refused(
      "the mesh encloses nothing, so it can't be told what is inside",
    )
  }
  {
    ..self,
    triangles: self.triangles.map(t => (t.0, t.2, t.1)),
    normals: self.normals.map(list => list.map(n => [n[0], n[2], n[1]])),
  }
}
