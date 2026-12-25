// Swept surfaces against areas worked out by hand.

///|
fn drawn_on_xz(segs : Array[@values.Seg2]) -> Array[@dress.PathPiece] {
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  segs.map(seg => { plane, seg, })
}

///|
fn swept_area(
  chains : Array[Array[@values.Seg2]],
  path : Array[@values.Seg2],
) -> (Double, Int32) raise {
  let made = sweep_sheet(@values.plane_xy, chains, drawn_on_xz(path))
  assert_eq(made.segments.length(), made.brep.faces.length())
  (@tess.measure(made.brep).area, made.brep.faces.length())
}

///|
test "a strip swept round a bend and a corner" {
  let across : Array[@values.Seg2] = [Line(a=v2(0.0, 0.0), b=v2(0.0, 10.0))]
  let up : @values.Seg2 = Line(a=v2(0.0, 0.0), b=v2(0.0, 5.0))
  let bend : @values.Seg2 = Arc(
    center=v2(5.0, 5.0),
    radius=5.0,
    start=PI,
    sweep=-PI / 2.0,
  )
  let (area, faces) = swept_area([across], [up, bend])
  assert_true((area - 10.0 * (5.0 + 2.5 * PI)).abs() < 1.0e-7)
  assert_eq(faces, 2)
  let over : @values.Seg2 = Line(a=v2(0.0, 5.0), b=v2(5.0, 5.0))
  let (area, faces) = swept_area([across], [up, over])
  assert_true((area - 100.0).abs() < 1.0e-9)
  assert_eq(faces, 2)
  // an L's flat side is cut at 45 degrees: longer outside the corner than inside by its width
  let l : Array[@values.Seg2] = [
    Line(a=v2(0.0, 0.0), b=v2(2.0, 0.0)),
    Line(a=v2(2.0, 0.0), b=v2(2.0, 3.0)),
  ]
  let (area, faces) = swept_area([l], [up, over])
  assert_true((area - (2.0 * 10.0 - 2.0 * 2.0 + 3.0 * 6.0)).abs() < 1.0e-9)
  assert_eq(faces, 4)
}

///|
test "what can't be swept is refused" {
  let up : Array[@values.Seg2] = [Line(a=v2(0.0, 0.0), b=v2(0.0, 5.0))]
  let refused = (chains, path) => {
    try {
      ignore(sweep_sheet(@values.plane_xy, chains, drawn_on_xz(path)))
      ""
    } catch {
      e => e.message()
    }
  }
  assert_eq(refused([], up), "pick the curves or profiles to sweep")
  assert_eq(
    refused([[Line(a=v2(0.0, 0.0), b=v2(0.0, 1.0))]], []),
    "the path needs 1…1000 segments",
  )
  let nan = @double.not_a_number
  assert_true(refused([[Line(a=v2(nan, 0.0), b=v2(0.0, 1.0))]], up) != "")
}
