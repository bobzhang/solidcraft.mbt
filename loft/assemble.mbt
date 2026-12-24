// Ported from solidcore-kernel: primitive/primitive_creation/p3/construct.rs (the loft
// primitive: `align_section_loop`, which skin) and solidcore-ops/src/sweep.rs (`loft_with`,
// `planar_sides`): a loft's body from its sections' curves.

///|
/// One curve of a section's loop.
priv struct Run {
  curve : SectionCurve
  /// The segments of the section's loop it comes from.
  numbers : Array[Int32]
}

///|
/// A section as the skin takes it: its plane, and each loop's curves (holes turned against the
/// outer loop).
priv struct Section {
  origin : @values.Vec3
  normal : @values.Vec3
  loops : Array[Array[Run]]
}

///|
fn SectionCurve::is_straight(self : SectionCurve) -> Bool {
  self.degree == 1 && self.points.length() == 2
}

///|
/// A lone closed curve in the pieces between its inner knots, each on its own interval.
fn at_its_knots(runs : Array[Run]) -> Array[Run] raise LoftError {
  guard runs is [only] else { return runs }
  let inner = interior(only.curve.degree, only.curve.knots)
  if inner.is_empty() {
    return runs
  }
  let mut rest : Skin = {
    u_degree: 1,
    v_degree: only.curve.degree,
    u_knots: [0.0, 0.0],
    v_knots: only.curve.knots,
    rows: [only.curve.points],
  }
  let out : Array[Run] = []
  let push = (s : Skin) => {
    let from = at(s.v_knots, 0)
    out.push({
      ..only,
      curve: {
        degree: s.v_degree,
        knots: s.v_knots.map(u => u - from),
        points: at(s.rows, 0),
      },
    })
  }
  for x in inner {
    let (a, b) = rest.split_v(x.0)
    push(a)
    rest = b
  }
  push(rest)
  out
}

///|
/// The runs end to end as one curve, each over its own width.
fn joined_runs(runs : Array[Run]) -> SectionCurve raise LoftError {
  let mut from = 0.0
  let mut out : SectionCurve? = None
  let unit = runs.map(r => {
    let k = r.curve.knots
    (k[k.length() - 1] - k[0], r.curve)
  })
  if unit.iter().all(x => x.0 == 1.0) {
    return joined_loop(runs.map(r => r.curve))
  }
  // widths other than one: joined on unit widths, then the knots moved
  let one = joined_loop(
    unit.map(x => {
      let a = at(x.1.knots, 0)
      { ..x.1, knots: x.1.knots.map(u => (u - a) / x.0), }
    }),
  )
  let starts : Array[Double] = []
  for x in unit {
    starts.push(from)
    from = from + x.0
  }
  starts.push(from)
  let last = unit.length()
  out = Some({
    ..one,
    knots: one.knots.map(u => {
      let i = u.floor().to_int()
      if i >= last {
        from
      } else {
        starts[i] + (u - i.to_double()) * unit[i].0
      }
    }),
  })
  match out {
    Some(c) => c
    None => raise Failed("a section without curves")
  }
}

///|
/// The curves of `runs` started where they run nearest to the loop of the section before.
fn aligned_runs(
  runs : Array[Run],
  previous : SectionCurve,
  reverse : Bool,
) -> Array[Run] raise LoftError {
  let mut runs = at_its_knots(runs)
  if reverse {
    runs = runs.rev().map(r => { ..r, curve: r.curve.reversed(), })
  }
  let mut best = runs
  let mut least = @double.infinity
  let total = at(previous.knots, previous.knots.length() - 1)
  for shift in 0..<runs.length() {
    let turned = Array::makei(runs.length(), i => {
      runs[(i + shift) % runs.length()]
    })
    let joined = joined_runs(turned)
    let range = at(joined.knots, joined.knots.length() - 1)
    let mut score = 0.0
    for i in 1..<joined.knots.length() {
      let a = joined.knots[i - 1]
      let b = joined.knots[i]
      if a == b {
        continue
      }
      for t in [a, (a + b) * 0.5] {
        let p = previous.eval(total * (t / range))
        score = score + (joined.eval(t) - p).len()
      }
    }
    guard score.is_finite() else { raise Failed("a section is not finite") }
    if score < least {
      least = score
      best = turned
    }
  }
  best
}

///|
/// The sections with their loops started and wound as the skin takes them.
fn started(sections : Array[Section]) -> Array[Section] raise LoftError {
  let out : Array[Section] = []
  for i, s in sections {
    if i == 0 {
      out.push(s)
      continue
    }
    let before = at(out, i - 1)
    let step = s.origin - before.origin
    let a = before.normal.dot(step)
    let b = s.normal.dot(step)
    let reverse = (a < 0.0 && b > 0.0) || (a > 0.0 && b < 0.0)
    if !(reverse || !parallel(before.normal, s.normal)) {
      out.push(s)
      continue
    }
    let loops : Array[Array[Run]] = []
    for j, runs in s.loops {
      let previous = joined_runs(at(before.loops, j))
      loops.push(aligned_runs(runs, previous, reverse))
    }
    out.push({
      ..s,
      normal: if reverse {
        s.normal.scale(-1.0)
      } else {
        s.normal
      },
      loops,
    })
  }
  out
}

///|
/// The segments each section's loop has over `[lo, hi]` of the skin's parameter along it.
fn segments_over(
  sections : Array[Section],
  loop_ : Int32,
  lo : Double,
  hi : Double,
) -> Array[Array[Int32]] {
  sections.map(s => {
    let out : Array[Int32] = []
    let runs = s.loops[loop_]
    let mut from = 0.0
    for r in runs {
      let k = r.curve.knots
      let to = from + k[k.length() - 1] - k[0]
      if from < hi && to > lo {
        for n in r.numbers {
          if !out.contains(n) {
            out.push(n)
          }
        }
      }
      from = to
    }
    out.sort()
    out
  })
}

///|
/// The skins' body, capped. Walls that cross are not looked for where the ends are `square`, as in the original.
fn assembled(
  sections : Array[Section],
  skins : Array[Skin],
  square : Bool,
) -> Solid raise LoftError {
  let work = Work::new()
  let starts : Array[Array[Edge]] = []
  let ends : Array[Array[Edge]] = []
  for j, skin in skins {
    // the joints where every section meets with two lines
    let corners : Array[Double] = []
    for s in sections {
      let runs = at(s.loops, j)
      let mut v = 0.0
      for i in 1..<runs.length() {
        let k = runs[i - 1].curve.knots
        v = v + k[k.length() - 1] - k[0]
        if runs[i - 1].curve.is_straight() &&
          runs[i].curve.is_straight() &&
          !corners.contains(v) {
          corners.push(v)
        }
      }
    }
    let first : Array[Edge] = []
    let last : Array[Edge] = []
    let pieces = skin.pieces(corners)
    if !square {
      refuse_crossing_walls(pieces)
    }
    for piece in pieces {
      let lo = at(piece.v_knots, 0)
      let hi = at(piece.v_knots, piece.v_knots.length() - 1)
      let across = piece.transposed()
      for row in [at(across.rows, 0), at(across.rows, across.rows.length() - 1)] {
        let p = h_point(at(row, 0))
        if row.iter().all(h => distance(h_point(h), p) < 2.0 * BODY_TOL) {
          raise Unsupported("a loft whose sections share a point")
        }
      }
      if in_line(piece.points()) {
        raise Unsupported("a loft with a wall of no width")
      }
      work.add_wall(
        piece,
        Side(loop_=j, segments=segments_over(sections, j, lo, hi)),
      )
      first.push(Bent(piece.iso_u(0.0)))
      last.push(Bent(piece.iso_u(1.0)))
    }
    starts.push(first)
    ends.push(last)
  }
  let a = at(sections, 0)
  let b = at(sections, sections.length() - 1)
  let toward = b.origin - a.origin
  let facing = (s : Section) => {
    if s.normal.dot(toward) >= 0.0 {
      s.normal
    } else {
      s.normal.scale(-1.0)
    }
  }
  work.add_flat(starts, facing(a).scale(-1.0), StartCap)
  work.add_flat(ends, facing(b), EndCap)
  work.closed()
}

///|
/// Whether the points all lie on one line, within a hundredth of the body's tolerance.
fn in_line(points : Array[@values.Vec3]) -> Bool {
  guard points.get(0) is Some(a) else { return true }
  let mut far = a
  for p in points {
    if distance(p, a) > distance(far, a) {
      far = p
    }
  }
  guard @geom.vector_unit(far - a) is Some(d) else { return true }
  points.iter().all(p => (p - a).cross(d).len() <= 0.01 * 2.0 * BODY_TOL)
}

///|
/// The loft through `sections`, of degree `degree` across them at most.
fn skinned(
  sections : Array[Section],
  degree : Int32,
  measured : Bool,
  ends : Ends,
) -> Solid raise LoftError {
  if ends is Free && planar_sides(sections) is Some(made) {
    return made
  }
  // a planar face's loop begins with the last of the curves it was given
  let sections = sections.map(s => {
    ..s,
    loops: s.loops.map(l => {
      let n = l.length()
      Array::makei(n, i => l[(i + n - 1) % n])
    }),
  })
  // conditioned against the plain loft the sections keep the starts they were matched with
  let sections = if ends is Leaving(_, _) {
    sections
  } else {
    started(sections)
  }
  let first = at(sections, 0)
  let layers : Array[Array[SectionCurve]] = []
  for j in 0..<first.loops.length() {
    layers.push(sections.map(s => joined_runs(at(s.loops, j))))
  }
  let planes = sections.map(s => (s.origin, s.normal))
  let tol = 2.0 * BODY_TOL
  let skins = match ends {
    Free =>
      unconditioned(layers, degree, planes, tol, measured, chord_ends=true).0
    Square(a, b) => square_skins(layers, planes, (a, b), tol, measured)
    Leaving(a, b) =>
      leaving_skins(layers, (a, b), tol, measured, planes, degree)
  }
  assembled(sections, skins.map(s => s.refined()), ends is Square(_, _))
}

///|
/// A loft of two sections of lines in equal number whose every side is flat: the sides as
/// planar faces on their lines. Where the sections share a corner the side there is a triangle,
/// and where they share a whole edge there is none. `None` for any other loft.
fn planar_sides(sections : Array[Section]) -> Solid? raise LoftError {
  guard sections is [{ loops: [first], .. } as a, { loops: [second], .. } as b] else {
    return None
  }
  let n = first.length()
  if n != second.length() ||
    n < 3 ||
    !first.iter().all(r => r.curve.is_straight()) ||
    !second.iter().all(r => r.curve.is_straight()) {
    return None
  }
  let bottom : Array[@values.Vec3] = []
  let top : Array[@values.Vec3] = []
  for r in first {
    bottom.push(r.curve.first())
  }
  for r in second {
    top.push(r.curve.first())
  }
  let sides : Array[(Array[@values.Vec3], FaceOrigin)] = []
  for i in 0..<n {
    let j = (i + 1) % n
    let pts : Array[@values.Vec3] = []
    for p in [bottom[i], bottom[j], top[j], top[i]] {
      if !(pts.last() is Some(q) && distance(p, q) <= 1.0e-9) {
        pts.push(p)
      }
    }
    if pts.length() > 1 && distance(pts[0], pts[pts.length() - 1]) <= 1.0e-9 {
      ignore(pts.pop())
    }
    let origin = Side(loop_=0, segments=[first[i].numbers, second[i].numbers])
    match pts {
      [p0, p1, p2, p3] => {
        let normal = (p1 - p0).cross(p2 - p0)
        let far = fmax(
          fmax(distance(p0, p1), distance(p1, p2)),
          distance(p2, p0),
        )
        guard @geom.vector_unit(normal) is Some(unit) else { return None }
        let size = fmax(far, distance(p0, p3))
        if unit.dot(p3 - p0).abs() > 1.0e-9 * size {
          return None
        }
        sides.push((pts, origin))
      }
      [_, _, _] => sides.push((pts, origin))
      _ => ()
    }
  }
  if sides.is_empty() {
    return None
  }
  let round = (pts : Array[@values.Vec3]) => {
    Array::makei(pts.length(), i => {
      Straight(pts[i], pts[(i + 1) % pts.length()])
    })
  }
  // twice the area of a ring, along its normal
  let area = (pts : Array[@values.Vec3]) => {
    let mut sum = v3(0.0, 0.0, 0.0)
    for i in 1..<(pts.length() - 1) {
      sum = sum + (pts[i] - pts[0]).cross(pts[i + 1] - pts[0])
    }
    sum
  }
  let toward = b.origin - a.origin
  let out = if area(bottom).dot(toward) >= 0.0 { 1.0 } else { -1.0 }
  let work = Work::new()
  work.add_flat([round(bottom)], area(bottom).scale(-out), StartCap)
  work.add_flat([round(top)], area(top).scale(out), EndCap)
  for s in sides {
    work.add_flat([round(s.0)], area(s.0).scale(out), s.1)
  }
  let made = work.closed() catch {
    // what the flat faces don't close, the skin takes
    _ => return None
  }
  Some(made)
}
