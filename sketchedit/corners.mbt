// Corners: which curves make one, the joins and splits before one is rounded or cut, and what
// is kept of it. Ported from `crates/engine/src/cmd/sketch_modify.rs` (`weld_corner` up to
// `corner_list`) and `merge_points` of `sketch.rs`.

///|
/// A corner to round or cut.
#derive(Eq, Debug)
pub(all) enum Corner {
  /// The point two curves meet at: a point's id, or an end of a curve such as `l1.end`.
  At(String)
  /// The two curves, by id. Two lines need not meet yet.
  Between(String, String)
}

///|
/// Within this two lines' ends touch: a solved sketch can leave an end that far off.
const END_TOL : Double = 1.0e-5

///|
/// How far past a line's end a fillet's tangent point may lie: ends this close join in a
/// profile.
const ENDPOINT_JOIN_TOL : Double = 1.0e-4

///|
/// The two curves of a corner given by its curves.
fn pair_of(sk : @sketch.Sketch, q : Corner) -> (Int32, Int32)? {
  guard q is Between(a, b) &&
    sk.curve_index(a) is Some(a) &&
    sk.curve_index(b) is Some(b) else {
    return None
  }
  Some((a, b))
}

///|
/// The curves a corner names, by id.
fn named_curves(sk : @sketch.Sketch, q : Corner) -> Array[Int32] {
  let out = []
  if q is Between(a, b) {
    for id in [a, b] {
      if sk.curve_index(id) is Some(c) {
        out.push(c)
      }
    }
  }
  out
}

///|
fn shares(ends : (Int32, Int32), p : Int32) -> Bool {
  ends.0 == p || ends.1 == p
}

///|
/// The end of `a` that is an end of `b` too.
fn shared_end(a : (Int32, Int32), b : (Int32, Int32)) -> Int32? {
  if shares(b, a.0) {
    Some(a.0)
  } else if shares(b, a.1) {
    Some(a.1)
  } else {
    None
  }
}

///|
fn line_ends(sk : @sketch.Sketch, l : Int32) -> (Int32, Int32)? {
  if kind_of(sk, l) is Some(Line(a~, b~)) {
    Some((a, b))
  } else {
    None
  }
}

///|
/// Whether line `l` is one of an ellipse's axes.
fn is_ellipse_axis(sk : @sketch.Sketch, l : Int32) -> Bool {
  // An axis is bisected by its ellipse's centre.
  let centres = []
  for k in sk.constraints {
    if k.kind is Midpoint(p~, l=m) && !k.driven && m == l {
      centres.push(p)
    }
  }
  if centres.is_empty() {
    return false
  }
  for e, curve in sk.curves {
    if curve.kind is Ellipse(c~, ..) &&
      centres.contains(c) &&
      sk.ellipse_axis_lines(e) is Some((major, minor)) {
      if major is Some((line, _)) && line == l {
        return true
      }
      if minor is Some((line, _, _)) && line == l {
        return true
      }
    }
  }
  false
}

///|
/// Whether a point has a place of its own: fixed, set by an expression or taken from the model.
fn has_place(sk : @sketch.Sketch, p : Int32) -> Bool {
  sk.points.get(p) is Some(q) &&
  (q.fixed || q.exprs is Some(_) || q.link is Some(_))
}

///|
fn refers_to(kind : @sketch.ConstraintKind, p : Int32) -> Bool {
  kind.indices().0.contains(p)
}

///|
/// Put point `to` in place of point `from` in every curve and constraint.
fn replace_point(sk : @sketch.Sketch, from : Int32, to : Int32) -> Unit {
  let map = x => if x == from { to } else { x }
  for c in sk.curves {
    c.kind = c.kind.map_points(map)
  }
  for k in sk.constraints {
    if k.kind.remap(x => Some(map(x)), x => Some(x)) is Some(kind) {
      k.kind = kind
    }
  }
}

///|
/// Whether something names point `idx` in a way joining it to another would break.
fn point_is_protected(sk : @sketch.Sketch, idx : Int32) -> Bool {
  guard sk.points.get(idx) is Some(pt) else { return true }
  if idx == 0 || has_place(sk, idx) {
    return true
  }
  // A group keeps its points by id, each tied to its axis.
  if sk.groups.any(g => g.points.any(x => x.0 == pt.id)) ||
    sk.curves.any(c => {
      c.kind.uses(idx) &&
      sk.groups.any(g => g.axis == c.id || g.curves.contains(c.id))
    }) {
    return true
  }
  if sk.parameters_read().contains(pt.id) {
    return true
  }
  for ci, c in sk.curves {
    if c.kind.uses(idx) &&
      (
        sk.is_linked_curve(ci) ||
        sk.is_freeform_offset_output(c.id) ||
        sk.offsets.any(o => o.outputs.contains(c.id))
      ) {
      return true
    }
  }
  sk.constraints.any(c => {
    match c.kind {
      Fix(p~) | Pierce(p~, ..) => p == idx
      PatternPoint(p~, q~, center~, ..) =>
        p == idx || q == idx || (center is Some(c) && c == idx)
      _ => false
    }
  })
}

///|
fn can_merge_points(
  sk : @sketch.Sketch,
  survive : Int32,
  remove : Int32,
) -> Bool {
  if survive == remove ||
    point_is_protected(sk, survive) ||
    point_is_protected(sk, remove) ||
    sk.curves.any(c => c.kind.uses(survive) && c.kind.uses(remove)) {
    return false
  }
  !sk.constraints.any(other => {
    !(other.kind is Coincident(..)) &&
    refers_to(other.kind, survive) &&
    refers_to(other.kind, remove)
  })
}

///|
/// Make point `remove` one with point `survive`: the point's index afterwards, or `None`
/// where the two have to stay apart.
fn merge_points(sk : @sketch.Sketch, survive : Int32, remove : Int32) -> Int32? {
  if !can_merge_points(sk, survive, remove) {
    return None
  }
  replace_point(sk, remove, survive)
  let seen = []
  keep_constraints(sk, k => {
    guard k.kind is Coincident(p~, q~) else { return true }
    let pair = if p <= q { (p, q) } else { (q, p) }
    if p == q || seen.contains(pair) {
      return false
    }
    seen.push(pair)
    true
  })
  sk.remove_points([remove])
  Some(if remove < survive { survive - 1 } else { survive })
}

///|
/// A corner drawn as two curves whose ends are separate points held together by a Coincident
/// constraint becomes one shared point, so it can be rounded or cut like a corner drawn
/// through one point. Only a partner held by nothing but that constraint is welded; anything
/// else is left as it is.
fn weld_corner(sk : @sketch.Sketch, corner : Corner) -> Unit {
  let mut found = None
  match corner {
    At(name) => found = sk.resolve_point(name)
    Between(_) => {
      guard pair_of(sk, corner) is Some((a, b)) &&
        ends_of(sk, a) is Some(ea) &&
        ends_of(sk, b) is Some(eb) &&
        shared_end(ea, eb) is None else {
        return
      }
      // The end of `a` held coincident with an end of `b`.
      for x in [ea.0, ea.1] {
        if sk.constraints.any(k => {
            k.kind is Coincident(p~, q~) &&
            ((p == x && shares(eb, q)) || (q == x && shares(eb, p)))
          }) {
          found = Some(x)
          break
        }
      }
    }
  }
  guard found is Some(at) else { return }
  let mut q = at
  // Each pass welds one partner; a pass removes a constraint, so this ends.
  for _ in 0..<sk.constraints.length() {
    let mut partner = None
    for k in sk.constraints {
      guard k.kind is Coincident(p=a, q=b) else { continue }
      let o = if a == q && b != q {
        b
      } else if b == q && a != q {
        a
      } else {
        continue
      }
      // What else holds the partner holds the corner instead: the two are one place. Not where
      // that would name the corner twice in one constraint.
      let twice = sk.constraints.any(other => {
        !(other.kind is Coincident(..)) &&
        refers_to(other.kind, o) &&
        refers_to(other.kind, q)
      })
      let mut linked = false
      for c, curve in sk.curves {
        if curve.kind.uses(o) && sk.is_linked_curve(c) {
          linked = true
        }
      }
      // A partner with a place of its own would lose it.
      let placed = sk.points.get(o) is Some(pt) &&
        (pt.fixed || pt.exprs is Some(_))
      if o != 0 && !twice && !linked && !placed {
        partner = Some(o)
        break
      }
    }
    guard partner is Some(o) else { return }
    replace_point(sk, o, q)
    // The coincidence, and any repeat of it, now joins the corner to itself.
    keep_constraints(sk, k => !(k.kind is Coincident(p=a, q=b) && a == b))
    sk.remove_points([o])
    if o < q {
      q -= 1
    }
  }
}

///|
/// The curves that are the sides of the corner at point `q`: the ones that end there, with an
/// ellipse's axis and a linked curve left out. A construction curve ending there too is not
/// one of the corner's sides: it keeps its end on the virtual sharp corner.
fn corner_sides(sk : @sketch.Sketch, q : Int32) -> Array[Int32] {
  let at = []
  for i, c in sk.curves {
    if c.kind.ends() is Some(ends) &&
      shares(ends, q) &&
      !sk.is_linked_curve(i) &&
      !is_ellipse_axis(sk, i) {
      at.push(i)
    }
  }
  profile_sides(sk, at)
}

///|
/// Two curves are the sides whatever they are; of more, the ones that are not construction.
fn profile_sides(sk : @sketch.Sketch, at : Array[Int32]) -> Array[Int32] {
  if at.length() == 2 {
    at
  } else {
    at.filter(i => sk.curves.get(i) is Some(c) && !c.construction)
  }
}

///|
/// Fillets and chamfers refuse a corner on an infinite line: it has no end there.
fn refuse_infinite_corner(
  sk : @sketch.Sketch,
  corner : Corner,
) -> Unit raise Refused {
  let sides = match corner {
    At(name) =>
      match sk.resolve_point(name) {
        Some(q) => corner_sides(sk, q)
        None => []
      }
    Between(_) => named_curves(sk, corner)
  }
  if sides.any(c => sk.curves.get(c) is Some(c) && c.infinite) {
    raise Refused(
      "an infinite line has no corner to round or cut: make it a normal line first",
    )
  }
}

///|
/// A corner that would change a member of a group is refused: a group keeps its shape. The
/// corner reaches every curve at its point or at a point held coincident with it.
fn refuse_group_corner(
  sk : @sketch.Sketch,
  corner : Corner,
) -> Unit raise Refused {
  if sk.groups.is_empty() {
    return
  }
  let roots = coincident_points(sk)
  let root = p => roots.get(p).unwrap_or(p)
  let named = named_curves(sk, corner)
  // The corner: the given point, else the end the two curves share, else all their ends.
  let at = []
  match corner {
    At(name) => if sk.resolve_point(name) is Some(p) { at.push(root(p)) }
    Between(_) => {
      let ends = i => {
        match named.get(i) {
          Some(c) =>
            match ends_of(sk, c) {
              Some((a, b)) => [root(a), root(b)]
              None => []
            }
          None => []
        }
      }
      let (a, b) = (ends(0), ends(1))
      let shared = a.filter(e => b.contains(e))
      at.append(if shared.is_empty() { [..a, ..b] } else { shared })
    }
  }
  for i, c in sk.curves {
    if named.contains(i) || c.kind.point_ids().any(q => at.contains(root(q))) {
      if sk.group_refusal(c.id) is Some(why) {
        raise Refused(why)
      }
    }
  }
}

///|
/// Fillets and chamfers refuse a corner of an offset's output that `release_corner_offsets`
/// could not release: the output's ends are recomputed from its source curves on every solve.
fn refuse_offset_corner(
  sk : @sketch.Sketch,
  corner : Corner,
) -> Unit raise Refused {
  let at = match corner {
    At(name) =>
      match sk.resolve_point(name) {
        Some(q) => {
          let out = []
          for i, c in sk.curves {
            if c.kind.uses(q) {
              out.push(i)
            }
          }
          out
        }
        None => []
      }
    Between(_) => named_curves(sk, corner)
  }
  for c in at {
    let id = curve_id(sk, c)
    if sk.offset_distance(id) is Some(_) {
      raise Refused(
        "`\{id}` is an offset, and its corners follow its source curves: round or cut the source corners before offsetting, or break the offset association first",
      )
    }
  }
}

///|
/// A fillet or chamfer at a corner of an offset's output releases the offset first: its curves
/// become ordinary lines and arcs that keep following their sources at the offset's distance.
/// Free-form offsets and chains with circles keep their association.
fn release_corner_offsets(
  sk : @sketch.Sketch,
  corners : Array[Corner],
) -> Array[String] raise Refused {
  let at = []
  for q in corners {
    match q {
      At(name) =>
        if sk.resolve_point(name) is Some(point) {
          for c in sk.curves {
            if c.kind.uses(point) {
              at.push(c.id)
            }
          }
        }
      Between(a, b) => {
        at.push(a)
        at.push(b)
      }
    }
  }
  let affected = []
  for i, o in sk.offsets {
    let whole = match o.topology {
      Some(t) => t.roles.length()
      None => o.outputs.length()
    }
    if o.sources.length() == whole &&
      o.outputs.any(id => at.contains(id)) &&
      o.outputs.all(id => is_line_or_arc(sk, id)) &&
      o.sources.all(s => is_line_or_arc(sk, s.0)) {
      affected.push(i)
    }
  }
  release_offsets(sk, affected)
}

///|
/// Whether a constraint sets the size of line `l` itself.
fn is_sized(sk : @sketch.Sketch, l : Int32) -> Bool {
  sk.constraints.any(k => {
    match k.kind {
      Length(l=x, ..) | Midpoint(l=x, ..) => x == l
      Equal(a~, b~) => a == l || b == l
      _ => false
    }
  })
}

///|
/// Two lines that share no end are brought to where they meet, so they make a corner to round
/// or cut. Each line's end nearer that point moves onto it: a line that stops short is
/// extended, and one that runs past the other is cut there, losing its shorter piece. Refused
/// when the lines are parallel or meet too far away, and when an end that would move is held by
/// anything else or its line has a size of its own.
fn meet_lines(sk : @sketch.Sketch, corner : Corner) -> Unit raise Refused {
  guard pair_of(sk, corner) is Some((la, lb)) &&
    la != lb &&
    line_ends(sk, la) is Some((a0, a1)) &&
    line_ends(sk, lb) is Some((b0, b1)) &&
    shared_end((a0, a1), (b0, b1)) is None else {
    return
  }
  guard (sk.point(a0), sk.point(a1), sk.point(b0), sk.point(b1))
    is (Some(p0), Some(p1), Some(q0), Some(q1)) else {
    return
  }
  let (da, db) = (p1 - p0, q1 - q0)
  let den = da.cross(db)
  if den.abs() <= 1.0e-9 * da.len() * db.len() {
    raise Refused("the lines are parallel")
  }
  // Where they meet, as a fraction along each line from its first end.
  let (t, u) = ((q0 - p0).cross(db) / den, (q0 - p0).cross(da) / den)
  let meet = p0 + da.scale(t)
  if !(meet.is_finite() && meet.len() < 1.0e7) {
    raise Refused("the lines meet too far away")
  }
  // The end on the shorter side of the meeting point moves (the nearer end, for a line that
  // stops short of it).
  let na = if t >= 0.5 { a1 } else { a0 }
  let nb = if u >= 0.5 { b1 } else { b0 }
  // An end already at the meeting point does not move, so what holds it does not matter.
  let at_meet = e => {
    sk.point(e) is Some(q) && q.dist(meet) <= 1.0e-9 * (1.0 + meet.len())
  }
  // A distance from end `e` of line `l` to a line held parallel to `l` places the whole line,
  // not the end: sliding the end along its line keeps that distance.
  let slides = (l : Int32, e : Int32, k : @sketch.ConstraintKind) => {
    guard k is PointLineDistance(p~, l=from, ..) && p == e && from != l else {
      return false
    }
    sk.constraints.any(c => {
      c.kind is Parallel(a~, b~) &&
      ((a == l && b == from) || (a == from && b == l))
    })
  }
  for pair in [(la, na), (lb, nb)] {
    let (l, e) = pair
    if at_meet(e) {
      continue
    }
    let id = curve_id(sk, l)
    let mut other = false
    for i, c in sk.curves {
      if i != l && c.kind.uses(e) {
        other = true
      }
    }
    let held = sk.constraints.any(k => {
      refers_to(k.kind, e) && !slides(l, e, k.kind)
    })
    if e == 0 || other || has_place(sk, e) || sk.is_linked_curve(l) || held {
      raise Refused(
        "`\{id}` doesn't reach the other line, and its end that would move there is held by other geometry",
      )
    }
    if is_sized(sk, l) {
      raise Refused(
        "`\{id}` doesn't reach the other line, and its length is held: extending or cutting it would change that",
      )
    }
  }
  // The distances that slide move to the line's end that stays.
  let moved = []
  for pair in [(la, na), (lb, nb)] {
    let (l, e) = pair
    if at_meet(e) {
      continue
    }
    guard line_ends(sk, l) is Some((x, y)) else { continue }
    let stays = if x == e { y } else { x }
    for k in sk.constraints {
      if slides(l, e, k.kind) {
        moved.push((k, stays))
      }
    }
  }
  for change in moved {
    let (k, stays) = change
    if k.kind is PointLineDistance(l~, value~, ..) {
      k.kind = PointLineDistance(p=stays, l~, value~)
    }
  }
  for e in [na, nb] {
    if sk.points.get(e) is Some(q) {
      q.pos = meet
    }
  }
  // One corner point: b's moved end becomes a's, and what held b's end holds the corner. The
  // sketch origin is never the one merged away.
  let (keep, gone) = if nb == 0 { (nb, na) } else { (na, nb) }
  guard sk.points.get(keep) is Some(kept) && sk.points.get(gone) is Some(left) else {
    return
  }
  // The merged-away end's placement must be one the kept end already has, or take on (the
  // origin takes on none). Nor may one end bring an expression placement and the other a link.
  let clash = (k_there : Bool, g_there : Bool, same : Bool) => {
    g_there && (keep == 0 || k_there) && !same
  }
  let (ke, ge) = (kept.exprs is Some(_), left.exprs is Some(_))
  let (kl, gl) = (kept.link is Some(_), left.link is Some(_))
  if clash(ke, ge, kept.exprs == left.exprs) ||
    clash(kl, gl, kept.link == left.link) ||
    (ke && !kl && !ge && gl) ||
    (ge && !gl && !ke && kl) {
    raise Refused(
      "the lines' ends at the corner are each placed by their own expressions or reference, and one corner point can't follow both",
    )
  }
  kept.fixed = kept.fixed || left.fixed
  if kept.exprs is None {
    kept.exprs = left.exprs
  }
  if kept.link is None {
    kept.link = left.link
  }
  // Only a constraint the move changed can now repeat another: such a repeat is said once.
  let changed = sk.constraints.map(k => refers_to(k.kind, gone))
  replace_point(sk, gone, keep)
  let all = sk.constraints.copy()
  let repeats = Array::makei(all.length(), i => {
    guard changed[i] else { return false }
    for j, o in all {
      if j != i &&
        all[i].kind == o.kind &&
        all[i].param == o.param &&
        (j < i || !changed[j]) {
        return true
      }
    }
    false
  })
  sk.constraints.clear()
  for i, k in all {
    if !repeats[i] {
      sk.constraints.push(k)
    }
  }
  sk.remove_points([gone])
}

///|
/// The ends of curve `c` if it is an editable line or arc that can be split or trimmed at a
/// corner.
fn editable_line_or_arc(sk : @sketch.Sketch, c : Int32) -> (Int32, Int32)? {
  guard sk.curves.get(c) is Some(curve) &&
    !curve.infinite &&
    !sk.is_linked_curve(c) &&
    !is_ellipse_axis(sk, c) &&
    sk.offset_distance(curve.id) is None else {
    return None
  }
  match curve.kind {
    Line(a~, b~) | Arc(a~, b~, ..) => Some((a, b))
    _ => None
  }
}

///|
/// Whether endpoint `e` of curve `ci` is attached to another curve or pinned in place.
fn end_attached(sk : @sketch.Sketch, ci : Int32, e : Int32) -> Bool {
  if e == 0 || has_place(sk, e) {
    return true
  }
  for i, c in sk.curves {
    if i != ci && c.kind.uses(e) {
      return true
    }
  }
  false
}

///|
/// Whether the side of `ci` past `t` that is not rounded is a free overhang that can be
/// discarded cleanly.
fn other_piece_is_free_overhang(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
  t : Double,
  keep_first : Bool,
) -> Bool {
  guard editable_line_or_arc(sk, ci) is Some((end0, end1)) else { return false }
  let other_end = if keep_first { end1 } else { end0 }
  if end_attached(sk, ci, other_end) ||
    sk.constraints.any(k => !k.driven && refers_to(k.kind, other_end)) {
    return false
  }
  let at_t = sh.point(t)
  for held in boundary_points(sk, ci) {
    let (_, pos) = held
    if pos.dist(at_t) <= BREAK_GAP {
      continue
    }
    if on_bounded(sh, pos) is Some(pt) && (pt < t) != keep_first {
      return false
    }
  }
  true
}

///|
/// Pick which side of `ci` (before `t`, or after it) forms the corner to round: an attached
/// side wins over a free overhang, otherwise the longer piece wins; `far_end` flips it.
fn choose_keep_first(
  sk : @sketch.Sketch,
  ci : Int32,
  sh : @sketch.Shape,
  t : Double,
  far_end : Bool,
) -> Bool {
  guard editable_line_or_arc(sk, ci) is Some((end0, end1)) else {
    return !far_end
  }
  let (t0, t1) = sh.range()
  let first = match (end_attached(sk, ci, end0), end_attached(sk, ci, end1)) {
    (true, false) => true
    (false, true) => false
    _ => t - t0 >= t1 - t
  }
  if far_end {
    !first
  } else {
    first
  }
}

///|
/// Split curve `ci` at interior parameter `t`, keeping the chosen side on `ci` (so it retains
/// its curve id and radius constraints) and ending it on `shared` (or on the new split point).
/// Discards the other piece when it is a free overhang; otherwise keeps it attached to the
/// corner. The corner point's index and the ids of constraints moved to a support line.
fn split_or_trim_at(
  sk : @sketch.Sketch,
  ci : Int32,
  t : Double,
  shared : Int32?,
  keep_first : Bool,
) -> (Int32, Array[String]) raise Refused {
  guard @sketch.shape_of(sk, ci) is Some(sh) else { raise Refused("curve") }
  let discard = other_piece_is_free_overhang(sk, ci, sh, t, keep_first)
  let line = is_line(sk, ci)
  // Preserve full-side `Equal` / `Midpoint` relations on a construction copy of the original
  // side before `release_extent` drops them, whenever both original endpoints stay.
  let moved = if line && !discard { keep_side_relations(sk, ci) } else { [] }
  loosen_along(sk, ci)
  release_extent(sk, ci)
  let tangencies = endpoint_tangencies(sk, ci)
  let (pieces, pts) = split_at(sk, ci, [t])
  guard pieces.get(1) is Some(second) && pts.get(0) is Some(mid) else {
    raise Refused("curve")
  }
  if !keep_first &&
    sk.curves.get(ci) is Some(ca) &&
    sk.curves.get(second) is Some(cb) {
    let kind = ca.kind
    ca.kind = cb.kind
    cb.kind = kind
  }
  rebind_endpoint_tangencies(sk, ci, pieces, tangencies)
  let corner = match shared {
    Some(q) => {
      for piece in pieces {
        swap_point(sk, piece, mid, q)
      }
      // `mid` is the newest point: removing it moves no other.
      sk.remove_points([mid])
      q
    }
    None => mid
  }
  let corner_id = point_id(sk, corner)
  if discard {
    rebind_attached_points(sk, ci, [ci])
    sk.remove_curves([second])
  } else {
    rebind_attached_points(sk, ci, pieces)
    if line {
      tie(sk, pieces)
    }
  }
  (sk.resolve_point(corner_id).unwrap_or(corner), moved)
}

///|
/// Bring a line or arc that ends on another line or arc's middle, or an arc crossing another
/// line or arc, to a shared corner point so it can be rounded. The two curve ids naming the
/// corner and the constraints moved to support geometry, when it split or trimmed a curve.
fn meet_touching_or_crossing(
  sk : @sketch.Sketch,
  corner : Corner,
  far_end : Bool,
) -> (Corner, Array[String])? raise Refused {
  let (id_a, id_b) = match corner {
    At(name) => return meet_at_point(sk, name, far_end)
    Between(a, b) => (a, b)
  }
  guard pair_of(sk, corner) is Some((ca, cb)) &&
    ca != cb &&
    editable_line_or_arc(sk, ca) is Some(ea) &&
    editable_line_or_arc(sk, cb) is Some(eb) &&
    shared_end(ea, eb) is None &&
    @sketch.shape_of(sk, ca) is Some(sa) &&
    @sketch.shape_of(sk, cb) is Some(sb) else {
    return None
  }
  let both_lines = is_line(sk, ca) && is_line(sk, cb)
  // Two lines touch where profiles say they do.
  let touch = if both_lines { END_TOL } else { BREAK_GAP }
  // Case 0: an end of each line within `touch` of the other are one corner.
  if both_lines {
    let mut near : (Int32, Int32, Double)? = None
    for a in [ea.0, ea.1] {
      for b in [eb.0, eb.1] {
        if sk.point(a) is Some(p) && sk.point(b) is Some(q) {
          let d = p.dist(q)
          if d <= touch &&
            (match near {
              Some((_, _, least)) => d < least
              None => true
            }) {
            near = Some((a, b, d))
          }
        }
      }
    }
    if near is Some((a, b, _)) &&
      (merge_points(sk, b, a) is Some(_) || merge_points(sk, a, b) is Some(_)) {
      return None
    }
  }
  // Case 1: an end of one curve lies on the interior of the other. Near enough within `touch`,
  // but kept clear of the other curve's ends by `BREAK_GAP`.
  let end_on = (ends : (Int32, Int32), target : @sketch.Shape) => {
    for e in [ends.0, ends.1] {
      if sk.point(e) is Some(q) &&
        target.dist(q) <= touch &&
        target.param_on(target.project(q), BREAK_GAP) is Some(t) {
        return Some((e, t))
      }
    }
    None
  }
  let junction = match end_on(ea, sb) {
    Some((q, t)) => Some((cb, sb, q, t))
    None =>
      match end_on(eb, sa) {
        Some((q, t)) => Some((ca, sa, q, t))
        None => None
      }
  }
  if junction is Some((bar, sh, q, t)) {
    let keep_first = choose_keep_first(sk, bar, sh, t, far_end)
    // For two lines with a free overhang `meet_lines` is in charge.
    if both_lines && other_piece_is_free_overhang(sk, bar, sh, t, keep_first) {
      return None
    }
    let (_, moved) = split_or_trim_at(sk, bar, t, Some(q), keep_first)
    return Some((corner, moved))
  }
  // Case 2: an arc crossing another line or arc in both curves' interiors.
  if both_lines {
    return None
  }
  let hits : Array[(@values.Vec2, Double, Double)] = []
  for x in @sketch.intersections_within(sa, sb, TOL * 10.0) {
    if sa.param_on(x, BREAK_GAP) is Some(ta) &&
      sb.param_on(x, BREAK_GAP) is Some(tb) &&
      !hits.any(h => h.0.dist(x) <= BREAK_GAP) {
      hits.push((x, ta, tb))
    }
  }
  let pick = if far_end && hits.length() > 1 {
    hits.get(1)
  } else {
    hits.get(0)
  }
  guard pick is Some((_, ta, tb)) else { return None }
  let keep_a = choose_keep_first(sk, ca, sa, ta, false)
  let keep_b = choose_keep_first(sk, cb, sb, tb, false)
  let (q, moved) = split_or_trim_at(sk, ca, ta, None, keep_a)
  guard sk.curve_index(id_b) is Some(cb) else { raise Refused("curve") }
  let (_, moved_b) = split_or_trim_at(sk, cb, tb, Some(q), keep_b)
  Some((Between(id_a, id_b), [..moved, ..moved_b]))
}

///|
/// The same for a corner given by its point: the one curve that ends there, and the one it
/// ends on.
fn meet_at_point(
  sk : @sketch.Sketch,
  name : String,
  far_end : Bool,
) -> (Corner, Array[String])? raise Refused {
  guard sk.resolve_point(name) is Some(q) &&
    sk.point(q) is Some(at) &&
    corner_sides(sk, q) is [stem] &&
    editable_line_or_arc(sk, stem) is Some(_) else {
    return None
  }
  let mut hits = []
  for c in 0..<sk.curves.length() {
    if c != stem &&
      editable_line_or_arc(sk, c) is Some(_) &&
      @sketch.shape_of(sk, c) is Some(sh) &&
      sh.param_on(at, BREAK_GAP) is Some(t) {
      hits.push((c, sh, t))
    }
  }
  if hits.length() > 1 {
    let solid = hits.filter(h => {
      sk.curves.get(h.0) is Some(c) && !c.construction
    })
    if !solid.is_empty() {
      hits = solid
    }
  }
  if hits.length() > 1 {
    let pinned = hits.filter(h => {
      sk.constraints.any(k => {
        !k.driven && k.kind is PointOnCurve(p~, c~) && p == q && c == h.0
      })
    })
    if !pinned.is_empty() {
      hits = pinned
    }
  }
  guard hits is [(bar, sh, t)] else { return None }
  let (stem_id, bar_id) = (curve_id(sk, stem), curve_id(sk, bar))
  if sk.group_refusal(bar_id) is Some(why) {
    raise Refused(why)
  }
  let keep_first = choose_keep_first(sk, bar, sh, t, far_end)
  let (_, moved) = split_or_trim_at(sk, bar, t, Some(q), keep_first)
  Some((Between(stem_id, bar_id), moved))
}

///|
/// What a curve is called in a message about a corner's sides.
fn kind_name(c : @sketch.Curve) -> String {
  match c.kind {
    Line(..) => "a line"
    Arc(..) => "an arc"
    Circle(..) => "a circle"
    Ellipse(..) => "an ellipse"
    Conic(..) => "a conic"
    Spline(periodic=true, ..) => "a closed spline"
    Spline(control=true, ..) => "a control point spline"
    Spline(..) => "a fit point spline"
  }
}

///|
/// What is done to a corner, for its messages.
priv enum Doing {
  Round
  Cut
}

///|
fn takes_side(sk : @sketch.Sketch, c : Int32) -> Bool {
  kind_of(sk, c) is Some(Line(..) | Arc(..))
}

///|
/// The refusal of a corner whose side `c` is of a kind the command does not round or cut. (The
/// original takes conics and open splines too.)
fn wrong_side(sk : @sketch.Sketch, c : Int32, doing : Doing) -> Refused {
  let (what, id) = match sk.curves.get(c) {
    Some(c) => (kind_name(c), c.id)
    None => ("no curve", "?")
  }
  let word = match doing {
    Round => "fillets"
    Cut => "chamfers"
  }
  Refused("\{word} work on lines and arcs here: `\{id}` is \{what}")
}

///|
/// The refusal of corner point `q` where the lines alone make no corner. It names the first
/// curve at the corner of a kind the command does not take; otherwise the corner joins too many
/// or too few curves.
fn not_two_lines(sk : @sketch.Sketch, q : Int32, doing : Doing) -> Refused {
  let pq = sk.point(q)
  let reaches = (i : Int32) => {
    guard sk.curves.get(i) is Some(c) else { return false }
    match c.kind.ends() {
      Some(ends) => shares(ends, q)
      None =>
        c.kind.uses(q) &&
        pq is Some(pq) &&
        sk
        .exact_pieces(i)
        .any(s => {
          s.point_at(s.closest_param(pq)).dist(pq) <= 1.0e-9 * (1.0 + pq.len())
        })
    }
  }
  let at = []
  let linked = []
  for i in 0..<sk.curves.length() {
    if !is_ellipse_axis(sk, i) && reaches(i) {
      if sk.is_linked_curve(i) {
        linked.push(i)
      } else {
        at.push(i)
      }
    }
  }
  let counted = profile_sides(sk, at)
  let named = (list : Array[Int32]) => {
    list.map(i => "`\{curve_id(sk, i)}`").join(", ")
  }
  let mut left_out = ""
  if !linked.is_empty() {
    let be = if linked.length() > 1 { "are" } else { "is" }
    left_out += "; \{named(linked)} \{be} projected from the model and not counted (use Break Link first)"
  }
  let construction = at.filter(i => !counted.contains(i))
  if !construction.is_empty() {
    left_out += "; construction \{named(construction)} not counted when more than two curves meet here"
  }
  for i in counted {
    if !takes_side(sk, i) {
      return wrong_side(sk, i, doing)
    }
  }
  let what = if counted.all(i => is_line(sk, i)) { "lines" } else { "curves" }
  Refused(
    "the corner must join exactly two \{what} (or give the two \{what} as `a` and `b`)\{left_out}",
  )
}

///|
/// A corner of two lines: line a, line b, the corner point, the far ends of a and of b.
priv struct LineCorner {
  la : Int32
  lb : Int32
  c : Int32
  fa : Int32
  fb : Int32
}

///|
fn line_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  doing : Doing,
) -> LineCorner raise Refused {
  let (la, lb) = match corner {
    At(name) => {
      guard sk.resolve_point(name) is Some(q) else {
        raise Refused("unknown point `\{name}`")
      }
      match corner_sides(sk, q).filter(i => is_line(sk, i)) {
        [a, b] => (a, b)
        _ => raise not_two_lines(sk, q, doing)
      }
    }
    Between(a, b) => {
      guard sk.curve_index(a) is Some(a) else {
        raise Refused("there is no curve `\{a}`")
      }
      guard sk.curve_index(b) is Some(b) else {
        raise Refused("there is no curve `\{b}`")
      }
      if is_ellipse_axis(sk, a) || is_ellipse_axis(sk, b) {
        raise Refused("an ellipse's axis is not a side of a corner")
      }
      for c in [a, b] {
        if !takes_side(sk, c) {
          raise wrong_side(sk, c, doing)
        }
      }
      (a, b)
    }
  }
  guard line_ends(sk, la) is Some(ea) && line_ends(sk, lb) is Some(eb) else {
    raise Refused("the curves must share a corner point")
  }
  guard shared_end(ea, eb) is Some(c) else {
    raise Refused("the lines must share a corner point")
  }
  {
    la,
    lb,
    c,
    fa: if ea.0 == c {
      ea.1
    } else {
      ea.0
    },
    fb: if eb.0 == c {
      eb.1
    } else {
      eb.0
    },
  }
}

///|
/// Equal lengths and midpoints describe the original side, not its shortened tangent segment.
/// Keep that side as construction geometry sharing the original corner points. The ids of the
/// constraints moved to it.
fn keep_side_relations(
  sk : @sketch.Sketch,
  line : Int32,
) -> Array[String] raise Refused {
  let affected = (k : @sketch.ConstraintKind) => {
    match k {
      Equal(a~, b~) => a == line || b == line
      Midpoint(l~, ..) => l == line
      _ => false
    }
  }
  guard sk.constraints.any(k => affected(k.kind)) &&
    line_ends(sk, line) is Some((a, b)) else {
    return []
  }
  let support = support_line(sk, a, b)
  let moved = []
  for k in sk.constraints {
    if !affected(k.kind) {
      continue
    }
    let on = x => if x == line { support } else { x }
    match k.kind {
      Equal(a~, b~) => k.kind = Equal(a=on(a), b=on(b))
      Midpoint(p~, ..) => k.kind = Midpoint(p~, l=support)
      _ => ()
    }
    moved.push(k.id)
  }
  moved
}

///|
/// A new construction line between two points.
fn support_line(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
) -> Int32 raise Refused {
  let support = asked(() => sk.add_line_pts(a, b))
  if sk.curves.get(support) is Some(c) {
    c.construction = true
  }
  support
}

///|
/// What became of a rounded or cut corner's point: kept as a virtual sharp corner (its id),
/// and the constraints and dimensions that now measure to it.
priv struct CornerKept {
  virtual_corner : String?
  moved : Array[String]
  /// The lines a fillet's radius used up, each with the construction line in its place.
  used_up : Array[(String, String?)]
  /// The constraints that went with them.
  dropped : Array[String]
}

///|
fn CornerKept::none() -> CornerKept {
  { virtual_corner: None, moved: [], used_up: [], dropped: [], }
}

///|
/// Keep corner point `c` of curves `ca`, `cb` (whose corner ends were just moved to `na`,
/// `nb`) when anything measures to it or places it. It stays as a virtual sharp corner, held on
/// both curves' extensions, and the line lengths become distances from the far end to it, so
/// the part keeps its size. `retain` also keeps an unmeasured corner for new chamfer
/// dimensions. Otherwise `None`: the caller removes the point.
fn keep_corner(
  sk : @sketch.Sketch,
  c : Int32,
  sides : Array[(Int32, Int32)],
  retain : Bool,
) -> CornerKept? raise Refused {
  let used = sk.curves.any(x => x.kind.uses(c))
  let moved = []
  for k in sk.constraints {
    if refers_to(k.kind, c) {
      moved.push(k.id)
    }
  }
  for k in sk.constraints {
    guard k.kind is Length(l~, value~) else { continue }
    for side in sides {
      if side.0 == l && line_ends(sk, l) is Some((a, b)) {
        // Same direction as the line, so the dimension keeps its side and text place.
        k.kind = if a == side.1 {
          Distance(p=c, q=b, value~)
        } else {
          Distance(p=a, q=c, value~)
        }
        moved.push(k.id)
        break
      }
    }
  }
  let positioned = sk.points.get(c) is Some(pt) &&
    (pt.fixed || pt.exprs is Some(_))
  if !retain && moved.is_empty() && !used && c != 0 && !positioned {
    return None
  }
  for side in sides {
    let kind : @sketch.ConstraintKind = PointOnCurve(p=c, c=side.0)
    if !sk.constraints.any(x => x.kind == kind) {
      put_c(sk, kind)
    }
  }
  // A point of its own now: `l1.end` names the line's new end, not the virtual corner.
  let virtual_corner = if used || c == 0 {
    None
  } else {
    let id = asked(() => sk.fresh("corner"))
    if sk.points.get(c) is Some(pt) {
      sk.points[c] = { ..pt, id, }
    }
    Some(id)
  }
  Some({ virtual_corner, moved, used_up: [], dropped: [], })
}

///|
/// Points at distances `da` along a and `db` along b from the corner; lines shortened to them.
/// The two new points and what became of the corner.
fn cut_corner(
  sk : @sketch.Sketch,
  corner : LineCorner,
  da : Double,
  db : Double,
  retain : Bool,
) -> (Int32, Int32, CornerKept) raise Refused {
  let { la, lb, c, fa, fb, } = corner
  let (pc, pa, pb) = (at_point(sk, c), at_point(sk, fa), at_point(sk, fb))
  if !(da > 1.0e-9 &&
    db > 1.0e-9 &&
    da < pc.dist(pa) - 1.0e-9 &&
    db < pc.dist(pb) - 1.0e-9) {
    raise Refused("too large for these lines")
  }
  guard (pa - pc).normalized() is Some(u) && (pb - pc).normalized() is Some(v) else {
    raise Refused("degenerate line")
  }
  let ta = new_point(sk, pc + u.scale(da))
  let tb = new_point(sk, pc + v.scale(db))
  let moved = keep_side_relations(sk, la)
  moved.append(keep_side_relations(sk, lb))
  swap_point(sk, la, c, ta)
  swap_point(sk, lb, c, tb)
  match keep_corner(sk, c, [(la, ta), (lb, tb)], retain) {
    Some(kept) => {
      kept.moved.append(moved)
      (ta, tb, kept)
    }
    None => {
      sk.remove_points([c])
      // The new points come after the corner's.
      (ta - 1, tb - 1, CornerKept::none())
    }
  }
}

///|
/// The point a corner entry names: the point itself, or the shared end of the two lines.
fn corner_point(sk : @sketch.Sketch, corner : Corner) -> Int32? {
  match corner {
    At(name) => sk.resolve_point(name)
    Between(_) => {
      guard pair_of(sk, corner) is Some((a, b)) &&
        line_ends(sk, a) is Some(a) &&
        line_ends(sk, b) is Some(b) else {
        return None
      }
      shared_end(a, b)
    }
  }
}

///|
/// The two ordinary lines that meet at the corner `twin` symmetric to `corner`, in the order
/// that mirrors its sides: the side the mirror of `la` runs along comes first. `None` when the
/// counterpart is not a corner two ordinary lines make.
fn twin_sides(
  sk : @sketch.Sketch,
  corner : LineCorner,
  twin : Int32,
  axis : Int32,
) -> Corner? {
  let lines = []
  for i, c in sk.curves {
    if c.kind is Line(a~, b~) &&
      shares((a, b), twin) &&
      !sk.is_linked_curve(i) &&
      !is_ellipse_axis(sk, i) {
      lines.push(i)
    }
  }
  guard profile_sides(sk, lines) is [a, b] else { return None }
  // The corners the command refuses when they are named.
  let ordinary = l => {
    sk.curves.get(l) is Some(c) &&
    !c.infinite &&
    sk.offset_distance(c.id) is None
  }
  if !ordinary(a) ||
    !ordinary(b) ||
    sk.curves.any(c => c.infinite && c.kind.uses(twin)) {
    return None
  }
  let far = (l, at) => {
    match line_ends(sk, l) {
      Some((a, b)) => sk.point(if a == at { b } else { a })
      None => None
    }
  }
  // A point reflected about the symmetry line, as the Mirror tool reflects it.
  let mirrored = (p : @values.Vec2) => {
    guard @sketch.shape_of(sk, axis) is Some(Line(a~, b~)) &&
      (b - a).normalized() is Some(u) else {
      return None
    }
    let foot = a + u.scale((p - a).dot(u))
    Some(foot.scale(2.0) - p)
  }
  let mut order = (a, b)
  if (
      far(corner.la, corner.c),
      far(corner.lb, corner.c),
      far(a, twin),
      far(b, twin),
    )
    is (Some(pa), Some(pb), Some(fa), Some(fb)) &&
    mirrored(pa) is Some(ma) &&
    mirrored(pb) is Some(mb) &&
    ma.dist(fa) + mb.dist(fb) > ma.dist(fb) + mb.dist(fa) {
    order = (b, a)
  }
  Some(Between(curve_id(sk, order.0), curve_id(sk, order.1)))
}

///|
/// The corners a fillet or chamfer works on, and the corners symmetric to them: a corner tied
/// to another by a Symmetry constraint is cut with its counterpart, so the mirrored part of a
/// sketch keeps the shape the other side has.
fn symmetric_corners(
  sk : @sketch.Sketch,
  corners : Array[Corner],
  doing : Doing,
) -> Array[Corner] {
  let out = corners.copy()
  let named = []
  for q in corners {
    if corner_point(sk, q) is Some(p) {
      named.push(p)
    }
  }
  // Newly found corners may themselves have mirrored copies.
  let mut next = 0
  while out.get(next) is Some(q) {
    next += 1
    guard corner_point(sk, q) is Some(c) else { continue }
    let lines = line_corner(sk, q, doing) catch { _ => continue }
    for k in sk.constraints {
      guard k.kind is Symmetric(p=a, q=b, l~) && a != b else { continue }
      let twin = if a == c { b } else if b == c { a } else { continue }
      if !named.contains(twin) && twin_sides(sk, lines, twin, l) is Some(other) {
        named.push(twin)
        out.push(other)
      }
    }
  }
  out
}
