// Expected values from the tests of crates/kernel-solidcore/src/surfaces.rs
// (`loft_sheet_faces_follow_the_first_section`, `loft_sheet_areas`,
// `loft_sheet_walls_through_three_sections_share_their_seam`, `loft_sheet_refuses_bad_input`) and
// of crates/engine/tests/unit/cmd/loft_rails_tests.rs. The first and third also ask for a face's
// normal and split a box by the walls, which is not done here: the side the walls face is read
// from the sheet's flux.

///|
fn sheet_at(z : Double, segs : Array[@values.Seg2]) -> SheetSection {
  Planar(plane=up(z), segs~, joins=segs.map(_ => false))
}

///|
fn flat_line(a : Double, b : Double, y~ : Double = 0.0) -> @values.Seg2 {
  Line(a=v2(a, y), b=v2(b, y))
}

///|
fn sheet_measures(
  sections : Array[SheetSection],
  faced~ : Bool = true,
) -> (@tess.Measures, Int32) raise {
  let sheet = loft_sheet(sections, faced~)
  (@tess.measure(sheet.brep), sheet.brep.faces.length())
}

///|
test "the areas of lofted sheets" {
  let near = (sections : Array[SheetSection], faces : Int32, area : Double) => {
    let (m, n) = sheet_measures(sections)
    assert_eq(n, faces)
    assert_true((m.area - area).abs() <= 1.0e-6 * area)
  }
  let line = flat_line(0.0, 10.0)
  near([sheet_at(0.0, [line]), sheet_at(5.0, [line])], 1, 50.0)
  near([sheet_at(0.0, [line]), sheet_at(5.0, [flat_line(10.0, 0.0)])], 1, 50.0)
  near(
    [
      sheet_at(0.0, [line]),
      sheet_at(5.0, [flat_line(0.0, 5.0), flat_line(5.0, 10.0)]),
    ],
    1,
    50.0,
  )
  near(
    [sheet_at(0.0, [line]), sheet_at(5.0, [line]), sheet_at(10.0, [line])],
    1,
    100.0,
  )
  near([sheet_at(0.0, sq(5.0)), sheet_at(4.0, sq(5.0))], 4, 160.0)
  let ring = ring_at(0.0, 0.0, 2.0)
  let (tube, _) = sheet_measures([
    sheet_at(0.0, ring),
    sheet_at(5.0, ring),
    sheet_at(10.0, ring),
  ])
  let want = 40.0 * 3.141592653589793
  assert_true((tube.area - want).abs() <= 1.0e-6 * want)
}

///|
/// A third of the flux of the position through the sheet's mesh, the way its faces face.
fn sheet_flux(
  sections : Array[SheetSection],
  faced~ : Bool = true,
) -> Double raise {
  let mesh = @tess.tessellate(
    loft_sheet(sections, faced~).brep,
    Display(Normal),
  )
  let mut sum = 0.0
  for t in mesh.triangles {
    let (a, b, c) = (
      mesh.positions[t.0],
      mesh.positions[t.1],
      mesh.positions[t.2],
    )
    sum = sum + a.dot(b.cross(c)) / 6.0
  }
  sum
}

///|
test "a lofted sheet faces the side its first section gives" {
  let ring = (r : Double, sweep : Double) => {
    [@values.Seg2::Arc(center=v2(0.0, 0.0), radius=r, start=0.0, sweep~)]
  }
  let tau = 6.283185307179586
  for
    x in [
      ((0.0, 10.0, tau), (20.0, 6.0, tau)),
      ((20.0, 6.0, tau), (0.0, 10.0, tau)),
      ((0.0, 10.0, -tau), (20.0, 6.0, -tau)),
    ] {
    let (a, b) = x
    let cone = sheet_flux([
      sheet_at(a.0, ring(a.1, a.2)),
      sheet_at(b.0, ring(b.1, b.2)),
    ])
    assert_true(cone > 1000.0)
  }
  let legacy = sheet_flux(
    [sheet_at(0.0, ring(10.0, tau)), sheet_at(20.0, ring(6.0, tau))],
    faced=false,
  )
  assert_true(legacy < -1000.0)
  for x in [((0.0, 10.0), -1.0), ((10.0, 0.0), 1.0)] {
    let ((a, b), side) = x
    let strip = sheet_flux([
      sheet_at(0.0, [flat_line(a, b, y=3.0)]),
      sheet_at(5.0, [flat_line(0.0, 10.0, y=3.0)]),
    ])
    assert_true((strip - side * 50.0).abs() < 1.0e-6)
  }
}

///|
test "walls through three sections share their seam" {
  let chain = (ends : Double, join : Double, l : Double, r : Double) => {
    [
      @values.Seg2::Cubic(
        p0=v2(0.0, ends),
        p1=v2(2.0, ends),
        p2=v2(5.0 - l, join),
        p3=v2(5.0, join),
      ),
      Cubic(
        p0=v2(5.0, join),
        p1=v2(5.0 + r, join),
        p2=v2(8.0, ends),
        p3=v2(10.0, ends),
      ),
    ]
  }
  let made = loft_sheet([
      sheet_at(0.0, chain(0.0, 0.0, 1.0, 1.0)),
      sheet_at(5.0, chain(1.0, 6.0, 3.0, 0.5)),
      sheet_at(10.0, chain(0.0, 2.0, 0.5, 2.5)),
    ]).brep
  assert_eq(
    (made.faces.length(), made.edges.length(), made.vertices.length()),
    (2, 7, 6),
  )
  assert_eq(made.edges.filter(e => e.uses.length() == 1).length(), 6)
}

///|
test "what a lofted sheet refuses" {
  let refused = (sections : Array[SheetSection]) => {
    let made = loft_sheet(sections) catch {
      Invalid(_) => return
      e => raise e
    }
    fail("not refused: \{made.brep.faces.length()} faces")
  }
  let line = flat_line(0.0, 10.0)
  let nan = @double.not_a_number
  refused([sheet_at(0.0, [line])])
  refused([sheet_at(0.0, [line]), sheet_at(1.0, sq(1.0))])
  refused([sheet_at(0.0, [line]), sheet_at(1.0, [])])
  refused([sheet_at(0.0, [line]), sheet_at(1.0, [line, flat_line(11.0, 12.0)])])
  refused([sheet_at(0.0, [line]), sheet_at(1.0, [flat_line(nan, 1.0)])])
  refused([sheet_at(nan, [line]), sheet_at(1.0, [line])])
  let spline = @geom.PathSpan::Line(a=v3(0.0, 0.0, 0.0), b=v3(nan, 0.0, 0.0))
  refused([sheet_at(3.0, [line]), InSpace(spans=[spline], joins=[false])])
}

///|
fn line(
  a : (Double, Double, Double),
  b : (Double, Double, Double),
) -> @geom.PathSpan {
  Line(a=@values.vec3(a.0, a.1, a.2), b=@values.vec3(b.0, b.1, b.2))
}

///|
test "three straight rails through open sections in space" {
  let section = (a, b, c) => {
    SheetSection::InSpace(spans=[line(a, b), line(b, c)], joins=[false, false])
  }
  let sections = [
    section((-20.0, 0.0, 0.0), (10.0, 20.0, 40.0), (40.0, 0.0, -10.0)),
    section((-12.5, 0.0, 25.0), (10.0, 15.0, 55.0), (32.5, 0.0, 17.5)),
    section((-5.0, 0.0, 50.0), (10.0, 10.0, 70.0), (25.0, 0.0, 45.0)),
  ]
  let rail = (a : (Double, Double, Double), b : (Double, Double, Double)) => {
    rail_through([line(a, b)])
  }
  let rails = [
    rail((-20.0, 0.0, 0.0), (-5.0, 0.0, 50.0)),
    rail((10.0, 20.0, 40.0), (10.0, 10.0, 70.0)),
    rail((40.0, 0.0, -10.0), (25.0, 0.0, 45.0)),
  ]
  let area = (leaning : Bool) => {
    @tess.measure(loft_sheet(sections, rails~, leaning~).brep).area
  }
  // two flat walls, 3/4 of two triangles
  // (`a_loft_along_three_rails_saved_by_0_69_0_keeps_its_shape_until_it_is_edited`)
  let flat = 0.375 * (7600000.0.sqrt() + 8440000.0.sqrt())
  assert_true((area(false) - flat).abs() < 1.0e-6 * flat)
  let saved = 2126.425269570262
  assert_true((area(true) - saved).abs() < 1.0e-6 * saved)
}
