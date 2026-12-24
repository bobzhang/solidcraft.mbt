// The surface through a network of curves: `network_surface`, `build` and the ring helpers of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs. By other means here: no cancelling.

///|
/// The surface through the curves `u` and those across them `v` (none: a surface through the
/// curves in turn), and which curves its sides are.
///
/// Curves of the two directions cross within `tol.cross`; the surface runs through its curves
/// within `tol.fit`. Closed curves of one direction are rings: the surface is closed round
/// them. A condition on a first or last curve makes the surface go on from the face beside it.
pub fn network_surface(
  u : Array[NetworkCurve],
  v : Array[NetworkCurve],
  tol : Tolerances,
) -> (NetSurface, Sides) raise NetworkError {
  surface_within(u, v, tol, FOLD_EXTRA_CELLS)
}

///|
fn surface_within(
  u : Array[NetworkCurve],
  v : Array[NetworkCurve],
  tol : Tolerances,
  extra : Int32,
) -> (NetSurface, Sides) raise NetworkError {
  build(u, v, tol, extra) catch {
    e =>
      match fit_failed(e, None) {
        Stop::Refused(r) => raise NoSurface(r)
        Stop::Failed(why) => raise Fault(why)
        _ => raise Fault("an error of another kind")
      }
  }
}

///|
/// The network as its curves are placed: where they cross, the common parameters, the orders of
/// the conditions at the ends, and the points whole sides shrink to.
priv struct Network {
  x : Array[Array[Crossing]]
  ubar : Array[Double]
  vbar : Array[Double]
  size : Double
  end_order : (Int32, Int32)
  end_order_v : (Int32, Int32)
  both : Bool
  meet : (@values.Vec3?, @values.Vec3?)
  closed : Bool
}

///|
/// The larger way the crossings run: up, down, or neither.
fn direction(xs : Array[Double]) -> Bool? {
  let gap = 1.0e-9
  let mut up = true
  let mut down = true
  for i in 1..<xs.length() {
    let d = xs[i] - xs[i - 1]
    up = up && d > gap
    down = down && -d > gap
  }
  if up {
    Some(true)
  } else if down {
    Some(false)
  } else {
    None
  }
}

///|
fn first_closed(ts : Array[Track]) -> CurveId? {
  for t in ts {
    if t.closed {
      return Some(t.id)
    }
  }
  None
}

///|
fn conditioned(ts : Array[Track]) -> Bool {
  ts.any(t => t.condition is Some(_))
}

///|
fn first_curve(ts : Array[Track]) -> Int32 {
  ts.search_by(t => !t.point).unwrap_or(0)
}

///|
/// How far apart the corners of the box round every curve are.
fn network_size(us : Array[Track], vs : Array[Track]) -> Double {
  let mut lo = nought
  let mut hi = nought
  let mut any = false
  for ts in [us, vs] {
    for t in ts {
      for p in t.pts {
        if any {
          lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
          hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
        } else {
          lo = p
          hi = p
          any = true
        }
      }
    }
  }
  lo.dist(hi)
}

///|
fn[T] reorder(items : Array[T], order : Array[Int32]) -> Array[T] {
  order.map(k => items[k])
}

///|
/// The point all of `ends` are at, within `tol`.
fn common_end(ends : Array[@values.Vec3], tol : Double) -> @values.Vec3? {
  guard ends.get(0) is Some(first) else { return None }
  if ends.iter().all(p => p.dist(first) <= tol) {
    Some(first)
  } else {
    None
  }
}

///|
fn build(
  u : Array[NetworkCurve],
  v : Array[NetworkCurve],
  tol : Tolerances,
  extra : Int32,
) -> (NetSurface, Sides) raise {
  if !(tol.cross > 0.0 &&
    tol.cross.is_finite() &&
    tol.fit > 0.0 &&
    tol.fit.is_finite()) {
    raise internal("the tolerances must be positive")
  }
  if u.length() > MAX_NETWORK_CURVES || v.length() > MAX_NETWORK_CURVES {
    refuse(TooManyCurves)
  }
  let mut us = u.mapi((index, c) => Track::new({ family: U, index, }, c))
  let mut vs = v.mapi((index, c) => Track::new({ family: V, index, }, c))
  for ts in [us, vs] {
    for t in ts {
      if !t.point {
        t.closed = t.pts.get(0) is Some(a) &&
          t.pts.last() is Some(b) &&
          a.dist(b) <= tol.cross
      }
    }
  }
  match (first_closed(us), first_closed(vs)) {
    (Some(u), Some(v)) => refuse(ClosedBothWays(u~, v~))
    (None, Some(_)) => {
      let t = us
      us = vs
      vs = t
    }
    _ => ()
  }
  let closed = first_closed(us) is Some(_)
  if closed {
    if first_closed(us) is Some(ring) &&
      us.search_by(t => !t.closed && !t.point) is Some(i) {
      refuse(ClosedAndOpen(closed=ring, open=us[i].id))
    }
    if us.search_by(t => t.condition is Some(_)) is Some(i) {
      refuse(ClosedConditioned(curve=us[i].id))
    }
    if vs.search_by(t => t.condition is Some(_)) is Some(i) {
      refuse(ConditionInside(curve=vs[i].id))
    }
  }
  let both = conditioned(us) && conditioned(vs)
  if both {
    if us.length() < 2 || vs.length() < 2 {
      refuse(ConditionsBothWays)
    }
    if [us, vs].any(ts => ts.any(t => t.continuity() == G2)) {
      refuse(CurvatureBothWays)
    }
  }
  if !closed &&
    (
      (conditioned(vs) && !both) ||
      (us.length() < 2 && vs.length() >= 2 && !conditioned(us))
    ) {
    let t = us
    us = vs
    vs = t
  }
  let size = network_size(us, vs)
  match (us.length(), vs.length()) {
    (0, _) | (1, 0) => refuse(TooFewCurves)
    (1, _) => if !conditioned(us) { refuse(OneCurve) }
    _ => ()
  }
  let nu = us.length()
  let nv = vs.length()
  let points = (ts : Array[Track]) => {
    let mut n = 0
    for t in ts {
      if t.point {
        n = n + 1
      }
    }
    n
  }
  match (points(us), points(vs)) {
    (0, 0) => ()
    (1, 0) => if !(nu >= 2 && nv != 1) { refuse(PointMisplaced) }
    (0, 1) => if !(nv >= 2 && nu >= 2) { refuse(PointMisplaced) }
    _ => refuse(PointMisplaced)
  }
  let mut x : Array[Array[Crossing]] = us.map(a => {
    vs.map(b => {
      let c = closest(a, b, tol.cross)
      if a.point {
        { ..c, at: a.at(0.0), }
      } else if b.point {
        { ..c, at: b.at(0.0), }
      } else {
        c
      }
    })
  })
  if closed {
    seams(us, x, nv)
  }
  if nv >= 1 && nu >= 2 {
    let j0 = first_curve(vs)
    let rows = x
    let order = stable_sort(Array::makei(nu, i => i), (a, b) => {
      total_cmp(rows[a][j0].r, rows[b][j0].r)
    })
    us = reorder(us, order)
    x = reorder(x, order)
    for j, vj in vs {
      if vj.point {
        continue
      }
      match direction(x.map(row => row[j].r)) {
        Some(true) => ()
        Some(false) => {
          vj.flipped = !vj.flipped
          for row in x {
            row[j] = { ..row[j], r: 1.0 - row[j].r, }
          }
        }
        None => refuse(OutOfOrder(curve=vj.id))
      }
    }
  } else if nv >= 1 {
    let row = x[0]
    for j, vj in vs {
      if row[j].r > 0.5 {
        vj.flipped = !vj.flipped
        row[j] = { ..row[j], r: 1.0 - row[j].r, }
      }
    }
  }
  if nv >= 2 {
    let i0 = first_curve(us)
    let first = x[i0]
    let order = stable_sort(Array::makei(nv, j => j), (a, b) => {
      total_cmp(first[a].s, first[b].s)
    })
    vs = reorder(vs, order)
    x = x.map(row => reorder(row, order))
    for i, ui in us {
      if ui.point {
        continue
      }
      let row = x[i]
      if closed {
        if nv >= 3 {
          match direction(row.iter().drop(1).map(c => c.s).to_array()) {
            Some(true) => ()
            Some(false) => flip_ring(ui, row)
            None => refuse(OutOfOrder(curve=ui.id))
          }
        }
        continue
      }
      match direction(row.map(c => c.s)) {
        Some(true) => ()
        Some(false) => {
          ui.flipped = !ui.flipped
          for j, c in row {
            row[j] = { ..c, s: 1.0 - c.s, }
          }
        }
        None => refuse(OutOfOrder(curve=ui.id))
      }
    }
  }
  if closed && nv < 3 {
    ring_directions(us, x)
  } else if nv < 2 {
    for i in 1..<nu {
      let prev = us[i - 1]
      let this = us[i]
      if this.point || prev.point {
        continue
      }
      let ps = prev.at(0.0)
      let pe = prev.at(1.0)
      let s = this.at(0.0)
      let e = this.at(1.0)
      if s.dist(ps) + e.dist(pe) > s.dist(pe) + e.dist(ps) {
        this.flipped = !this.flipped
        for j, c in x[i] {
          x[i][j] = { ..c, s: 1.0 - c.s, }
        }
      }
    }
  }
  // Sides shrunk to a point where every curve of a surface with nothing across ends at one.
  let mut meet : (@values.Vec3?, @values.Vec3?) = (None, None)
  if nv == 0 && !closed {
    let side = (e : Double) => {
      let ends = us.map(t => t.at(e))
      if common_end(ends, tol.cross) is Some(first) {
        return if ends.length() >= 2 { Some(first) } else { None }
      }
      for i in 1..<ends.length() {
        if ends[i - 1].dist(ends[i]) <= tol.cross {
          refuse(MeetAtEnd(a=us[i - 1].id, b=us[i].id))
        }
      }
      None
    }
    let first = side(0.0)
    meet = (first, side(1.0))
  }
  for ts in [us, vs] {
    for i, t in ts {
      if t.point && i != 0 && i + 1 != ts.length() {
        refuse(PointInside(curve=t.id))
      }
    }
  }
  let inner_condition = (ts : Array[Track]) => {
    for i, t in ts {
      if t.condition is Some(_) && i != 0 && i + 1 != ts.length() {
        refuse(ConditionInside(curve=t.id))
      }
    }
  }
  let orders = (ts : Array[Track]) => {
    let of = (t : Track?) => {
      match t {
        Some(t) => t.continuity().order()
        None => 0
      }
    }
    (of(ts.get(0)), if ts.length() >= 2 { of(ts.last()) } else { 0 })
  }
  inner_condition(us)
  let end_order = orders(us)
  inner_condition(vs)
  let end_order_v = orders(vs)
  let rows = []
  for i, t in us {
    if !t.point {
      rows.push(x[i].map(c => c.s))
    }
  }
  let v_ids = vs.map(t => t.id)
  let ubar = if closed && nv >= 1 {
    let round = network_params(rows.map(r => [..r, 1.0]), nv + 1, v_ids)
    let _ = round.pop()
    round
  } else {
    network_params(rows, nv, v_ids)
  }
  let vbar = if nv == 0 {
    chord_params(us)
  } else if nu >= 2 {
    let cols = []
    for j, t in vs {
      if !t.point {
        cols.push(x.map(row => row[j].r))
      }
    }
    network_params(cols, nu, us.map(t => t.id))
  } else {
    for j, vj in vs {
      if x[0][j].r * vj.length > tol.cross {
        refuse(MustStartOn(v=vj.id, u=us[0].id))
      }
    }
    [0.0]
  }
  if !closed && nu >= 2 && nv >= 1 && points(us) == 0 && points(vs) == 0 {
    let side = (e : Double, kept : @values.Vec3?) => {
      if ubar.contains(e) {
        kept
      } else {
        common_end(us.map(t => t.at(e)), tol.cross)
      }
    }
    let first = side(0.0, meet.0)
    meet = (first, side(1.0, meet.1))
  }
  for i, row in x {
    for j, c in row {
      let s = if us[i].point { ubar.get(j).unwrap_or(c.s) } else { c.s }
      let r = if vs[j].point { vbar.get(i).unwrap_or(c.r) } else { c.r }
      row[j] = { ..c, s, r, }
    }
  }
  guard us.get(0) is Some(a) && us.last() is Some(b) else {
    refuse(TooFewCurves)
  }
  let inside = !closed && ubar is [x] && x > 0.0 && x < 1.0
  let v_ends = if vs.get(0) is Some(c) && vs.last() is Some(d) && !inside {
    Some((c.id, if closed { c.id } else { d.id }))
  } else {
    None
  }
  let sides : Sides = { closed, u_ends: (a.id, b.id), v_ends, }
  let network : Network = {
    x,
    ubar,
    vbar,
    size,
    end_order,
    end_order_v,
    both,
    meet,
    closed,
  }
  let made = construct(us, vs, network, tol)
  let n = made.net.length()
  if closed && n > 0 {
    made.net[n - 1] = made.net[0].copy()
  }
  if !made.checks.is_empty() {
    check_folds(made, () => at_strength_one(us, vs, network, tol), extra)
  }
  (surface_of(made), sides)
}

///|
/// The same network with every strength 1.
fn at_strength_one(
  us : Array[Track],
  vs : Array[Track],
  network : Network,
  tol : Tolerances,
) -> Made raise {
  let all = [..us, ..vs]
  let given = all.map(t => t.strength)
  for t in all {
    t.strength = 1.0
  }
  defer (for i, t in all {
    t.strength = given[i]
  })
  construct(us, vs, network, tol)
}

///|
/// Starts each ring where the first curve across crosses it, or nearest the ring before it.
fn seams(
  us : Array[Track],
  x : Array[Array[Crossing]],
  nv : Int32,
) -> Unit raise {
  if nv >= 1 {
    for i, t in us {
      if t.point {
        continue
      }
      let row = x[i]
      let off = row[0].s
      t.offset = off
      for j, c in row {
        row[j] = { ..c, s: if j == 0 { 0.0 } else { wrap1(c.s - off) }, }
      }
    }
    return
  }
  let mut prev : @values.Vec3? = None
  for t in us {
    if t.point {
      continue
    }
    if prev is Some(p) {
      t.offset = nearest_on_ring(t, p)
    }
    prev = Some(t.at(0.0))
  }
}

///|
fn nearest_on_ring(t : Track, p : @values.Vec3) -> Double raise {
  let pts = t.polyline()
  let k = least_index(pts.length(), i => pts[i].dist(p)).unwrap_or(0)
  let mut cell = 0.0
  for i in 1..<t.s.length() {
    cell = fmax(cell, t.s[i] - t.s[i - 1])
  }
  let mid = t.sample_s(k)
  let mut lo = mid - cell
  let mut hi = mid + cell
  let g = 0.5 * (5.0.sqrt() - 1.0)
  for _ in 0..<80 {
    let a = hi - g * (hi - lo)
    let b = lo + g * (hi - lo)
    if t.at(a).dist(p) < t.at(b).dist(p) {
      hi = b
    } else {
      lo = a
    }
  }
  wrap1(0.5 * (lo + hi))
}

///|
fn flip_ring(t : Track, row : Array[Crossing]) -> Unit {
  t.flipped = !t.flipped
  for j in 1..<row.length() {
    row[j] = { ..row[j], s: 1.0 - row[j].s, }
  }
}

///|
/// Turns each ring the way the one before it runs.
fn ring_directions(us : Array[Track], x : Array[Array[Crossing]]) -> Unit raise {
  let mut prev : Track? = None
  for i, t in us {
    if t.point {
      continue
    }
    if prev is Some(before) {
      let mut same = 0.0
      let mut other = 0.0
      for k in 0..<32 {
        let s = k.to_double() / 32.0
        let q = before.at(s)
        same = same + t.at(s).dist(q)
        other = other + t.at(1.0 - s).dist(q)
      }
      if other < same {
        flip_ring(t, x[i])
      }
    }
    prev = Some(t)
  }
}

///|
fn surface_of(made : Made) -> NetSurface raise {
  let nu = made.su.count()
  let nv = made.sv.count()
  if made.net.length() != nu || made.net.any(c => c.length() != nv) {
    raise internal("a control net of the wrong size")
  }
  {
    u_degree: made.su.degree(),
    v_degree: made.sv.degree(),
    u_knots: made.su.knots().to_owned(),
    v_knots: made.sv.knots().to_owned(),
    points: made.net,
  }
}
