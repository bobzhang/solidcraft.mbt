// Ported from crates/kernel-solidcore/src/build.rs (`offset_loop`, `offset_segments`, `arc_corners`,
// `mitre`, `meet`) and `circles_cross` of solidcore/crates/cad-geom/src/loop_corner.rs: an outline
// moved out, what a weld gap grows a member's tool by. Outlines with free curves are not covered:
// `offset_curve` and `offset_polygon` are left out. The refusals are the original's; a weld gap says
// them in its own words.

///|
fn closes() -> FrameError {
  Invalid("the taper closes the profile")
}

///|
fn at_corner() -> FrameError {
  Invalid(
    "not supported yet: tapered profiles where an arc meets another edge at a corner",
  )
}

///|
/// The sign as Rust's `signum` gives it: never nil.
fn sign(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) {
    -1.0
  } else {
    1.0
  }
}

///|
fn to_right(t : @values.Vec2) -> @values.Vec2 {
  v2(t.y, -t.x)
}

///|
/// Every segment of a loop moved to its right by `d` (outward for a region's outer loop and holes
/// alike), less the lines the offset swallows, whose neighbours now meet at one point. Loops of arcs,
/// and loops of lines and arcs where the arcs meet their neighbours tangentially.
pub fn offset_loop(
  outline : @values.Loop2,
  d : Double,
) -> @values.Loop2 raise FrameError {
  if d == 0.0 {
    return outline
  }
  let segs = outline.segs
  if segs.any(s => !(s is (Line(..) | Arc(..)))) {
    raise NotCovered("a weld gap round a profile with free curves")
  }
  let moved = segs.map(s => {
    match s {
      Arc(center~, radius~, start~, sweep~) => {
        let r = radius + sign(sweep) * d
        if !(r > 1.0e-6) {
          raise closes()
        }
        Some(@values.Seg2::Arc(center~, radius=r, start~, sweep~))
      }
      _ => None
    }
  })
  let arcs = moved.filter_map(m => m)
  if arcs.length() == segs.length() {
    return { segs: arc_corners(segs, arcs), }
  }
  offset_segments(outline, moved, d)
}

///|
/// The moved arcs of an all-arc loop made to meet again: where two arcs of different circles meet at a
/// corner, the corner goes to where the moved circles cross, nearest the old corner. Arcs meeting
/// tangentially keep their angles.
fn arc_corners(
  segs : Array[@values.Seg2],
  moved : Array[@values.Seg2],
) -> Array[@values.Seg2] raise FrameError {
  let n = moved.length()
  let from = []
  let to = []
  for s in moved {
    guard s is Arc(start~, sweep~, ..) else {
      raise Invalid("taper: profile loop")
    }
    from.push(start)
    to.push(start + sweep)
  }
  for i in 0..<n {
    let k = (i + n - 1) % n
    let tin = segs[k].end_tangent()
    let tout = segs[i].start_tangent()
    if tin.cross2(tout).abs() < 1.0e-6 && tin.dot2(tout) > 0.0 {
      continue
    }
    guard moved[k] is Arc(center=c1, radius=r1, ..) &&
      moved[i] is Arc(center=c2, radius=r2, ..) &&
      circles_cross(c1, r1, c2, r2, 1.0e-9, segs[i].start()) is Some(x) else {
      raise Invalid(
        "not supported yet: a taper this steep for arcs meeting at a corner (their moved circles part)",
      )
    }
    to[k] = (x - c1).angle()
    from[i] = (x - c2).angle()
  }
  moved.mapi((i, s) => {
    guard s is Arc(center~, radius~, sweep~, ..) else {
      raise Invalid("taper: profile loop")
    }
    // The same turning sense, the whole-turn equivalent nearest the old sweep.
    let mut turn = to[i] - from[i]
    turn += round_away((sweep - turn) / TAU) * TAU
    if turn * sweep <= 0.0 || turn.abs() < 1.0e-9 {
      raise closes()
    }
    @values.Seg2::Arc(center~, radius~, start=from[i], sweep=turn)
  })
}

///|
/// Rust's `round`: halves away from nil.
fn round_away(x : Double) -> Double {
  if x < 0.0 {
    -(-x + 0.5).floor()
  } else {
    (x + 0.5).floor()
  }
}

///|
/// Where the circles about `c0` and `c1` cross, nearest `near`; circles up to `slack` farther apart
/// than an outer touch, or closer than an inner one, touch.
fn circles_cross(
  c0 : @values.Vec2,
  r0 : Double,
  c1 : @values.Vec2,
  r1 : Double,
  slack : Double,
  near : @values.Vec2,
) -> @values.Vec2? {
  let (cs, rs, cl, rl) = if r0.abs() <= r1.abs() {
    (c0, r0, c1, r1)
  } else {
    (c1, r1, c0, r0)
  }
  let l = cs.dist2(cl)
  if l.is_nan() || l <= 1.0e-12 {
    return None
  }
  let (big, small) = (rl.abs(), rs.abs())
  if l > big + small + slack || l < big - small - slack {
    return None
  }
  let u = (cl - cs).scale(1.0 / l)
  let x = ((l - rl) * (l + rl) + rs * rs) / (2.0 * l)
  let h2 = rs * rs - x * x
  let half = if h2 > 0.0 { h2.sqrt() } else { 0.0 }
  let m = cs + u.scale(x)
  let n = v2(-u.y, u.x).scale(half)
  let (p, q) = (m + n, m - n)
  let pick = if p.dist2(near) <= q.dist2(near) { p } else { q }
  if @values.is_finite(pick.x) && @values.is_finite(pick.y) {
    Some(pick)
  } else {
    None
  }
}

///|
/// Where the line through `p` along `tin` and the one through `q` along `tout` meet once each has
/// moved `d` to its right (`q` moved, where they run on together).
fn mitre(
  p : @values.Vec2,
  tin : @values.Vec2,
  q : @values.Vec2,
  tout : @values.Vec2,
  d : Double,
) -> @values.Vec2 {
  let p0 = p + to_right(tin).scale(d)
  let p1 = q + to_right(tout).scale(d)
  let den = tin.cross2(tout)
  if den.abs() < 1.0e-12 {
    p1
  } else {
    p0 + tin.scale((p1 - p0).cross2(tout) / den)
  }
}

///|
/// `offset_loop` for lines and arcs. Each arc keeps its centre and angles and its radius moves; each
/// line moves `d` to its right. Where two moved lines part they are carried on to where they meet;
/// where they run into each other both are cut where they cross. A line shorter than the offset can
/// turn around between its moved neighbours: it goes, and its neighbours meet. An arc has to meet its
/// neighbours tangentially.
fn offset_segments(
  outline : @values.Loop2,
  moved : Array[@values.Seg2?],
  d : Double,
) -> @values.Loop2 raise FrameError {
  let segs = outline.segs
  let n = segs.length()
  let gone = Array::make(n, false)
  // Each round takes away at least one line, or ends.
  while true {
    let kept = Array::makei(n, i => i).filter(i => !gone[i])
    if kept.length() < 2 {
      raise closes()
    }
    let starts = Array::make(n, zero2)
    let ends = Array::make(n, zero2)
    let into : Array[(Int32, Int32)] = []
    for j, i in kept {
      let k = kept[(j + kept.length() - 1) % kept.length()]
      let (prev, s) = (segs[k], segs[i])
      let (tin, tout) = (prev.end_tangent(), s.start_tangent())
      let adjacent = (k + 1) % n == i
      let turn = tin.cross2(tout)
      let tangent = adjacent && turn.abs() < 1.0e-6 && tin.dot2(tout) > 0.0
      let (end, start) = match (moved[k], moved[i]) {
        (Some(a), _) if tangent => (a.end(), a.end())
        (None, Some(b)) if tangent => (b.start(), b.start())
        // Two sides running back towards each other across a gone tip.
        (None, None) if !adjacent && turn.abs() < 1.0e-9 => raise closes()
        (None, None) if tangent => {
          let m = s.start() + to_right(tout).scale(d)
          (m, m)
        }
        (None, None) if turn * d < 0.0 => {
          into.push((k, i))
          (
            prev.end() + to_right(tin).scale(d),
            s.start() + to_right(tout).scale(d),
          )
        }
        (None, None) => {
          let m = mitre(prev.end(), tin, s.start(), tout, d)
          (m, m)
        }
        _ => raise at_corner()
      }
      ends[k] = end
      starts[i] = start
    }
    let pieces : Array[@values.Seg2?] = Array::make(n, None)
    for i in kept {
      let (a, b) = (starts[i], ends[i])
      pieces[i] = match moved[i] {
        Some(arc) =>
          if arc.start().dist2(a) <= 1.0e-6 && arc.end().dist2(b) <= 1.0e-6 {
            Some(arc)
          } else {
            raise at_corner()
          }
        None => Some(@values.Seg2::Line(a~, b~))
      }
    }
    // Cut the two pieces at each corner the offset goes into where they cross; pieces that don't
    // cross meet where their end tangents do.
    for pair in into {
      let (k, i) = pair
      guard pieces[k] is Some(p) && pieces[i] is Some(q) else {
        raise Invalid("taper: profile loop")
      }
      let x = match lines_cross(p, q) {
        Some(x) => x
        None =>
          mitre(p.end(), p.end_tangent(), q.start(), q.start_tangent(), 0.0)
      }
      if p is Line(a~, ..) {
        pieces[k] = Some(Line(a~, b=x))
      }
      if q is Line(b~, ..) {
        pieces[i] = Some(Line(a=x, b~))
      }
    }
    let mut more = false
    for i in kept {
      // A line that turned around has been swallowed by its neighbours.
      if segs[i] is Line(a=s0, b=s1) &&
        pieces[i] is Some(Line(a~, b~)) &&
        (b - a).dot2(s1 - s0) <= 0.0 {
        gone[i] = true
        more = true
      }
    }
    if more {
      continue
    }
    let out : @values.Loop2 = { segs: pieces.filter_map(p => p), }
    if sign(out.signed_area()) != sign(outline.signed_area()) ||
      out.signed_area().abs() < 1.0e-9 {
      raise closes()
    }
    return out
  } nobreak {
    outline
  }
}

///|
/// Where line `p` crosses line `q`, neither cut to nothing.
fn lines_cross(p : @values.Seg2, q : @values.Seg2) -> @values.Vec2? {
  let r = p.end() - p.start()
  let s = q.end() - q.start()
  let den = r.cross2(s)
  if den.abs() < 1.0e-15 {
    return None
  }
  let w = q.start() - p.start()
  let (u, v) = (w.cross2(s) / den, w.cross2(r) / den)
  if u >= 0.0 &&
    u <= 1.0 &&
    v >= 0.0 &&
    v <= 1.0 &&
    !(u <= 1.0e-9) &&
    v < 1.0 - 1.0e-9 {
    Some(p.point_at(u))
  } else {
    None
  }
}
