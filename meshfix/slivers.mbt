// Ported from solidcore-faceted's faceted_exchange/repair.rs (`remove_slivers`,
// `merge_crowded_folds`): triangles too narrow for a solid.

///|
/// A triangle no higher than this is a sliver: nothing makes it, and its plane is lost in rounding.
const SLIVER : Double = 1.0e-4

///|
/// The furthest a corner is moved, over the whole repair: below what a printer or a mill makes.
const FOLD_MOVE : Double = 0.01

///|
const MOST_ROUNDS : Int32 = 8

///|
priv enum Sliver {
  /// Two corners where one should be: the first becomes the second.
  Needle(Int32, Int32)
  /// The last corner lies on the edge between the others, all but.
  Cap(Int32, Int32, Int32)
}

///|
fn sliver(points : Array[Vec3], t : Tri) -> Sliver? {
  let mut long = -1.0
  let mut short = 0.0
  let mut k = 0
  let mut j = 0
  let sides = sides(t)
  for i, s in sides {
    let length = (points[s.1] - points[s.0]).len()
    if length > long {
      long = length
      k = i
    }
    if i == 0 || length < short {
      short = length
      j = i
    }
  }
  let (a, b) = sides[k]
  let c = corners(t)[(k + 2) % 3]
  guard long > 0.0 && area(points, (a, b, c)).len() / long < SLIVER else {
    return None
  }
  if short < FOLD_MOVE {
    let (x, y) = sides[j]
    Some(Needle(x.max(y), x.min(y)))
  } else {
    Some(Cap(a, b, c))
  }
}

///|
/// Whether a triangle made from another faces the way that did and is no sliver.
fn stays_clean(points : Array[Vec3], before : Tri, after : Tri) -> Bool {
  let new = area(points, after)
  let mut long = 0.0
  for s in sides(after) {
    long = long.fmax((points[s.1] - points[s.0]).len())
  }
  area(points, before).dot(new) > 0.0 &&
  long > 0.0 &&
  new.len() / long >= SLIVER
}

///|
/// A mesh as one round of changes finds it, and the changes.
priv struct Round {
  triangles : Array[Tri]
  uses : Map[Int64, Int32]
  along : Map[(Int32, Int32), Int32]
  around : Map[Int32, Array[Int32]]
  /// Triangles that a change has taken part in, and those that go.
  touched : Array[Bool]
  gone : Array[Bool]
  added : Array[Tri]
  names : Map[Int32, Int32]
  diagonals : Map[Int64, Unit]
}

///|
/// The corners next to one.
fn Round::next_to(self : Round, v : Int32) -> Map[Int32, Unit] {
  let found : Map[Int32, Unit] = Map([])
  for i in self.around[v] {
    for c in corners(self.triangles[i]) {
      if c != v {
        found[c] = ()
      }
    }
  }
  found
}

///|
/// The edges across from a corner in the triangles that don't have the other one.
fn Round::across_from(
  self : Round,
  v : Int32,
  other : Int32,
) -> Map[Int64, Unit] {
  let found : Map[Int64, Unit] = Map([])
  for i in self.around[v] {
    let t = self.triangles[i]
    if !has(t, other) {
      for s in sides(t) {
        if s.0 != v && s.1 != v {
          found[edge(s.0, s.1)] = ()
        }
      }
    }
  }
  found
}

///|
/// The short edge of a needle taken out, where every edge keeps two triangles, none is turned over
/// or left a sliver, and no corner goes too far.
fn Round::collapse(
  self : Round,
  points : Array[Vec3],
  from : Int32,
  to : Int32,
  reach : Array[Double],
) -> Bool {
  let faces = [..self.around[from], ..self.around[to]]
  guard self.uses.get_or_default(edge(from, to), 0) == 2 &&
    !faces.any(f => self.touched[f]) else {
    return false
  }
  // The corners next to both ends are the two across the edge.
  let across : Map[Int32, Unit] = Map([])
  for f in self.around[from] {
    let t = self.triangles[f]
    if has(t, to) {
      for c in corners(t) {
        if c != from && c != to {
          across[c] = ()
        }
      }
    }
  }
  let near = self.next_to(to)
  let common = self.next_to(from).keys().filter(c => near.contains(c)).count()
  guard across.length() == 2 && common == 2 else { return false }
  let edges = self.across_from(to, from)
  guard !self.across_from(from, to).keys().any(e => edges.contains(e)) else {
    return false
  }
  for f in self.around[from] {
    let t = self.triangles[f]
    let moved = renamed(t, c => if c == from { to } else { c })
    guard has(t, to) || stays_clean(points, t, moved) else { return false }
  }
  let far = (points[from] - points[to]).len() + reach[from]
  guard far <= FOLD_MOVE else { return false }
  reach[to] = reach[to].fmax(far)
  for f in faces {
    self.touched[f] = true
  }
  self.names[from] = to
  true
}

///|
/// A cap taken out with the triangle across its long edge, whose place two others take.
fn Round::uncap(
  self : Round,
  points : Array[Vec3],
  i : Int32,
  a : Int32,
  b : Int32,
  c : Int32,
  made : Array[(Tri, Tri)],
) -> Bool {
  guard self.along.get((b, a)) is Some(n) && n != i && !self.touched[n] else {
    return false
  }
  let other = self.triangles[n]
  let d = if other.0 != a && other.0 != b {
    other.0
  } else if other.1 != a && other.1 != b {
    other.1
  } else {
    other.2
  }
  let diagonal = edge(c, d)
  guard self.uses.get_or_default(edge(a, b), 0) == 2 &&
    d != c &&
    !self.uses.contains(diagonal) &&
    !self.diagonals.contains(diagonal) &&
    stays_clean(points, other, (b, c, d)) &&
    stays_clean(points, other, (c, a, d)) else {
    return false
  }
  for f in [i, n] {
    self.touched[f] = true
    self.gone[f] = true
  }
  for part in [(b, c, d), (c, a, d)] {
    self.added.push(part)
    made.push((other, part))
  }
  self.diagonals[diagonal] = ()
  true
}

///|
/// Slivers taken out. `reach` is how far each corner stands for others, and `made` takes what each
/// triangle that a change moves or splits becomes. Gives how many went.
fn remove_slivers(
  points : Array[Vec3],
  triangles : Array[Tri],
  reach : Array[Double],
  made : Array[(Tri, Tri)],
) -> Int32 {
  let mut removed = 0
  for _ in 0..<MOST_ROUNDS {
    let found = []
    for i, t in triangles {
      if sliver(points, t) is Some(shape) {
        found.push((i, shape))
      }
    }
    if found.is_empty() {
      break
    }
    let round : Round = {
      triangles,
      uses: edge_counts(triangles),
      along: along(triangles),
      around: around(triangles),
      touched: Array::make(triangles.length(), false),
      gone: Array::make(triangles.length(), false),
      added: [],
      names: Map([]),
      diagonals: Map([]),
    }
    let known = removed
    for pair in found {
      let (i, shape) = pair
      guard !round.touched[i] else { continue }
      let changed = match shape {
        Needle(from, to) => round.collapse(points, from, to, reach)
        Cap(a, b, c) => round.uncap(points, i, a, b, c, made)
      }
      if changed {
        removed += 1
      }
    }
    if removed == known {
      break
    }
    keep(triangles, i => !round.gone[i])
    rename(triangles, round.names, made)
    triangles.append(round.added)
  }
  removed
}

///|
/// Corners given their new names; triangles left with a corner twice go, and what each other one
/// became is put in `made`.
fn rename(
  triangles : Array[Tri],
  names : Map[Int32, Int32],
  made : Array[(Tri, Tri)],
) -> Unit {
  guard !names.is_empty() else { return }
  for i, t in triangles {
    let now = renamed(t, c => names.get_or_default(c, c))
    if now != t {
      if whole(now) {
        made.push((t, now))
      }
      triangles[i] = now
    }
  }
  keep(triangles, i => whole(triangles[i]))
}

///|
/// The most corners looked at to be joined in one pass.
const MOST_FOLD_CORNERS : Int32 = 4096

///|
/// Where the surface folds back on itself, corners that crowd there made one: each becomes the
/// first within `FOLD_MOVE`.
fn crowded(
  points : Array[Vec3],
  triangles : Array[Tri],
  reach : Array[Double],
) -> Map[Int32, Int32] {
  let into : Map[Int32, Int32] = Map([])
  let hot : Map[Int32, Unit] = Map([])
  for fold in folds(points, triangles, along(triangles)) {
    for i in [fold.0, fold.1] {
      for c in corners(triangles[i]) {
        hot[c] = ()
      }
    }
  }
  guard !hot.is_empty() else { return into }
  let near : Map[Int32, Unit] = Map([])
  for t in triangles {
    if hot.contains(t.0) || hot.contains(t.1) || hot.contains(t.2) {
      for c in corners(t) {
        near[c] = ()
      }
    }
  }
  guard near.length() <= MOST_FOLD_CORNERS else { return into }
  let list = near.keys().collect()
  list.sort()
  for i, c in list {
    guard !into.contains(c) else { continue }
    for k in (i + 1)..<list.length() {
      let d = list[k]
      guard !into.contains(d) else { continue }
      let far = (points[d] - points[c]).len() + reach[d]
      if far <= FOLD_MOVE {
        into[d] = c
        reach[c] = reach[c].fmax(far)
      }
    }
  }
  into
}
