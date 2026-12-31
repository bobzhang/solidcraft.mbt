// Which curve and which point of a link's new reading each old one is. Ported from
// `crates/sketch/src/link.rs`, with `same_closed_arc_circle` of
// `solidcore/crates/cad-geom/src/sketch.rs`.

///|
/// The place in `fresh` that each of `held` has, for the pieces of one face read twice: the pairing
/// that lies closest once each reading is taken about its own middle. The order read wins a tie, and
/// stands for more than 6 pieces.
fn pair_by_place(
  held : Array[@values.Vec2],
  fresh : Array[@values.Vec2],
) -> Array[Int32] {
  let n = fresh.length()
  let given = Array::makei(n, i => i)
  if held.length() != n || n < 2 || n > 6 {
    return given
  }
  let middle = (l : Array[@values.Vec2]) => {
    let mut sum = @values.vec2(0.0, 0.0)
    for p in l {
      sum = sum + p
    }
    sum.scale(1.0 / n.to_double())
  }
  let a = middle(held)
  let b = middle(fresh)
  let cost = (order : Array[Int32]) => {
    let mut sum = 0.0
    for i, k in order {
      sum += (held[i] - a).dist(fresh[k] - b)
    }
    sum
  }
  let mut best = given
  let mut least = cost(given)
  let order = given.copy()
  // Every other order, one swap at a time (Heap's algorithm).
  let c = Array::make(n, 0)
  let mut i = 1
  while i < n {
    if c[i] < i {
      order.swap(if i % 2 == 0 { 0 } else { c[i] }, i)
      let here = cost(order)
      if here < least - 1.0e-9 {
        least = here
        best = order.copy()
      }
      c[i] += 1
      i = 1
    } else {
      c[i] = 0
      i += 1
    }
  }
  best
}

///|
/// A circle about a centre that others share: its number, its radius and whether the sketch holds it.
priv struct Ring {
  id : Int32
  r : Double
  held : Bool
}

///|
/// What a pairing leaves: held old circles without a new one, circles without another, and how far the
/// radii move.
priv struct PairCost {
  held : Int64
  alone : Int64
  moved : Double
}

///|
const NEVER : Int64 = 1000000000000L

///|
fn PairCost::plus(self : PairCost, other : PairCost) -> PairCost {
  {
    held: self.held + other.held,
    alone: self.alone + other.alone,
    moved: self.moved + other.moved,
  }
}

///|
fn PairCost::less(self : PairCost, other : PairCost) -> PairCost {
  let c = if self.held != other.held {
    self.held.compare(other.held)
  } else if self.alone != other.alone {
    self.alone.compare(other.alone)
  } else {
    total_cmp(self.moved, other.moved)
  }
  if c <= 0 {
    self
  } else {
    other
  }
}

///|
/// Circles about one centre paired by radius, the inner one staying the inner one: by rank where there
/// are as many of each; else by the pairings that leave the fewest held old circles alone, then the
/// fewest circles, then move the radii least, an old circle with the new one that it has in all of
/// them. One that can't be told from a neighbour by its radius is paired with none. `None` past
/// `MAX_FAMILY` circles, unless by rank.
fn pair_by_radius(
  old : Array[Ring],
  new : Array[Ring],
) -> Array[(Int32, Int32)]? {
  let sorted = (l : Array[Ring]) => {
    let order = Array::makei(l.length(), i => i)
    order.sort_by((i, k) => {
      let c = total_cmp(l[i].r, l[k].r)
      if c == 0 {
        i.compare(k)
      } else {
        c
      }
    })
    order.map(i => l[i])
  }
  let a = sorted(old)
  let b = sorted(new)
  let blurred = (l : Array[Ring]) => {
    Array::makei(l.length(), i => {
      let r = l[i].r
      let close = (k : Int32) => {
        k >= 0 &&
        k < l.length() &&
        l[k].r.is_finite() &&
        !radii_apart(l[k].r, r)
      }
      !r.is_finite() || close(i - 1) || close(i + 1)
    })
  }
  let blur_a = blurred(a)
  let blur_b = blurred(b)
  let n = a.length()
  let m = b.length()
  if n == m && !blur_a.contains(true) && !blur_b.contains(true) {
    return Some(Array::makei(n, i => (a[i].id, b[i].id)))
  }
  if n > MAX_FAMILY || m > MAX_FAMILY {
    return None
  }
  let mut largest = 0.0
  for l in [a, b] {
    for x in l {
      largest = fmax(largest, x.r.abs())
    }
  }
  let same = (x : PairCost, y : PairCost) => {
    x.held == y.held &&
    x.alone == y.alone &&
    (x.moved - y.moved).abs() <= MERGE_TOL * (1.0 + largest)
  }
  let free : PairCost = { held: 0L, alone: 0L, moved: 0.0, }
  let alone = (i : Int32) => {
    held: if a[i].held {
      1L
    } else {
      0L
    },
    alone: 1L,
    moved: 0.0,
  }
  let paired = (i : Int32, k : Int32) => {
    if blur_a[i] || blur_b[k] {
      { held: NEVER, alone: NEVER, moved: @double.infinity, }
    } else {
      { held: 0L, alone: 0L, moved: (a[i].r - b[k].r).abs(), }
    }
  }
  // The least cost of the first i old and k new circles.
  let least = (alone : (Int32) -> PairCost, paired : (Int32, Int32) -> PairCost) => {
    let table : Array[Array[PairCost]] = []
    for i in 0..<=n {
      let row = []
      for k in 0..<=m {
        row.push(
          if i == 0 {
            free
          } else {
            let without = table[i - 1][k].plus(alone(i - 1))
            if k == 0 {
              without
            } else {
              without
              .less(row[k - 1])
              .less(table[i - 1][k - 1].plus(paired(i - 1, k - 1)))
            }
          },
        )
      }
      table.push(row)
    }
    table
  }
  let before = least(alone, paired)
  // The same from old circle i and new circle k on.
  let reversed = least(i => alone(n - 1 - i), (i, k) => {
    paired(n - 1 - i, m - 1 - k)
  })
  let after = (i : Int32, k : Int32) => reversed[n - i][m - k]
  let best = before[n][m]
  let out = []
  for i in 0..<n {
    let with_ = []
    for k in 0..<m {
      if same(before[i][k].plus(paired(i, k)).plus(after(i + 1, k + 1)), best) {
        with_.push(k)
      }
    }
    let mut can_be_alone = false
    for k in 0..<=m {
      if same(before[i][k].plus(alone(i)).plus(after(i + 1, k)), best) {
        can_be_alone = true
      }
    }
    if with_ is [k] && !can_be_alone {
      out.push((a[i].id, b[k].id))
    }
  }
  Some(out)
}

///|
/// Which new point each old point is, with room for what isn't known yet. No two become one.
priv struct PointMap {
  to : Array[Int32]
  used : Array[Bool]
}

///|
fn PointMap::set(self : PointMap, old : Int32, new : Int32) -> Bool {
  if self.to[old] >= 0 {
    return self.to[old] == new
  }
  if self.used[new] {
    return false
  }
  self.to[old] = new
  self.used[new] = true
  true
}

///|
/// Which end of a line each of its ends is, from the one that is known.
fn PointMap::along_lines(
  self : PointMap,
  lines : Array[((Int32, Int32), (Int32, Int32))],
) -> Bool {
  let mut progress = true
  while progress {
    progress = false
    for l in lines {
      let ((a, b), (c, d)) = l
      let other = (x : Int32) => {
        if x == c {
          d
        } else if x == d {
          c
        } else {
          -1
        }
      }
      let x = self.to[a]
      let y = self.to[b]
      if x >= 0 && y >= 0 {
        if other(x) != y {
          return false
        }
      } else if x >= 0 || y >= 0 {
        let (from, known) = if x >= 0 { (b, x) } else { (a, y) }
        let to = other(known)
        if to < 0 || !self.set(from, to) {
          return false
        }
        progress = true
      }
    }
  }
  true
}

///|
/// Which new point each old point is, where the curves of `cur` and `fresh` are the same ones one by
/// one, by their names. A line may run the other way; a spline or a conic is only taken where its ends
/// show that it runs as it did. `None` where that leaves a doubt.
fn named_point_map(
  cur : Array[LCurve],
  old_at : Array[@values.Vec2],
  fresh : Array[LCurve],
  fresh_at : Array[@values.Vec2],
) -> Array[Int32]? {
  if cur.length() != fresh.length() || old_at.length() != fresh_at.length() {
    return None
  }
  for i, a in cur {
    match (a, fresh[i]) {
      (Spline(_, _, _, n, f), Spline(_, _, _, m, g)) =>
        if n != m ||
          f.control != g.control ||
          f.degree != g.degree ||
          f.periodic != g.periodic {
          return None
        }
      (a, b) => if a.shape() != b.shape() { return None }
    }
  }
  let n = old_at.length()
  let map : PointMap = { to: Array::make(n, -1), used: Array::make(n, false), }
  let all = (a : LCurve, b : LCurve) => {
    let to = b.points()
    for i, p in a.points() {
      if !map.set(p, to[i]) {
        return false
      }
    }
    true
  }
  for i, a in cur {
    let fixed = match (a, fresh[i]) {
      (Arc(_, _, _), b) | (Circle(_, _), b) | (Ellipse(_, _, _), b) => all(a, b)
      (Conic(_, _, x, _), Conic(_, _, y, _)) => map.set(x, y)
      _ => true
    }
    if !fixed {
      return None
    }
  }
  // Two open curves with one end in common put that end where the new ones have it.
  let open = []
  let lines = []
  for i, a in cur {
    if a.open_ends() is Some(old) && fresh[i].open_ends() is Some(new) {
      if old.0 != old.1 && new.0 != new.1 {
        open.push((old, new))
      }
      if a is Line(_, _) {
        lines.push((old, new))
      }
    }
  }
  let shared = (a : (Int32, Int32), b : (Int32, Int32)) => {
    [a.0, a.1].filter(p => p == b.0 || p == b.1)
  }
  for i, x in open {
    for k in (i + 1)..<open.length() {
      let y = open[k]
      if shared(x.0, y.0) is [p] && shared(x.1, y.1) is [q] && !map.set(p, q) {
        return None
      }
    }
  }
  if !map.along_lines(lines) {
    return None
  }
  let runs_as_it_did = (a : (Int32, Int32), b : (Int32, Int32)) => {
    let x = map.to[a.0]
    let y = map.to[a.1]
    if x < 0 && y < 0 {
      let old = [old_at[a.0], old_at[a.1]]
      let (p, q) = (fresh_at[b.0], fresh_at[b.1])
      ordered_nearby_points(old, [p, q], SAME_TOL, 16) &&
      !ordered_nearby_points(old, [q, p], SAME_TOL, 16)
    } else {
      (x < 0 || x == b.0) && (y < 0 || y == b.1)
    }
  }
  for i, a in cur {
    let b = fresh[i]
    match (a, b) {
      (Spline(a0, a1, _, _, _), Spline(b0, b1, _, _, _)) => {
        let forward = if a0 == a1 && b0 == b1 {
          a.turn(old_at) * b.turn(fresh_at) > 0.0
        } else {
          runs_as_it_did((a0, a1), (b0, b1))
        }
        if !forward || !all(a, b) {
          return None
        }
      }
      (Conic(a0, a1, _, _), Conic(b0, b1, _, _)) =>
        if !runs_as_it_did((a0, a1), (b0, b1)) ||
          !map.set(a0, b0) ||
          !map.set(a1, b1) {
          return None
        }
      _ => ()
    }
  }
  if !map.along_lines(lines) || map.to.contains(-1) {
    return None
  }
  for i, a in cur {
    if !a.lies_on(map.to, fresh[i]) {
      return None
    }
  }
  Some(map.to)
}

///|
/// Whether the points `to` gives for the curve's own are those of `other`, a line's either way.
fn LCurve::lies_on(self : LCurve, to : Array[Int32], other : LCurve) -> Bool {
  let at = self.points().map(p => to[p])
  let there = other.points()
  at == there || (self is Line(_, _) && at == [there[1], there[0]])
}

///|
/// Twice the signed area within a closed spline's control polygon: positive where it turns
/// anticlockwise.
fn LCurve::turn(self : LCurve, pts : Array[@values.Vec2]) -> Double {
  guard self is Spline(a, _, first, n, _) else { return 0.0 }
  let ring = [pts[a], ..Array::makei(n, i => pts[first + i])]
  let mut sum = 0.0
  for i, p in ring {
    let q = ring[(i + 1) % ring.length()]
    sum += p.x * q.y - q.x * p.y
  }
  sum
}

///|
/// The points of the layout in the order they are first used, curves first, as `build_link` makes them,
/// and the place of each in that order.
fn LinkLayout::first_uses(self : LinkLayout) -> (Array[Int32], Array[Int32]) {
  let order = []
  let place = Array::make(self.pts.length(), -1)
  let use_ = (i : Int32) => {
    if place[i] < 0 {
      place[i] = order.length()
      order.push(i)
    }
  }
  for c in self.curves {
    c.points().each(use_)
  }
  self.lone.each(use_)
  (order, place)
}

///|
/// How often each point is what of a curve: an end of a line, a circle's centre, an arc's centre or
/// end, a conic's end or apex, an ellipse's centre or major point, a spline's end or inner point.
fn point_roles(curves : Array[LCurve], points : Int32) -> Array[Array[Int32]] {
  let roles = Array::makei(points, _ => Array::make(10, 0))
  let add = (p : Int32, role : Int32) => roles[p][role] += 1
  for c in curves {
    match c {
      Line(a, b) => {
        add(a, 0)
        add(b, 0)
      }
      Circle(c, _) => add(c, 1)
      Arc(c, a, b) => {
        add(c, 2)
        add(a, 3)
        add(b, 3)
      }
      Conic(a, b, x, _) => {
        add(a, 4)
        add(b, 4)
        add(x, 5)
      }
      Ellipse(c, m, _) => {
        add(c, 6)
        add(m, 7)
      }
      Spline(a, b, first, n, _) => {
        add(a, 8)
        add(b, 8)
        for i in 0..<n {
          add(first + i, 9)
        }
      }
    }
  }
  roles
}

///|
/// Whether two sets of arcs each make up the same whole circle, once round.
fn same_closed_arc_circle(
  old : Array[(@values.Vec2, @values.Vec2, @values.Vec2)],
  fresh : Array[(@values.Vec2, @values.Vec2, @values.Vec2)],
) -> Bool {
  guard closed_arc_circle(old) is Some((c, r)) &&
    closed_arc_circle(fresh) is Some((d, s)) else {
    return false
  }
  let tol = 1.0e-8 * (1.0 + r)
  c.dist(d) <= tol && (r - s).abs() <= tol
}

///|
/// The circle that arcs, each by its centre, start and end, go once round.
fn closed_arc_circle(
  arcs : Array[(@values.Vec2, @values.Vec2, @values.Vec2)],
) -> (@values.Vec2, Double)? {
  if arcs.length() < 2 || arcs.length() > 512 {
    return None
  }
  let (centre, start, _) = arcs[0]
  let radius = centre.dist(start)
  let tol = 1.0e-8 * (1.0 + radius)
  if !radius.is_finite() || radius <= tol {
    return None
  }
  let mut sweep = 0.0
  for arc in arcs {
    let (c, a, b) = arc
    let mut next = 0
    let mut last = 0
    for other in arcs {
      if b.dist(other.1) <= tol {
        next += 1
      }
      if a.dist(other.2) <= tol {
        last += 1
      }
    }
    if !(c.dist(centre) <= tol &&
      (a.dist(centre) - radius).abs() <= tol &&
      (b.dist(centre) - radius).abs() <= tol &&
      a.dist(b) > tol &&
      next == 1 &&
      last == 1) {
      return None
    }
    sweep += rem_euclid(
      (b - centre).angle() - (a - centre).angle(),
      @values.TAU,
    )
  }
  if (sweep - @values.TAU).abs() <= 1.0e-8 {
    Some((centre, radius))
  } else {
    None
  }
}
