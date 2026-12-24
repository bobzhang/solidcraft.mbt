// Splitting a curve, and what the sketch holds on it afterwards: `pin`, `split_at`, `tie`,
// `release_extent`, `rebind_*`, `hold_cut` of `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// Constrain a new end point onto the curve that cut there.
fn pin(sk : @sketch.Sketch, p : Int32, cutter : Int32) -> Unit raise Refused {
  let at = at_point(sk, p)
  // An end point of the cutter there: coincident with it; otherwise on the curve.
  if ends_of(sk, cutter) is Some((a, b)) {
    for e in [a, b] {
      if sk.point(e) is Some(q) && q.dist(at) < TOL * 10.0 {
        if e != p {
          put_c(sk, Coincident(p~, q=e))
          drop_implied_point_on_curve(sk, p, e)
        }
        return
      }
    }
  }
  put_c(sk, PointOnCurve(p~, c=cutter))
}

///|
/// Points `p` and `q` were just made coincident: a Point On Curve holding either one on a
/// curve the other ends is implied by that and goes.
fn drop_implied_point_on_curve(
  sk : @sketch.Sketch,
  p : Int32,
  q : Int32,
) -> Unit {
  let ends_with = (c : Int32, x : Int32) => {
    ends_of(sk, c) is Some((a, b)) && (a == x || b == x)
  }
  keep_constraints(sk, k => {
    !(k.kind is PointOnCurve(p=x, c~) &&
    ((x == p && ends_with(c, q)) || (x == q && ends_with(c, p))))
  })
}

///|
/// Split curve `ci` at interior parameters `ts` (sorted). The pieces in parameter order (the
/// first keeps the original index) and the new points.
fn split_at(
  sk : @sketch.Sketch,
  ci : Int32,
  ts : Array[Double],
) -> (Array[Int32], Array[Int32]) raise Refused {
  guard @sketch.shape_of(sk, ci) is Some(sh) && sk.curves.get(ci) is Some(cu) else {
    raise Refused("not supported yet for ellipses, splines and conics")
  }
  let pts = []
  for t in ts {
    pts.push(new_point(sk, sh.point(t)))
  }
  let pieces = [ci]
  let push = (kind : @sketch.CurveKind, prefix) => {
    let id = asked(() => sk.fresh(prefix))
    sk.curves.push({
      ..@sketch.Curve::of(id, kind),
      construction: cu.construction,
      cut_from: cu.cut_from,
    })
    pieces.push(sk.curves.length() - 1)
  }
  match cu.kind {
    Line(a~, b~) => {
      let chain = [a, ..pts, b]
      cu.kind = Line(a~, b=chain[1])
      for i in 2..<chain.length() {
        push(Line(a=chain[i - 1], b=chain[i]), "l")
      }
    }
    Arc(c~, a~, b~) => {
      let chain = [a, ..pts, b]
      cu.kind = Arc(c~, a~, b=chain[1])
      for i in 2..<chain.length() {
        push(Arc(c~, a=chain[i - 1], b=chain[i]), "a")
      }
    }
    Circle(c~, ..) => {
      guard pts is [first, _, ..] else {
        raise Refused("a circle needs two points to split at")
      }
      // An arc has no radius of its own for a pattern relation to follow.
      sk.release_pattern_radius(ci)
      let chain = [..pts, first]
      cu.kind = Arc(c~, a=chain[0], b=chain[1])
      cu.reversed = false
      for i in 2..<chain.length() {
        push(Arc(c~, a=chain[i - 1], b=chain[i]), "a")
      }
    }
    _ => raise Refused("not supported yet for ellipses, splines and conics")
  }
  // Every piece cut from a projected curve is tied to its source here, whichever command
  // split it, so none is left behind when the model moves.
  for p in pieces {
    tie_to_source(sk, p)
  }
  (pieces, pts)
}

///|
/// Points placed at a share of curve `ci`'s length stay on what is left of it, free to
/// slide: a trim or a break changes the length they share.
fn loosen_along(sk : @sketch.Sketch, ci : Int32) -> Unit {
  for k in sk.constraints {
    if k.kind is PointAlong(p~, c~, ..) && c == ci {
      k.kind = PointOnCurve(p~, c~)
    }
  }
}

///|
/// The curve a piece was cut from, where it is still in the sketch.
fn source_of(sk : @sketch.Sketch, ci : Int32) -> Int32? {
  match sk.curves.get(ci) {
    Some({ cut_from: Some(id), .. }) => sk.curve_index(id)
    _ => None
  }
}

///|
/// Keep the pieces of a split tied together: lines collinear, arcs on one circle. Pieces cut
/// from one projected curve are each tied to that source instead.
fn tie(sk : @sketch.Sketch, pieces : Array[Int32]) -> Unit raise Refused {
  for p in pieces {
    tie_to_source(sk, p)
  }
  for i in 1..<pieces.length() {
    let (a, b) = (pieces[i - 1], pieces[i])
    if source_of(sk, a) is Some(s) && source_of(sk, b) is Some(t) && s == t {
      continue
    }
    put_c(sk, if is_line(sk, a) { Collinear(a~, b~) } else { Equal(a~, b~) })
  }
}

///|
/// Tie piece `ci` to the hidden source it was cut from, if it names one and is not tied yet:
/// a line collinear with it, an arc or circle of its radius.
fn tie_to_source(sk : @sketch.Sketch, ci : Int32) -> Unit raise Refused {
  guard source_of(sk, ci) is Some(src) && src != ci else { return }
  // Only the tie of the piece's kind counts: Equal between lines is an equal length.
  let line = is_line(sk, ci)
  let both = (a, b) => (a == ci && b == src) || (a == src && b == ci)
  let tied = sk.constraints.any(k => {
    match k.kind {
      Collinear(a~, b~) if line => both(a, b)
      Equal(a~, b~) if !line => both(a, b)
      _ => false
    }
  })
  if !tied {
    put_c(sk, if line { Collinear(a=ci, b=src) } else { Equal(a=ci, b=src) })
  }
}

///|
/// Dimensions and relations that measure the whole of curve `ci` would stay on the piece
/// that keeps its id after a trim and stretch that piece back to the old size. A length
/// becomes the distance between the curve's old ends (it goes with an end the trim removes);
/// an equal length, an arc's length and sweep go; a midpoint stays on the curve.
fn release_extent(sk : @sketch.Sketch, ci : Int32) -> Unit {
  let ends = match kind_of(sk, ci) {
    Some(Line(a~, b~)) => Some((a, b))
    _ => None
  }
  keep_constraints(sk, k => {
    match k.kind {
      Length(l~, value~) if l == ci =>
        match ends {
          Some((p, q)) => {
            k.kind = Distance(p~, q~, value~)
            true
          }
          None => false
        }
      Equal(a~, b~) if ends is Some(_) && (a == ci || b == ci) => false
      Midpoint(p~, l~) if l == ci => {
        k.kind = PointOnCurve(p~, c=ci)
        true
      }
      ArcLength(c~, ..) | ArcSweep(c~, ..) if c == ci => false
      _ => true
    }
  })
}

///|
/// Keep each attached point on the piece that contains it. A piece that now uses the point
/// as its endpoint already supplies the attachment through that shared endpoint.
fn rebind_attached_points(
  sk : @sketch.Sketch,
  ci : Int32,
  keep : Array[Int32],
) -> Unit {
  let pieces = []
  for i in keep {
    if @sketch.shape_of(sk, i) is Some(sh) && ends_of(sk, i) is Some(ends) {
      pieces.push((i, sh, ends))
    }
  }
  keep_constraints(sk, k => {
    guard k.kind is PointOnCurve(p~, c~) && c == ci && !k.driven else {
      return true
    }
    if pieces.any(x => p == x.2.0 || p == x.2.1) {
      return false
    }
    if sk.point(p) is Some(at) {
      for piece in pieces {
        if on_bounded(piece.1, at) is Some(_) {
          k.kind = PointOnCurve(p~, c=piece.0)
          break
        }
      }
    }
    true
  })
}

///|
/// Tangencies tied to one of the curve's ends, through a shared point or Coincident
/// constraints: recorded by constraint id before splitting, since keeping the curve id alone
/// would leave an end tangent on the wrong piece.
fn endpoint_tangencies(
  sk : @sketch.Sketch,
  ci : Int32,
) -> Array[(String, Int32)] {
  guard ends_of(sk, ci) is Some((start, end)) else { return [] }
  let groups = coincident_points(sk)
  let root = p => groups.get(p).unwrap_or(p)
  let out = []
  for k in sk.constraints {
    guard k.kind is Tangent(a~, b~) else { continue }
    let other = if a == ci { b } else if b == ci { a } else { continue }
    guard ends_of(sk, other) is Some((a, b)) else { continue }
    let joined = p => root(p) == root(a) || root(p) == root(b)
    match (joined(start), joined(end)) {
      (true, false) => out.push((k.id, start))
      (false, true) => out.push((k.id, end))
      _ => ()
    }
  }
  out
}

///|
/// Follow the original endpoints after the pieces have exchanged geometry to keep the
/// original curve id. A tangent on the removed piece goes with it in `remove_curves`.
fn rebind_endpoint_tangencies(
  sk : @sketch.Sketch,
  ci : Int32,
  pieces : Array[Int32],
  tangencies : Array[(String, Int32)],
) -> Unit {
  for tangency in tangencies {
    let (constraint, point) = tangency
    let mut owner = None
    for i in pieces {
      if ends_of(sk, i) is Some((a, b)) && (a == point || b == point) {
        owner = Some(i)
        break
      }
    }
    guard owner is Some(owner) else { continue }
    for k in sk.constraints {
      if k.id == constraint && k.kind is Tangent(a~, b~) {
        if a == ci {
          k.kind = Tangent(a=owner, b~)
        } else if b == ci {
          k.kind = Tangent(a~, b=owner)
        }
        break
      }
    }
  }
}

///|
/// Whether the sketch already holds point `m` at the middle of line `l`, though no
/// constraint says so: adding that Midpoint takes away no degree of freedom.
fn middle_implied(sk : @sketch.Sketch, m : Int32, l : Int32) -> Bool {
  let with_it = sk.copy()
  put_c(with_it, Midpoint(p=m, l~)) catch {
    _ => return false
  }
  dof_now(with_it) == dof_now(sk)
}

///|
/// Points held at the middle of line `ci`: `release_extent` drops that hold, so a cut there
/// remembers them (a center rectangle's centre on its first diagonal).
fn held_midpoints(sk : @sketch.Sketch, ci : Int32) -> Array[Int32] {
  let out = []
  for k in sk.constraints {
    if k.kind is Midpoint(p~, l~) && l == ci {
      out.push(p)
    }
  }
  out
}

///|
/// A point a Midpoint constraint holds at `at`, on a line `on` accepts.
fn held_middle(
  sk : @sketch.Sketch,
  at : @values.Vec2,
  on : (Int32) -> Bool,
) -> Int32? {
  for k in sk.constraints {
    if k.kind is Midpoint(p~, l~) &&
      on(l) &&
      sk.point(p) is Some(q) &&
      q.dist(at) < TOL * 10.0 {
      return Some(p)
    }
  }
  None
}

///|
/// A line other than `ci` that holds a point at `at` at its middle.
fn middle_holder(sk : @sketch.Sketch, at : @values.Vec2, ci : Int32) -> Int32? {
  for k in sk.constraints {
    if k.kind is Midpoint(p~, l~) &&
      l != ci &&
      sk.point(p) is Some(q) &&
      q.dist(at) < TOL * 10.0 {
      return Some(l)
    }
  }
  None
}

///|
/// Hold the new point `pi` that a cut was made at. A cut on a point already held there ends
/// the pieces on that point instead, with no second point: the point to put in place of
/// `pi`. `midpoints` are the points held at the cut line's middle before `release_extent`,
/// and `before` the sketch as it was then.
fn hold_cut(
  sk : @sketch.Sketch,
  before : @sketch.Sketch?,
  midpoints : Array[Int32],
  pi : Int32,
  boundary : Boundary,
) -> Int32? raise Refused {
  guard boundary.cutter is Some(cutter) else { return boundary.point }
  let cutter_end = p => {
    ends_of(sk, cutter) is Some((a, b)) && (p == a || p == b)
  }
  // A cutter endpoint already supplies a Coincident via `pin`. Keep the two endpoints
  // independently addressable, as for any other endpoint crossing.
  if boundary.point is Some(p) && !midpoints.contains(p) && !cutter_end(p) {
    let there = sk.constraints.any(k => {
      !k.driven && k.kind == PointOnCurve(p~, c=cutter)
    })
    if !there {
      pin(sk, p, cutter)
    }
    return Some(p)
  }
  guard sk.point(pi) is Some(at) else { return None }
  // The cutter's middle, held there, is taken as its ends are (`pin`).
  if held_middle(sk, at, l => l == cutter) is Some(m) {
    return Some(m)
  }
  let mut mine = None
  for m in midpoints {
    if sk.point(m) is Some(q) && q.dist(at) < TOL * 10.0 {
      mine = Some(m)
      break
    }
  }
  guard mine is Some(m) else {
    pin(sk, pi, cutter)
    return None
  }
  // The cut line's middle: it moves to the cutter's middle when the sketch makes it that too
  // (a center rectangle's diagonals bisect each other), else it stays on the cutter.
  let at_middle = match kind_of(sk, cutter) {
    Some(Line(a~, b~)) =>
      (sk.point(a), sk.point(b)) is (Some(a), Some(b)) &&
      (a + b).scale(0.5).dist(at) < TOL * 10.0
    _ => false
  }
  let implied = at_middle &&
    before is Some(was) &&
    middle_implied(was, m, cutter)
  if implied {
    put_c(sk, Midpoint(p=m, l=cutter))
  } else {
    pin(sk, m, cutter)
  }
  Some(m)
}
