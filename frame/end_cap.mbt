// The outline of an end cap: the plate that closes a frame member's open end, its outline the
// profile's outside, set in and chamfered. Ported from `crates/doc/src/end_cap.rs` (`inset`,
// `chamfered`, `cap_outline`).

///|
extend @values.Vec2 with @geom.Vec2Geom::{lerp}

///|
/// Most edges in an outline an end cap follows.
const MAX_CAP_EDGES : Int32 = 4096

///|
/// Where a segment of the outline goes when it moves in: a line through a point along a unit
/// direction, or a circle.
priv enum Carrier {
  Through(@values.Vec2, @values.Vec2)
  Around(@values.Vec2, Double)
}

///|
/// The points where two carriers cross.
fn carrier_crossings(c1 : Carrier, c2 : Carrier) -> Array[@values.Vec2] {
  match (c1, c2) {
    (Through(p1, t1), Through(p2, t2)) => {
      let den = t1.cross2(t2)
      if den.abs() < 1.0e-9 {
        []
      } else {
        [p1 + t1.scale((p2 - p1).cross2(t2) / den)]
      }
    }
    (Through(p, t), Around(c, r)) | (Around(c, r), Through(p, t)) => {
      let foot = p + t.scale((c - p).dot2(t))
      let h2 = r * r - (c - foot).dot2(c - foot)
      if h2 < -1.0e-9 * fmax(r, 1.0) {
        return []
      }
      let h = fmax(h2, 0.0).sqrt()
      [foot - t.scale(h), foot + t.scale(h)]
    }
    (Around(c1, r1), Around(c2, r2)) => {
      let dd = c1.dist2(c2)
      if dd < 1.0e-12 {
        return []
      }
      let u = (c2 - c1).over(dd)
      let along = (r1 * r1 - r2 * r2 + dd * dd) / (2.0 * dd)
      let h2 = r1 * r1 - along * along
      if h2 < -1.0e-9 * fmax(r1, 1.0) {
        return []
      }
      let h = fmax(h2, 0.0).sqrt()
      let foot = c1 + u.scale(along)
      [foot - u.perp().scale(h), foot + u.perp().scale(h)]
    }
  }
}

///|
/// How far `p` is from segment `s` (a line or an arc).
fn from_segment(s : @values.Seg2, p : @values.Vec2) -> Double {
  let ends = () => fmin(p.dist2(s.start()), p.dist2(s.end()))
  match s {
    Line(a~, b~) => {
      let ab = b - a
      let l2 = ab.dot2(ab)
      let u = if l2 > 0.0 {
        fmin(fmax((p - a).dot2(ab) / l2, 0.0), 1.0)
      } else {
        0.0
      }
      p.dist2(a + ab.scale(u))
    }
    Arc(center~, radius~, start~, sweep~) => {
      let rel = (p - center).angle() - start
      let u = if sweep >= 0.0 {
        rem_euclid(rel, TAU)
      } else {
        rem_euclid(-rel, TAU)
      }
      if u <= sweep.abs() {
        (p.dist2(center) - radius).abs()
      } else {
        ends()
      }
    }
    _ => ends()
  }
}

///|
/// Points along `s`: a few on a line, more on an arc.
fn segment_samples(s : @values.Seg2) -> Array[@values.Vec2] {
  let k = match s {
    Arc(sweep~, ..) => {
      let n = (sweep.abs() / (PI / 32.0)).ceil()
      fmin(fmax(n, 2.0), 128.0).to_int()
    }
    _ => 8
  }
  Array::makei(k + 1, i => s.point_at(i.to_double() / k.to_double()))
}

///|
/// Whether two straight pieces cross (touching at their ends does not count).
fn pieces_cross(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let (o1, o2) = ((b - a).cross2(c - a), (b - a).cross2(d - a))
  let (o3, o4) = ((d - c).cross2(a - c), (d - c).cross2(b - c))
  let size = 1.0 + a.dist2(b) + c.dist2(d)
  let eps = 1.0e-12 * (size * size)
  o1 * o2 < -eps && o3 * o4 < -eps
}

///|
/// Whether the loop's edges cross one another.
fn crosses_itself(outline : @values.Loop2) -> Bool {
  let pts = []
  for s in outline.segs {
    let v = segment_samples(s)
    v.pop() |> ignore
    pts.append(v)
  }
  let n = pts.length()
  for i in 0..<n {
    for j in (i + 2)..<n {
      if i == 0 && j + 1 == n {
        continue
      }
      if pieces_cross(pts[i], pts[(i + 1) % n], pts[j], pts[(j + 1) % n]) {
        return true
      }
    }
  }
  false
}

///|
fn no_plate(d : Double) -> FrameError {
  Invalid(
    "an inset of \{short(d)} mm leaves no plate inside the profile's outline (it is more than half a wall somewhere)",
  )
}

///|
/// `outline`, a counter-clockwise loop of lines and arcs, moved in by `d` all round: lines move
/// along their inward normal, arcs that bulge out lose `d` of radius and arcs that curve in (the
/// root of an angle or a beam) gain it. An arc that shrinks away leaves its neighbours meeting
/// at a corner. An inset more than half a wall somewhere (an angle's leg, a beam's web) is refused.
pub fn cap_inset(
  outline : @values.Loop2,
  d : Double,
) -> @values.Loop2 raise FrameError {
  if !d.is_finite() || d < 0.0 {
    raise Invalid("the end cap's inset must be a length of 0 or more")
  }
  let segs = outline.segs
  let n = segs.length()
  if n == 0 || outline.signed_area() <= 0.0 {
    raise Invalid("the profile's outline has no area")
  }
  if n > MAX_CAP_EDGES {
    raise Invalid("end caps follow outlines of at most \{MAX_CAP_EDGES} edges")
  }
  // A full circle (arcs on one circle): its radius shrinks.
  if segs[0] is Arc(center~, radius~, ..) &&
    segs.all(s => {
      s is Arc(center=c, radius=r, sweep~, ..) &&
      c.dist2(center) < 1.0e-9 &&
      (r - radius).abs() < 1.0e-9 &&
      sweep > 0.0
    }) {
    guard radius - d > 1.0e-6 else { raise no_plate(d) }
    return @values.Loop2::circle(center, radius - d)
  }
  let carriers : Array[Carrier?] = []
  for s in segs {
    carriers.push(
      match s {
        Line(a~, b~) => {
          guard (b - a).normalized2() is Some(t) else {
            raise Invalid("the profile's outline has an edge of no length")
          }
          Some(Through(a + t.perp().scale(d), t))
        }
        // Counter-clockwise arcs bulge out and shrink; clockwise ones curve in and grow.
        Arc(center~, radius~, sweep~, ..) if sweep.abs() > 1.0e-12 &&
          radius > 0.0 => {
          let r = radius - d * (if sweep < 0.0 { -1.0 } else { 1.0 })
          if r > 1.0e-6 {
            Some(Around(center, r))
          } else {
            None
          }
        }
        Arc(_) => raise Invalid("the profile's outline has an arc of no length")
        _ =>
          raise Invalid(
            "end caps follow outlines of lines and arcs (a spline or conic outline is not supported)",
          )
      },
    )
  }
  let kept = []
  for i, c in carriers {
    if c is Some(c) {
      kept.push((i, c))
    }
  }
  let m = kept.length()
  if m < 2 {
    raise no_plate(d)
  }
  // Where kept segment `k` starts: after a smooth join, the old point moved in; otherwise (a
  // corner, or arcs shrunk away between) where it meets the previous kept segment, nearest the
  // corner it replaces.
  let starts = []
  for j, one in kept {
    let (k, c2) = one
    let (p, c1) = kept[(j + m - 1) % m]
    let (prev, this) = (segs[p], segs[k])
    let (tin, tout) = (prev.end_tangent(), this.start_tangent())
    if (p + 1) % n == k &&
      tin.cross2(tout).abs() < 1.0e-7 &&
      tin.dot2(tout) > 0.0 {
      starts.push(this.start() + tout.perp().scale(d))
      continue
    }
    let near = prev.end().lerp(this.start(), 0.5)
    let mut best : @values.Vec2? = None
    for q in carrier_crossings(c1, c2) {
      if !(best is Some(b) && b.dist2(near) <= q.dist2(near)) {
        best = Some(q)
      }
    }
    guard best is Some(best) else { raise no_plate(d) }
    starts.push(best)
  }
  let out : Array[@values.Seg2] = []
  for j, one in kept {
    let (k, carrier) = one
    let (a, b) = (starts[j], starts[(j + 1) % m])
    match (segs[k], carrier) {
      (Line(a=oa, b=ob), _) => {
        if (b - a).dot2(ob - oa) <= 1.0e-6 * oa.dist2(ob) || a.dist2(b) < 1.0e-6 {
          raise no_plate(d)
        }
        out.push(Line(a~, b~))
      }
      (Arc(sweep~, ..), Around(center, r)) => {
        let (s, e) = ((a - center).angle(), (b - center).angle())
        let sw = if sweep > 0.0 {
          rem_euclid(e - s, TAU)
        } else {
          -rem_euclid(s - e, TAU)
        }
        // An arc turned inside out shows as one sweeping most of the way round.
        if sw.abs() < 1.0e-9 || sw.abs() > sweep.abs() + PI / 2.0 {
          raise no_plate(d)
        }
        out.push(Arc(center~, radius=r, start=s, sweep=sw))
      }
      _ => raise no_plate(d)
    }
  }
  let made : @values.Loop2 = { segs: out, }
  // Every point of the plate's edge is at least `d` from the profile's: closer means the inset
  // reached across a wall thinner than twice the inset.
  let tol = 1.0e-6 * (1.0 + d)
  let far_enough = out.all(s => {
    segment_samples(s).all(q => {
      segs.fold(init=@double.infinity, (x, s) => fmin(x, from_segment(s, q))) >=
      d - tol
    })
  })
  if !(made.signed_area() > 1.0e-6) || !far_enough || crosses_itself(made) {
    raise no_plate(d)
  }
  made
}

///|
/// `outline` (as `cap_inset` makes it) with every outside corner cut by a chamfer `c` long along
/// each edge, measured from where the edges meet. A rounded corner is cut away whole, so `c`
/// must be at least as long as its rounding. Inside corners (the root of an angle or a beam)
/// stay as they are.
pub fn cap_chamfered(
  outline : @values.Loop2,
  c : Double,
) -> @values.Loop2 raise FrameError {
  if !c.is_finite() || c < 0.0 {
    raise Invalid("the end cap's chamfer must be a length of 0 or more")
  }
  if c == 0.0 {
    return outline
  }
  let segs = outline.segs
  let n = segs.length()
  let round = FrameError::Invalid(
    "a round end cap has no corners to chamfer (set the chamfer to 0)",
  )
  // The lines in order from the first; an outline with none is round.
  let lines = []
  for i, s in segs {
    if s is Line(a~, b~) {
      lines.push((i, a, b))
    }
  }
  let k = lines.length()
  if k < 2 {
    raise round
  }
  let along = []
  for l in lines {
    guard (l.2 - l.1).normalized2() is Some(t) else {
      raise Invalid("the end cap's outline has an edge of no length")
    }
    along.push(t)
  }
  // The segments between line `i` and the next line.
  let between = (i : Int32) => {
    let (a, b) = (lines[i % k].0, lines[(i + 1) % k].0)
    Array::makei((b + n - a - 1) % n, o => segs[(a + o + 1) % n])
  }
  // Each line's corner at its end, where chamfered: an outside corner, sharp or rounded by arcs
  // that bulge out.
  let corners : Array[(@values.Vec2, @values.Vec2)?] = []
  for i in 0..<k {
    let next = (i + 1) % k
    let (_, a1, b1) = lines[i]
    let (_, a2, _) = lines[next]
    let (t1, t2) = (along[i], along[next])
    let den = t1.cross2(t2)
    let outside = den > 1.0e-9 &&
      between(i).all(s => s is Arc(sweep~, ..) && sweep > 0.0)
    if !outside {
      corners.push(None)
      continue
    }
    let v = a1 + t1.scale((a2 - a1).cross2(t2) / den)
    let setback = fmax(v.dist2(b1), v.dist2(a2))
    if c + 1.0e-9 < setback {
      raise Invalid(
        "the chamfer must be at least the corner rounding it cuts away (\{short(setback)} mm), or 0",
      )
    }
    corners.push(Some((v - t1.scale(c), v + t2.scale(c))))
  }
  if corners.all(c => c is None) {
    raise Invalid(
      "the end cap has no outside corners to chamfer (set the chamfer to 0)",
    )
  }
  let too_large = FrameError::Invalid(
    "the chamfer is too large for the end cap's edges",
  )
  let out : Array[@values.Seg2] = []
  for i in 0..<k {
    let (_, a, b) = lines[i]
    let start = match corners[(i + k - 1) % k] {
      Some((_, s)) => s
      None => a
    }
    let end = match corners[i] {
      Some((e, _)) => e
      None => b
    }
    if (end - start).dot2(along[i]) <= 1.0e-6 {
      raise too_large
    }
    out.push(Line(a=start, b=end))
    match corners[i] {
      Some((e, s)) => out.push(Line(a=e, b=s))
      None => out.append(between(i))
    }
  }
  let made : @values.Loop2 = { segs: out, }
  if !(made.signed_area() > 1.0e-6) || crosses_itself(made) {
    raise too_large
  }
  made
}

///|
/// The outline an end cap is cut from: the outside of the profile. A closed section (a tube, a
/// pipe, a bar) keeps its own outline. An open section that turns inward somewhere (an angle, a
/// channel, a beam, an extrusion with slots) keeps the edges on its bounding rectangle and the
/// rounds and chamfers turning between them, and bridges each inward stretch along the
/// rectangle, so the plate closes the whole end with the profile's own outside corners.
pub fn cap_outline(outer : @values.Loop2) -> @values.Loop2 {
  let ring = @profile.Loop2Geom::polyline(outer, 1.0e-3)
  if ring.corners().all(p => (p.1 - p.0).cross2(p.2 - p.1) >= -1.0e-9) {
    return outer
  }
  let bb = ring.bounds()
  let round = [v2(bb.max.x, bb.min.y), bb.max, v2(bb.min.x, bb.max.y), bb.min]
  let rect = @values.Loop2::polygon([bb.min, round[0], bb.max, round[2]])
  let tol = 1.0e-6 * (1.0 + bb.max.dist2(bb.min))
  // How far a point is off each side of the rectangle (0 bottom, 1 right, 2 top, 3 left,
  // counter-clockwise); a line lies on a side when both its ends do.
  let off = (q : @values.Vec2) => {
    [
      (q.y - bb.min.y).abs(),
      (q.x - bb.max.x).abs(),
      (q.y - bb.max.y).abs(),
      (q.x - bb.min.x).abs(),
    ]
  }
  let segs = outer.segs
  let n = segs.length()
  let sides : Array[Int32?] = segs.map(s => {
    guard s is Line(a~, b~) else { return None }
    let (a, b) = (off(a), off(b))
    (0).until(4).find_first(i => a[i] < tol && b[i] < tol)
  })
  guard sides.search_by(s => s is Some(_)) is Some(first) else { return rect }
  let out : Array[@values.Seg2] = []
  let mut i = first
  for _ in 0..<n {
    let seg = segs[i]
    guard sides[i] is Some(si) else { return rect }
    out.push(seg)
    // The stretch up to the next edge on the rectangle.
    let mut j = (i + 1) % n
    let run = []
    while sides[j] is None {
      run.push(segs[j])
      j = (j + 1) % n
    }
    let next = segs[j]
    guard sides[j] is Some(sj) else { return rect }
    // Kept when it only turns outward from one side to the next: a round or a chamfer.
    let chain = [seg, ..run, next]
    let mut turns_out = chain.all(s => !(s is Arc(sweep~, ..) && sweep < 0.0))
    for k in 1..<chain.length() {
      if !(chain[k - 1].end_tangent().cross2(chain[k].start_tangent()) >=
        -1.0e-9) {
        turns_out = false
      }
    }
    if !run.is_empty() && turns_out && sj == (si + 1) % 4 {
      out.append(run)
    } else if !run.is_empty() || seg.end().dist2(next.start()) > tol {
      // Along the rectangle from this side round to the next one's.
      let mut p = seg.end()
      let steps = (sj + 4 - si) % 4
      let steps = if steps == 0 && (next.start() - p).dot2(round[si] - p) < 0.0 {
        4
      } else {
        steps
      }
      for k in 0..<steps {
        let c = round[(si + k) % 4]
        if p.dist2(c) > tol {
          out.push(Line(a=p, b=c))
        }
        p = c
      }
      if p.dist2(next.start()) > tol {
        out.push(Line(a=p, b=next.start()))
      }
    }
    if j == first {
      break
    }
    i = j
  }
  let made : @values.Loop2 = { segs: out, }
  if made.signed_area() > 0.0 &&
    @profile.Loop2Geom::is_closed(made, tol) &&
    !crosses_itself(made) {
    made
  } else {
    rect
  }
}
