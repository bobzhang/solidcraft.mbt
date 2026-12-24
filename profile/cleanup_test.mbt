///|
fn times(
  p : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2),
  k : Double,
) -> (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2) {
  (p.0.scale(k), p.1.scale(k), p.2.scale(k), p.3.scale(k))
}

///|
/// A narrow arch whose middle turns too tightly.
let tight_arch : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2) = (
  @values.vec2(0.0, 0.0),
  @values.vec2(12.0, 12.0),
  @values.vec2(0.02, 12.0),
  @values.vec2(12.0, 0.0),
)

///|
/// A cubic that turns too tightly at both of its ends.
let tight_ends : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2) = (
  @values.vec2(0.0, 0.0),
  @values.vec2(0.0001, 0.0),
  @values.vec2(12.0, 12.0),
  @values.vec2(12.0, 12.0001),
)

///|
fn assert_chained(pieces : Array[@values.Seg2]) -> Unit raise {
  for i in 1..<pieces.length() {
    assert_eq(pieces[i - 1].end(), pieces[i].start())
  }
}

///|
/// Our own narrow arch, monotone in x: at t=1/2, v=(0.015,0) and a=(-0.06,-72), so
/// R=0.015²/72=0.000003125. Its box diagonal is >=12, hence the kernel minimum is
/// >=0.0012.
test "text curvature corners have a certified height bound" {
  for scale in [1.0, 4.0, 16.0] {
    let p = times(tight_arch, scale)
    let tolerance = 12.0 * scale / 500.0
    let result = @profile.cubic_cleanup_corners(
      p,
      tolerance,
      1.0e-4,
      [],
      Pointed,
    ).unwrap()
    assert_eq(result[0].start(), p.0)
    assert_eq(result.last().unwrap().end(), p.3)
    assert_chained(result)
    let lines = result.filter(s => s is Line(..))
    assert_eq(lines.length(), 2)
    // The two replacement segments fit in one box of diameter <=h/500.
    let a = lines[0].start()
    let corner = lines[0].end()
    let b = lines[1].end()
    assert_eq(corner, lines[1].start())
    // The arch has exact box [0,12] x [0,9], diagonal 15.
    // Distinct shoulders must survive profile endpoint joining; the
    // radius minimum (15/10000) exceeds its 0.0001 mm join tolerance
    // at every scale in this fixture.
    assert_true(a.dist(b) >= 0.0015 * scale)
    assert_true(
      a.dist(b) <= tolerance &&
      a.dist(corner) <= tolerance &&
      b.dist(corner) <= tolerance,
    )
    let original = cubic(p.0, p.1, p.2, p.3)
    // Measured checks supplement the analytic, outward-rounded hull
    // certificate in the implementation; they do not make decisions.
    for i in 0..<201 {
      let q = original.point_at(i.to_double() / 200.0)
      let mut distance = inf
      for s in result {
        let d = q.dist(s.point_at(s.closest_param(q)))
        if d < distance {
          distance = d
        }
      }
      assert_true(distance <= tolerance)
    }
    for l in lines {
      for i in 0..<101 {
        let q = l.point_at(i.to_double() / 100.0)
        assert_true(
          q.dist(original.point_at(original.closest_param(q))) <= tolerance,
        )
      }
    }
  }
}

///|
test "text curvature cleanup covers both ends and respects other contours" {
  let cleaned = @profile.cubic_cleanup_corners(
    tight_ends,
    0.06,
    0.0,
    [],
    Pointed,
  ).unwrap()
  assert_eq(cleaned.filter(s => s is Line(..)).length(), 4)
  let nearby = [line(v(5.9, 9.0), v(6.1, 9.0))]
  assert_true(
    @profile.cubic_cleanup_corners(tight_arch, 0.024, 1.0e-4, [nearby], Pointed)
    is None,
  )
}

///|
/// No piece is shorter than the distance the caller joins points at, in either
/// form: the tight ends of the first curve lie within 1e-7 of its own ends, so its
/// corners become chords, and the second is like a letter's top at the default
/// 5 mm.
test "text curvature corners leave no piece the caller would join" {
  let curves = [
    tight_ends,
    (v(2.5, 5.1), v(2.525, 5.113), v(1.6, 4.78), v(1.605, 4.757)),
  ]
  let mut cut = 0
  for points in curves {
    for scale in [0.5, 1.0, 2.0, 4.0] {
      for corner in [@profile.TextCorner::Pointed, Flat] {
        let p = times(points, scale)
        guard @profile.cubic_cleanup_corners(
            p,
            0.02 * scale,
            2.0e-4,
            [],
            corner,
          )
          is Some(pieces) else {
          continue
        }
        cut += 1
        assert_eq(pieces[0].start(), p.0)
        assert_eq(pieces.last().unwrap().end(), p.3)
        assert_chained(pieces)
        for s in pieces {
          assert_true(s.start().dist(s.end()) > 2.0e-4, msg="\{scale}")
        }
      }
    }
  }
  assert_true(cut >= 8, msg="\{cut}")
}

///|
/// Whatever is replaced, the pieces start and end at the cubic's own ends to the
/// last bit, so they still meet the segments beside it.
test "text curvature cleanup keeps the cubic's own ends" {
  let mut replaced = 0
  let mut d = 16.0
  for _ in 0..<64 {
    let points = (v(24.0, 32.0), v(24.0, 28.0), v(12.0001, d), v(12.0, d))
    if @profile.cubic_cleanup_corners(points, 0.024, 1.0e-4, [], Pointed)
      is Some(pieces) {
      replaced += 1
      assert_eq(pieces[0].start(), points.0)
      assert_eq(pieces.last().unwrap().end(), points.3)
    }
    // The next double below.
    d = (d.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
  }
  assert_true(replaced > 0, msg="some end is tight enough to replace")
}

///|
test "text curvature cleanup keeps ordinary and uncertified cubics" {
  let kept = (points, tolerance) => {
    @profile.cubic_cleanup_corners(points, tolerance, 1.0e-4, [], Pointed)
    is None
  }
  let arch = (zero, v(0.0, 12.0), v(12.0, 12.0), v(12.0, 0.0))
  assert_true(kept(arch, 12.0 / 500.0))
  assert_true(kept(tight_arch, 1.0e-12))
  assert_true(kept(tight_arch, nan))
  let (p0, p1, p2, p3) = tight_arch
  assert_true(kept((p0, v(inf, p1.y), p2, p3), 0.024))
}
