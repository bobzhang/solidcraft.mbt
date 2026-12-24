// The constructive seed: where the numerical solve starts. Ported from
// `crates/sketch/src/construct.rs`.
//
// Before the iteration, every point the constraints pin down relative to the
// given points is placed exactly, in two steps repeated until neither places
// anything: propagation (a point with two loci on placed points goes to their
// intersection) and decomposition (`decompose.mbt`). Then a rigid cluster whose
// pose nothing decides is placed by its reference pose, a guess that nothing is
// built on.
//
// Of two mirror-image intersections the one keeping the orientation the points
// had before the solve is kept, so an edit keeps each triangle's turn and each
// arc on its side of its lines. The solve still verifies every constraint, and
// the rank analysis still decides the freedoms. A point with one locus keeps its
// own place.

///|
/// Rounds of decomposition then propagation per seed.
const MAX_ROUNDS : Int32 = 16

///|
/// Where the solve starts: the place of each point given or constructed with how
/// it was placed, and the radius of each curve its dimensions set.
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Seed {
  pos : Array[@values.Vec2?]
  placed_by : Array[Placement?]
  radius : Array[Double?]
}

///|
#warnings("-unused_value-unused_constructor-unused_field")
#derive(Eq, Debug)
priv enum Placement {
  /// Fixed, or held for this solve.
  Given
  /// At the intersection of two loci anchored on the placed points `a` ≤ `b`.
  /// `transversal` when they cross; false when they touch.
  TwoLoci(a~ : Int32, b~ : Int32, transversal~ : Bool)
  /// By cluster decomposition.
  Clustered
  /// A point of a rigid cluster nothing decides the pose of: a guess.
  Float
}

///|
/// The solve starts from it; a touching placement is left where it was.
fn Placement::anchors(self : Placement) -> Bool {
  !(self is TwoLoci(transversal=false, ..))
}

///|
/// Later points may be built on it, and the solve may keep it.
fn Placement::builds(self : Placement) -> Bool {
  self.anchors() && !(self is Float)
}

///|
/// Whether solves use the seed; only tests turn it off.
let seed_on : Ref[Bool] = Ref(true)

///|
/// Whether the seed decomposes besides propagating; only tests turn it off.
let decompose_on : Ref[Bool] = Ref(true)

///|
/// Place the points the constraints pin down; `given` marks the constants of
/// this solve. Branches keep the orientation of `reference` where it covers a
/// point, of the sketch's places otherwise; one longer than the points is
/// ignored. `edits`: the solve applies edits, rather than a drag step. The
/// decomposition works within `budget`, and charges it. Group members in
/// `left_out` are not placed.
fn seed_leaving_out(
  sk : Sketch,
  given : Array[Bool],
  reference : Array[@values.Vec2]?,
  edits : Bool,
  on_curve : Array[(Int32, Int32)],
  left_out : Array[Bool],
  budget : Budget,
) -> Seed {
  let out = seed_points(sk, given, reference, edits, on_curve, left_out, budget)
  free_group_radii(sk, out)
  out
}

///|
/// The radii of the members of each group free to scale whose axis ends are
/// placed and built on.
fn free_group_radii(sk : Sketch, out : Seed) -> Unit {
  fn built(i : Int32) -> @values.Vec2? {
    match (out.pos.get(i), out.placed_by.get(i)) {
      (Some(p), Some(Some(how))) if how.builds() => p
      _ => None
    }
  }

  let found = []
  for f in sk.frame_rows() {
    guard f.scale is Free && built(f.o) is Some(o) && built(f.x) is Some(x) else {
      continue
    }
    let length = o.dist(x)
    for entry in f.radii {
      let r = entry.1 * length
      if radius_in_range(r) {
        found.push((entry.0, r))
      }
    }
  }
  for entry in found {
    let (k, r) = entry
    if out.radius.get(k) is Some(None) {
      out.radius[k] = Some(r)
    }
  }
}

///|
fn seed_points(
  sk : Sketch,
  given : Array[Bool],
  reference : Array[@values.Vec2]?,
  edits : Bool,
  on_curve : Array[(Int32, Int32)],
  left_out : Array[Bool],
  budget : Budget,
) -> Seed {
  let n = sk.points.length()
  let reference = match reference {
    Some(r) if r.length() <= n => r
    _ => []
  }
  fn before(i : Int32) -> @values.Vec2? {
    match reference.get(i) {
      Some(p) => Some(p)
      None => sk.point(i)
    }
  }

  fn is_given(i : Int32) {
    given.get(i).unwrap_or(false)
  }

  let pos = sk.points.mapi((i, p) => {
    if is_given(i) && in_range(p.pos) {
      Some(p.pos)
    } else {
      None
    }
  })
  let placed_by = pos.map(p => p.map(_ => Given))
  let out : Seed = { pos, placed_by, radius: seed_radii(sk), }
  let reading = read_loci(sk, before, on_curve, out.radius, left_out)
  let prop : Propagation = {
    reading,
    free: Array::makei(n, i => !is_given(i)),
    anchors: pos.copy(),
    placed_near: Array::make(n, 0),
    queued: Array::make(n, false),
    queue: @deque.Deque([]),
  }
  for i in 0..<n {
    if prop.anchors[i] is Some(_) {
      prop.anchored(i)
    }
  }
  // Every free point is examined once, and again when a neighbour placed later
  // can complete a pair of loci.
  if prop.next_to_free() {
    for i in 0..<n {
      if !is_given(i) {
        enqueue(prop.queued, prop.queue, i)
      }
    }
  }
  let steps = Ref(
    (n + reading.ties.length()).to_int64() * (2 * (MAX_LOCI + 1)).to_int64(),
  )
  prop.run(out, steps) |> ignore
  last_work.val = 0L
  if !decompose_on.val {
    return out
  }
  // Where propagation stalls, the decomposition places what is rigid relative to
  // the anchors, and propagation goes on from there.
  let clusters = Decomposition::new(reading, prop.anchors, edits, budget.left)
  if !clusters.built() {
    return out
  }
  for _ in 0..<MAX_ROUNDS {
    let candidates = []
    for i in 0..<n {
      if prop.is_free(i) && clusters.pos(i) is Some(at) {
        candidates.push((i, at))
      }
    }
    let accepted = prop.consistent(candidates)
    if accepted.is_empty() {
      break
    }
    for entry in accepted {
      prop.place(out, entry.0, entry.1, Clustered) |> ignore
    }
    let anchored = prop.run(out, steps)
    if anchored.is_empty() || clusters.exhausted() {
      break
    }
    clusters.know(anchored)
  }
  // A rigid cluster left free to move goes where its reference pose puts it, if
  // that holds every relation to the anchors and no point of it has a place.
  let floats = clusters.floats(i => {
    match prop.anchors.get(i) {
      Some(p) => p
      None => None
    }
  })
  for float in floats {
    if float.all(p => out.pos.get(p.0) is Some(None)) &&
      prop.consistent(float).length() == float.length() {
      for entry in float {
        prop.place(out, entry.0, entry.1, Float) |> ignore
      }
    }
  }
  let (work, cut) = clusters.work()
  last_work.val = work
  budget.charge(work, cut)
  out
}

///|
/// The placement point by point, kept across the rounds of decomposition.
priv struct Propagation {
  reading : Reading
  /// Not given: may be placed.
  free : Array[Bool]
  /// The points later ones may be built on.
  anchors : Array[@values.Vec2?]
  /// Per point: how many neighbours, by a relation, are anchors.
  placed_near : Array[Int32]
  queued : Array[Bool]
  queue : @deque.Deque[Int32]
}

///|
fn Propagation::is_free(self : Propagation, i : Int32) -> Bool {
  self.free.get(i).unwrap_or(false) && self.anchors[i] is None
}

///|
/// Is some free point related to an anchor?
fn Propagation::next_to_free(self : Propagation) -> Bool {
  for i in 0..<self.free.length() {
    if self.is_free(i) &&
      self.reading.neighbours(i).any(o => self.anchors[o] is Some(_)) {
      return true
    }
  }
  false
}

///|
/// The candidate places of free points that hold every relation to the anchors
/// and to the other candidates. One that misses is not placed, nor is any
/// candidate related to it.
fn Propagation::consistent(
  self : Propagation,
  candidates : Array[(Int32, @values.Vec2)],
) -> Array[(Int32, @values.Vec2)] {
  let by_point : @sorted_map.SortedMap[Int32, @values.Vec2] = @sorted_map.from_array([],
  )
  for c in candidates {
    if self.is_free(c.0) && in_range(c.1) {
      by_point[c.0] = c.1
    }
  }
  let view = {
    at: i => {
      match self.anchors.get(i) {
        Some(Some(p)) => Some(p)
        _ => by_point.get(i)
      }
    },
    oriented: true,
  }
  let dropped : Map[Int32, Unit] = Map([])
  let cascade = []
  for i, x in by_point {
    if !self.reading.holds(i, x, view) {
      dropped[i] = ()
      cascade.push(i)
    }
  }
  while cascade.pop() is Some(i) {
    for o in self.reading.neighbours(i) {
      if by_point.contains(o) && !dropped.contains(o) {
        dropped[o] = ()
        cascade.push(o)
      }
    }
  }
  let out = []
  for i, x in by_point {
    if !dropped.contains(i) {
      out.push((i, x))
    }
  }
  out
}

///|
/// Record `p` at `at`; true when that anchors it, and its neighbours are queued.
/// A given point is never placed.
fn Propagation::place(
  self : Propagation,
  out : Seed,
  p : Int32,
  at : @values.Vec2,
  how : Placement,
) -> Bool {
  if !self.is_free(p) {
    return false
  }
  out.pos[p] = Some(at)
  out.placed_by[p] = Some(how)
  if !how.builds() {
    return false
  }
  self.anchors[p] = Some(at)
  self.anchored(p)
  true
}

///|
/// Count the new anchor `p` at each neighbour, and queue the free ones it can
/// complete a pair of loci for.
fn Propagation::anchored(self : Propagation, p : Int32) -> Unit {
  for e in self.reading.adj(p) {
    let o = e.other(p)
    let count = self.placed_near[o] + 1
    self.placed_near[o] = count
    if count <= MAX_LOCI &&
      (e.rel is Same || count >= 2 || !self.reading.ties_of(o).is_empty()) &&
      self.is_free(o) {
      enqueue(self.queued, self.queue, o)
    }
  }
  for o in self.reading.woken(p) {
    if self.is_free(o) {
      enqueue(self.queued, self.queue, o)
    }
  }
}

///|
/// Place queued points until the queue or `steps` runs out; the points that
/// became anchors.
fn Propagation::run(
  self : Propagation,
  out : Seed,
  steps : Ref[Int64],
) -> Array[(Int32, @values.Vec2)] {
  let anchored = []
  let view = {
    at: i => {
      match self.anchors.get(i) {
        Some(p) => p
        None => None
      }
    },
    oriented: true,
  }
  while steps.val > 0L && self.queue.pop_front() is Some(p) {
    steps.val -= 1L
    self.queued[p] = false
    if !self.is_free(p) {
      continue
    }
    let items = self.reading.items(p, view)
    guard place(items, self.reading.before(p)) is Some(fix) else { continue }
    let how = TwoLoci(a=fix.a, b=fix.b, transversal=fix.transversal)
    if self.place(out, p, fix.at, how) {
      anchored.push((p, fix.at))
    }
  }
  anchored
}
