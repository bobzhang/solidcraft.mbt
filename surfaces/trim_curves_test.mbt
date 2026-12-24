// Trims by sketch curves: the tests of crates/kernel-solidcore/src/surface_trim.rs that cut
// with `SplitTool::Curves`.

///|
fn cut_line(ax : Double, ay : Double, bx : Double, by : Double) -> @values.Seg2 {
  Line(a=@values.vec2(ax, ay), b=@values.vec2(bx, by))
}

///|
fn lifted_xy(z : Double) -> @values.Plane {
  { ..@values.plane_xy, origin: p3(0.0, 0.0, z), }
}

///|
fn sheet_area(made : @surfaces.Made) -> Double raise {
  made.body.validate_built()
  @tess.measure(made.body).area
}

///|
test "several curves cut regions" {
  let sq = floor(0.0, 0.0, 10.0, 10.0)
  let tool : @surfaces.TrimTool = Curves(
    lifted_xy(5.0),
    [[cut_line(3.0, -5.0, 3.0, 15.0)], [cut_line(7.0, -5.0, 7.0, 15.0)]],
    None,
  )
  let mid = @surfaces.trim(sq, tool, Side(p3(5.0, 5.0, 0.0)))
  @debug.assert_eq((sheet_area(mid) - 40.0).abs() < 1.0e-9, true)
  let outer = @surfaces.trim(
    sq,
    tool,
    Regions([p3(1.0, 5.0, 0.0), p3(9.0, 5.0, 0.0)]),
  )
  @debug.assert_eq((sheet_area(outer) - 60.0).abs() < 1.0e-9, true)
  @debug.assert_eq(outer.body.faces.length(), 2)
}

///|
test "curves swept aslant" {
  let sq = floor(0.0, 0.0, 20.0, 20.0)
  let curves = [[cut_line(5.0, -5.0, 5.0, 25.0)]]
  let made = @surfaces.trim(
    sq,
    Curves(lifted_xy(10.0), curves, Some(p3(1.0, 0.0, -1.0))),
    Side(p3(1.0, 5.0, 0.0)),
  )
  @debug.assert_eq((sheet_area(made) - 300.0).abs() < 1.0e-9, true)
  assert_eq(
    refusal(() => {
      @surfaces.trim(
        sq,
        Curves(lifted_xy(10.0), curves, Some(p3(1.0, 0.0, 0.0))),
        Side(p3(1.0, 5.0, 0.0)),
      )
    }),
    "the projection direction runs along the sketch plane",
  )
}

///|
/// The slot |x| ≤ 3 in front of a half cylinder: inside it ∫∫ R / √(R² − x²) dx dz.
test "a slot projected onto a cylinder" {
  let r = 10.0
  let pi = 3.14159265358979323846
  let at0 = @values.vec2(0.0, 0.0)
  let half = @surfaces.extrude_sheet(
      @values.plane_xy,
      [[Arc(center=at0, radius=r, start=0.0, sweep=pi)]],
      0.0,
      40.0,
    ).body
  let a = 3.0
  let slot : Array[@values.Seg2] = [
    cut_line(a, 12.0, a, 28.0),
    Arc(center=@values.vec2(0.0, 28.0), radius=a, start=0.0, sweep=pi),
    cut_line(-a, 28.0, -a, 12.0),
    Arc(center=@values.vec2(0.0, 12.0), radius=a, start=pi, sweep=pi),
  ]
  let front : @values.Plane = {
    origin: p3(0.0, 0.0, 0.0),
    x: p3(1.0, 0.0, 0.0),
    y: p3(0.0, 0.0, 1.0),
  }
  let n = 4000
  let h = pi / n.to_double()
  let mut ends = 0.0
  for k in 0..<=n {
    let w = if k == 0 || k == n { 1.0 } else if k % 2 == 1 { 4.0 } else { 2.0 }
    let phi = -pi / 2.0 + h * k.to_double()
    let (s, c) = (@det.sin(phi), @det.cos(phi))
    ends += w * (2.0 * a * a * c * c * r / (r * r - a * s * (a * s)).sqrt())
  }
  let ends = ends * h / 3.0
  let inside = 16.0 * 2.0 * r * @det.asin(a / r) + ends
  let on = p3(0.0, r, 20.0)
  let kept = @surfaces.trim(half, Curves(front, [slot], None), Side(on))
  let got = sheet_area(kept)
  @debug.assert_eq((got - inside).abs() < 1.0e-6 * inside, true)
  let rest = @surfaces.trim(
    half,
    Curves(front, [slot], None),
    Side(p3(r, 0.0, 20.0)),
  )
  let all = pi * r * 40.0
  @debug.assert_eq(
    (sheet_area(rest) - (all - inside)).abs() < 1.0e-6 * all,
    true,
  )
  let picked = @surfaces.trim(half, Curves(front, [slot], None), Regions([on]))
  @debug.assert_eq((sheet_area(picked) - got).abs() < 1.0e-9 * got, true)
}
