///|
/// Count edges used once (`once`), edges used more than twice (`over`), edges
/// shared by two triangles whose boundary runs go the same way (`flipped`), and
/// the lowest invalid edge at file precision (`as_f32` merges vertices that
/// round to the same single-precision coordinates).
fn mesh_topology_counts(
  positions : ArrayView[@values.Vec3],
  triangles : ArrayView[@mesh.Triangle],
  as_f32 : Bool,
  require_closed : Bool,
) -> (Int32, Int32, Int32, (UInt32, UInt32)?) {
  // The vertex each index is in the file: itself, or the first with the same
  // single-precision point.
  let canonical = []
  if as_f32 {
    let first = Map([])
    for i, p in positions {
      let key = single_bits(p)
      canonical.push(
        match first.get(key) {
          Some(v) => v
          None => {
            first[key] = i.reinterpret_as_uint()
            i.reinterpret_as_uint()
          }
        },
      )
    }
  }
  let at = (i : UInt32) => item(canonical, i).unwrap_or(i)
  // How often each side is run up and down in index order.
  let uses : Map[(UInt32, UInt32), (Int32, Int32)] = Map([])
  for t in triangles {
    let (a, b, c) = (at(t.0), at(t.1), at(t.2))
    if a == b || b == c || c == a {
      continue
    }
    for side in [(a, b), (b, c), (c, a)] {
      let up = side.0 < side.1
      let key = if up { side } else { (side.1, side.0) }
      let (ahead, back) = uses.get(key).unwrap_or((0, 0))
      uses[key] = if up { (ahead + 1, back) } else { (ahead, back + 1) }
    }
  }
  let mut once = 0
  let mut over = 0
  let mut flipped = 0
  let mut first = None
  for side, counts in uses {
    let (ahead, back) = counts
    let n = ahead + back
    if (ahead == 1 && back == 1) || (n == 1 && !require_closed) {
      continue
    }
    if n > 2 {
      over += 1
    } else if n == 1 {
      once += 1
    } else {
      flipped += 1
    }
    match first {
      Some(f) if side >= f => ()
      _ => first = Some(side)
    }
  }
  (once, over, flipped, first)
}

///|
/// The export's warning for a welded mesh that is not a clean closed surface:
/// the sides used by one triangle only (a hole), those used by more than two and
/// those shared by triangles facing opposite ways, with a vertex of the lowest
/// such side. Without `require_closed` (a sheet) sides used once are its
/// boundary. `as_f32`: the file stores single-precision coordinates (STL, plain
/// 3MF), so vertices that round to the same point are one, as a reader sees
/// them. `None` when nothing is wrong.
pub fn mesh_topology_note(
  positions : ArrayView[@values.Vec3],
  triangles : ArrayView[@mesh.Triangle],
  as_f32~ : Bool,
  require_closed~ : Bool,
) -> String? {
  let (once, over, flipped, first) = mesh_topology_counts(
    positions, triangles, as_f32, require_closed,
  )
  guard first is Some((vertex, _)) && item(positions, vertex) is Some(p) else {
    return None
  }
  // To the micrometre, a hair below zero reading 0.
  let um = (v : Double) => {
    plain(@values.round_half_away(v * 1.0e6) / 1.0e6 + 0.0)
  }
  let sides = (n : Int32) => if n == 1 { "1 side" } else { "\{n} sides" }
  let what = []
  if once > 0 {
    what.push("\{sides(once)} used by one triangle only (a hole)")
  }
  if over > 0 {
    what.push(
      "\{sides(over)} used by more than two triangles (non-manifold: a defect, or parts touching along an edge)",
    )
  }
  if flipped > 0 {
    what.push(
      "\{sides(flipped)} shared by two triangles facing opposite ways (inverted winding)",
    )
  }
  let problem = if require_closed {
    "is not a clean closed surface"
  } else {
    "has non-manifold edges"
  }
  let what = what.join("; ")
  Some(
    "the mesh written \{problem}: \{what}; a vertex of the first is at (\{um(p.x)}, \{um(p.y)}, \{um(p.z)}). Slicers will report or repair it",
  )
}

///|
/// Whether at least one triangle survives being written (in single precision
/// when `as_f32`).
pub fn has_surviving_facets(
  positions : ArrayView[@values.Vec3],
  triangles : ArrayView[@mesh.Triangle],
  as_f32~ : Bool,
) -> Bool {
  if !as_f32 {
    return !triangles.is_empty()
  }
  let point = (i : UInt32) => item(positions, i).map(single_bits)
  triangles.any(t => {
    (point(t.0), point(t.1), point(t.2)) is (Some(a), Some(b), Some(c)) &&
    a != b &&
    b != c &&
    c != a
  })
}

///|
/// What `weld_closed` gives.
#derive(Eq, Debug)
pub(all) struct ClosedWeld {
  mesh : Welded
  /// The weld distance used.
  distance : Double
  /// The topology defect no distance cleared.
  note : String?
}

///|
/// The shares of the weld distance tried in turn when the distance itself
/// breaks the mesh.
let finer : ReadOnlyArray[Double] = [0.1, 0.01, 0.001, 0.0001, 1.0e-6, 0.0]

///|
/// Weld a mesh at `eps`. With `require_closed` (`true` for a closed solid,
/// `false` for a sheet, whose boundary may stay open) the topology is checked,
/// and where welding breaks it smaller distances are tried, down to exact
/// equality and, `as_f32`, a last weld of the coordinates rounded to single
/// precision.
pub fn weld_closed(
  positions : ArrayView[@values.Vec3],
  triangles : ArrayView[@mesh.Triangle],
  eps : Double,
  tags~ : ArrayView[UInt32] = [],
  lines~ : ArrayView[Array[@values.Vec3]] = [],
  require_closed? : Bool,
  as_f32~ : Bool,
) -> ClosedWeld {
  let original = weld(positions, triangles, eps, tags~, lines~)
  guard require_closed is Some(require_closed) && !triangles.is_empty() else {
    return { mesh: original, distance: eps, note: None, }
  }
  let defect = (m : Welded, as_f32 : Bool) => {
    if !has_surviving_facets(m.positions, m.triangles, as_f32~) {
      Some(
        if as_f32 {
          "the mesh written lost every triangle at 32-bit float precision"
        } else {
          "welding collapsed every triangle"
        },
      )
    } else {
      mesh_topology_note(m.positions, m.triangles, as_f32~, require_closed~)
    }
  }
  guard defect(original, as_f32) is Some(note) else {
    return { mesh: original, distance: eps, note: None, }
  }
  // The first weld that is clean in double precision, if none is as written.
  let mut clean = if as_f32 && defect(original, false) is None {
    Some((original, eps))
  } else {
    None
  }
  for factor in finer {
    let distance = eps * factor
    let candidate = weld(positions, triangles, distance, tags~, lines~)
    if candidate.triangles.is_empty() {
      continue
    }
    if defect(candidate, as_f32) is None {
      return { mesh: candidate, distance, note: None, }
    }
    if clean is None && as_f32 && defect(candidate, false) is None {
      clean = Some((candidate, distance))
    }
  }
  if clean is Some((m, distance)) {
    // Slivers thinner than a float's step can close in double precision while
    // snapping onto an opposite-winding fold in single precision: rounding once
    // and welding equal points drops degenerate triangles and cancels those
    // folds.
    let rounded = m.positions.map(p => {
      let (x, y, z) = p.to_floats()
      @values.vec3(x.to_double(), y.to_double(), z.to_double())
    })
    let snapped = weld(
      rounded,
      m.triangles,
      0.0,
      tags=m.tags,
      lines=m.lines.map(path => path.filter_map(v => item(rounded, v))),
    )
    if defect(snapped, true) is None {
      return { mesh: snapped, distance, note: None, }
    }
  }
  { mesh: original, distance: eps, note: Some(note), }
}
