// New in this port: curvature-continuous rounds and rounds by their chord, against the original's
// own values.

///|
/// `equal_area_thumbweights_are_the_fork_s` (fillet_section/section.rs), its row of order 2.
test "equal area thumbweights are the fork's" {
  for
    c in [
      (0.05, -40.158432198687606),
      (0.3, -5.9593132523273784),
      (1.0, -1.2200674332497643),
      (0.5 * PI, -0.52521240458755813),
      (2.0, -0.29072725674815347),
      (2.5, -0.1505880430432826),
      (3.0, -0.097163726970223796),
      (3.1, -0.094769962349426001),
    ] {
    let (wedge, want) = c
    let w = equal_area_thumbweight(0.5 * (PI - wedge))
    assert_true((w - want).abs() <= 1.0e-13 * want.abs())
  }
}

///|
/// The part of a 10 mm round bar beyond a chord, 20 high (curvature-rounds-arc-and-chord-*.sc).
fn bar_piece(turn : Double) -> @brep.Brep raise DressError {
  let a = v2(10.0, 0.0)
  let b = v2(10.0 * @det.cos(turn), 10.0 * @det.sin(turn))
  let made = @extrude.extrude_region(
    flat_xy,
    {
      outer: {
        segs: [
          Arc(center=v2(0.0, 0.0), radius=10.0, start=0.0, sweep=turn),
          Line(a=b, b=a),
        ],
      },
      holes: [],
    },
    0.0,
    20.0,
  ) catch {
    _ => raise Broken("fixture")
  }
  made.brep
}

///|
/// The app's volumes. Its areas are 7e-9 to 1.1e-8 less than these bodies', whose area a sum
/// over the section in closed form (to 1e-9) also gives.
test "a curvature round of an arc and its chord" {
  for
    c in [
      (0.5 * PI, 0.5, 569.263121644, 647.492578778),
      (0.75 * PI, 1.0, 1640.46822, 987.11292361),
      (0.75 * PI, 2.0, 1616.28218788, 967.253104812),
    ] {
    let (turn, r, volume, area) = c
    let half = 0.5 * turn
    let picks = at_points([
      (10.0 * @det.cos(half), 10.0 * @det.sin(half), 20.0),
      (5.0 * (1.0 + @det.cos(turn)), 5.0 * @det.sin(turn), 20.0),
    ])
    let made = fillet(bar_piece(turn), picks, r, style=Curvature)
    let (v, a) = measure(made.body)
    assert_true(close(v, volume, 1.0e-11) && close(a, area, 2.0e-8))
    assert_eq(made.body.faces.length(), 6)
    assert_eq(made.body.edges.length(), 10)
  }
}

///|
/// `curvature_rounds_over_mixed_wedges_each_take_their_own_balls_area` (solidcore-ops/tests/
/// blend.rs), its limits.
test "curvature rounds over mixed wedges each take their own ball's area" {
  let per_length = 0.0860579227 + 0.8584073464
  let box_ = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 20.0)).brep
  let cut = chamfer(box_, at_points([(20.0, 30.0, 20.0)]), 5.0).body
  assert_true(close(measure(cut).0, 23500.0, 1.0e-9))
  for
    edges in [
      [(20.0, 25.0, 20.0), (20.0, 0.0, 0.0)],
      [(20.0, 0.0, 0.0), (20.0, 25.0, 20.0)],
    ] {
    let made = fillet(cut, at_points(edges), 2.0, style=Curvature)
    let took = 23500.0 - measure(made.body).0
    assert_true((took - 40.0 * per_length).abs() < 1.0e-5)
  }
}

///|
test "a round by its chord is one by its radius" {
  let box_ = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 20.0)).brep
  let picks = at_points([(20.0, 0.0, 20.0)])
  let made = fillet(box_, picks, 3.0 * 2.0.sqrt(), style=Chord)
  let want = fillet(box_, picks, 3.0)
  let (v, a) = measure(made.body)
  let (v2, a2) = measure(want.body)
  assert_true(close(v, v2, 1.0e-13) && close(a, a2, 1.0e-13))
}

///|
/// Whole rims, by the app's own numbers for the same bodies.
test "curvature rounds round rims" {
  let bar = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      10.0,
      15.0,
    ).brep
  let made = fillet(bar, at_points([(10.0, 0.0, 15.0)]), 2.0, style=Curvature)
  measures("rim", made.body, 4660.8390532, 1515.25159436, 2.0e-8)
  let plate = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 20.0, 10.0)).brep
  let bored = less(
    plate,
    cylinder(v3(15.0, 10.0, -5.0), v3(0.0, 0.0, 1.0), 4.0, 20.0),
  )
  let made = fillet(
    bored,
    at_points([(19.0, 10.0, 10.0)]),
    2.0,
    style=Curvature,
  )
  measures("hole", made.body, 5473.38564863, 2331.12596669, 2.0e-8)
}
