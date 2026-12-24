// Break: `break_cmd` and its helpers of `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// Cuts closer than this to a curve's end or to each other are one place (mm).
const BREAK_GAP : Double = 1.0e-6

///|
/// Break curve `ci` at the crossings either side of `at` (what `at` alone does in the
/// original), or apart from the curves it shares the end at `at` with. The pieces, by id.
pub fn break_around(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Array[String] raise Refused {
  editable(sk, ci, "Break", live=true)
  let ci = detach_linked(sk, ci)
  if break_shared_end(sk, ci, at) is Some(end) {
    separate_end(sk, ci, end)
    return ids_of(sk, [ci])
  }
  loosen_along(sk, ci)
  let sh = breakable(sk, ci)
  let cuts = cuts_around(
    trim_cuts(sk, ci, sh),
    sh.param(sh.project(at)),
    sh.is_full(),
  )
  break_with(sk, ci, sh, cuts.map(c => (c.parameter, Some(c))))
}

///|
/// Break curve `ci` at each of the places `points` over it. The pieces, by id.
pub fn break_at(
  sk : @sketch.Sketch,
  ci : Int32,
  points : Array[@values.Vec2],
) -> Array[String] raise Refused {
  editable(sk, ci, "Break", live=true)
  let ci = detach_linked(sk, ci)
  let rest = []
  for q in points {
    match break_shared_end(sk, ci, q) {
      Some(end) => separate_end(sk, ci, end)
      None => rest.push(q)
    }
  }
  if rest.is_empty() && !points.is_empty() {
    return ids_of(sk, [ci])
  }
  loosen_along(sk, ci)
  let sh = breakable(sk, ci)
  // A cut on a point already there (a point held on the curve, or one held at the middle of
  // any line through the cut) keeps that point. A plain crossing still gets a free new
  // point. The crossings only serve that reuse: when they cannot be found, the points held on
  // the curve still count and the break goes on.
  let mut searched = true
  let known = trim_cuts(sk, ci, sh) catch {
    _ => {
      searched = false
      held_cuts(sk, ci, sh, [])
    }
  }
  let entries = rest.map(q => {
    let t = sh.param(sh.project(q))
    let at = sh.point(t)
    let mut held = None
    for c in known {
      if c.position.dist(at) < TOL * 10.0 {
        held = if c.point is Some(_) {
          Some(c)
        } else {
          // The line that holds the point at its middle is the cutter here.
          middle_holder(sk, c.position, ci).map(l => {
            (
              {
                parameter: c.parameter,
                position: c.position,
                cutter: Some(l),
                point: None,
              } : Boundary)
          })
        }
        break
      }
    }
    if held is None && !searched {
      held = middle_holder(sk, at, ci).map(l => {
        (
          { parameter: t, position: at, cutter: Some(l), point: None, } :
          Boundary)
      })
    }
    // Every entry on one held point cuts at that point: one cut, not one each side of it.
    match held {
      Some(c) => (c.parameter, held)
      None => (t, None)
    }
  })
  // Entries on a point already there go first, so a free entry a hair from one gives way.
  let kept : Array[(Double, Boundary?)] = []
  for held in [true, false] {
    for e in entries {
      if (e.1 is Some(_)) == held && !kept.any(k => (k.0 - e.0).abs() <= 1.0e-9) {
        kept.push(e)
      }
    }
  }
  sort_by_number(kept, e => e.0)
  break_with(sk, ci, sh, kept)
}

///|
/// The shape of a curve that can be broken.
fn breakable(sk : @sketch.Sketch, ci : Int32) -> @sketch.Shape raise Refused {
  refuse_freeform(sk, ci, "broken")
  refuse_offset_ends(sk, ci, "break")
  guard @sketch.shape_of(sk, ci) is Some(sh) else { raise Refused("curve") }
  sh
}

///|
/// Break curve `ci` at the parameters `cuts`, each with the boundary there if one is.
fn break_with(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
  cuts : Array[(Double, Boundary?)],
) -> Array[String] raise Refused {
  let (t0, t1) = sh.range()
  if cuts.is_empty() || (!sh.is_full() && cuts.any(c => c.0 <= t0 || c.0 >= t1)) {
    raise Refused("nothing to break at there")
  }
  // A cut on (or a hair from) an end or another cut would make a piece of no length.
  let taken = if sh.is_full() { [] } else { [sh.point(t0), sh.point(t1)] }
  let kept : Array[(Double, Boundary?)] = []
  for held in [true, false] {
    for c in cuts {
      if (c.1 is Some(_)) == held {
        let q = sh.point(c.0)
        if !taken.any(e => e.dist(q) < BREAK_GAP) {
          kept.push(c)
          taken.push(q)
        }
      }
    }
  }
  sort_by_number(kept, c => c.0)
  if kept.is_empty() {
    raise Refused("the curve is already broken there")
  }
  let midpoints = held_midpoints(sk, ci)
  let before = if midpoints.is_empty() { None } else { Some(sk.copy()) }
  // Its length (and its midpoint, an equal length) measured the whole curve.
  release_extent(sk, ci)
  let (pieces, pts) = split_at(sk, ci, kept.map(c => c.0))
  let welded = []
  for i, pi in pts {
    if kept[i].1 is Some(cut) &&
      hold_cut(sk, before, midpoints, pi, cut) is Some(m) {
      for piece in pieces {
        swap_point(sk, piece, pi, m)
      }
      welded.push(pi)
    }
  }
  rebind_attached_points(sk, ci, pieces)
  sk.remove_points(welded)
  tie(sk, pieces)
  if kept is [(_, Some({ cutter: None, point: Some(p), .. }))] &&
    midpoints.contains(p) &&
    pieces is [a, b] {
    // Both pieces share the held point. Equal lengths keep it halfway along their line.
    put_c(sk, Equal(a~, b~))
  }
  ids_of(sk, pieces)
}

///|
/// The end of curve `ci` at `at` that another curve also ends at or passes through: Break
/// there separates the two.
pub fn break_shared_end(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Int32? {
  guard ends_of(sk, ci) is Some((a, b)) else { return None }
  for e in [a, b] {
    if sk.point(e) is Some(q) && q.dist(at) <= 1.0e-6 {
      for oi, c in sk.curves {
        if oi != ci && c.kind.uses(e) {
          return Some(e)
        }
      }
      return None
    }
  }
  None
}

///|
/// Give curve `ci` its own point in place of `end`, at the same place (`<curve>.start` or
/// `.end` when that id is free): the curves that met there stay where they are.
fn separate_end(
  sk : @sketch.Sketch,
  ci : Int32,
  end : Int32,
) -> Unit raise Refused {
  guard sk.point(end) is Some(at) && sk.curves.get(ci) is Some(curve) else {
    raise Refused("point")
  }
  let role = if curve.kind.ends() is Some((a, _)) && a == end {
    "start"
  } else {
    "end"
  }
  let own = sk.add_point(at, id="\{curve.id}.\{role}") catch {
    Duplicate(_) => new_point(sk, at)
    e => raise Refused(words(e))
  }
  swap_point(sk, ci, end, own)
}
