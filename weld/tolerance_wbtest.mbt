// Weld tolerances, ported from `weld_tolerance_tests.rs`.

///|
fn close(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-12
}

///|
fn of(
  family : Family,
  joint : Joint,
  deviation : Deviation,
  sizes : Sizes,
  level : Level,
) -> Band {
  tolerance(family, joint, deviation, sizes, level).unwrap()
}

///|
fn gap_of_leg(family : Family, level : Level, t : Double, z : Double) -> Band {
  of(family, Fillet, Gap, Sizes::new(t, reach=z), level)
}

///|
let levels : ReadOnlyArray[Level] = [B, C, D]

///|
test "a fillet's gap follows ISO 5817 row 3.2 by level and AWS D1.1" {
  let a = 6.0 / SQRT_2
  for row in [(Level::B, 0.5 + 0.1 * a), (C, 0.5 + 0.2 * a), (D, 1.0 + 0.3 * a)] {
    let b = gap_of_leg(Iso, row.0, 10.0, 6.0)
    assert_true(close(b.silent, row.1))
    assert_true(b.outside is None)
    assert_true(close(b.refused_past.unwrap(), 1.0 + 0.3 * a))
    assert_false(b.proposed)
  }
  // The most each level allows.
  assert_true(close(gap_of_leg(Iso, B, 10.0, 30.0).silent, 2.0))
  assert_true(close(gap_of_leg(Iso, C, 10.0, 30.0).silent, 3.0))
  assert_true(close(gap_of_leg(Iso, C, 10.0, 30.0).refused_past.unwrap(), 4.0))
  let thin = level => of(Iso, Fillet, Gap, Sizes::new(2.0, a=2.0), level)
  assert_true(close(thin(B).silent, 0.4))
  assert_true(close(thin(C).silent, 0.5))
  assert_true(close(thin(D).silent, 0.7))
  assert_true(close(thin(C).refused_past.unwrap(), 0.7))
  let b = gap_of_leg(Aws, C, 10.0, 4.0)
  assert_true(
    b.silent == 1.6 && b.outside is None && b.refused_past is Some(5.0),
  )
  // Without a size ISO says nothing; AWS's limits need none.
  let none = Sizes::new(5.0)
  assert_true(tolerance(Iso, Fillet, Gap, none, C) is None)
  let b = of(Aws, Fillet, Gap, none, C)
  assert_true(b.silent == 1.6 && b.refused_past is Some(5.0))
}

///|
test "a fillet's face follows ISO 5817 rows 1.10 and 1.20 and AWS D1.1" {
  let convex = (family, b, level) => {
    of(family, Fillet, Convexity, Sizes::new(10.0, b~), level)
  }
  for row in [(Level::B, 1.0 + 0.1 * 8.0), (C, 1.0 + 0.15 * 8.0), (D, 3.0)] {
    let b = convex(Iso, 8.0, row.0)
    assert_true(close(b.silent, row.1))
    assert_true(close(b.outside.unwrap(), 3.0))
    assert_true(b.refused_past is None && !b.proposed)
  }
  assert_true(close(convex(Iso, 30.0, B).silent, 3.0))
  assert_true(close(convex(Iso, 30.0, C).silent, 4.0))
  assert_true(close(convex(Iso, 30.0, C).outside.unwrap(), 5.0))
  let inch = 25.4
  for
    row in [
      (7.9, inch / 16.0),
      (8.0, inch / 8.0),
      (25.3, inch / 8.0),
      (25.4, 3.0 * inch / 16.0),
    ] {
    let b = convex(Aws, row.0, C)
    assert_true(close(b.silent, row.1) && b.outside == Some(b.silent))
  }
  assert_true(tolerance(Iso, Fillet, Convexity, Sizes::new(10.0), C) is None)
  for family in [Family::Iso, Aws] {
    let b = of(family, Fillet, Concavity, Sizes::new(10.0), D)
    assert_true(
      b.silent == ACCURACY &&
      b.outside == Some(ACCURACY) &&
      b.refused_past is None,
    )
  }
  // Only a fillet's face.
  assert_true(
    tolerance(Iso, Butt, Convexity, Sizes::new(10.0, b=8.0), C) is None,
  )
  assert_true(tolerance(Iso, Butt, Concavity, Sizes::new(0.0), C) is None)
}

///|
test "a butt's high-low follows ISO 5817 row 3.1 and AWS D1.1" {
  let at = (family, t, tube, level) => {
    of(family, Butt, Misalignment, Sizes::new(t, tube~), level)
  }
  assert_true(close(at(Iso, 2.0, false, C).silent, 0.2 + 0.15 * 2.0))
  assert_true(close(at(Iso, 10.0, false, C).silent, 1.5))
  assert_true(close(at(Iso, 40.0, false, C).silent, 4.0))
  assert_true(close(at(Iso, 10.0, false, C).outside.unwrap(), 2.5))
  assert_true(close(at(Iso, 10.0, true, C).silent, 3.0))
  assert_true(close(at(Iso, 4.0, true, B).silent, 2.0))
  assert_true(close(at(Aws, 10.0, false, C).silent, 1.0))
  assert_true(close(at(Aws, 40.0, false, C).silent, 3.0))
  assert_true(close(at(Aws, 20.0, true, C).silent, 4.0))
  assert_false(at(Iso, 10.0, false, C).proposed)
  let edge = of(Iso, Edge, Misalignment, Sizes::new(10.0), C)
  assert_true(close(edge.silent, 1.5) && edge.proposed)
}

///|
test "an aluminium weld follows ISO 10042 rows 1.12, 1.13, 3.1 and 3.2" {
  let named = (b : Band) => b.source.has_prefix("ISO 10042:2018")
  let a = 6.0 / SQRT_2
  for
    row in [(Level::B, 0.5 + 0.1 * a), (C, 0.5 + 0.15 * a), (D, 1.0 + 0.2 * a)] {
    let b = gap_of_leg(IsoAluminium, row.0, 10.0, 6.0)
    assert_true(
      close(b.silent, row.1) &&
      close(b.refused_past.unwrap(), 1.0 + 0.2 * a) &&
      named(b),
    )
  }
  assert_true(close(gap_of_leg(IsoAluminium, B, 10.0, 40.0).silent, 3.0))
  assert_true(close(gap_of_leg(IsoAluminium, C, 10.0, 40.0).silent, 4.0))
  assert_true(
    close(gap_of_leg(IsoAluminium, C, 10.0, 40.0).refused_past.unwrap(), 5.0),
  )
  let thin = of(IsoAluminium, Fillet, Gap, Sizes::new(2.0, a=2.0), C)
  assert_true(close(thin.silent, 0.8))
  let convex = (b, level) => {
    of(IsoAluminium, Fillet, Convexity, Sizes::new(10.0, b~), level)
  }
  for row in [(Level::B, 2.3), (C, 2.7), (D, 3.9)] {
    let b = convex(8.0, row.0)
    assert_true(
      close(b.silent, row.1) && close(b.outside.unwrap(), 3.9) && named(b),
    )
  }
  assert_true(
    close(convex(30.0, B).silent, 3.0) &&
    close(convex(30.0, C).outside.unwrap(), 5.0),
  )
  let b = of(IsoAluminium, Fillet, Concavity, Sizes::new(0.0), B)
  assert_true(b.outside == Some(ACCURACY) && named(b))
  let high_low = (t, tube, level) => {
    of(IsoAluminium, Butt, Misalignment, Sizes::new(t, tube~), level)
  }
  for
    row in [
      (10.0, false, [2.0, 3.0, 4.0]),
      (40.0, false, [2.0, 4.0, 8.0]),
      (40.0, true, [4.0, 6.0, 10.0]),
      (2.0, false, [0.4, 0.6, 0.8]),
    ] {
    for k, level in levels {
      let b = high_low(row.0, row.1, level)
      assert_true(close(b.silent, row.2[k]) && named(b))
    }
    assert_true(close(high_low(row.0, row.1, B).outside.unwrap(), row.2[2]))
  }
  // Rows ISO 10042 leaves to the others stay the ISO ones.
  for row in [(Joint::Butt, Deviation::Tilt), (Butt, Gap), (Plug, Gap)] {
    let sizes = Sizes::new(5.0)
    assert_true(
      tolerance(IsoAluminium, row.0, row.1, sizes, C) ==
      tolerance(Iso, row.0, row.1, sizes, C),
    )
  }
}

///|
test "angles follow ISO 13920 class B, beam welds ISO 13919-1" {
  let tilt = (joint, l : Double?, level) => {
    of(Iso, joint, Tilt, Sizes::new(5.0, l?), level)
  }
  assert_true(close(tilt(Butt, None, C).silent, 0.75))
  assert_true(close(tilt(Resistance, Some(700.0), C).silent, 0.5))
  assert_true(close(tilt(Stud, Some(1500.0), C).silent, 20.0 / 60.0))
  for row in [(Level::B, 1.0), (C, 2.0), (D, 4.0)] {
    let b = tilt(Fusion, None, row.0)
    assert_true(close(b.silent, row.1) && b.outside is Some(4.0) && !b.proposed)
    assert_true(tilt(Stake, None, row.0) == b)
  }
  assert_true(tolerance(Iso, Fillet, Tilt, Sizes::new(0.0), C) is None)
}

///|
test "the other rows read their sizes and name their refusal point" {
  let gap = (joint, t, reach : Double?) => {
    of(Iso, joint, Gap, Sizes::new(t, reach?), C)
  }
  assert_true(gap(Resistance, 1.0, None).refused_past is Some(1.0))
  assert_true(gap(Resistance, 1.0, Some(0.6)).refused_past is Some(0.6))
  let b = gap(Fusion, 2.0, Some(1.5))
  assert_true(close(b.silent, 0.2) && b.refused_past is Some(1.5) && b.proposed)
  let b = gap(Plug, 5.0, None)
  assert_true(
    b.silent == 0.0 && b.outside is Some(2.0) && b.refused_past is None,
  )
  assert_true(close(gap(Butt, 6.0, None).outside.unwrap(), 12.0))
  assert_true(close(gap(Butt, 15.0, None).outside.unwrap(), 20.0))
  assert_true(gap(Butt, 6.0, None).proposed)
  assert_true(gap(Butt, 6.0, None).refused_past is Some(12.0))
  assert_true(gap(Butt, 15.0, None).refused_past is Some(20.0))
  let d = of(Aws, Butt, Drift, Sizes::new(6.0), C)
  assert_true(close(d.silent, 1.5875))
  for joint in [Joint::Fillet, Butt, Plug, Resistance, Stud] {
    let b = of(Aws, joint, Overlap, Sizes::new(3.0), C)
    assert_true(close(b.silent, ACCURACY) && b.proposed)
  }
  assert_true(
    close(of(Iso, Stake, Misalignment, Sizes::new(1.0), C).silent, ACCURACY),
  )
}

///|
test "every band is finite with a source" {
  let sizes = Sizes::new(4.0, a=3.0, reach=4.0, l=300.0, b=8.0)
  let joints : Array[Joint] = [
    Fillet,
    Butt,
    Edge,
    Plug,
    Resistance,
    Fusion,
    Stake,
    Stud,
    Surfacing,
  ]
  let all : Array[Deviation] = [
    Gap,
    Overlap,
    Tilt,
    Drift,
    Toe,
    Misalignment,
    Convexity,
    Concavity,
  ]
  assert_true(all.map(d => d.key()) == deviations.iter().to_array())
  let finite = (v : Double) => !v.is_inf() && !v.is_nan() && v >= 0.0
  let mut n = 0
  for family in [Family::Iso, IsoAluminium, Aws] {
    for joint in joints {
      for deviation in all {
        for level in levels {
          guard tolerance(family, joint, deviation, sizes, level) is Some(b) else {
            continue
          }
          n += 1
          assert_true(finite(b.silent) && b.source != "")
          if b.outside is Some(o) {
            assert_true(finite(o) && o >= b.silent)
          }
          if b.refused_past is Some(r) {
            assert_true(finite(r) && r >= b.silent)
          }
        }
      }
    }
  }
  inspect(n > 300, content="true")
  assert_true(tolerance(Iso, Surfacing, Gap, sizes, C) is None)
  assert_true(tolerance(Iso, Plug, Drift, sizes, C) is None)
}

///|
test "the user's value replaces the silent band only" {
  let b = gap_of_leg(Iso, C, 10.0, 6.0)
  assert_true(b.with_override(None) == b)
  let mine = b.with_override(Some(0.4))
  assert_true(mine == { ..b, silent: 0.4, user: true, })
  assert_true(!b.user)
}

///|
test "a weld's family and level" {
  let of = (standard, quality : String?) => Family::of(standard, quality)
  assert_true(of("aws_a2_4_2020", None) == Aws)
  assert_true(of("iso2553_2019_a", None) == Iso)
  assert_true(of("iso2553_2019_b", None) == Iso)
  assert_true(of("iso2553_2019_a", Some("ISO 10042-B")) == IsoAluminium)
  assert_true(of("iso2553_2019_a", Some("ISO 5817-B")) == Iso)
  assert_true(of("aws_a2_4_2020", Some("ISO 10042-C")) == Aws)
  let weld = (quality : Json) => {
    Settings::read({ "weld_type": "fillet", "quality": quality })
  }
  assert_true(weld("ISO 5817-B").level() == B)
  assert_true(weld("ISO 10042-D").level() == D)
  assert_true(weld(Json::null()).level() == C)
}
