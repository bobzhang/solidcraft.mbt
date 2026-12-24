// Ported from crates/kernel-solidcore/src/freeform.rs (`net`, `segment`) and
// smlib_sweeps.rs (`curve`, `loft_joins`, `loft_section_curves`, `loft_degree`): a matched
// section's segments as the curves the skin goes through.

///|
/// How sharply a Bézier piece's control polygon may turn back between neighbouring steps before
/// the original halves it (cosine of the turn, 160°).
const UNFOLD_TURN : Double = -0.9396926207859084

///|
/// How sharply a closed run of pieces of one curve may turn back where it meets its own start
/// before it is broken (cosine of the turn, 169.9°).
const SEAM_TURN : Double = -0.9845031799744367

///|
/// An arc as a rational quadratic of `m` equal spans on [0, 1].
fn arc_curve(
  plane : @values.Plane,
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
  m : Int32,
) -> SectionCurve {
  let d = sweep / m.to_double()
  let place = (a : Double, r : Double, w : Double) => {
    let p = plane.to_world(center + from_angle(a).scale(r))
    hp(p.x * w, p.y * w, p.z * w, w)
  }
  let w = @det.cos(d / 2.0)
  let points = [place(start, radius, 1.0)]
  let knots = [0.0, 0.0, 0.0]
  for j in 0..<m {
    let a0 = start + d * j.to_double()
    points.push(place(a0 + d / 2.0, radius / w, w))
    points.push(place(a0 + d, radius, 1.0))
    if j + 1 < m {
      let u = (j + 1).to_double() / m.to_double()
      knots.push(u)
      knots.push(u)
    }
  }
  for _ in 0..<3 {
    knots.push(1.0)
  }
  { degree: 2, knots, points, }
}

///|
/// The segment in space, on [0, 1]. An arc taken alone has a span for every quarter turn or
/// less, measured with a degree to spare as the kernel does, one in a run without.
fn segment_curve(
  plane : @values.Plane,
  s : @values.Seg2,
  given : Bool,
) -> SectionCurve raise LoftError {
  let bezier = (points : Array[@values.Vec2], w : Array[Double]) => {
    let p = points.length() - 1
    let c : SectionCurve = {
      degree: p,
      knots: Array::makei(2 * p + 2, i => if i <= p { 0.0 } else { 1.0 }),
      points: points.mapi((i, q) => {
        let r = plane.to_world(q)
        hp(r.x * w[i], r.y * w[i], r.z * w[i], w[i])
      }),
    }
    c
  }
  let ones = [1.0, 1.0, 1.0, 1.0]
  let c = match s {
    Line(a~, b~) => {
      if !(dist(a, b) > 0.0) {
        raise Invalid("a profile line has no length")
      }
      bezier([a, b], ones)
    }
    Arc(center~, radius~, start~, sweep~) => {
      if !(radius.is_finite() &&
        radius > 0.0 &&
        sweep.is_finite() &&
        sweep != 0.0 &&
        sweep.abs() <= TAU * (1.0 + 1.0e-9)) {
        raise Invalid(
          "an arc with no radius or turn, or turning more than once",
        )
      }
      let sweep = clamp(sweep, -TAU, TAU)
      let degrees = sweep.abs() * 180.0 / PI
      let m = if given {
        if degrees < 91.0 {
          1
        } else if degrees < 181.0 {
          2
        } else if degrees <= 271.0 {
          3
        } else {
          4
        }
      } else {
        let q = (sweep.abs() / (PI / 2.0) - 1.0e-9).ceil()
        if q < 1.0 {
          1
        } else {
          q.to_int()
        }
      }
      arc_curve(plane, center, radius, start, sweep, m)
    }
    Cubic(p0~, p1~, p2~, p3~) => bezier([p0, p1, p2, p3], ones)
    Conic(a~, apex~, b~, w~) => {
      if !(w.is_finite() && w > 0.0) {
        raise Invalid("a conic's weight must be positive")
      }
      bezier([a, apex, b], [1.0, w, 1.0])
    }
    Bezier(p) => {
      if p.length() < 2 {
        raise Invalid("Bézier degree")
      }
      bezier(p, Array::make(p.length(), 1.0))
    }
  }
  guard c.points.iter().all(h_finite) else {
    raise Invalid("a profile curve is not finite")
  }
  c
}

///|
/// Whether the control polygon turns back by more than `UNFOLD_TURN` between two steps, a step
/// too short to have a direction passed over.
fn SectionCurve::unfolds(self : SectionCurve) -> Bool {
  let points = self.points.map(h_point)
  let mut size = 1.0
  for p in points {
    size = fmax(size, p.len())
  }
  let mut last : @values.Vec3? = None
  for i in 1..<points.length() {
    let d = points[i] - points[i - 1]
    if !(d.len() > size * 1.0e-12) {
      continue
    }
    let step = d.scale(1.0 / d.len())
    if last is Some(l) && l.dot(step) < UNFOLD_TURN {
      return true
    }
    last = Some(step)
  }
  false
}

///|
/// The matched sections of one loop as the skin's runs, one curve each. `joins` says which
/// segments go on the run of the one before. Neighbouring runs that meet without a corner meet
/// at one speed, unless not `smoothed`. A run of one segment is that segment's curve as the skin
/// takes it, or for `rails` as it is.
fn section_runs(
  planes : Array[@values.Plane],
  sections : Array[MatchedSection],
  smoothed~ : Bool = true,
  rails~ : Bool = false,
) -> Array[Array[Run]] raise LoftError {
  let joins = at(sections, 0).joins.copy()
  for s, section in sections {
    for x in section.segs {
      if !is_plain(x) && segment_curve(planes[s], x, true).unfolds() {
        raise Unsupported(
          "a loft section curve whose control points turn back on themselves",
        )
      }
    }
  }
  // a closed run that turns back where it meets its own start is broken half-way round
  if joins.contains(true) {
    for section in sections {
      let segs = section.segs
      let mut i = 0
      while i < segs.length() {
        let mut j = i + 1
        while j < segs.length() && joins[j] {
          j = j + 1
        }
        if j - i > 1 && !is_plain(segs[j - 1]) && !is_plain(segs[i]) {
          let x = segs[j - 1]
          let y = segs[i]
          let start = seg_start(y)
          if dist(seg_end(x), start) <= 1.0e-9 * (1.0 + len_of(start)) &&
            dot2(seg_tangent(x, 1.0), seg_tangent(y, 0.0)) < SEAM_TURN {
            joins[i + (j - i) / 2] = false
          }
        }
        i = j
      }
    }
  }
  let given : Array[RunSection] = []
  for s, section in sections {
    let pieces : Array[SectionCurve] = []
    for x in section.segs {
      pieces.push(segment_curve(planes[s], x, false))
    }
    given.push({ pieces, joins, })
  }
  let made = loft_runs(given, true, smoothed)
  let out : Array[Array[Run]] = []
  for s, runs in made {
    let section = sections[s]
    let row : Array[Run] = []
    for r in runs {
      let numbers = united(r.pieces.map(i => section.from[i]))
      let curve = match r.given {
        Some(_) if rails => r.curve
        Some(i) => segment_curve(planes[s], at(section.segs, i), true)
        None => {
          if r.curve.unfolds() && r.pieces.length() == 1 {
            raise Unsupported(
              "a loft section curve made tangent whose control points turn back on themselves",
            )
          }
          r.curve
        }
      }
      row.push({ curve, numbers, })
    }
    out.push(row)
  }
  out
}

///|
/// Ruled between two sections, else smooth through them (cubic from four).
fn loft_degree(sections : Int32) -> Int32 {
  if sections <= 2 {
    1
  } else if sections == 3 {
    2
  } else {
    3
  }
}
