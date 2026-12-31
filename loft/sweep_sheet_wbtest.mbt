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

///|
/// The areas are SolidCraft 0.70.0's own for the same designs. Where a corner of
/// the path turns a leaning profile off the axis its walls end before the mitre on one side, and the sheet is
/// open there.
test "a profile leaning on a path with a corner" {
  let line = (a : (Double, Double), b : (Double, Double)) => {
    let seg : @values.Seg2 = Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
    seg
  }
  let up = [line((0.0, 0.0), (3.0, 8.0)), line((3.0, 8.0), (3.0, 20.0))]
  let back = [line((0.0, 0.0), (3.0, 8.0)), line((3.0, 8.0), (0.0, 16.0))]
  let on_axis = [line((0.0, -3.0), (0.0, 3.0))]
  assert_true((swept_area([on_axis], up).0 - 123.264022472).abs() < 1.0e-8)
  assert_true((swept_area([on_axis], back).0 - 102.528044944).abs() < 1.0e-8)
  let beside = [line((2.0, -3.0), (2.0, 3.0))]
  assert_true((swept_area([beside], back).0 - 110.955007542).abs() < 1.0e-8)
  let quarter : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=5.0, start=0.0, sweep=PI / 2.0),
  ]
  // (the arc's by an integral over the profile; areas, faces, edges and corners)
  for
    case in [
      ([line((-2.0, 0.0), (2.0, 0.0))], 76.5746550212, (2, 9, 8)),
      (beside, 125.424800273, (2, 8, 8)),
      (quarter, 158.5269019, (2, 9, 8)),
    ] {
    let made = sweep_sheet(@values.plane_xy, [case.0], drawn_on_xz(up)).brep
    assert_true((@tess.measure(made).area - case.1).abs() < 1.0e-7)
    assert_eq(
      (made.faces.length(), made.edges.length(), made.vertices.length()),
      case.2,
    )
  }
}
