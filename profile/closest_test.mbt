///|
/// The least distance from `p` to `n + 1` points along `s`.
fn dense(s : @values.Seg2, p : @values.Vec2, n : Int32) -> Double {
  let mut least = inf
  for i in 0..<(n + 1) {
    let d = s.point_at(i.to_double() / n.to_double()).dist(p)
    if d < least {
      least = d
    }
  }
  least
}

///|
test "closest line projection and degeneracy" {
  let base = line(v(-3.0, 4.0), v(7.0, 4.0))
  for pair in [(v(-9.0, 20.0), 0.0), (v(2.0, -5.0), 0.5), (v(15.0, 4.0), 1.0)] {
    let (p, t) = pair
    assert_eq(base.closest_param(p), t)
    assert_eq(base.reversed().closest_param(p), 1.0 - t)
  }
  let a = v(1.0e100, -1.0e100)
  let b = a + v(1.0e90, 2.0e90)
  assert_true(close(line(a, b).closest_param(a.lerp(b, 0.5)), 0.5, 1.0e-6))
  assert_eq(line(a, a).closest_param(zero), 0.0)
  let tiny = line(zero, v(1.0e-12, 0.0))
  assert_eq(tiny.closest_param(v(0.5e-12, 1.0)), 0.5)
  for l in [base, base.reversed(), tiny] {
    for k in 0..<53 {
      let p = v(
        (k * 17 % 37).to_double() - 18.0,
        (k * 31 % 29).to_double() - 14.0,
      )
      let closest = l.point_at(l.closest_param(p)).dist(p)
      assert_true(closest <= dense(l, p, 8192) + 1.0e-12)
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
fn sampled_closest(s : @values.Seg2, p : @values.Vec2) -> Double {
  let mut t = 0.0
  let mut least = s.point_at(0.0).dist(p)
  for i in 1..<65 {
    let x = i.to_double() / 64.0
    let d = s.point_at(x).dist(p)
    if d < least {
      t = x
      least = d
    }
  }
  for _ in 0..<30 {
    let (q, d) = (s.point_at(t), s.derivative(t))
    let ahead = if t + 1.0e-6 < 1.0 { t + 1.0e-6 } else { 1.0 }
    let behind = if t - 1.0e-6 > 0.0 { t - 1.0e-6 } else { 0.0 }
    let d2 = (s.derivative(ahead) - s.derivative(behind)).over(2.0e-6)
    let h = q - p
    let dot = (a : @values.Vec2, b : @values.Vec2) => a.x * b.x + a.y * b.y
    let df = dot(d, d) + dot(h, d2)
    if df.abs() < 1.0e-300 {
      break
    }
    let nt = clamp01(t - dot(h, d) / df)
    if (nt - t).abs() < 1.0e-14 {
      t = nt
      break
    }
    t = nt
  }
  t
}

///|
test "closest projection preserves clearance tolerance and generic fallback" {
  let curves = [
    line(v(-4.0, 7.0), v(3.0, -2.0)),
    arc(v(3.0, -2.0), 6.0, 5.9, 1.3),
    arc(zero, 2.0, 0.2, -TAU),
    arc(zero, 2.0, 0.0, TAU),
    arc(zero, 2.0, 0.0, 0.0),
    arc(zero, 2.0, 0.0, 1.0e-12),
    cubic(zero, v(2.0, 7.0), v(6.0, -3.0), v(8.0, 4.0)),
  ]
  for i, s in curves {
    for k in 0..<101 {
      let p = v(
        (k * 17 % 37).to_double() - 18.0,
        (k * 31 % 29).to_double() - 14.0,
      )
      let old = sampled_closest(s, p)
      let new = s.closest_param(p)
      let (old_dist, new_dist) = (
        s.point_at(old).dist(p),
        s.point_at(new).dist(p),
      )
      // Curves other than lines and arcs keep today's answer wherever it was the
      // nearest.
      if i >= curves.length() - 1 && old_dist <= new_dist + 1.0e-10 {
        assert_true(close(new, old, 1.0e-9))
      }
      assert_true(new_dist <= old_dist + 1.0e-10)
      let on_curve = s.point_at(k.to_double() / 100.0)
      assert_true(s.point_at(s.closest_param(on_curve)).dist(on_curve) < 1.0e-9)
    }
  }
  // A full circle's points just before its start, either way round: nearest just
  // before its end, not at its start (Newton from the start stays held there).
  for sweep in [TAU, -TAU] {
    let ring = arc(v(1.0, 2.0), 5.0, 0.6131, sweep)
    for delta in [1.0e-4, 0.01, 0.04] {
      let before = 0.6131 - delta * (if sweep > 0.0 { 1.0 } else { -1.0 })
      let p = v(1.0, 2.0) + @geom.from_angle(before).scale(4.99)
      assert_true(
        close(ring.point_at(ring.closest_param(p)).dist(p), 0.01, 1.0e-9),
        msg="sweep \{sweep}, \{delta}",
      )
    }
  }
}

///|
/// The parts of a segment that no cover runs along: a line half covered leaves its
/// other half, an arc covered at both ends leaves the middle, covers that overlap
/// count once, a cover that only crosses or touches the segment covers nothing, and
/// nothing covered leaves it whole.
test "uncovered_by leaves the parts no cover runs along" {
  let l = (a : (Double, Double), b : (Double, Double)) => {
    line(v(a.0, a.1), v(b.0, b.1))
  }
  let total = (pieces : Array[@values.Seg2]) => {
    pieces.fold(init=0.0, (sum, s) => sum + s.length())
  }
  let base = l((0.0, 0.0), (10.0, 0.0))
  let tol = 1.0e-3
  // Half covered: the other half is left, from 5 to 10.
  let rest = base.uncovered_by([l((0.0, 0.0), (5.0, 0.0))], tol)
  assert_eq(rest.length(), 1)
  assert_true(close(total(rest), 5.0, 1.0e-9))
  assert_true(
    close(rest[0].start().x, 5.0, 1.0e-9) &&
    close(rest[0].end().x, 10.0, 1.0e-9),
  )
  // The ends covered, the middle left; overlapping covers and a cover given twice
  // count once.
  let middle = base.uncovered_by(
    [
      l((0.0, 0.0), (3.0, 0.0)),
      l((2.0, 0.0), (4.0, 0.0)),
      l((8.0, 0.0), (10.0, 0.0)),
      l((8.0, 0.0), (10.0, 0.0)),
    ],
    tol,
  )
  assert_eq(middle.length(), 1)
  assert_true(close(total(middle), 4.0, 1.0e-9))
  // Covered all along, however it is cut up: nothing is left.
  assert_true(
    base
    .uncovered_by([l((0.0, 0.0), (6.0, 0.0)), l((6.0, 0.0), (10.0, 0.0))], tol)
    .is_empty(),
  )
  // A cover that crosses it, or touches it with an end, covers nothing; no cover,
  // nothing covered: the whole segment comes back.
  for covers in [[], [l((5.0, -3.0), (5.0, 3.0))], [l((5.0, 0.0), (5.0, 3.0))]] {
    let whole = base.uncovered_by(covers, tol)
    assert_eq(whole.length(), 1)
    assert_true(close(total(whole), 10.0, 1.0e-9))
  }
  // A part no longer than the tolerance is not a piece.
  assert_true(base.uncovered_by([l((0.0, 0.0), (9.9995, 0.0))], tol).is_empty())
  // An arc covered at both ends: a three-quarter circle, covered for its first and
  // last quarter turns of 90 degrees, leaves the 90 degrees in the middle.
  let bow = arc(zero, 10.0, 0.0, 3.0 * FRAC_PI_2)
  let covers = [bow.part(0.0, 1.0 / 3.0), bow.part(2.0 / 3.0, 1.0)]
  let middle = bow.uncovered_by(covers, tol)
  assert_eq(middle.length(), 1)
  assert_true(close(total(middle), 10.0 * FRAC_PI_2, 1.0e-6))
  assert_true(
    bow.uncovered_by([bow.part(0.0, 0.5), bow.part(0.5, 1.0)], tol).is_empty(),
  )
}

///|
/// A point's distance from a segment is from the segment as drawn: past a line's
/// end or an arc's end it is the distance to that end, not to the rest of the line
/// or circle.
test "distance_to is from the segment as drawn" {
  let l = line(zero, v(10.0, 0.0))
  assert_true(close(l.distance_to(v(5.0, 3.0)), 3.0, 1.0e-12))
  assert_true(
    close(l.distance_to(v(13.0, 4.0)), 5.0, 1.0e-12),
    msg="past the end, from the end",
  )
  let quarter = arc(zero, 10.0, 0.0, FRAC_PI_2)
  assert_true(quarter.distance_to(v(0.0, 10.0)) < 1.0e-9, msg="on the arc")
  assert_true(
    close(quarter.distance_to(v(-10.0, 0.0)), 200.0.sqrt(), 1.0e-9),
    msg="on the circle past the arc, from its end",
  )
}

///|
test "closest_param finds the nearest part of the curve" {
  let gap = (s : @values.Seg2, p) => s.point_at(s.closest_param(p)).dist(p)
  // The lowest sample is on the wrong part of the curve.
  let doubled = cubic(v(0.0, 0.0), v(100.0, 10.0), v(-90.0, 10.0), v(10.0, 0.0))
  let p = v(10.0, 1.0)
  assert_true(
    close(doubled.closest_param(p), 0.0372, 1.0e-3) && gap(doubled, p) < 0.08,
  )
  // The lowest sample is the answer, its end, and Newton must not walk away from it.
  let s = cubic(v(0.0, 0.0), v(2.0, 7.0), v(6.0, -3.0), v(8.0, 4.0))
  assert_eq(s.closest_param(v(4.75, 13.0)), 1.0)
  // A closed curve, which has no exact answer to use, is searched from both ends.
  let closed = cubic(v(0.0, 0.0), v(30.0, 20.0), v(-30.0, 20.0), v(0.0, 0.0))
  let (start, end) = (closed.point_at(1.0e-3), closed.point_at(1.0 - 1.0e-3))
  assert_true(
    close(closed.closest_param(start), 1.0e-3, 1.0e-9) &&
    close(closed.closest_param(end), 1.0 - 1.0e-3, 1.0e-9),
  )
  // A loop tighter than a sample: Newton must stay beside its sample, or it lands
  // far from it.
  let looped = cubic(
    v(0.0, 0.0),
    v(440.96668404407825, 8.394467272561808),
    v(-444.93401227675724, 8.394467272561808),
    v(1.5292259603454506, 0.0),
  )
  assert_true(gap(looped, v(126.39305028911927, 4.398065468717801)) < 1.0e-5)
  // A heavy weight rushes the parameter, but refining still ends at the nearest
  // point.
  let heavy : @values.Seg2 = Conic(
    a=v(0.9110380263611129, -9.82486500633782),
    apex=v(-78.51917171728384, -76.49370802914093),
    b=v(6.049669594010543, 8.821535281358884),
    w=7243.232077589842,
  )
  assert_true(gap(heavy, v(6.049585703470391, 8.821579216771788)) < 1.0e-4)
  // A point on the curve is found exactly, also when the last step rounds to no step
  // at all.
  let oval : @values.Seg2 = Conic(
    a=v(19.33004733688409, 2.4328030999200934),
    apex=v(16.965885683593374, 10.075495012924941),
    b=v(2.6358383467092836, 5.642691913004848),
    w=0.7071067811865476,
  )
  assert_true(gap(oval, v(4.9066583889092845, 6.2420408748003124)) < 1.0e-12)
  // An arc outside its sweep answers with its nearer end.
  let quarter = arc(zero, 2.0, 0.0, TAU / 4.0)
  assert_eq(quarter.closest_param(v(3.0, -0.1)), 0.0)
  assert_eq(quarter.closest_param(v(-0.1, 3.0)), 1.0)
  assert_eq(quarter.reversed().closest_param(v(3.0, -0.1)), 1.0)
}

///|
/// Two parts of a curve the same distance away: the answer stays the one found
/// first, whatever the last bit of the two distances says.
test "closest_param keeps the first of two equally near parts" {
  let arch = cubic(v(0.0, 0.0), v(0.3, 10.0), v(9.7, 10.0), v(10.0, 0.0))
  for k in 0..<400 {
    let p = v(5.0, k.to_double() * 0.0173 - 3.0)
    assert_true(
      close(arch.closest_param(p), sampled_closest(arch, p), 1.0e-9),
      msg="\{k}",
    )
  }
}

///|
/// Random curves, sharp bends and closed ones among them, and points anywhere, near
/// them and beside their ends, against a dense search.
test "closest_param is never further than a dense search" {
  let mut seed = 0x9E3779B97F4A7C15UL
  let unit = () => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    (seed >> 11).to_double() / 9007199254740992.0
  }
  let at = (r : Double) => {
    let x = (unit() * 2.0 - 1.0) * r
    v(x, (unit() * 2.0 - 1.0) * r)
  }
  for _ in 0..<60 {
    let p0 = at(10.0)
    let p3 = at(10.0)
    let control = Array::makei(@values.MAX_BEZIER_CTRL, _ => at(30.0))
    let center = at(5.0)
    let radius = 0.5 + at(10.0).x.abs()
    // (Each draw on a line of its own, in the original's order.)
    let (a1, a2) = (at(10.0), at(10.0))
    let (b1, b2) = (at(200.0), at(200.0))
    let (c1, c2) = (at(30.0), at(30.0))
    let apex = at(50.0)
    let w = @det.powf(10.0, at(2.0).x)
    let start = at(20.0).x
    let sweep = at(TAU).x
    let turn_start = at(20.0).x
    let turn = if at(1.0).x < 0.0 { -TAU } else { TAU }
    let curves : Array[@values.Seg2] = [
      cubic(p0, a1, a2, p3),
      cubic(p0, b1, b2, p3),
      cubic(p0, c1, c2, p0),
      Conic(a=p0, apex~, b=p3, w~),
      Bezier(control),
      arc(center, radius, start, sweep),
      arc(center, radius, turn_start, turn),
    ]
    for s in curves {
      let anywhere = at(60.0)
      let along = at(0.5).x + 0.5
      let near = s.point_at(along) + at(2.0)
      let by_start = s.start() + at(0.5)
      let by_end = s.end() + at(0.5)
      for p in [anywhere, near, by_start, by_end] {
        let closest = s.point_at(s.closest_param(p)).dist(p)
        let least = dense(s, p, 2048)
        assert_true(
          closest <= least + 1.0e-9 * (1.0 + least),
          msg="\{closest} against \{least}",
        )
      }
    }
  }
}

///|
/// Nonsense in, a parameter on the curve out: a caller feeds the answer straight to
/// `point_at`.
test "closest_param of hostile input stays in range" {
  let big = 1.7976931348623157e308 / 4.0
  let bad = v(nan, 1.0)
  let curves : Array[@values.Seg2] = [
    arc(zero, 2.0, 0.0, 0.0),
    arc(zero, 0.0, 0.0, 1.0),
    arc(zero, -2.0, 0.0, 1.0),
    arc(zero, 2.0, 0.0, 2.0 * TAU),
    arc(zero, 2.0, big, 1.0),
    arc(zero, inf, 0.0, 1.0),
    arc(bad, 2.0, 0.0, 1.0),
    arc(zero, 2.0, nan, nan),
    cubic(zero, zero, zero, zero),
    cubic(bad, zero, v(1.0, 1.0), v(2.0, 0.0)),
    cubic(v(big, big), v(-big, big), v(big, -big), v(-big, -big)),
    Conic(a=zero, apex=v(1.0, 1.0), b=v(2.0, 0.0), w=nan),
    Conic(a=zero, apex=v(1.0, 1.0), b=v(2.0, 0.0), w=-1.0),
  ]
  for i, s in curves {
    for p in [zero, v(3.0, -1.0), bad, v(inf, 0.0), v(big, -big)] {
      let t = s.closest_param(p)
      assert_true(t >= 0.0 && t <= 1.0, msg="\{i}: \{t}")
    }
  }
  // A negative radius is a point on the far side of the centre, and still gets the
  // nearest.
  let flipped = arc(zero, -2.0, 0.0, 1.0)
  let p = @geom.from_angle(0.5).scale(-3.0)
  assert_true(close(flipped.closest_param(p), 0.5, 1.0e-6))
}

///|
/// Control points no Bézier has (none, one, too many) answer without a trap: the
/// original's fixed array cannot hold them, this one's can.
test "a Bézier of too few or too many controls does not trap" {
  for n in [0, 1, 2, 40] {
    let s : @values.Seg2 = Bezier(
      Array::makei(n, i => v(i.to_double(), (i * i).to_double())),
    )
    let t = s.closest_param(v(3.0, 4.0))
    assert_true(t >= 0.0 && t <= 1.0)
    assert_true(s.polyline(1.0e-2).length() >= 2)
    let _ = (s.start(), s.end(), s.length(), s.bounds(), s.part(0.25, 0.75))
    let _ = (s.reversed(), @profile.Seg2Geom::start_tangent(s))
    let _ = @profile.Seg2Geom::end_tangent(s)
    let _ = @profile.Seg2Geom::derivatives(s, 0.5, 4)
    let refused = try {
      @profile.Seg2Geom::check(s, 1.0e6)
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
}
