// Runs of arcs on one circle swept as one wall. Ported from `join_circle_runs` of
// `solidcore/crates/solidcore-ops/src/sweep.rs`, `arcs_on_one_circle`, `join_arcs` and
// `through_ends` of `solidcore/crates/solidcore-kernel/src/curve/arc.rs`, and `extrude` of
// `crates/smlib/src/core/sweep.rs`, in the sketch's plane.

///|
/// The model's zone tolerance, within which a profile's curves meet.
const ZONE : Double = 1.0e-5

///|
/// How far rounding alone puts the ends of a joined arc from its pieces' ends, of the
/// profile's size.
const ARC_ROUNDING : Double = 1.0e-15

///|
/// The region with each run of arcs on one circle made one arc, its outer loop
/// counter-clockwise and its holes clockwise, and for each segment of each loop the drawn
/// ones under it. A leaning wall is made for each arc drawn: `join` is off for those.
fn whole_arcs(
  region : @values.Region2,
  join~ : Bool = true,
) -> (@values.Region2, Array[Array[Array[Int32]]]) {
  let loops = []
  let under = []
  for l, drawn in [region.outer, ..region.holes] {
    let n = drawn.segs.length()
    let row = if drawn.is_ccw() == (l > 0) {
      drawn.reversed().segs.mapi((i, s) => (s, [n - 1 - i]))
    } else {
      drawn.segs.mapi((i, s) => (s, [i]))
    }
    let row = if join { joined_arcs(row) } else { row }
    loops.push(({ segs: row.map(p => p.0), } : @values.Loop2))
    under.push(row.map(p => p.1))
  }
  ({ outer: loops[0], holes: loops[1:].to_owned(), }, under)
}

///|
/// Whether `b` goes on where `a` ends, on its circle.
fn arcs_go_on(a : @values.Seg2, b : @values.Seg2) -> Bool {
  guard (a, b)
    is (
      Arc(center=c, radius=r, sweep=s, ..),
      Arc(center=d, radius=q, sweep=t, ..),
    ) else {
    return false
  }
  c.dist(d) <= ZONE &&
  (r - q).abs() <= ZONE &&
  (s > 0.0) == (t > 0.0) &&
  a.end().dist(b.start()) <= ZONE
}

///|
fn joined_arcs(
  row : Array[(@values.Seg2, Array[Int32])],
) -> Array[(@values.Seg2, Array[Int32])] {
  let n = row.length()
  let on = (i : Int32) => arcs_go_on(row[(i + n - 1) % n].0, row[i % n].0)
  if n < 2 || !Array::makei(n, on).contains(true) {
    return row
  }
  // A run starts where its curve does not go on from the one before it.
  let mut begin = 0
  while begin < n && on(begin) {
    begin += 1
  }
  if begin == n {
    return match one_arc(row.map(p => p.0), true) {
      Some(whole) => [(whole, Array::makei(n, i => row[i].1[0]))]
      None => row
    }
  }
  let out = []
  let mut k = 0
  while k < n {
    let mut m = 1
    while k + m < n && on(begin + k + m) {
      m += 1
    }
    let run = Array::makei(m, i => row[(begin + k + i) % n])
    match (if m > 1 { one_arc(run.map(p => p.0), false) } else { None }) {
      Some(arc) => out.push((arc, run.map(p => p.1[0])))
      None => out.append(run)
    }
    k += m
  }
  out
}

///|
/// The one arc of a run of arcs, each on the first one's circle where the run reaches;
/// `None` for a run that drifts off it. A whole turn has its seam at angle 0.
fn one_arc(run : Array[@values.Seg2], whole : Bool) -> @values.Seg2? {
  guard run is [Arc(center~, radius~, start~, sweep=first), ..] else {
    return None
  }
  let on = (center : @values.Vec2, radius : Double, angle : Double) => {
    let (sin, cos) = @det.sin_cos(angle)
    @values.vec2(center.x + radius * cos, center.y + radius * sin)
  }
  let mut sweep = 0.0
  for piece in run {
    guard piece is Arc(center=c, radius=r, sweep=s, ..) &&
      c.dist(center) <= ZONE &&
      (r - radius).abs() <= ZONE else {
      return None
    }
    sweep += s
    if !(on(center, radius, start + sweep).dist(piece.end()) <= ZONE) {
      return None
    }
  }
  if whole {
    if !((sweep.abs() - TAU).abs() <= TAU / 2.0) {
      return None
    }
    return Some(
      Arc(
        center~,
        radius~,
        start=0.0,
        sweep=if first > 0.0 { TAU } else { -TAU },
      ),
    )
  }
  let plain = @values.Seg2::Arc(center~, radius~, start~, sweep~)
  // Pieces of nearly one circle: the arc is moved to meet both ends of the run.
  let s = run[0].start()
  let e = run[run.length() - 1].end()
  let size = center.x.abs() + center.y.abs() + radius
  let near = 16.0 * ARC_ROUNDING * size
  if on(center, radius, start).dist(s) <= near &&
    on(center, radius, start + sweep).dist(e) <= near {
    return Some(plain)
  }
  let chord = e - s
  let length = chord.len()
  if !(length > ZONE) {
    return Some(plain)
  }
  let along = chord.scale(1.0 / length)
  let middle = s + chord.scale(0.5)
  let c = center + along.scale((middle - center).dot(along))
  let r = s.dist(c)
  let from = @det.atan2(s.y - c.y, s.x - c.x)
  let mut turn = @det.atan2(e.y - c.y, e.x - c.x) - from
  while turn - sweep > TAU / 2.0 {
    turn -= TAU
  }
  while sweep - turn > TAU / 2.0 {
    turn += TAU
  }
  if !(@values.is_finite(r) &&
    (turn > 0.0) == (sweep > 0.0) &&
    turn.abs() <= TAU) ||
    !run.all(piece => {
      piece is Arc(center=d, radius=q, ..) &&
      d.dist(c) <= ZONE &&
      (q - r).abs() <= ZONE
    }) {
    return Some(plain)
  }
  Some(Arc(center=c, radius=r, start=from, sweep=turn))
}
