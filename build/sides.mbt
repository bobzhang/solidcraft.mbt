// Profiles told apart by the side of their curves they lie on. Ported from
// `crates/doc/src/profile_refs.rs` (`curve_sides` to `sided_fallback`), and
// `left_side_along_line_2d` and `left_side_inside_circle_2d` of
// `solidcore/crates/solidcore-kernel/src/math.rs`.

///|
/// How far, relative to its size, a piece of a loop may lie from a curve and still be a
/// piece of it.
const SIDE_TOL : Double = 1.0e-9

///|
/// Whether the left of the piece `a`–`b` is the left of the line `p`–`q` it lies on;
/// `None` when it lies elsewhere.
fn left_side_along_line(
  a : @values.Vec2,
  b : @values.Vec2,
  p : @values.Vec2,
  q : @values.Vec2,
  tol : Double,
) -> Bool? {
  let u = q - p
  let len = u.len()
  let size = 1.0 + len + p.len()
  if !(@values.is_finite(tol) &&
    tol >= 0.0 &&
    @values.is_finite(len) &&
    @values.is_finite(size) &&
    len > tol * (1.0 + len)) {
    return None
  }
  let off = (x : @values.Vec2) => {
    let d = x - p
    (d.x * u.y - d.y * u.x).abs()
  }
  if !(off(a) <= tol * size * len && off(b) <= tol * size * len) {
    return None
  }
  let along = (b - a).dot(u)
  if along > 0.0 {
    Some(true)
  } else if along < 0.0 {
    Some(false)
  } else {
    None
  }
}

///|
/// Whether the left of an arc lies inside the circle about `c` it lies on; `None` when it
/// lies elsewhere.
fn left_side_inside_circle(
  centre : @values.Vec2,
  radius : Double,
  sweep : Double,
  c : @values.Vec2,
  r : Double,
  tol : Double,
) -> Bool? {
  let size = 1.0 + r.abs() + c.len()
  if !(@values.is_finite(tol) &&
    tol >= 0.0 &&
    @values.is_finite(size) &&
    @values.is_finite(sweep) &&
    sweep != 0.0) {
    return None
  }
  if centre.dist(c) <= tol * size &&
    (radius.abs() - r.abs()).abs() <= tol * size {
    Some(sweep > 0.0)
  } else {
    None
  }
}

///|
/// The side of each curve of a profile's outer loop that the profile lies on, by the
/// curves' ids; `None` when a curve is free-form, or a piece lies on none or several.
fn curve_sides(
  sketch : @sketch.Sketch,
  profile : @regions.Profile,
) -> Map[String, Side]? {
  let ids = @regions.distinct_curves(profile.outer_curves)
  let segs = profile.region.outer.segs
  if ids.is_empty() ||
    ids.length() > MAX_SIDED_LOOP_CURVES ||
    segs.length() > 4096 {
    return None
  }
  // Each curve as a line through two points, or a circle.
  let carriers : Array[(String, @values.Vec2, @values.Vec2, Double?)] = []
  for id in ids {
    guard is_analytic(sketch, id) &&
      sketch.curve_index(id) is Some(i) &&
      sketch.curves.get(i) is Some(curve) else {
      return None
    }
    match curve.kind {
      Line(a~, b~) => {
        guard (sketch.point(a), sketch.point(b)) is (Some(a), Some(b)) else {
          return None
        }
        carriers.push((id, a, b, None))
      }
      Circle(c~, r~) => {
        guard sketch.point(c) is Some(c) else { return None }
        carriers.push((id, c, c, Some(r)))
      }
      Arc(c~, a~, ..) => {
        guard (sketch.point(c), sketch.point(a)) is (Some(c), Some(a)) else {
          return None
        }
        carriers.push((id, c, c, Some(c.dist(a))))
      }
      _ => return None
    }
  }
  let sides : Map[String, Side] = Map([])
  for seg in segs {
    let mut on = None
    for carrier in carriers {
      let (id, p, q, radius) = carrier
      let side = match (seg, radius) {
        (Line(a~, b~), None) =>
          match left_side_along_line(a, b, p, q, SIDE_TOL) {
            Some(true) => Left
            Some(false) => Right
            None => continue
          }
        (Arc(center~, radius~, sweep~, ..), Some(r)) =>
          match left_side_inside_circle(center, radius, sweep, p, r, SIDE_TOL) {
            Some(true) => Inside
            Some(false) => Outside
            None => continue
          }
        _ => continue
      }
      if on is Some(_) {
        return None
      }
      on = Some((id, side))
    }
    guard on is Some((id, side)) else { return None }
    match sides.get(id) {
      None => sides[id] = side
      Some(was) => if was != side { sides[id] = Both }
    }
  }
  if sides.length() == ids.length() {
    Some(sides)
  } else {
    None
  }
}

///|
/// The sides saved for loop `k`, when they name exactly its curves.
fn saved_sides(
  loops : Array[Array[String]],
  sides : Array[Array[(String, Side)]],
  k : Int32,
) -> Array[(String, Side)]? {
  guard sides.length() == loops.length() &&
    loops.get(k) is Some(curves) &&
    sides.get(k) is Some(sided) &&
    !sided.is_empty() &&
    Set::from_iter(sided.iter().map(s => s.0)) == Set::from_array(curves) else {
    return None
  }
  Some(sided)
}

///|
/// The one profile on the same sides of the same curves.
fn sided_twin(ss : Solved, sided : Array[(String, Side)]) -> Int32? {
  let found = sided_indices(ss, [sided], None) catch { _ => return None }
  if found is [index] {
    Some(index)
  } else {
    None
  }
}

///|
/// The sketch with every curve but those `keep` names made construction.
fn alone_sketch(
  sketch : @sketch.Sketch,
  keep : (String) -> Bool,
) -> @sketch.Sketch {
  let alone = sketch.copy()
  for curve in alone.curves {
    if !keep(curve.id) {
      curve.construction = true
    }
  }
  alone
}

///|
/// The profiles `inside` places in a region that join up with its saved curves: those
/// whose outer loop has a saved curve, or a curve of the outer loop of one taken.
fn joined_pieces(
  ss : Solved,
  inside : (@regions.Profile) -> Bool,
  saved : (String) -> Bool,
) -> Array[Int32] {
  let outer = i => ss.profiles[i].outer_curves
  let candidates = []
  let by_curve : Map[String, Array[Int32]] = Map([])
  for i, profile in ss.profiles {
    if inside(profile) {
      candidates.push(i)
      for id in profile.outer_curves {
        match by_curve.get(id) {
          Some(on) => on.push(i)
          None => by_curve[id] = [i]
        }
      }
    }
  }
  let queue = candidates.filter(i => outer(i).any(saved))
  let taken = Set([])
  let reached = Set([])
  while queue.pop() is Some(i) {
    if !insert_new(taken, i) {
      continue
    }
    for id in outer(i) {
      if insert_new(reached, id) && by_curve.get(id) is Some(next) {
        for other in next {
          if !taken.contains(other) {
            queue.push(other)
          }
        }
      }
    }
  }
  let out = taken.to_array()
  out.sort()
  out
}

///|
fn same_sides(found : Map[String, Side], want : Map[String, Side]) -> Bool {
  found.length() == want.length() &&
  found.iter().all(e => want.get(e.0) == Some(e.1))
}

///|
/// The pieces a sided pick's region was cut into, when its curves alone still bound it on
/// those sides, and what to say.
fn sided_pieces(
  ss : Solved,
  want : Map[String, Side],
) -> (Array[Int32], String)? {
  if want.is_empty() ||
    want.length() > MAX_SIDED_LOOP_CURVES ||
    ss.profiles.length() > MAX_FALLBACK_PROFILES ||
    !want.keys().all(id => ss.is_drawn(id)) {
    return None
  }
  let alone = alone_sketch(ss.sketch, id => want.contains(id))
  let regions = @regions.find_profiles(alone).filter(p => {
    curve_sides(alone, p) is Some(found) && same_sides(found, want)
  })
  guard regions is [region] else { return None }
  let pieces = joined_pieces(
    ss,
    p => region.contains(p.region.interior_point()),
    id => want.contains(id),
  )
  if pieces.is_empty() {
    return None
  }
  Some(
    (
      pieces,
      "the profile of \{ss.name} that lies \{sided_names(want)} is cut by another curve now; using the \{pieces.length()} pieces inside it (\{ISLANDS})",
    ),
  )
}

///|
fn sided_names(want : Map[String, Side]) -> String {
  sorted(want.keys().to_array())
  .map(curve => {
    let side = match want.get(curve) {
      Some(Inside) => "inside"
      Some(Outside) => "outside"
      Some(Left) => "left of"
      Some(Right) => "right of"
      Some(Both) | None => "on both sides of"
    }
    "\{side} `\{curve}`"
  })
  .join(", ")
}

///|
/// The profiles saved by the sides of their curves.
fn sided_indices(
  ss : Solved,
  loops : Array[Array[(String, Side)]],
  notes : Array[String]?,
) -> Array[Int32] raise Failure {
  validate_sided_size(loops)
  if ss.profiles.length() > MAX_FALLBACK_PROFILES {
    raise Invalid(
      "a sided profile selection needs a sketch with at most 10000 profiles",
    )
  }
  let sides = ss.profiles.map(p => curve_sides(ss.sketch, p))
  let indices = []
  for stored in loops {
    let want = Map::from_array(stored)
    if want.is_empty() || want.length() != stored.length() {
      raise Invalid("a sided profile lists no curve, or a curve twice")
    }
    let exact = []
    for i, found in sides {
      if found is Some(found) && same_sides(found, want) {
        exact.push(i)
      }
    }
    match exact {
      [index] => add_new(indices, [index])
      [] => {
        let lost : Failure = Unknown(
          "profile \{sided_names(want)} in \{ss.name}",
        )
        guard notes is Some(notes) else { raise lost }
        // A curve now cuts the region: its pieces, together.
        if sided_pieces(ss, want) is Some((pieces, note)) {
          notes.push(note)
          add_new(indices, pieces)
          continue
        }
        guard sided_fallback(sides, want) is Some((index, shared)) else {
          raise lost
        }
        notes.push(
          "no profile of \{ss.name} lies \{sided_names(want)} any more; using the profile that lies the same way on \{shared} of those \{want.length()} curves",
        )
        add_new(indices, [index])
      }
      more =>
        raise Invalid(
          "\{more.length()} profiles of \{ss.name} lie \{sided_names(want)}; pick by point, or add a curve that tells them apart",
        )
    }
  }
  indices
}

///|
fn validate_sided_size(
  loops : Array[Array[(String, Side)]],
) -> Unit raise Failure {
  if loops.is_empty() || loops.length() > MAX_SIDED_PROFILES {
    raise Invalid("a sided profile selection needs 1 to 1024 profiles")
  }
  // At most 1024 lists of 512 are added up.
  let mut total = 0
  for entry in loops {
    if entry.length() > MAX_SIDED_LOOP_CURVES {
      raise Invalid("a sided profile selection has too many curves")
    }
    total += entry.length()
  }
  if total > MAX_SIDED_CURVES {
    raise Invalid("a sided profile selection has too many curves")
  }
}

///|
/// The one profile that shares the most of the saved curves on the same sides, at least
/// half, and lies on the other side of none; and how many it shares.
fn sided_fallback(
  sides : Array[Map[String, Side]?],
  want : Map[String, Side],
) -> (Int32, Int32)? {
  let scored = []
  let mut best = 0
  for i, found in sides {
    guard found is Some(found) else { continue }
    let mut shared = 0
    let mut against = false
    for id, side in found {
      if want.get(id) is Some(saved) {
        if saved == side {
          shared += 1
        } else {
          against = true
        }
      }
    }
    if !against {
      scored.push((i, shared, found.length() - shared))
      if shared > best {
        best = shared
      }
    }
  }
  if best == 0 || best * 2 < want.length() {
    return None
  }
  match only_fewest(scored, best) {
    Some(index) => Some((index, best))
    None => None
  }
}
