// Where other curves cut a line, circle or arc, and the piece between two cuts: the first
// part of Trim in `crates/engine/src/cmd/sketch_modify.rs`, with `analytic_cut_points` of
// `sketch_freeform.rs`.

///|
/// One cut: a crossing with the curve `cutter`, a constrained point, or both.
priv struct Boundary {
  parameter : Double
  position : @values.Vec2
  mut cutter : Int32?
  mut point : Int32?
}

///|
/// Parameter of `p` on the bounded shape, ends included.
fn on_bounded(sh : @sketch.Shape, p : @values.Vec2) -> Double? {
  if sh.dist(p) > TOL * 10.0 {
    return None
  }
  let t = sh.param(p)
  let (t0, t1) = sh.range()
  let slack = match sh {
    Line(a~, b~) => TOL * 10.0 / fmax(a.dist(b), 1.0e-12)
    Round(r~, ..) => TOL * 10.0 / fmax(r, 1.0e-12)
  }
  if sh.is_full() || (t >= t0 - slack && t <= t1 + slack) {
    Some(t)
  } else {
    None
  }
}

///|
/// Does curve `oi` end at `q`.
fn ends_at(sk : @sketch.Sketch, oi : Int32, q : @values.Vec2) -> Bool {
  match ends_of(sk, oi) {
    Some((a, b)) =>
      [a, b].any(e => sk.point(e) is Some(p) && p.dist(q) < TOL * 10.0)
    None => false
  }
}

///|
/// One cut per place. Where several curves cut at one place, the one with an end there is
/// kept: `pin` makes the new end coincident with it. Pinned onto a curve passing through
/// instead, the end would come loose when a later trim removed that curve.
fn add_cut(
  sk : @sketch.Sketch,
  out : Array[Boundary],
  parameter : Double,
  position : @values.Vec2,
  cutter : Int32,
) -> Unit {
  for known in out {
    if known.position.dist(position) < TOL * 10.0 {
      if known.cutter is Some(had) &&
        !ends_at(sk, had, known.position) &&
        ends_at(sk, cutter, position) {
        known.cutter = Some(cutter)
      }
      return
    }
  }
  out.push({ parameter, position, cutter: Some(cutter), point: None, })
}

///|
/// Points where other curves meet curve `ci`: crossings, and end points touching it.
fn cut_points(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
) -> Array[Boundary] raise Refused {
  let out : Array[Boundary] = []
  let sources = sk.cut_sources()
  for oi, other in sk.curves {
    if oi == ci || sources.get(oi).unwrap_or(false) {
      continue
    }
    guard @sketch.shape_of(sk, oi) is Some(shape) else { continue }
    // A line or circle the solver made tangent to a circle touches it within rounding
    // noise, and the exact roots miss it whenever the noise falls outside: the touch counts
    // as a cut, or trim would delete the whole curve.
    let pts = @sketch.intersections_within(sh, shape, TOL * 10.0)
    // Overlapping or touching ends that the analytic intersection misses (parallel lines).
    match shape {
      Line(a~, b~) => pts.append([a, b])
      Round(sweep~, ..) =>
        if sweep < TAU - 1.0e-12 {
          pts.append([shape.point(0.0), shape.point(sweep)])
        }
    }
    // An infinite line cuts wherever its line crosses, beyond its two points too.
    for q in pts {
      if (other.infinite || on_bounded(shape, q) is Some(_)) &&
        on_bounded(sh, q) is Some(t) {
        add_cut(sk, out, t, q, oi)
      }
    }
  }
  for cut in freeform_cut_points(sk, ci, sh) {
    if on_bounded(sh, cut.0) is Some(t) {
      add_cut(sk, out, t, cut.0, cut.1)
    }
  }
  out
}

///|
/// A shape as a plain piece.
fn seg_of(shape : @sketch.Shape) -> @values.Seg2 {
  match shape {
    Line(a~, b~) => Line(a~, b~)
    Round(c~, r~, start~, sweep~) => Arc(center=c, radius=r, start~, sweep~)
  }
}

///|
/// Where the free-form curves of the sketch meet curve `ci`, a line, circle or arc.
fn freeform_cut_points(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
) -> Array[(@values.Vec2, Int32)] raise Refused {
  guard sk.curves.get(ci) is Some(target) else { return [] }
  let out : Array[(@values.Vec2, Int32)] = []
  let budget = { left: 1000000, }
  let reach = seg_of(sh)
  let (t0, t1) = sh.range()
  for oi, curve in sk.curves {
    if oi == ci ||
      !curve.kind.is_freeform() ||
      (curve.spline_guide_owner() is Some(owner) && owner == target.id) {
      continue
    }
    let found = []
    for seg in pieces_of(sk, oi) {
      // A finite support keeps only hits within 1e-6 of it (below): a span that cannot
      // come that close spends no intersection work.
      if !target.infinite && !@geom.segs_may_meet(seg, reach, 1.0e-6) {
        continue
      }
      found.append(hits(sh, seg, budget))
    }
    let found = found.filter(q => target.infinite || sh.dist(q) < 1.0e-6)
    if curve.kind.ends() is Some((a, b)) {
      for p in [a, b] {
        if sk.point(p) is Some(p) {
          found.push(p)
        }
      }
    }
    for position in found {
      // The nearest place of the target itself, not of its line or circle run on.
      let t = sh.param(position)
      let q = if sh.is_full() || (t >= t0 && t <= t1) {
        sh.point(t)
      } else {
        let (a, b) = (sh.point(t0), sh.point(t1))
        if a.dist(position) <= b.dist(position) {
          a
        } else {
          b
        }
      }
      if q.dist(position) < 1.0e-6 && !out.any(c => c.0.dist(position) < 1.0e-6) {
        out.push((q, oi))
      }
    }
  }
  out
}

///|
/// Only an explicit, driving attachment makes a sketch point a boundary.
fn boundary_points(
  sk : @sketch.Sketch,
  ci : Int32,
) -> Array[(Int32, @values.Vec2)] {
  let out = []
  for k in sk.constraints {
    match k.kind {
      PointOnCurve(p~, c~) | PointAlong(p~, c~, ..) | Midpoint(p~, l=c) =>
        if c == ci && !k.driven && sk.point(p) is Some(at) {
          out.push((p, at))
        }
      _ => ()
    }
  }
  out
}

///|
/// Take in a constrained point. A crossing and a point can mark the same cut: it keeps both.
fn add_boundary_point(
  cuts : Array[Boundary],
  parameter : Double,
  position : @values.Vec2,
  point : Int32,
) -> Unit {
  for cut in cuts {
    if cut.position.dist(position) < TOL * 10.0 {
      if cut.point is None {
        cut.point = Some(point)
      }
      return
    }
  }
  cuts.push({ parameter, position, cutter: None, point: Some(point), })
}

///|
/// Near-coincident ends are already split and must not leave a zero-length piece.
fn without_end_cuts(
  sh : @sketch.Shape,
  cuts : Array[Boundary],
) -> Array[Boundary] {
  if sh.is_full() {
    return cuts
  }
  let (t0, t1) = sh.range()
  let margin = 1.0e-9 * (t1 - t0)
  let ends = [sh.point(t0), sh.point(t1)]
  cuts.filter(cut => {
    cut.parameter > t0 + margin &&
    cut.parameter < t1 - margin &&
    ends.all(p => p.dist(cut.position) >= TOL * 10.0)
  })
}

///|
/// The places held on curve `ci` alone, without its crossings.
fn held_cuts(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
  cuts : Array[Boundary],
) -> Array[Boundary] {
  for held in boundary_points(sk, ci) {
    if on_bounded(sh, held.1) is Some(t) {
      add_boundary_point(cuts, t, held.1, held.0)
    }
  }
  without_end_cuts(sh, cuts)
}

///|
/// Every place where curve `ci` is cut, in the order they come along it.
fn trim_cuts(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
) -> Array[Boundary] raise Refused {
  let cuts = held_cuts(sk, ci, sh, cut_points(sk, ci, sh))
  sort_by_number(cuts, c => c.parameter)
  cuts
}

///|
/// The two boundaries around the pick in traversal order. A pick on a boundary selects the
/// following piece. A closed curve wraps and needs two distinct boundaries.
fn around(
  sorted : Array[Boundary],
  at : Double,
  closed : Bool,
) -> (Boundary?, Boundary?) {
  let mut next = 0
  while sorted.get(next) is Some(cut) && cut.parameter <= at {
    next += 1
  }
  let before = if next > 0 { sorted.get(next - 1) } else { None }
  let after = sorted.get(next)
  if !closed {
    return (before, after)
  }
  if sorted.length() < 2 {
    return (None, None)
  }
  (
    if before is None {
      sorted.last()
    } else {
      before
    },
    if after is None {
      sorted.get(0)
    } else {
      after
    },
  )
}

///|
/// The boundaries around the pick, in the order of their parameters.
fn cuts_around(
  sorted : Array[Boundary],
  at : Double,
  closed : Bool,
) -> Array[Boundary] {
  let (before, after) = around(sorted, at, closed)
  let out = []
  if before is Some(cut) {
    out.push(cut)
  }
  if after is Some(cut) {
    out.push(cut)
  }
  sort_by_number(out, c => c.parameter)
  out
}

///|
/// The piece of curve `ci` a trim at `at` takes away, as points along it, for the page to
/// show under the cursor: the part between the crossings either side of `at`, or the whole
/// curve where nothing crosses it. `None` where trim refuses.
pub fn trim_piece(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Array[@values.Vec2]? {
  guard sk.curves.get(ci) is Some(c) && !c.infinite else { return None }
  editable(sk, ci, "Trim", live=true) catch {
    _ => return None
  }
  guard @sketch.shape_of(sk, ci) is Some(sh) else { return None }
  let cuts = trim_cuts(sk, ci, sh) catch { _ => return None }
  let full = sh.is_full()
  let tq = sh.param(sh.project(at))
  let (t0, t1) = sh.range()
  let (before, after) = around(cuts, tq, full)
  let a = match before {
    Some(cut) => cut.parameter
    None => t0
  }
  let b = match after {
    Some(cut) => cut.parameter
    None => t1
  }
  let b = if full && b < a { b + TAU } else { b }
  let n = if sh is Line(..) { 1 } else { 64 }
  Some(
    Array::makei(n + 1, i => {
      sh.point(a + (b - a) * i.to_double() / n.to_double())
    }),
  )
}
