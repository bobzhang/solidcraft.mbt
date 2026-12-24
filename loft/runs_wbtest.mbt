// Ported from solidcore-sweep: the tests of sweep/loft_sections/runs.rs.

///|
fn cubic3(p : Array[(Double, Double, Double)]) -> SectionCurve {
  {
    degree: 3,
    knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
    points: p.map(q => hp(q.0, q.1, q.2, 1.0)),
  }
}

///|
/// The point of a section curve at `u`.
fn curve_point(c : SectionCurve, u : Double) -> @values.Vec3 raise LoftError {
  let (spans, widths) = beziers(c)
  let mut start = c.knots[c.degree]
  for i, s in spans {
    let w = widths[i]
    if u <= start + w || i + 1 == spans.length() {
      let (l, _) = split_span(s, clamp((u - start) / w, 0.0, 1.0))
      return h_point(l[l.length() - 1])
    }
    start = start + w
  }
  raise Failed("no span")
}

///|
/// The natural chord-length cubic through `pts` as Bézier spans (the sketch's fit spline).
fn fit_pieces(
  pts : Array[(Double, Double)],
  z : Double,
) -> Array[SectionCurve] raise {
  @fit.fit_beziers(pts.map(p => v2(p.0, p.1))).map(s => {
    match s {
      Cubic(p0~, p1~, p2~, p3~) =>
        cubic3([p0, p1, p2, p3].map(q => (q.x, q.y, z)))
      _ => cubic3([])
    }
  })
}

///|
fn chords(pts : Array[(Double, Double)]) -> Array[Double] {
  Array::makei(pts.length() - 1, i => {
    let dx = pts[i + 1].0 - pts[i].0
    let dy = pts[i + 1].1 - pts[i].1
    (dx * dx + dy * dy).sqrt()
  })
}

///|
test "a fit spline's spans join into one C2 curve on chord knots" {
  let pts = [
    (0.0, -598.27),
    (677.78, -566.21),
    (1217.13, -396.47),
    (1650.0, 1200.0),
  ]
  let pieces = fit_pieces(pts, 0.0)
  let section : RunSection = { pieces, joins: [true, true, true], }
  let runs = loft_runs([section], false, true)
  assert_eq(runs[0].length(), 1)
  let run = runs[0][0]
  let c = run.curve
  assert_eq(run.pieces, [0, 1, 2])
  assert_eq(c.knots.length(), c.points.length() + 4)
  let inner = interior(3, c.knots)
  assert_eq(inner.map(e => e.1), [1, 1])
  let ch = chords(pts)
  let total = sum_of(ch)
  assert_true((inner[0].0 - ch[0] / total).abs() < 1.0e-9)
  assert_true((inner[1].0 - (ch[0] + ch[1]) / total).abs() < 1.0e-9)
  let mut before = 0.0
  for k, piece in pieces {
    for j in 0..<=10 {
      let t = j.to_double() / 10.0
      let u = (before + t * ch[k]) / total
      assert_true((curve_point(c, u) - curve_point(piece, t)).len() < 1.0e-9)
    }
    before = before + ch[k]
  }
}

///|
fn cut_curve(c : SectionCurve, t : Double) -> (SectionCurve, SectionCurve) {
  let (l, r) = split_span(c.points, t)
  ({ ..c, points: l, }, { ..c, points: r, })
}

///|
test "a cut no curve needs shares no knot and leaves no crease" {
  let a = [(0.0, 0.0), (10.0, 4.0), (20.0, 3.0), (30.0, 0.0)]
  let b = [(0.0, 0.0), (7.0, 5.0), (15.0, 6.0), (23.0, 4.0), (30.0, 0.0)]
  let ca = chords(a)
  let cb = chords(b)
  let ta = sum_of(ca)
  let tb = sum_of(cb)
  let joint = (cb[0] + cb[1]) / tb
  let t = (joint * ta + 1.0e-9 * ta - ca[0]) / ca[1]
  assert_true(t > 0.1 && t < 0.9)
  let p = fit_pieces(a, 0.0)
  let (l, r) = cut_curve(p[1], t)
  let pieces = [p[0], l, r, p[2]]
  let sections : Array[RunSection] = [
    { pieces, joins: [true, true, true, true], },
    { pieces: fit_pieces(b, 10.0), joins: [true, true, true, true], },
  ]
  for section in loft_runs(sections, false, true) {
    assert_eq(section.length(), 1)
    let knots = interior(3, section[0].curve.knots)
    assert_true(knots.iter().all(e => e.1 == 1))
  }
}

///|
test "a cut past the mean of a shared knot moves with its joint" {
  let a = [(0.0, 0.0), (0.01, 0.004), (0.02, 0.003), (0.03, 0.003)]
  let ca = chords(a)
  let ta = sum_of(ca)
  let ja = ca[0] / ta
  let b = a.copy()
  b[3] = (b[3].0 + 6.0e-5 * ta * ta / (ca[0] - 6.0e-5 * ta), b[3].1)
  let cb = chords(b)
  let jb = cb[0] / sum_of(cb)
  assert_true((ja - jb - 6.0e-5).abs() < 1.0e-12)
  let t = (ja - 1.0e-5) * ta / ca[0]
  let p = fit_pieces(a, 0.0)
  let (l, r) = cut_curve(p[0], t)
  let sections : Array[RunSection] = [
    { pieces: [l, r, p[1], p[2]], joins: [true, true, true, true], },
    { pieces: fit_pieces(b, 0.01), joins: [true, true, true], },
  ]
  for section in loft_runs(sections, false, true) {
    assert_eq(section.length(), 1)
    assert_eq(interior(3, section[0].curve.knots).length(), 3)
  }
}

///|
test "unneeded breaks follow the needed ones round them" {
  let moved = [0.2, 0.3, 0.5, 0.8]
  carry_unneeded(moved, [0.2, 0.4, 0.5, 0.8], [false, true, false, false])
  let want = [0.15, 0.3, 0.3 + 0.1 * 0.7 / 0.6, 0.3 + 0.4 * 0.7 / 0.6]
  for i, m in moved {
    assert_true((m - want[i]).abs() < 1.0e-15)
  }
  let tiny = [1.0e-200, 2.0e-200]
  carry_unneeded(tiny, [1.0e-200, 2.0e-200], [false, true])
  assert_true(tiny[0] > 0.0 && tiny[0] < tiny[1])
}

///|
test "a profile's pieces join on their own points at the speed they meet" {
  let s = 0.7071067811865476
  let a = [hp(2.0, 0.0, 0.0, 1.0), hp(2.0, 2.0, 0.0, s), hp(0.0, 2.0, 0.0, 1.0)]
  let b = [
    hp(0.0, 2.0, 0.0, 2.0),
    hp(-2.0, 2.0, 0.0, 2.0 * s),
    hp(-2.0, 0.0, 0.0, 2.0),
  ]
  let c = joined_pieces([(2, a), (2, b)])
  assert_eq(c.degree, 2)
  assert_eq(c.knots, [0.0, 0.0, 0.0, 1.0, 1.0, 2.0, 2.0, 2.0])
  assert_eq(c.points, [
    a[0],
    a[1],
    a[2],
    hp(-2.0, 2.0, 0.0, s),
    hp(-2.0, 0.0, 0.0, 1.0),
  ])
  let a = [0.0, 1.0, 2.0, 3.0].map(x => hp(x, 0.0, 0.0, 1.0))
  let b = [3.0, 5.0, 7.0, 9.0].map(x => hp(x, 0.0, 0.0, 1.0))
  let c = joined_pieces([(3, a), (3, b)])
  assert_eq(c.knots, [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0])
  assert_eq(c.points, [a[0], a[1], a[2], a[3], b[1], b[2], b[3]])
  let (l, r) = split_span(
    cubic3([(0.0, 0.0, 0.0), (3.0, 1.0, 0.0), (0.0, 1.0, 0.0), (3.0, 0.0, 0.0)]).points,
    0.5,
  )
  let c = joined_pieces([(3, l), (3, r)])
  assert_eq(c.knots, [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 2.0, 2.0, 2.0, 2.0])
  let line = [hp(3.0, 0.0, 0.0, 1.0), hp(9.0, 0.0, 0.0, 1.0)]
  for
    bad in [
      ([] : Array[(Int32, Array[@geom.HPoint])]),
      [(3, a), (1, line)],
      [(3, a), (2, b)],
      [(0, [line[0]])],
    ] {
    let refused = try {
      ignore(joined_pieces(bad))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(refused)
  }
}

///|
test "corners cut runs and fewer runs are halved" {
  let l1 = cubic3([
    (0.0, 0.0, 0.0),
    (1.0, 0.0, 0.0),
    (2.0, 0.0, 0.0),
    (3.0, 0.0, 0.0),
  ])
  let l2 = cubic3([
    (3.0, 0.0, 0.0),
    (3.0, 1.0, 0.0),
    (3.0, 2.0, 0.0),
    (3.0, 3.0, 0.0),
  ])
  let corner : RunSection = { pieces: [l1, l2], joins: [false, true], }
  let smooth : RunSection = {
    pieces: fit_pieces([(0.0, 0.0), (2.0, 1.0), (3.0, 3.0)], 4.0),
    joins: [false, true],
  }
  let runs = loft_runs([corner, smooth], false, true)
  assert_eq(runs[0].length(), 2)
  assert_eq(runs[1].length(), 2)
  assert_eq(runs[0][0].pieces, [0])
  assert_eq(runs[0][0].given, None)
  assert_eq(runs[0][0].curve.knots, runs[1][0].curve.knots)
  assert_eq(runs[1][0].pieces, [0, 1])
  assert_eq(runs[1][1].pieces, [0, 1])
  for run in runs[1] {
    assert_true(strays(smooth, run) < 1.0e-9)
  }
}

///|
test "composing with the identity elevates the degree" {
  let span = [
    (0.0, 0.0, 0.0),
    (1.0, 2.0, 0.0),
    (3.0, 2.0, 1.0),
    (4.0, 0.0, 1.0),
  ].map(q => hp(q.0, q.1, q.2, 1.0))
  let out = compose(span, [0.0, 0.5, 1.0], [1.0, 1.0, 1.0])
  assert_eq(out.length(), 7)
  for i in 0..<=8 {
    let t = i.to_double() / 8.0
    let a = split_span(out, t).0
    let b = split_span(span, t).0
    assert_true((h_point(a[6]) - h_point(b[3])).len() < 1.0e-14)
  }
}

///|
/// A circular arc from `a` to `b` about `c` (under 180°), as a rational quadratic.
fn arc3(c : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> SectionCurve {
  let ua = a - c
  let ub = b - c
  let r = ua.len()
  let w = ((1.0 + ua.dot(ub) / (r * r)) / 2.0).sqrt()
  let mid = ua + ub
  let apex = mid.scale(r / w / mid.len())
  {
    degree: 2,
    knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    points: [
      hp(a.x, a.y, a.z, 1.0),
      hp((c.x + apex.x) * w, (c.y + apex.y) * w, (c.z + apex.z) * w, w),
      hp(b.x, b.y, b.z, 1.0),
    ],
  }
}

///|
fn line3(a : @values.Vec3, b : @values.Vec3) -> SectionCurve {
  {
    degree: 1,
    knots: [0.0, 0.0, 1.0, 1.0],
    points: [hp(a.x, a.y, a.z, 1.0), hp(b.x, b.y, b.z, 1.0)],
  }
}

///|
/// A rounded rectangle `w` by `h` with corners of radius `r` on the plane x = `x`, turned by
/// `rot` in it: four lines and four quarter arcs, each drawn on its own.
fn rounded_rectangle(
  x : Double,
  w : Double,
  h : Double,
  r : Double,
  rot : Double,
) -> RunSection {
  let c = @det.cos(rot)
  let s = @det.sin(rot)
  let p = (y : Double, z : Double) => v3(x, c * y - s * z, s * y + c * z)
  let a = w / 2.0
  let b = h / 2.0
  let pieces = [
    line3(p(-a + r, -b), p(a - r, -b)),
    arc3(p(a - r, -b + r), p(a - r, -b), p(a, -b + r)),
    line3(p(a, -b + r), p(a, b - r)),
    arc3(p(a - r, b - r), p(a, b - r), p(a - r, b)),
    line3(p(a - r, b), p(-a + r, b)),
    arc3(p(-a + r, b - r), p(-a + r, b), p(-a, b - r)),
    line3(p(-a, b - r), p(-a, -b + r)),
    arc3(p(-a + r, -b + r), p(-a, -b + r), p(-a + r, -b)),
  ]
  { joins: pieces.map(_ => false), pieces, }
}

///|
/// A closed curve of six cubics through six points of an ellipse, tangent at each point, the
/// derivative after joint j `ratio(j)` times the one before, each cubic drawn on its own.
fn creased_section(
  a : Double,
  b : Double,
  z : Double,
  ratio : (Int32) -> Double,
) -> RunSection {
  let n = 6
  let angle = (j : Int32) => TAU * (j % n).to_double() / n.to_double()
  let pt = (j : Int32) => v3(a * @det.cos(angle(j)), b * @det.sin(angle(j)), z)
  let tangent = (j : Int32) => {
    let t = v3(-a * @det.sin(angle(j)), b * @det.cos(angle(j)), 0.0)
    t.scale(1.0 / t.len())
  }
  let before = (j : Int32) => (pt(j) - pt(j + n - 1)).len()
  let after = (j : Int32) => ratio(j % n) * before(j)
  let h = (v : @values.Vec3) => (v.x, v.y, v.z)
  {
    joins: Array::make(n, false),
    pieces: Array::makei(n, j => {
      cubic3([
        h(pt(j)),
        h(pt(j) + tangent(j).scale(after(j) / 3.0)),
        h(pt(j + 1) - tangent(j + 1).scale(before(j + 1) / 3.0)),
        h(pt(j + 1)),
      ])
    }),
  }
}

///|
/// The worst disagreement between the sections, at every joint of their runs, of the speed
/// ratio (relative) and of `w'/w(+) − ratio · w'/w(−)`.
fn joint_disagreement(
  runs : Array[Array[SectionRun]],
  loops : Array[(Int32, Int32)],
  closed : Bool,
) -> Double {
  let side = (c : SectionCurve, at_end : Bool) => {
    let p = c.degree
    let n = c.points.length()
    let (a, b, span) = if at_end {
      (c.points[n - 2], c.points[n - 1], c.knots[n + p - 1] - c.knots[n - 1])
    } else {
      (c.points[0], c.points[1], c.knots[p + 1] - c.knots[1])
    }
    let f = p.to_double() / span
    let d = hp(
      (b.x - a.x) * f,
      (b.y - a.y) * f,
      (b.z - a.z) * f,
      (b.w - a.w) * f,
    )
    let h = if at_end { b } else { a }
    ((v3(d.x, d.y, d.z) - h_point(h).scale(d.w)).scale(1.0 / h.w), d.w / h.w)
  }
  let mut worst = 0.0
  for j in joints(loops, closed) {
    let mut first = (0.0, 0.0)
    for i, s in runs {
      let (dl, wl) = side(s[j.0].curve, true)
      let (dr, wr) = side(s[j.1].curve, false)
      let rho = dr.len() / dl.len()
      let x = (rho, wr - rho * wl)
      if i == 0 {
        first = x
      }
      worst = fmax(
        worst,
        fmax((x.0 / first.0 - 1.0).abs(), (x.1 - first.1).abs()),
      )
    }
  }
  worst
}

///|
fn as_given(sections : Array[RunSection]) -> Array[Array[SectionRun]] {
  sections.map(s => {
    Array::makei(s.pieces.length(), i => {
      curve: normalized(s.pieces[i]),
      pieces: [i],
      given: Some(i),
    })
  })
}

///|
/// The farthest a run's curve strays from the pieces it covers.
fn strays(given : RunSection, run : SectionRun) -> Double raise LoftError {
  let mut worst = 0.0
  for i in 0..<=64 {
    let q = curve_point(run.curve, i.to_double() / 64.0)
    let mut near = @double.infinity
    for k in run.pieces {
      let d = t => (curve_point(given.pieces[k], t) - q).len()
      let mut j = 0
      let mut least = @double.infinity
      for s in 0..<=256 {
        let x = d(s.to_double() / 256.0)
        if x < least {
          least = x
          j = s
        }
      }
      let mut lo = fmax(j.to_double() - 1.0, 0.0) / 256.0
      let mut hi = fmin(j.to_double() + 1.0, 256.0) / 256.0
      for _ in 0..<100 {
        let x = hi - 0.618 * (hi - lo)
        let y = lo + 0.618 * (hi - lo)
        if d(x) < d(y) {
          hi = y
        } else {
          lo = x
        }
      }
      near = fmin(near, d(0.5 * (lo + hi)))
    }
    worst = fmax(worst, near)
  }
  worst
}

///|
test "rounded rectangles of other radii are made tangent across every joint" {
  let sections = [
    rounded_rectangle(0.0, 60.0, 40.0, 5.0, 0.0),
    rounded_rectangle(60.0, 50.0, 50.0, 20.0, 0.35),
    rounded_rectangle(120.0, 80.0, 30.0, 2.0, -0.2),
  ]
  assert_true(joint_disagreement(as_given(sections), [(0, 8)], true) > 0.1)
  let runs = loft_runs(sections, true, true)
  assert_true(joint_disagreement(runs, [(0, 8)], true) < 1.0e-9)
  for i, given in sections {
    assert_eq(runs[i].length(), 8)
    for run in runs[i] {
      let piece = given.pieces[run.pieces[0]]
      if piece.degree == 1 {
        assert_eq(run.given, run.pieces.get(0))
        assert_eq(numbers_in(run.curve), numbers_in(normalized(piece)))
      } else {
        assert_eq(run.curve.degree, 4)
      }
      assert_true(strays(given, run) < 1.0e-9)
    }
  }
}

///|
test "nearly equal ratios are left or matched on shared breaks" {
  for x in [(1.0e-7, false), (1.0e-5, true)] {
    let (d, matched) = x
    let pattern = d => j => 1.0 + d * (if j % 2 == 0 { 1.0 } else { -0.5 })
    let sections = [
      creased_section(15.0, 10.0, 0.0, pattern(0.0)),
      creased_section(20.0, 12.0, 10.0, pattern(d)),
    ]
    let runs = loft_runs(sections, true, true)
    if !matched {
      assert_eq(plainly(runs), plainly(as_given(sections)))
      continue
    }
    assert_true(joint_disagreement(runs, [(0, 6)], true) < 1.0e-9)
    let mut least = @double.infinity
    for s in runs {
      for r in s {
        assert_eq(r.curve.degree, 6)
        least = fmin(least, least_gap([r.curve.points]))
      }
    }
    assert_true(least > 0.1)
  }
}

///|
test "a hole's joints are its own loop's" {
  let holed = (x, r, hr, rot) => {
    let outer = rounded_rectangle(x, 60.0, 40.0, r, rot)
    let hole = rounded_rectangle(x, 30.0, 16.0, hr, -rot)
    (
      { joins: Array::make(16, false), pieces: outer.pieces + hole.pieces, } :
      RunSection)
  }
  let sections = [holed(0.0, 5.0, 2.0, 0.0), holed(60.0, 15.0, 6.0, 0.3)]
  let loops = [(0, 8), (8, 16)]
  assert_true(joint_disagreement(as_given(sections), loops, true) > 0.1)
  let runs = loft_runs(sections, true, true)
  assert_true(runs.iter().all(r => r.length() == 16))
  assert_true(joint_disagreement(runs, loops, true) < 1.0e-9)
}

///|
test "a joint that cannot be matched is left and the others are not" {
  let section = (z, a, r, b, big) => {
    let p = (x, y) => v3(x, y, z)
    let w = 10.0
    let conic : SectionCurve = {
      degree: 2,
      knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
      points: [hp(0.0, 0.0, z, 1.0), hp(r * w, 0.0, z * w, w), hp(r, r, z, 1.0)],
    }
    let pieces = [
      line3(p(-a, 0.0), p(0.0, 0.0)),
      conic,
      line3(p(r, r), p(r, r + b)),
      arc3(p(r - big, r + b), p(r, r + b), p(r - big, r + b + big)),
      line3(p(r - big, r + b + big), p(r - big - a, r + b + big)),
    ]
    ({ joins: pieces.map(_ => false), pieces, } : RunSection)
  }
  let sections = [
    section(0.0, 10.0, 4.0, 8.0, 5.0),
    section(20.0, 15.0, 6.0, 5.0, 12.0),
    section(40.0, 8.0, 3.0, 12.0, 7.0),
  ]
  let runs = loft_runs(sections, false, true)
  for i, given in sections {
    assert_eq(runs[i][1].given, Some(1))
    assert_eq(
      numbers_in(runs[i][1].curve),
      numbers_in(normalized(given.pieces[1])),
    )
    assert_eq(runs[i][3].curve.degree, 4)
  }
  assert_true(joint_disagreement(runs, [(2, 5)], false) < 1.0e-9)
}

///|
test "a tiny circle far from the origin is kept without recomposition" {
  let circle = (o : @values.Vec3, r : Double) => {
    let c = 0.7071067811865476
    let points = [
      (1.0, 0.0, 1.0),
      (1.0, 1.0, c),
      (0.0, 1.0, 1.0),
      (-1.0, 1.0, c),
      (-1.0, 0.0, 1.0),
      (-1.0, -1.0, c),
      (0.0, -1.0, 1.0),
      (1.0, -1.0, c),
      (1.0, 0.0, 1.0),
    ].map(q => hp((o.x + r * q.0) * q.2, (o.y + r * q.1) * q.2, o.z * q.2, q.2))
    let curve : SectionCurve = {
      degree: 2,
      knots: [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0],
      points,
    }
    ({ pieces: [curve], joins: [false], } : RunSection)
  }
  for
    o in [
      v3(0.0, -200_000.0, 0.0),
      v3(100_000.0, -200_000.0, 50_000.0),
      v3(0.0, -400_000.0, 0.0),
    ] {
    let sections = [
      circle(o, 15.00002),
      circle(v3(o.x, o.y, o.z + 20.0), 2.0e-5),
    ]
    assert_eq(
      plainly(loft_runs(sections, true, true)),
      plainly(as_given(sections)),
    )
  }
}

///|
test "an uncertain section does not mask a mismatch between other sections" {
  let two = (z, l, r) => {
    let left = cubic3([
      (-3.0 * l, 0.0, z),
      (-2.0 * l, 0.0, z),
      (-l, 0.0, z),
      (0.0, 0.0, z),
    ])
    let right = cubic3([
      (0.0, 0.0, z),
      (r, 0.0, z),
      (2.0 * r, 0.0, z),
      (3.0 * r, 0.0, z),
    ])
    ({ pieces: [left, right], joins: [false, false], } : RunSection)
  }
  let chains : Array[Array[Chain]] = []
  for
    s in [
      two(0.0, 10.0, 10.0),
      two(10.0, 10.0, 10.1),
      two(1.0e9, 1.0e-4, 1.0e-4),
    ] {
    chains.push(s.chains(false).0)
  }
  assert_true(joint_kind(chains, 0, 1) is Matched(_))
}

///|
/// A curve as a sweep's profile gives it: control points beside their weights.
priv struct WeightedCurve {
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
/// Bézier pieces of one degree, each its control points beside their weights, each starting
/// where the one before ends, as the one B-spline they are, exactly. Lofts do not need it (sweeps
/// do in the original); it is here for its tests of the knots' removal.
fn joined_pieces(
  pieces : Array[(Int32, Array[@geom.HPoint])],
) -> WeightedCurve raise LoftError {
  let not_one = "the pieces of one curve are not Béziers of one degree"
  let xyz = (q : @geom.HPoint) => v3(q.x, q.y, q.z)
  guard pieces.get(0) is Some((degree, _)) else { raise Invalid(not_one) }
  let points : Array[@geom.HPoint] = []
  let knots : Array[Double] = []
  let mut from = 0.0
  let mut span = 1.0
  for piece in pieces {
    let (d, ps) = piece
    guard d == degree && ps.length() == d + 1 && d > 0 else {
      raise Invalid(not_one)
    }
    if points.is_empty() {
      points.append(ps)
      for _ in 0..<ps.length() {
        knots.push(0.0)
      }
      continue
    }
    let last = at(points, points.length() - 1)
    let before = at(points, points.length() - 2)
    let first = ps[0]
    let second = ps[1]
    let scale = last.w / first.w
    guard scale.is_finite() && scale > 0.0 else { raise Invalid(not_one) }
    let ending = (xyz(last) - xyz(before))
      .scale(before.w / last.w)
      .scale(1.0 / span)
    let starting = (xyz(second) - xyz(first)).scale(second.w / first.w)
    let next = starting.len() / ending.len()
    from = from + span
    span = if next.is_finite() && next > 0.0 { next } else { 1.0 }
    for i in 1..<ps.length() {
      let q = ps[i]
      points.push(hp(q.x, q.y, q.z, q.w * scale))
    }
    for _ in 0..<d {
      knots.push(from)
    }
  }
  for _ in 0..<=degree {
    knots.push(from + span)
  }
  { degree, knots, points, }
}

///|
/// A curve's numbers, to compare: its degree, knots and points.
fn numbers_in(
  c : SectionCurve,
) -> (Int32, Array[Double], Array[(Double, Double, Double, Double)]) {
  (c.degree, c.knots, c.points.map(h => (h.x, h.y, h.z, h.w)))
}

///|
fn plainly(
  runs : Array[Array[SectionRun]],
) -> Array[
  Array[
    (
      (Int32, Array[Double], Array[(Double, Double, Double, Double)]),
      Array[Int32],
      Int32?,
    ),
  ],
] {
  runs.map(s => s.map(r => (numbers_in(r.curve), r.pieces, r.given)))
}
