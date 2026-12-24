// Ported from the wrap tests of crates/feature-plastic/src/emboss.rs
// (`curved_and_slanted_profiles_wrap_to_the_analytic_volume`): a profile of area A laid round a
// wall of radius r is A * |R² − S²| / (2r) between the radii S and R.

///|
fn wrap_plane() -> @values.Plane {
  {
    origin: @values.vec3(1.0, 2.0, 3.0),
    x: @values.vec3(0.0, 1.0, 0.0),
    y: @values.vec3(0.0, 0.0, 1.0),
  }
}

///|
fn check_wrap(
  region : @values.Region2,
  area : Double,
  r : Double,
  small : Double,
  large : Double,
  counts : String,
) -> Unit raise {
  let made = @primitives.wrapped_region(wrap_plane(), region, r, small, large)
  let b = made.brep
  b.validate_built()
  let want = area * (large * large - small * small) / (2.0 * r)
  let got = @tess.measure(b).volume
  if (got - want).abs() > 2.0e-6 * want {
    fail("volume \{got}, not \{want}")
  }
  let seen = "\{b.faces.length()} \{b.edges.length()} \{b.vertices.length()}"
  assert_eq(seen, counts)
}

///|
test "upright, slanted and curved profiles wrap to the exact volume" {
  let v = @values.vec2
  let poly = (p : Array[@values.Vec2]) => @values.Loop2::polygon(p)
  let region = (outer : @values.Loop2, holes : Array[@values.Loop2]) => {
    ({ outer, holes, } : @values.Region2)
  }
  let square = poly([v(-2.0, 1.0), v(3.0, 1.0), v(3.0, 4.0), v(-2.0, 4.0)])
  check_wrap(region(square, []), 15.0, 5.0, 4.5, 6.0, "6 12 8")
  // run the other way
  let back = poly([v(-2.0, 4.0), v(3.0, 4.0), v(3.0, 1.0), v(-2.0, 1.0)])
  check_wrap(region(back, []), 15.0, 5.0, 4.5, 6.0, "6 12 8")
  let slanted = poly([v(-2.0, 1.0), v(3.0, 1.0), v(0.0, 5.0)])
  check_wrap(region(slanted, []), 10.0, 5.0, 4.0, 5.5, "5 9 6")
  let round = @values.Loop2::circle(v(0.5, 2.0), 1.5)
  let pi = @values.TAU / 2.0
  check_wrap(region(round, []), 2.25 * pi, 5.0, 4.0, 5.5, "4 6 4")
  let hole = @values.Loop2::circle(v(0.5, 2.5), 0.75)
  check_wrap(
    region(square, [hole]),
    15.0 - 0.5625 * pi,
    5.0,
    4.0,
    5.5,
    "8 18 12",
  )
  // three quarters round
  let long = poly([v(-10.0, 0.0), v(13.0, 0.0), v(13.0, 1.0), v(-10.0, 2.5)])
  check_wrap(region(long, []), 40.25, 5.0, 4.0, 5.5, "6 12 8")
  // an upright line where the cap's arcs meet
  let bend = @values.Seg2::Cubic(
    p0=v(3.0, 0.0),
    p1=v(4.5, 1.0),
    p2=v(1.5, 2.0),
    p3=v(3.0, 3.0),
  )
  let shape : @values.Loop2 = {
    segs: [
      Line(a=v(-1.0, 0.0), b=v(3.0, 0.0)),
      bend,
      Line(a=v(3.0, 3.0), b=v(-1.0, 3.0)),
      Conic(a=v(-1.0, 3.0), apex=v(-1.5, 1.5), b=v(-1.0, 0.0), w=1.0),
    ],
  }
  check_wrap(region(shape, []), 12.5, 5.0, 4.0, 5.5, "6 12 8")
}

///|
test "a profile right round the wall is refused" {
  let v = @values.vec2
  let square = @values.Loop2::polygon([
    v(0.0, 0.0),
    v(32.0, 0.0),
    v(32.0, 1.0),
    v(0.0, 1.0),
  ])
  let _ = @primitives.wrapped_region(
    wrap_plane(),
    { outer: square, holes: [], },
    5.0,
    4.0,
    6.0,
  ) catch {
    Failed(why) => {
      assert_eq(why, "profile wraps a whole turn")
      return
    }
    e => raise e
  }
  fail("made")
}
