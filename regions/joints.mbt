// `crates/sketch/src/profiles.rs`: closing the corners of a traced loop.

///|
/// Do two circles lie within `tol` of each other all the way round?
fn same_circle(
  c : @values.Vec2,
  r : Double,
  c2 : @values.Vec2,
  r2 : Double,
  tol : Double,
) -> Bool {
  c.dist(c2) + (r - r2).abs() <= tol
}

///|
/// The segment with its end moved to `p` (lines; arcs keep their circle).
fn with_end(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2 {
  match s {
    Line(a~, ..) => Line(a~, b=p)
    Arc(center~, radius~, start~, sweep~) => {
      let target = (p - center).angle()
      let end = start + sweep
      // The same end angle, wound the same way.
      let delta = rem_euclid(target - end + PI, TAU) - PI
      Arc(center~, radius~, start~, sweep=sweep + delta)
    }
    other => other
  }
}

///|
/// The segment with its start moved to `p` (`set_start` in the original).
fn with_start(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2 {
  with_end(s.reversed(), p).reversed()
}

///|
/// `p` moved straight out or in onto the circle.
fn onto_circle(
  p : @values.Vec2,
  center : @values.Vec2,
  radius : Double,
) -> @values.Vec2 {
  center + @geom.from_angle((p - center).angle()).scale(radius)
}

///|
/// Where the end of `a` and the start of `b` join.
fn join_point(
  a : @values.Seg2,
  b : @values.Seg2,
  tol : Double,
) -> @values.Vec2? {
  match (a, b) {
    (Line(..), Line(..)) => Some((a.end() + b.start()).scale(0.5))
    (Line(..), Arc(center~, radius~, ..)) =>
      Some(onto_circle(b.start(), center, radius))
    (Arc(center~, radius~, ..), Line(..)) =>
      Some(onto_circle(a.end(), center, radius))
    (Arc(center~, radius~, ..), Arc(center=c2, radius=r2, ..)) => {
      let mid = (a.end() + b.start()).scale(0.5)
      let on_a = onto_circle(mid, center, radius)
      if same_circle(center, radius, c2, r2, MERGE_TOL) {
        return Some(on_a)
      }
      // Two arcs whose ends both lie on both circles meet there: keep that point. Where
      // the circles touch tangentially (an arc leaving another's end along its tangent,
      // as two corner arcs of one outline do) their intersection moves along the tangent
      // by about sqrt(2 * radius * gap) for a gap between them, 3e-5 mm for a 1e-9 mm
      // round-off, and trimming both arcs there moved the outline's corner off the
      // sketch's point.
      if (on_a.dist(c2) - r2).abs() <= ON_CARRIER_TOL &&
        on_a.dist(mid) <= ON_CARRIER_TOL {
        return Some(on_a)
      }
      let mut best : @values.Vec2? = None
      let mut least = 0.0
      for
        p in intersections_within(
          Round(c=center, r=radius, start=0.0, sweep=TAU),
          Round(c=c2, r=r2, start=0.0, sweep=TAU),
          tol,
        ) {
        let away = p.dist(mid)
        if away <= tol * 2.0 && (best is None || total_cmp(away, least) < 0) {
          best = Some(p)
          least = away
        }
      }
      best
    }
    _ => None
  }
}

///|
/// Where the loops through each node close their corner there: one point for the node,
/// so every loop through it carries each piece with the same ends and two regions beside
/// one piece share it exactly (#31100). A polygon whose corners lie a few nanometres off
/// a circle meets it at nodes of two sides and two arc pieces: the polygon's loop closed
/// its corner where the sides meet and each circle segment's loop where its side meets
/// the arc, so a side lay 3e-6 mm apart in the two loops and the holes they bound did not
/// merge. The point is where the arc pieces end, on their circle (the middle of their
/// ends when those differ, as two arcs of one circle join), or the middle of the lines'
/// ends at a node of lines only. `None` where a node has a free-form piece or arcs of
/// more than one circle: its corners are closed loop by loop.
fn node_joints(
  n : Int32,
  edges : Array[Edge],
  alive : Array[Bool],
) -> Array[@values.Vec2?] {
  let line_ends : Array[Array[@values.Vec2]] = Array::makei(n, _ => [])
  let arc_ends : Array[Array[(@values.Vec2, @values.Vec2, Double)]] = Array::makei(
    n,
    _ => [],
  )
  let open = Array::make(n, false)
  let end_at = (e : Edge, node : Int32, end : @values.Vec2) => {
    match e.seg {
      Line(..) if e.analytic => line_ends[node].push(end)
      Arc(center~, radius~, ..) if e.analytic =>
        arc_ends[node].push((end, center, radius))
      _ => open[node] = true
    }
  }
  for i, e in edges {
    if alive[i] {
      end_at(e, e.u, e.seg.start())
      end_at(e, e.v, e.seg.end())
    }
  }
  Array::makei(n, k => {
    if open[k] {
      return None
    }
    let arcs = arc_ends[k]
    guard arcs is [(first, center, radius), ..] else {
      let ends = line_ends[k]
      return if ends.length() > 1 { middle_of(ends) } else { None }
    }
    if !arcs.all(t => same_circle(center, radius, t.1, t.2, MERGE_TOL)) {
      return None
    }
    if arcs.all(t => t.0.dist(first) <= 1.0e-12) {
      return Some(first)
    }
    middle_of(arcs.map(t => t.0)).map(mid => onto_circle(mid, center, radius))
  })
}

///|
/// The middle of `points` (their sum over their count; for two, `(a + b) * 0.5`),
/// `None` for none.
fn middle_of(points : Array[@values.Vec2]) -> @values.Vec2? {
  if points.is_empty() {
    return None
  }
  let sum = points.fold(init=@values.vec2_zero, (s, p) => s + p)
  Some(sum.scale(1.0 / points.length().to_double()))
}

///|
/// Closes the corners of `segs`, in place, where the graph joined them into one node.
/// `steps` says which half-edge each segment is.
fn close_graph_joints(
  segs : Array[@values.Seg2],
  steps : Array[Step],
  joints : Array[@values.Vec2?],
  tol : Double,
) -> Unit {
  let n = segs.length()
  if steps.length() != n {
    return
  }
  for i in 0..<n {
    let j = (i + 1) % n
    let node = steps[i].to
    if node != steps[j].from ||
      !steps[i].edge.analytic ||
      !steps[j].edge.analytic {
      continue
    }
    let a = segs[i]
    let b = segs[j]
    if joints.get(node) is Some(Some(point)) {
      // An arc's end within round-off of the node's point stays as it is, so a corner
      // already closed keeps its bits.
      let at = (s : @values.Seg2, p : @values.Vec2) => {
        if s is Arc(..) && p.dist(point) <= 1.0e-12 {
          p
        } else {
          point
        }
      }
      let end = at(a, a.end())
      let start = at(b, b.start())
      let moved_end = a.end().dist(end)
      let moved_start = b.start().dist(start)
      if moved_end <= 1.0e-12 && moved_start <= 1.0e-12 {
        continue
      }
      // A pair the node's point is not within `tol` of both ends of is closed on its own,
      // below, as before.
      if moved_end <= tol && moved_start <= tol {
        let ended = (s : @values.Seg2, to : @values.Vec2) => {
          if s.end() == to {
            s
          } else {
            with_end(s, to)
          }
        }
        let started = (s : @values.Seg2, to : @values.Vec2) => {
          if s.start() == to {
            s
          } else {
            with_start(s, to)
          }
        }
        // A line meeting an arc ends where the arc's moved end lands on its circle.
        match (a, b) {
          (Line(..), Arc(..)) => {
            let b = started(b, start)
            segs[i] = ended(a, b.start())
            segs[j] = b
          }
          (Arc(..), Line(..)) => {
            let a = ended(a, end)
            segs[i] = a
            segs[j] = started(b, a.end())
          }
          _ => {
            segs[i] = ended(a, end)
            segs[j] = started(b, start)
          }
        }
        continue
      }
    }
    let gap = a.end().dist(b.start())
    if gap <= 1.0e-12 || gap > tol {
      continue
    }
    guard join_point(a, b, tol) is Some(point) else { continue }
    match (a, b) {
      (Line(..), Line(..)) | (Arc(..), Arc(..)) => {
        segs[i] = with_end(a, point)
        segs[j] = with_start(b, point)
      }
      (Line(..), Arc(..)) => segs[i] = with_end(a, b.start())
      (Arc(..), Line(..)) => segs[j] = with_start(b, a.end())
      _ => ()
    }
  }
}

///|
/// Close, in place, the joints a line leaves open: the graph joins ends within `tol` into
/// one node, but a free-form curve's polyline pieces keep their own ends, so two
/// near-coincident curves can leave a loop open by more than the closing tolerance. A
/// line meeting a line moves both ends to their middle; a line meeting another segment
/// moves its end onto that segment's.
fn close_line_joints(segs : Array[@values.Seg2], tol : Double) -> Unit {
  let n = segs.length()
  for i in 0..<n {
    let j = (i + 1) % n
    let a = segs[i]
    let b = segs[j]
    let gap = a.end().dist(b.start())
    if gap <= 1.0e-12 || gap > tol {
      continue
    }
    match (a, b) {
      (Line(..), Line(..)) => {
        let p = (a.end() + b.start()).scale(0.5)
        segs[i] = with_end(a, p)
        segs[j] = with_start(b, p)
      }
      (Line(..), _) => segs[i] = with_end(a, b.start())
      (_, Line(..)) => segs[j] = with_start(b, a.end())
      _ => ()
    }
  }
}
