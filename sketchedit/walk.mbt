// The chain of curves an offset follows, from `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// Two ends this near make one corner of a chain (mm).
const ENDPOINT_JOIN : Double = 1.0e-4

///|
/// How many leading sets of picks a chain tries to close with.
const CLOSING_TRIES : Int32 = 64

///|
/// The grid cell of `EndIndex`: ten times `ENDPOINT_JOIN`.
const END_CELL : Double = 10.0 * ENDPOINT_JOIN

///|
/// How far from the origin an end goes in the grid of `EndIndex`.
const END_GRID_REACH : Double = 1.0e9

///|
fn finite(p : @values.Vec2) -> Bool {
  !(p.x.is_nan() || p.x.is_inf() || p.y.is_nan() || p.y.is_inf())
}

///|
/// The ends of a pool's curves, to find the ones that may meet a corner without testing the
/// whole pool at every step. It only picks candidates, in the pool's order.
priv struct EndIndex {
  /// Places in the pool by the joint of an end.
  by_joint : Map[Int32, Array[Int32]]
  /// By the grid cell of an end within reach.
  by_cell : Map[(Int64, Int64), Array[Int32]]
  /// With an end out of reach.
  far : Array[Int32]
  len : Int32
}

///|
/// The grid cell of an end; `None` out of reach.
fn end_cell(p : @values.Vec2) -> (Int64, Int64)? {
  if p.x.abs() <= END_GRID_REACH && p.y.abs() <= END_GRID_REACH {
    Some(
      ((p.x / END_CELL).floor().to_int64(), (p.y / END_CELL).floor().to_int64()),
    )
  } else {
    None
  }
}

///|
fn[K : Eq + Hash] put(
  map : Map[K, Array[Int32]],
  key : K,
  value : Int32,
) -> Unit {
  match map.get(key) {
    Some(list) => list.push(value)
    None => map[key] = [value]
  }
}

///|
fn EndIndex::new(
  sk : @sketch.Sketch,
  pool : Array[Int32],
  ends : (Int32) -> (Int32, Int32)?,
) -> EndIndex {
  let index = {
    by_joint: Map([]),
    by_cell: Map([]),
    far: [],
    len: pool.length(),
  }
  for i, c in pool {
    guard ends(c) is Some((a, b)) else { continue }
    for end in [a, b] {
      put(index.by_joint, end, i)
      if sk.point(end) is Some(p) && finite(p) {
        match end_cell(p) {
          Some(cell) => put(index.by_cell, cell, i)
          None => index.far.push(i)
        }
      }
    }
  }
  index
}

///|
/// The places in the pool that may meet a corner, in order.
fn EndIndex::candidates(
  self : EndIndex,
  joint : Int32,
  at : @values.Vec2?,
) -> Array[Int32] {
  let found = self.by_joint.get(joint).unwrap_or([]).copy()
  if at is Some(p) && finite(p) {
    guard end_cell(p) is Some((x, y)) else {
      return Array::makei(self.len, i => i)
    }
    for dx in -1..<=1 {
      for dy in -1..<=1 {
        if self.by_cell.get((x + dx.to_int64(), y + dy.to_int64()))
          is Some(list) {
          found.append(list)
        }
      }
    }
    found.append(self.far)
  }
  found.sort()
  found.dedup()
  found
}

///|
/// A walked chain: its curves in order, each with whether it is walked forwards; whether it
/// closes; and the picks it leaves alone.
priv struct Walk {
  order : Array[(Int32, Bool)]
  closed : Bool
  strays : Array[Int32]
}

///|
/// Follow the curves connected end to end from `start` through `pool`, both ways. A corner
/// where more than two curves meet stops the chain unless exactly one of the others was picked.
/// Once the picks close a shape, a pick that only meets it at a corner is a stray: left alone.
fn walk_chain(
  sk : @sketch.Sketch,
  start : Int32,
  pool : Array[Int32],
  picks : Array[Int32],
) -> Walk {
  // Ends joined by a coincident constraint are one joint, as a shared point is.
  let groups = coincident_points(sk)
  let root = (i : Int32) => groups.get(i).unwrap_or(i)
  let endpoints = sk.curves.map(c => {
    c.kind.ends().map(e => (root(e.0), root(e.1)))
  })
  let ends = (c : Int32) => endpoints.get(c).unwrap_or(None)
  guard ends(start) is Some((s0, s1)) else {
    return { order: [(start, true)], closed: true, strays: [], }
  }
  let same = (a : Int32, b : Int32) => {
    a == b ||
    (match (sk.point(a), sk.point(b)) {
      (Some(p), Some(q)) => finite(p) && finite(q) && p.dist(q) <= ENDPOINT_JOIN
      _ => false
    })
  }
  let meets = (c : Int32, at : Int32) => {
    ends(c) is Some((a, b)) && (same(a, at) || same(b, at))
  }
  let index = EndIndex::new(sk, pool, ends)
  let near = (at : Int32) => {
    index.candidates(at, sk.point(at)).filter_map(i => pool.get(i))
  }
  fn walk(picked : ArrayView[Int32]) -> (Array[(Int32, Bool)], Bool) {
    let next = (from : Int32, at : Int32, used : Array[Int32]) => {
      let others = near(at).filter(c => c != from && meets(c, at))
      let chosen = match others {
        [only] => only
        _ =>
          match others.filter(c => picked.contains(c)) {
            [only] => only
            _ => return None
          }
      }
      if used.contains(chosen) {
        None
      } else {
        Some(chosen)
      }
    }
    let fwd = [(start, true)]
    let used = [start]
    let mut cur = start
    let mut at = s1
    while next(cur, at, used) is Some(n) {
      guard ends(n) is Some((a, b)) else { break }
      let forward = same(a, at)
      fwd.push((n, forward))
      used.push(n)
      cur = n
      at = if forward { b } else { a }
      if used.length() > 10_000 {
        break
      }
    }
    if fwd.length() > 1 && same(at, s0) {
      return (fwd, true)
    }
    // Then backwards from the start. Coming round to the corner where the forward walk stopped
    // closes the chain.
    let stopped = at
    cur = start
    at = s0
    let back = []
    while next(cur, at, used) is Some(n) {
      guard ends(n) is Some((a, b)) else { break }
      let forward = same(b, at)
      back.push((n, forward))
      used.push(n)
      cur = n
      at = if forward { a } else { b }
      if used.length() > 10_000 {
        break
      }
    }
    let joined = !back.is_empty() && same(at, stopped)
    back.rev_in_place()
    back.append(fwd)
    (back, joined)
  }

  // Fewer picks go first: all of them together can close another shape than the first ones did.
  // Picks decide only where more than two curves meet.
  let branch = (c : Int32) => {
    ends(c) is Some((a, b)) &&
    [a, b].any(at => near(at).filter(o => meets(o, at)).length() > 2)
  }
  let mut found = None
  let mut tries = 0
  for k in 1..<=picks.length() {
    if tries >= CLOSING_TRIES {
      break
    }
    if k == 1 || branch(picks[k - 1]) {
      tries += 1
      let w = walk(picks[:k])
      if w.1 {
        found = Some(w)
        break
      }
    }
  }
  let (order, closed) = found.unwrap_or_else(() => walk(picks))
  let strays = []
  if closed {
    let corners = []
    for c in order {
      if ends(c.0) is Some((a, b)) {
        corners.push(a)
        corners.push(b)
      }
    }
    let in_pool = Set(pool)
    for p in picks {
      if in_pool.contains(p) &&
        !order.any(c => c.0 == p) &&
        corners.any(at => meets(p, at)) {
        strays.push(p)
      }
    }
  }
  { order, closed, strays, }
}

///|
/// The curves a chain from `first` may walk: every eligible curve of its kind (drawn or
/// construction) when the chain follows, else only the picks.
fn offset_pool(
  sk : @sketch.Sketch,
  first : Int32,
  picks : Array[Int32],
  eligible : Set[String],
  use_chain : Bool,
) -> Array[Int32] {
  if !use_chain {
    return picks.copy()
  }
  let construction = sk.curves.get(first) is Some({ construction: true, .. })
  let out = []
  for i, c in sk.curves {
    if eligible.contains(c.id) && c.construction == construction {
      out.push(i)
    }
  }
  out
}

///|
/// Whether an offset would leave the curve `id` out if it were picked next, after `picks`: the
/// picks close a shape, and the curve only meets that shape at a corner.
pub fn offset_leaves_out(
  sk : @sketch.Sketch,
  picks : Array[String],
  id : String,
  chain~ : Bool = true,
) -> Bool {
  guard sk.curve_index(id) is Some(next) else { return false }
  let pending = picks.filter_map(id => sk.curve_index(id))
  if pending.contains(next) {
    return false
  }
  pending.push(next)
  let eligible = Set(sk.curves.map(c => c.id))
  while pending is [first, ..] && first != next && pending.contains(next) {
    let pool = offset_pool(sk, first, pending, eligible, chain)
    let { order, strays, .. } = walk_chain(sk, first, pool, pending)
    if strays.contains(next) {
      return true
    }
    pending.retain(c => {
      c != first && !strays.contains(c) && !order.any(o => o.0 == c)
    })
  }
  false
}

///|
/// A line or an arc of a chain as the chain walks it; an arc turns round `c` anticlockwise when
/// `ccw`.
priv enum Walked {
  Straight(from~ : @values.Vec2, to~ : @values.Vec2)
  Bent(c~ : @values.Vec2, from~ : @values.Vec2, to~ : @values.Vec2, ccw~ : Bool)
}

///|
fn Walked::of(sk : @sketch.Sketch, curve : Int32, forward : Bool) -> Walked? {
  match kind_of(sk, curve) {
    Some(Line(a~, b~)) => {
      guard sk.point(a) is Some(a) && sk.point(b) is Some(b) else {
        return None
      }
      if forward {
        Some(Straight(from=a, to=b))
      } else {
        Some(Straight(from=b, to=a))
      }
    }
    Some(Arc(c~, a~, b~)) => {
      guard sk.point(c) is Some(c) &&
        sk.point(a) is Some(a) &&
        sk.point(b) is Some(b) else {
        return None
      }
      if forward {
        Some(Bent(c~, from=a, to=b, ccw=true))
      } else {
        Some(Bent(c~, from=b, to=a, ccw=false))
      }
    }
    _ => None
  }
}

///|
fn Walked::ends(self : Walked) -> (@values.Vec2, @values.Vec2) {
  match self {
    Straight(from~, to~) | Bent(from~, to~, ..) => (from, to)
  }
}

///|
/// An arc's centre, radius, and its anticlockwise start and sweep.
fn Walked::circle(
  self : Walked,
) -> (@values.Vec2, Double, @values.Vec2, Double)? {
  guard self is Bent(c~, from~, to~, ccw~) else { return None }
  let (a, b) = if ccw { (from, to) } else { (to, from) }
  Some(
    (c, (a - c).len(), a, rem_euclid((b - c).angle() - (a - c).angle(), TAU)),
  )
}

///|
/// The point of the piece nearest `q`, and the way the chain runs there.
fn Walked::nearest(
  self : Walked,
  q : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  match self {
    Straight(from~, to~) => {
      let along = to - from
      let t = if along.len2() > 0.0 {
        clamp01((q - from).dot(along) / along.len2())
      } else {
        0.0
      }
      (from + along.scale(t), along)
    }
    Bent(c~, from~, to~, ccw~) => {
      let (centre, r, a, sweep) = self.circle().unwrap_or((c, 0.0, from, 0.0))
      let w = q - centre
      let on_span = w.len2() > 0.0 &&
        rem_euclid(w.angle() - (a - centre).angle(), TAU) <= sweep
      let p = if on_span {
        centre + w.scale(r / w.len())
      } else if q.dist(from) <= q.dist(to) {
        from
      } else {
        to
      }
      // Anticlockwise the way on is the radius turned a quarter left.
      let radial = p - centre
      let tangent = @values.vec2(-radial.y, radial.x)
      (p, if ccw { tangent } else { tangent.scale(-1.0) })
    }
  }
}

///|
fn clamp01(t : Double) -> Double {
  if t < 0.0 {
    0.0
  } else if t > 1.0 {
    1.0
  } else {
    t
  }
}

///|
/// Whether `q` is on the left of a chain of lines and arcs, as it is walked; `None` when the
/// chain has another kind of curve. For a closed chain the side is inside or outside the loop, by
/// its winding number round `q`, or outside by its signed area; for an open one it is the side of
/// the piece nearest to `q`.
fn chain_side(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
  closed : Bool,
  q : @values.Vec2,
) -> Bool? {
  let pieces = []
  for x in order {
    guard Walked::of(sk, x.0, x.1) is Some(piece) else { return None }
    pieces.push(piece)
  }
  if !closed {
    let mut best = @double.infinity
    let mut left = None
    for piece in pieces {
      let (p, along) = piece.nearest(q)
      let d = q.dist(p)
      if d < best {
        best = d
        left = Some(along.cross(q - p) >= 0.0)
      }
    }
    return left
  }
  // The winding number counts the loop's crossings of the ray from `q` toward +x, up +1 and
  // down -1, each on a stretch that only rises or only falls, its lower end counted and its upper
  // end not. The gaps between pieces' ends are stretches too.
  let mut winding = 0
  let mut area2 = 0.0
  let cross_line = (p0 : @values.Vec2, p1 : @values.Vec2) => {
    let turn = (p1 - p0).cross(q - p0)
    if p0.y <= q.y && q.y < p1.y && turn > 0.0 {
      1
    } else if p1.y <= q.y && q.y < p0.y && turn < 0.0 {
      -1
    } else {
      0
    }
  }
  for k, piece in pieces {
    let (from, to) = piece.ends()
    let next = pieces[(k + 1) % pieces.length()].ends().0
    area2 += from.cross(to) + to.cross(next)
    winding += cross_line(to, next)
    match (piece, piece.circle()) {
      (Straight(..), _) => winding += cross_line(from, to)
      (Bent(ccw~, ..), Some((c, r, a, sweep))) => {
        let way = if ccw { 1.0 } else { -1.0 }
        // The region between the arc and its chord, its own way round.
        area2 += way * r * r * (sweep - @det.sin(sweep))
        // Split at the top and bottom of the circle, where it stops rising or falling.
        let start = (a - c).angle()
        let cuts = [(start, a)]
        let half_pi = PI / 2.0
        let mut turn = ((start - half_pi) / PI).floor() + 1.0
        while half_pi + turn * PI < start + sweep {
          let t = half_pi + turn * PI
          cuts.push((t, c + @values.vec2(r * @det.cos(t), r * @det.sin(t))))
          turn += 1.0
        }
        cuts.push((start + sweep, if ccw { to } else { from }))
        for i in 1..<cuts.length() {
          let ((t0, p0), (t1, p1)) = (cuts[i - 1], cuts[i])
          let (lo, hi) = if p0.y <= p1.y { (p0.y, p1.y) } else { (p1.y, p0.y) }
          if lo > q.y || q.y >= hi {
            continue
          }
          // Right or left half of the circle, by the stretch's middle.
          let half = if @det.cos((t0 + t1) * 0.5) >= 0.0 { 1.0 } else { -1.0 }
          let x = c.x +
            half * fmax(r * r - (q.y - c.y) * (q.y - c.y), 0.0).sqrt()
          if x > q.x {
            // Rising anticlockwise, walked the arc's own way.
            winding += if (p1.y > p0.y) == ccw { 1 } else { -1 }
          }
        }
      }
      _ => ()
    }
  }
  Some(if winding != 0 { winding > 0 } else { area2 < 0.0 })
}

///|
/// How near a line's end has to lie to the curve it is constrained onto before that curve's
/// direction there decides which way the line offsets.
const SPUR_NEAR : Double = 1.0

///|
/// The direction `curve` is walked at the point of it nearest `at`, and how far `at` is from
/// that point.
fn walk_dir_near(
  sk : @sketch.Sketch,
  curve : Int32,
  forward : Bool,
  at : @values.Vec2,
) -> (@values.Vec2, Double)? {
  let mut pieces = sk.exact_pieces(curve)
  if !forward {
    pieces = pieces.map(p => p.reversed())
    pieces.rev_in_place()
  }
  let mut best : (@values.Vec2, Double)? = None
  for piece in pieces {
    let t = piece.closest_param(at)
    let d = piece.point_at(t).dist(at)
    if d.is_nan() || d.is_inf() || (best is Some((_, bd)) && d >= bd) {
      continue
    }
    let dir = piece.derivative(t)
    let length = dir.len()
    if length.is_nan() || length.is_inf() || length <= 1.0e-9 {
      continue
    }
    best = Some((dir, d))
  }
  best
}

///|
/// Whether `host` is walked forwards in the chain an offset builds for it from `selection`.
fn host_chain_forward(
  sk : @sketch.Sketch,
  host : Int32,
  selection : Array[Int32],
  eligible : Set[String],
  use_chain : Bool,
) -> Bool? {
  let pending = selection.copy()
  while pending is [first, ..] {
    let pool = offset_pool(sk, first, pending, eligible, use_chain)
    let { order, strays, .. } = walk_chain(sk, first, pool, pending)
    for x in order {
      if x.0 == host {
        return Some(x.1)
      }
    }
    pending.retain(c => {
      c != first && !strays.contains(c) && !order.any(o => o.0 == c)
    })
  }
  None
}

///|
/// The signed distance for one group. A line that ends on another selected curve, held there
/// by a point-on-curve and a tangent, is not part of that curve's chain: the curve it ends on
/// decides its side.
fn tangent_matched_distance(
  sk : @sketch.Sketch,
  order : Array[(Int32, Bool)],
  selection : Array[Int32],
  eligible : Set[String],
  use_chain : Bool,
  d0 : Double,
) -> Double {
  if !use_chain || d0.is_nan() || d0.is_inf() || order.is_empty() {
    return d0
  }
  let held = []
  let tangents = []
  for c in sk.constraints {
    match c {
      { driven: false, kind: PointOnCurve(p~, c~), .. } => held.push((p, c))
      { driven: false, kind: Tangent(a~, b~), .. } => tangents.push((a, b))
      _ => ()
    }
  }
  // The spur, whether it is walked forwards, where it touches, and its host.
  let hits = []
  for x in order {
    let (spur, spur_forward) = x
    guard ends_of(sk, spur) is Some((start, end)) else { continue }
    for contact in [start, end] {
      for h in held {
        let (p, host) = h
        if p == contact &&
          host != spur &&
          !order.any(o => o.0 == host) &&
          selection.contains(host) &&
          tangents.any(t => t == (spur, host) || t == (host, spur)) {
          hits.push((spur, spur_forward, contact, host))
        }
      }
    }
  }
  let mut negate = None
  for hit in hits {
    let (spur, spur_forward, contact, host) = hit
    guard sk.point(contact) is Some(at) && finite(at) else { continue }
    guard host_chain_forward(sk, host, selection, eligible, use_chain)
      is Some(host_forward) else {
      continue
    }
    guard walk_dir_near(sk, host, host_forward, at) is Some((host_dir, gap)) &&
      gap <= SPUR_NEAR else {
      continue
    }
    guard walk_dir_near(sk, spur, spur_forward, at) is Some((spur_dir, _)) else {
      continue
    }
    // The left sides disagree exactly when the walks are more than a right angle apart.
    let want = host_dir.angle_between(spur_dir) > PI / 2.0
    match negate {
      None => negate = Some(want)
      Some(already) => if already != want { return d0 }
    }
  }
  if negate is Some(true) {
    -d0
  } else {
    d0
  }
}
