///|
fn cubic(points : Array[(Double, Double)]) -> Nurb {
  joined([points.map(p => ({ x: p.0, y: p.1, z: 0.0, }, 1.0))]).unwrap()
}

///|
fn sharp_cubic(leg : Double) -> Nurb {
  let a = 225.0 * (PI / 180.0)
  cubic([
    (-30.0, -20.0),
    (-10.0, 20.0),
    (30.0 + leg * @det.cos(a), 15.0 + leg * @det.sin(a)),
    (30.0, 15.0),
  ])
}

///|
fn check_cut(c : Nurb) -> Unit raise {
  let parts = c.gentle_parts()
  assert_true(parts.length() >= 2)
  assert_eq(parts[0].span().lo, c.span().lo)
  assert_eq(parts[parts.length() - 1].span().hi, c.span().hi)
  assert_eq(parts[0].first(), c.first())
  assert_eq(parts[parts.length() - 1].last(), c.last())
  for i in 1..<parts.length() {
    assert_eq(parts[i - 1].span().hi, parts[i].span().lo)
    assert_eq(parts[i - 1].last(), parts[i].first())
  }
  for p in parts {
    assert_true(p.sharp() is Nowhere)
    assert_eq(p.knots.length(), p.points.length() + p.degree + 1)
    let t = p.span().at(0.5)
    assert_true(distance(p.eval(t), c.eval(t)) <= 1.0e-12)
  }
}

///|
test "a cubic that turns sharply at its end is cut there exactly" {
  let c = sharp_cubic(0.05)
  assert_true(c.sharp() is AtEnd)
  check_cut(c)
}

///|
test "a cubic that turns sharply at its start is cut there exactly" {
  let c = sharp_cubic(0.05)
  let c = { ..c, points: c.points.rev(), }
  assert_true(c.sharp() is AtStart)
  check_cut(c)
}

///|
test "a cubic that turns sharply inside is not cut" {
  let c = cubic([(0.0, 0.0), (10.0, 10.0), (0.01, 10.0), (10.0, 0.0)])
  assert_true(c.sharp() is Elsewhere)
  assert_eq(c.gentle_parts().length(), 1)
}

///|
test "a cubic too sharp at its end to cut off is not cut" {
  let c = sharp_cubic(1.0e-3)
  assert_true(c.sharp() is AtEnd)
  assert_eq(c.gentle_parts().length(), 1)
}

///|
test "a cubic with an ordinary end is not cut" {
  let c = cubic([(-30.0, -20.0), (-10.0, 20.0), (18.0, 12.0), (30.0, 15.0)])
  assert_true(c.sharp() is Nowhere)
  assert_eq(c.gentle_parts().length(), 1)
}

///|
test "a run of curves is cut inside its last one" {
  let a = sharp_cubic(0.05)
  let ends = (c : Nurb) => c.points.map(q => (divided(q, false), q.w))
  let before : Poles = [
    ({ x: -60.0, y: -40.0, z: 0.0, }, 1.0),
    ({ x: -50.0, y: -40.0, z: 0.0, }, 1.0),
    ({ x: -40.0, y: -40.0, z: 0.0, }, 1.0),
    ({ x: -30.0, y: -20.0, z: 0.0, }, 1.0),
  ]
  let c = joined([before, ends(a)]).unwrap()
  check_cut(c)
  let back = c.points.rev()
  let hi = c.span().hi
  check_cut({ ..c, points: back, knots: c.knots.rev().map(k => hi - k), })
}
