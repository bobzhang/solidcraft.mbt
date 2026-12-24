// The constrained Delaunay triangulation the original takes from the crate `spade`
// (2.15, MIT or Apache-2.0): points inserted one at a time by Lawson's flips, constraint edges,
// point location, and Ruppert refinement as `spade`'s `refine` does it with constraint edges kept
// and outer faces excluded. Written anew from the algorithms, on triangles that close round a
// vertex at infinity; where more than three points lie on one circle the diagonals may differ
// from `spade`'s once a constraint has been forced through them.

///|
/// The vertex at infinity, on every triangle outside the hull.
const GHOST : Int32 = -1

///|
/// Triangle `t` is the half-edges `3t`, `3t + 1`, `3t + 2`, counter-clockwise.
priv struct Cdt {
  x : Array[Double]
  y : Array[Double]
  /// Per half-edge: the vertex it starts at.
  org : Array[Int32]
  /// Per half-edge: the same edge from the other triangle.
  twin : Array[Int32]
  /// Per half-edge: whether it is a constraint.
  fixed : Array[Bool]
  /// Per vertex: a half-edge that starts there.
  out : Array[Int32]
  /// The vertices so far while they all lie on one line.
  line : Array[Int32]
  /// How many edges are constraints.
  mut constraints : Int32
  /// Where the next search starts.
  mut near : Int32
  /// Half-edges to look at after an insertion.
  stack : Array[Int32]
}

///|
/// Where a point lies.
priv enum Located {
  /// No triangles yet.
  Nowhere
  AtVertex(Int32)
  /// On the edge of this half-edge.
  OnEdge(Int32)
  InTriangle(Int32)
  /// Beyond the hull: a triangle on the vertex at infinity.
  Outside(Int32)
}

///|
fn Cdt::new() -> Cdt {
  {
    x: [],
    y: [],
    org: [],
    twin: [],
    fixed: [],
    out: [],
    line: [],
    constraints: 0,
    near: 0,
    stack: [],
  }
}

///|
#inline
fn next_of(e : Int32) -> Int32 {
  if e % 3 == 2 {
    e - 2
  } else {
    e + 1
  }
}

///|
#inline
fn prev_of(e : Int32) -> Int32 {
  if e % 3 == 0 {
    e + 2
  } else {
    e - 1
  }
}

///|
/// How many triangles there are, those at infinity included.
fn Cdt::triangles(self : Cdt) -> Int32 {
  self.org.length() / 3
}

///|
fn Cdt::vertices(self : Cdt) -> Int32 {
  self.x.length()
}

///|
fn Cdt::at(self : Cdt, v : Int32) -> @values.Vec2 {
  { x: self.x[v], y: self.y[v], }
}

///|
/// Whether triangle `t` is inside the hull.
fn Cdt::real(self : Cdt, t : Int32) -> Bool {
  self.org[3 * t] >= 0 && self.org[3 * t + 1] >= 0 && self.org[3 * t + 2] >= 0
}

///|
fn Cdt::corners(self : Cdt, t : Int32) -> Triangle {
  (self.org[3 * t], self.org[3 * t + 1], self.org[3 * t + 2])
}

///|
/// `orient` of vertices `a`, `b` and the point `p`.
#inline
fn Cdt::side(
  self : Cdt,
  a : Int32,
  b : Int32,
  px : Double,
  py : Double,
) -> Double {
  orient(self.x[a], self.y[a], self.x[b], self.y[b], px, py)
}

///|
fn Cdt::side_of(self : Cdt, a : Int32, b : Int32, c : Int32) -> Double {
  self.side(a, b, self.x[c], self.y[c])
}

///|
/// `in_circle` of the vertices `a`, `b`, `c` and the point `p`.
fn Cdt::circle(
  self : Cdt,
  a : Int32,
  b : Int32,
  c : Int32,
  px : Double,
  py : Double,
) -> Double {
  in_circle(
    self.x[a],
    self.y[a],
    self.x[b],
    self.y[b],
    self.x[c],
    self.y[c],
    px,
    py,
  )
}

///|
/// A new triangle, its neighbours to be set.
fn Cdt::triangle(self : Cdt, a : Int32, b : Int32, c : Int32) -> Int32 {
  let e = self.org.length()
  for v in [a, b, c] {
    self.org.push(v)
    self.twin.push(-1)
    self.fixed.push(false)
  }
  e
}

///|
fn Cdt::link(self : Cdt, e : Int32, f : Int32) -> Unit {
  self.twin[e] = f
  self.twin[f] = e
}

///|
/// Slot `e` made to hold the edge that `was` holds the other side of.
fn Cdt::hold(self : Cdt, e : Int32, was : Int32, fixed : Bool) -> Unit {
  self.link(e, was)
  self.fixed[e] = fixed
}

///|
fn Cdt::starts(self : Cdt, v : Int32, e : Int32) -> Unit {
  self.org[e] = v
  if v >= 0 {
    self.out[v] = e
  }
}

///|
/// Where `(px, py)` lies, searched from triangle `from`.
fn Cdt::locate(self : Cdt, px : Double, py : Double, from : Int32) -> Located {
  if self.org.is_empty() {
    return Nowhere
  }
  let mut t = if from >= 0 && from < self.triangles() { from } else { 0 }
  if !self.real(t) {
    // The triangle inside its hull edge.
    for e in (3 * t)..<(3 * t + 3) {
      if self.org[e] >= 0 && self.org[next_of(e)] >= 0 {
        t = self.twin[e] / 3
        break
      }
    }
  }
  let mut came = -1
  let mut steps = 0
  let most = 4 * self.triangles() + 16
  while steps < most {
    steps += 1
    let mut zero = -1
    let mut second = -1
    let mut moved = false
    for k in 0..<3 {
      let e = 3 * t + (k + steps) % 3
      if e == came {
        continue
      }
      let s = self.side(self.org[e], self.org[next_of(e)], px, py)
      if s < 0.0 {
        let f = self.twin[e]
        if !self.real(f / 3) {
          return Outside(f / 3)
        }
        came = f
        t = f / 3
        moved = true
        break
      }
      if s == 0.0 {
        if zero < 0 {
          zero = e
        } else {
          second = e
        }
      }
    }
    if moved {
      continue
    }
    // The edge come through has the point strictly inside it.
    return self.settled(t, zero, second)
  }
  // The walk went round: look at every triangle.
  for t in 0..<self.triangles() {
    if !self.real(t) {
      continue
    }
    let mut zero = -1
    let mut second = -1
    let mut inside = true
    for e in (3 * t)..<(3 * t + 3) {
      let s = self.side(self.org[e], self.org[next_of(e)], px, py)
      if s < 0.0 {
        inside = false
        break
      }
      if s == 0.0 {
        if zero < 0 {
          zero = e
        } else {
          second = e
        }
      }
    }
    if inside {
      return self.settled(t, zero, second)
    }
  }
  for t in 0..<self.triangles() {
    for e in (3 * t)..<(3 * t + 3) {
      let a = self.org[e]
      let b = self.org[next_of(e)]
      if a >= 0 &&
        b >= 0 &&
        self.org[prev_of(e)] < 0 &&
        self.side(a, b, px, py) > 0.0 {
        return Outside(t)
      }
    }
  }
  Nowhere
}

///|
/// The place in triangle `t` of a point on the lines of the edges `zero` and
/// `second` (−1 for none) and inside the others.
fn Cdt::settled(self : Cdt, t : Int32, zero : Int32, second : Int32) -> Located {
  if zero < 0 {
    InTriangle(t)
  } else if second < 0 {
    OnEdge(zero)
  } else if next_of(zero) == second {
    AtVertex(self.org[second])
  } else {
    AtVertex(self.org[zero])
  }
}

///|
/// Coordinates the triangulation takes: `spade`'s least and greatest magnitude.
const LEAST : Double = 1.793662034335766e-43

///|
const MOST : Double = 4.0480e61

///|
/// A coordinate below the least magnitude taken as zero (`mitigate_underflow`).
fn no_underflow(p : @values.Vec2) -> @values.Vec2 {
  let f = (x : Double) => if x.abs() < LEAST { 0.0 } else { x }
  { x: f(p.x), y: f(p.y), }
}

///|
/// The vertex at `p`: the one already there, or a new one. `None` when `p` is no
/// point the triangulation takes.
fn Cdt::insert(self : Cdt, p : @values.Vec2) -> Int32? {
  self.insert_near(p, self.near)
}

///|
fn Cdt::insert_near(self : Cdt, p : @values.Vec2, from : Int32) -> Int32? {
  if !(p.x.abs() <= MOST && p.y.abs() <= MOST) {
    return None
  }
  let v = self.vertices()
  let add = () => {
    self.x.push(p.x)
    self.y.push(p.y)
    self.out.push(-1)
  }
  match self.locate(p.x, p.y, from) {
    AtVertex(w) => return Some(w)
    Nowhere => {
      for w in self.line {
        if self.x[w] == p.x && self.y[w] == p.y {
          return Some(w)
        }
      }
      add()
      if self.line.length() < 2 ||
        self.side_of(self.line[0], self.line[1], v) == 0.0 {
        self.line.push(v)
      } else {
        self.first_triangles(v)
      }
      return Some(v)
    }
    InTriangle(t) | Outside(t) => {
      add()
      self.split_triangle(t, v)
    }
    OnEdge(e) => {
      add()
      self.split_edge(e, v)
    }
  }
  self.legalize()
  self.near = self.out[v] / 3
  Some(v)
}

///|
/// The first triangles: the vertices on one line, each neighbouring two joined to
/// `v` beside it.
fn Cdt::first_triangles(self : Cdt, v : Int32) -> Unit {
  let chain = self.line.copy()
  self.line.clear()
  chain.sort_by((a, b) => {
    let c = total_cmp(self.x[a], self.x[b])
    if c == 0 {
      total_cmp(self.y[a], self.y[b])
    } else {
      c
    }
  })
  if self.side_of(chain[0], chain[1], v) < 0.0 {
    chain.rev_in_place()
  }
  let n = chain.length() - 1
  // Inside: (p[i], p[i + 1], v), then outside each the edge back.
  let inner = Array::makei(n, i => self.triangle(chain[i], chain[i + 1], v))
  let outer = Array::makei(n, i => self.triangle(chain[i + 1], chain[i], GHOST))
  let last = self.triangle(v, chain[n], GHOST)
  let first = self.triangle(chain[0], v, GHOST)
  for i in 0..<n {
    self.link(inner[i], outer[i])
    if i + 1 < n {
      self.link(inner[i] + 1, inner[i + 1] + 2)
      // p[i + 1]: from the vertex at infinity, and to it.
      self.link(outer[i] + 2, outer[i + 1] + 1)
    }
  }
  self.link(inner[n - 1] + 1, last)
  self.link(inner[0] + 2, first)
  self.link(outer[n - 1] + 2, last + 1)
  self.link(outer[0] + 1, first + 2)
  self.link(last + 2, first + 1)
  for i in 0..<n {
    self.out[chain[i]] = inner[i]
    self.out[chain[i + 1]] = inner[i] + 1
  }
  self.out[v] = inner[0] + 2
  self.near = inner[0] / 3
}

///|
fn Cdt::split_triangle(self : Cdt, t : Int32, v : Int32) -> Unit {
  let e = 3 * t
  let a = self.org[e]
  let b = self.org[e + 1]
  let c = self.org[e + 2]
  let bc = (self.twin[e + 1], self.fixed[e + 1])
  let ca = (self.twin[e + 2], self.fixed[e + 2])
  let f = self.triangle(b, c, v)
  let g = self.triangle(c, a, v)
  self.org[e + 2] = v
  self.fixed[e + 1] = false
  self.fixed[e + 2] = false
  self.hold(f, bc.0, bc.1)
  self.hold(g, ca.0, ca.1)
  self.link(e + 1, f + 2)
  self.link(f + 1, g + 2)
  self.link(g + 1, e + 2)
  self.starts(a, e)
  self.starts(b, f)
  self.starts(c, g)
  self.starts(v, e + 2)
  self.stack.push(e)
  self.stack.push(f)
  self.stack.push(g)
}

///|
fn Cdt::split_edge(self : Cdt, e : Int32, v : Int32) -> Unit {
  let n = next_of(e)
  let p = prev_of(e)
  let w = self.twin[e]
  let wn = next_of(w)
  let wp = prev_of(w)
  let a = self.org[e]
  let b = self.org[w]
  let c = self.org[p]
  let d = self.org[wp]
  let kept = self.fixed[e]
  let bc = (self.twin[n], self.fixed[n])
  let ad = (self.twin[wn], self.fixed[wn])
  // (a, v, c) and (v, b, c); (b, v, d) and (v, a, d).
  let f = self.triangle(v, b, c)
  let g = self.triangle(v, a, d)
  self.org[n] = v
  self.org[wn] = v
  self.fixed[n] = false
  self.fixed[wn] = false
  self.hold(f + 1, bc.0, bc.1)
  self.hold(g + 1, ad.0, ad.1)
  self.link(e, g)
  self.link(f, w)
  self.link(n, f + 2)
  self.link(wn, g + 2)
  self.fixed[f] = kept
  self.fixed[g] = kept
  if kept {
    self.constraints += 1
  }
  self.starts(a, e)
  self.starts(b, w)
  self.starts(c, p)
  self.starts(d, wp)
  self.starts(v, f)
  self.stack.push(p)
  self.stack.push(f + 1)
  self.stack.push(wp)
  self.stack.push(g + 1)
}

///|
/// The edge of `e` turned to the other diagonal of its two triangles.
fn Cdt::flip(self : Cdt, e : Int32) -> Unit {
  let n = next_of(e)
  let p = prev_of(e)
  let w = self.twin[e]
  let wn = next_of(w)
  let wp = prev_of(w)
  let a = self.org[e]
  let b = self.org[w]
  let v = self.org[p]
  let q = self.org[wp]
  let bv = (self.twin[n], self.fixed[n])
  let va = (self.twin[p], self.fixed[p])
  let aq = (self.twin[wn], self.fixed[wn])
  let qb = (self.twin[wp], self.fixed[wp])
  // (v, q, b) and (q, v, a).
  self.starts(v, e)
  self.starts(q, n)
  self.starts(b, p)
  self.starts(a, wp)
  self.org[w] = q
  self.org[wn] = v
  self.hold(n, qb.0, qb.1)
  self.hold(p, bv.0, bv.1)
  self.hold(wn, va.0, va.1)
  self.hold(wp, aq.0, aq.1)
}

///|
/// Flips the edges on the stack, each opposite the new vertex in its triangle,
/// until every circle is empty.
fn Cdt::legalize(self : Cdt) -> Unit {
  while self.stack.pop() is Some(e) {
    if self.fixed[e] {
      continue
    }
    let v = self.org[prev_of(e)]
    let w = self.twin[e]
    if self.violates(e, self.x[v], self.y[v]) {
      self.flip(e)
      self.stack.push(next_of(e))
      self.stack.push(prev_of(w))
    }
  }
}

///|
/// Whether the point `(px, py)`, on the near side of the half-edge `e`, lies in the
/// circle of the triangle across it.
fn Cdt::violates(self : Cdt, e : Int32, px : Double, py : Double) -> Bool {
  let w = self.twin[e]
  let a = self.org[w]
  let b = self.org[e]
  let q = self.org[prev_of(w)]
  if q < 0 {
    // A hull edge seen from inside.
    false
  } else if a < 0 {
    // (−, b, q): the hull edge b–q.
    self.side(b, q, px, py) > 0.0
  } else if b < 0 {
    self.side(q, a, px, py) > 0.0
  } else {
    self.circle(a, b, q, px, py) > 0.0
  }
}

///|
/// The half-edge from `a` to `b`, or −1.
fn Cdt::edge_between(self : Cdt, a : Int32, b : Int32) -> Int32 {
  let first = self.out[a]
  if first < 0 {
    return -1
  }
  let mut e = first
  while true {
    if self.org[next_of(e)] == b {
      return e
    }
    e = self.twin[prev_of(e)]
    if e == first {
      break
    }
  }
  -1
}

///|
fn Cdt::has_constraint(self : Cdt, a : Int32, b : Int32) -> Bool {
  let e = self.edge_between(a, b)
  e >= 0 && self.fixed[e]
}

///|
/// One stretch of a constraint between two vertices on its line, with the edges
/// that cross it.
priv struct Stretch {
  from : Int32
  to : Int32
  across : Array[(Int32, Int32)]
}

///|
/// The stretches of the segment from `a` to `b`; `None` when a constraint crosses
/// it.
fn Cdt::stretches(self : Cdt, a : Int32, b : Int32) -> Array[Stretch]? {
  let out = []
  let bx = self.x[b]
  let by = self.y[b]
  let mut u = a
  let mut guard_ = 0
  while u != b {
    guard_ += 1
    if guard_ > self.vertices() {
      return None
    }
    let dx = bx - self.x[u]
    let dy = by - self.y[u]
    let first = self.out[u]
    if first < 0 {
      return None
    }
    let mut e = first
    let mut found : Stretch? = None
    while true {
      let p = self.org[next_of(e)]
      let q = self.org[prev_of(e)]
      if p >= 0 {
        let op = self.side_of(u, b, p)
        if op == 0.0 {
          if (self.x[p] - self.x[u]) * dx + (self.y[p] - self.y[u]) * dy > 0.0 {
            found = Some({ from: u, to: p, across: [], })
            break
          }
        } else if op < 0.0 && q >= 0 && self.side_of(u, b, q) > 0.0 {
          let across = []
          let mut f = next_of(e)
          let mut to = -1
          while to < 0 {
            if self.fixed[f] {
              return None
            }
            across.push((self.org[f], self.org[next_of(f)]))
            let w = self.twin[f]
            let r = self.org[prev_of(w)]
            if r < 0 {
              return None
            }
            let or = self.side_of(u, b, r)
            if or == 0.0 {
              to = r
            } else if or > 0.0 {
              f = next_of(w)
            } else {
              f = prev_of(w)
            }
          }
          found = Some({ from: u, to, across, })
          break
        }
      }
      e = self.twin[prev_of(e)]
      if e == first {
        break
      }
    }
    guard found is Some(s) else { return None }
    out.push(s)
    u = s.to
  }
  Some(out)
}

///|
/// Makes the segment from `a` to `b` a constraint, in as many pieces as there are
/// vertices on it. `false`, and nothing changed, when it crosses one.
fn Cdt::constrain(self : Cdt, a : Int32, b : Int32) -> Bool {
  guard self.stretches(a, b) is Some(stretches) else { return false }
  for s in stretches {
    if !s.across.is_empty() {
      self.clear_way(s)
    }
    let e = self.edge_between(s.from, s.to)
    if e < 0 {
      return false
    }
    if !self.fixed[e] {
      self.fixed[e] = true
      self.fixed[self.twin[e]] = true
      self.constraints += 1
    }
  }
  true
}

///|
/// Flips the edges across a stretch away, then the new ones until their circles
/// are empty.
fn Cdt::clear_way(self : Cdt, s : Stretch) -> Unit {
  let queue = s.across
  let fresh = []
  let mut head = 0
  // (each edge that crosses is flipped within a bounded number of rounds)
  let most = 64 + 16 * queue.length() * (queue.length() + 1)
  while head < queue.length() && head < most {
    let (a, b) = queue[head]
    head += 1
    let e = self.edge_between(a, b)
    if e < 0 {
      continue
    }
    let v = self.org[prev_of(e)]
    let q = self.org[prev_of(self.twin[e])]
    // The two triangles must make a convex quadrilateral.
    if !(self.side_of(v, q, a) < 0.0 && self.side_of(v, q, b) > 0.0) &&
      !(self.side_of(v, q, a) > 0.0 && self.side_of(v, q, b) < 0.0) {
      queue.push((a, b))
      continue
    }
    self.flip(e)
    let crosses = v != s.from &&
      v != s.to &&
      q != s.from &&
      q != s.to &&
      self.side_of(s.from, s.to, v) * self.side_of(s.from, s.to, q) < 0.0
    if crosses {
      queue.push((v, q))
    } else {
      fresh.push((v, q))
    }
  }
  let mut changed = true
  while changed {
    changed = false
    for i in 0..<fresh.length() {
      let (a, b) = fresh[i]
      if (a == s.from && b == s.to) || (a == s.to && b == s.from) {
        continue
      }
      let e = self.edge_between(a, b)
      if e < 0 || self.fixed[e] {
        continue
      }
      let v = self.org[prev_of(e)]
      let q = self.org[prev_of(self.twin[e])]
      if v >= 0 && q >= 0 && self.violates(e, self.x[v], self.y[v]) {
        self.flip(e)
        fresh[i] = (v, q)
        changed = true
      }
    }
  }
}

///|
/// Per triangle: whether it is inside the region the constraints bound, an odd
/// number of them from the outside. The constraints in `slits` count for none.
fn Cdt::region(self : Cdt, slits : Map[(Int32, Int32), Unit]) -> Array[Bool] {
  let n = self.triangles()
  let known = Array::make(n, false)
  let inside = Array::make(n, false)
  let todo = []
  for t in 0..<n {
    if !self.real(t) {
      known[t] = true
      todo.push(t)
    }
  }
  while todo.pop() is Some(t) {
    for e in (3 * t)..<(3 * t + 3) {
      let f = self.twin[e]
      let o = f / 3
      if known[o] {
        continue
      }
      let crossed = self.fixed[e] &&
        (
          slits.is_empty() ||
          !slits.contains(in_order(self.org[e], self.org[f]))
        )
      known[o] = true
      inside[o] = inside[t] != crossed
      todo.push(o)
    }
  }
  inside
}

///|
fn in_order(a : Int32, b : Int32) -> (Int32, Int32) {
  if a < b {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// The centre of the circle through triangle `t`'s corners, with its squared
/// radius.
fn Cdt::circumcircle(self : Cdt, t : Int32) -> (@values.Vec2, Double) {
  let (i, j, k) = self.corners(t)
  let a = self.at(i)
  let b = self.at(j) - a
  let c = self.at(k) - a
  let d = 2.0 * (b.x * c.y - c.x * b.y)
  let len_b = b.x * b.x + b.y * b.y
  let len_c = c.x * c.x + c.y * c.y
  let inv = 1.0 / d
  let x = (len_b * c.y - len_c * b.y) * inv
  let y = (-len_b * c.x + len_c * b.x) * inv
  ({ x: x + a.x, y: y + a.y, }, x * x + y * y)
}

///|
/// Ruppert refinement for the triangles inside the constraints: every one of area
/// at least `min_area` whose circle's radius is more than `ratio` times its
/// shortest side gets the circle's centre, unless that would encroach on a
/// constraint; at most `most` points. Constraints are never split.
fn Cdt::refine(
  self : Cdt,
  ratio : Double,
  min_area : Double,
  most : Int32,
) -> Unit {
  let excluded = self.region(Map([])).map(x => !x)
  let queue = []
  for t in 0..<self.triangles() {
    if self.real(t) {
      queue.push(t)
    }
  }
  let limit = self.vertices() + most
  let buffer = []
  let mut head = 0
  while head < queue.length() && self.vertices() < limit {
    let t = queue[head]
    head += 1
    if (t < excluded.length() && excluded[t]) || !self.real(t) {
      continue
    }
    let (i, j, k) = self.corners(t)
    let a = self.at(i)
    let b = self.at(j)
    let c = self.at(k)
    let area = ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)).abs() *
      0.5
    if area < min_area {
      continue
    }
    let len2 = (p : @values.Vec2, q : @values.Vec2) => {
      let d = p - q
      d.x * d.x + d.y * d.y
    }
    let shortest = len2(a, b).fmin(len2(b, c)).fmin(len2(c, a))
    let (centre, radius2) = self.circumcircle(t)
    if !(radius2 / shortest > ratio * ratio) {
      continue
    }
    buffer.clear()
    match self.locate(centre.x, centre.y, t) {
      OnEdge(e) => {
        if self.fixed[e] {
          continue
        }
        for s in [e, self.twin[e]] {
          if self.real(s / 3) {
            buffer.push(next_of(s))
            buffer.push(prev_of(s))
          }
        }
      }
      InTriangle(u) => {
        if u < excluded.length() && excluded[u] {
          continue
        }
        buffer.push(3 * u)
        buffer.push(3 * u + 1)
        buffer.push(3 * u + 2)
      }
      _ => continue
    }
    // The flips the centre would make, stopped at the constraints it would
    // encroach on.
    let mut encroaching = false
    while buffer.pop() is Some(e) {
      let w = self.twin[e]
      let p = self.org[e]
      let q = self.org[w]
      if self.fixed[e] || !self.real(w / 3) {
        let from = self.at(p)
        let to = self.at(q)
        let middle : @values.Vec2 = {
          x: (from.x + to.x) * 0.5,
          y: (from.y + to.y) * 0.5,
        }
        if len2(centre, middle) < len2(from, to) * 0.25 {
          encroaching = true
        }
        continue
      }
      if self.violates(e, centre.x, centre.y) {
        buffer.push(next_of(w))
        buffer.push(prev_of(w))
      }
    }
    if encroaching {
      continue
    }
    let before = self.vertices()
    if self.insert_near(centre, t) is Some(v) && v == before {
      let first = self.out[v]
      let mut e = first
      while true {
        if self.real(e / 3) {
          queue.push(e / 3)
        }
        e = self.twin[prev_of(e)]
        if e == first {
          break
        }
      }
    }
  }
}
