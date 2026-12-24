// The unit tests of folds in `crates/doc/src/sheet_surface_features.rs`.

///|
fn fold_rule(t : Double, r : Double) -> @sheetmetal.Rule {
  {
    ..@sheetmetal.Rule::of_thickness(t),
    bend_radius: r,
    k_factor: 0.5,
    gap: 0.1,
    corner_relief: Notch,
    corner_relief_size: 0.0,
    relief_width: 0.0,
    relief_depth: 0.0,
    bend_relief: Rectangular,
  }
}

///|
let quarter_turn : Double = 1.5707963267948966

///|
/// K = 0.5 puts the neutral surface mid-thickness, so the bend keeps the flat's volume.
test "a plate folds across a round ended notch in its outline" {
  let pi = quarter_turn * 2.0
  let t = 1.5
  let (r, x0) = (3.05, 50.0)
  let v = @values.vec2
  let p = @values.vec3
  for deepest in [75.0, 79.16, 79.5] {
    let c = deepest + r
    let line = (a : @values.Vec2, b : @values.Vec2) => {
      (Line(a~, b~) : @values.Seg2)
    }
    let outline : @values.Loop2 = {
      segs: [
        line(v(0.0, 0.0), v(200.0, 0.0)),
        line(v(200.0, 0.0), v(200.0, 100.0)),
        line(v(200.0, 100.0), v(x0 + 2.0 * r, 100.0)),
        line(v(x0 + 2.0 * r, 100.0), v(x0 + 2.0 * r, c)),
        Arc(center=v(x0 + r, c), radius=r, start=0.0, sweep=-pi),
        line(v(x0, c), v(x0, 100.0)),
        line(v(x0, 100.0), v(0.0, 100.0)),
        line(v(0.0, 100.0), v(0.0, 0.0)),
      ],
    }
    let made = @sheetmetal.base(
      fold_rule(t, 0.2),
      @values.plane_xy,
      { outer: outline, holes: [], },
      feature="F2",
    )
    let (folded, _) = made.sheet.fold(
      p(0.0, 80.0, t),
      p(200.0, 80.0, t),
      angle=quarter_turn,
      fixed=p(100.0, 10.0, t),
      feature="F3",
    )
    folded.body.validate_built()
    let area = 200.0 * 100.0 - (2.0 * r * (100.0 - c) + pi * r * r / 2.0)
    let volume = @tess.measure(folded.body).volume
    assert_true((volume - area * t).abs() < 1.0e-6 * area * t)
    // Mid-thickness on the flange, halfway up it: in the notch is no material, beside it is.
    let box = @tess.tessellate(folded.body, Display(Fine)).positions
    let top = box.fold(init=0.0, (m, q) => {
      if q.z.abs() > m.abs() {
        q.z
      } else {
        m
      }
    })
    let far = box.fold(init=0.0, (m, q) => if q.y > m { q.y } else { m })
    let on_flange = x => p(x, far - t / 2.0, top * 0.8)
    assert_eq(
      @boolean.contains(folded.body, [on_flange(x0 + r), on_flange(x0 - 10.0)]),
      [false, true],
    )
    let flat = @tess.measure(folded.sheet.unfold(feature="F4").body).volume / t
    assert_true((flat - area).abs() < 0.02)
  }
}

///|
/// The tongue and the U-shaped piece around its slot meet three separate stretches of the fold
/// line. The outer piece cannot have one bend that crosses the tongue's stretch. A line on the
/// tongue alone still produces a valid solid of the flat's volume.
test "a fold locates the strip that blocks the piece around it" {
  let v = @values.vec2
  let slot = @values.Loop2::polygon([
    v(-10.0, -20.0),
    v(25.0, -20.0),
    v(25.0, 20.0),
    v(-10.0, 20.0),
    v(-10.0, 25.0),
    v(30.0, 25.0),
    v(30.0, -25.0),
    v(-10.0, -25.0),
  ])
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      v(-60.0, -40.0),
      v(60.0, -40.0),
      v(60.0, 40.0),
      v(-60.0, 40.0),
    ]),
    holes: [slot],
  }
  let made = @sheetmetal.base(
    fold_rule(2.0, 2.0),
    @values.plane_xy,
    region,
    feature="F2",
  )
  let point = y => @values.vec3(-7.0, y, 2.0)
  let fixed = @values.vec3(-40.0, 0.0, 2.0)
  let said = try {
    ignore(
      made.sheet.fold(
        point(-40.0),
        point(40.0),
        angle=quarter_turn,
        fixed~,
        feature="F3",
      ),
    )
    ""
  } catch {
    Refused(why) => why
    e => raise e
  }
  if !said.contains("intervening strip at (-7.000, 0.000,") {
    fail(said)
  }
  let (folded, _) = made.sheet.fold(
    point(-15.0),
    point(15.0),
    angle=quarter_turn,
    fixed~,
    feature="F3",
  )
  folded.body.validate_built()
  let want = (120.0 * 80.0 - (40.0 * 50.0 - 35.0 * 40.0)) * 2.0
  let got = @tess.measure(folded.body).volume
  assert_true((got - want).abs() < 1.0e-6 * want)
}
