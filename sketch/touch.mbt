// Where two tangent curves meet, when the sketch says so. Ported from
// `touch_point` and `TouchIndex` in `crates/sketch/src/solver.rs`.

///|
/// The points that constraints put on each curve, and which points are one.
priv struct TouchIndex {
  roots : Array[Int32]
  on_curve : Map[Int32, Array[Int32]]
  midpoints : Map[Int32, Array[Int32]]
}

///|
/// The points and curves of every `PointOnCurve`, in order.
fn points_on_curves(sk : Sketch) -> Array[(Int32, Int32)] {
  let on = []
  for c in sk.constraints {
    if c.kind is PointOnCurve(p~, c~) {
      on.push((p, c))
    }
  }
  on.sort()
  on
}

///|
fn push_to(map : Map[Int32, Array[Int32]], key : Int32, p : Int32) -> Unit {
  match map.get(key) {
    Some(list) => list.push(p)
    None => map[key] = [p]
  }
}

///|
fn TouchIndex::build(
  sk : Sketch,
  on_curve : Array[(Int32, Int32)],
) -> TouchIndex {
  let n = sk.points.length()
  let parent = Array::makei(n, i => i)
  let midpoints = Map([])
  for c in sk.constraints {
    if c.driven {
      continue
    }
    match c.kind {
      Coincident(p~, q~) =>
        if p != q && p < n && q < n {
          @union_find.union(parent, p, q)
        }
      Midpoint(p~, l~) => if p < n { push_to(midpoints, l, p) }
      _ => ()
    }
  }
  for i in 0..<n {
    parent[i] = @union_find.find(parent, i)
  }
  let by_curve = Map([])
  for entry in on_curve {
    let (p, c) = entry
    if p < n {
      push_to(by_curve, c, p)
    }
  }
  { roots: parent, on_curve: by_curve, midpoints, }
}

///|
fn TouchIndex::root(self : TouchIndex, p : Int32) -> Int32 {
  self.roots.get(p).unwrap_or(p)
}

///|
/// The points that lie on curve `c`: its ends, then the ones held on it, then
/// the ones held at its middle.
fn TouchIndex::lying(
  self : TouchIndex,
  c : Int32,
  ends : Array[Int32],
) -> Array[Int32] {
  let out = ends.filter(p => p >= 0 && p < self.roots.length())
  out.append(self.on_curve.get(c).unwrap_or([]))
  out.append(self.midpoints.get(c).unwrap_or([]))
  out
}

///|
/// The point where the two curves of a tangency meet: an end of both, an end of
/// one held on the other, or points of each that are one. `None` when nothing
/// says where they touch.
fn touch_point(
  sk : Sketch,
  k : ConstraintKind,
  on_curve : Array[(Int32, Int32)],
  index : Ref[TouchIndex?],
) -> Int32? {
  guard k is Tangent(a~, b~) else { return None }
  fn ends(c : Int32) -> Array[Int32] {
    match sk.curves.get(c) {
      Some(c) =>
        match c.kind.ends() {
          Some((p, q)) => [p, q]
          None => []
        }
      None => []
    }
  }

  let (ea, eb) = (ends(a), ends(b))
  for p in ea {
    if eb.contains(p) {
      return Some(p)
    }
  }
  fn on(p : Int32, c : Int32) {
    on_curve.binary_search((p, c)) is Ok(_)
  }

  for p in ea {
    if on(p, b) {
      return Some(p)
    }
  }
  for p in eb {
    if on(p, a) {
      return Some(p)
    }
  }
  let index = match index.val {
    Some(i) => i
    None => {
      let built = TouchIndex::build(sk, on_curve)
      index.val = Some(built)
      built
    }
  }
  // Free-form curves count only their ends.
  let (free_a, free_b) = (sk.is_freeform(a), sk.is_freeform(b))
  let lying_a = if free_a { ea } else { index.lying(a, ea) }
  let lying_b = if free_b { eb } else { index.lying(b, eb) }
  if lying_a.is_empty() || lying_b.is_empty() {
    return None
  }
  let first_b : Map[Int32, Int32] = Map([])
  for q in lying_b {
    let root = index.root(q)
    if !first_b.contains(root) {
      first_b[root] = q
    }
  }
  for p in lying_a {
    if first_b.get(index.root(p)) is Some(q) {
      // The end of a free-form curve, else the point of the round one: the
      // direction is taken there.
      return Some(if !free_a && (free_b || sk.is_line(a)) { q } else { p })
    }
  }
  None
}
