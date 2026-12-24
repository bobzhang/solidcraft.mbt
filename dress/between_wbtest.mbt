// Shells of bodies that are what several whole shapes have in common: what the web app 0.70.0
// gave for the same bodies, and what is refused.

///|
fn cut_by(b : @brep.Brep, tools : Array[@brep.Brep]) -> @brep.Brep raise Error {
  let mut b = b
  for t in tools {
    b = combined(b, t, Difference).0
  }
  b
}

///|
/// Volume and area, and the counts with seams and smooth pieces merged as the app has them.
fn between_as(
  name : String,
  b : @brep.Brep,
  volume : Double,
  area : Double,
  counted : (Int32, Int32, Int32),
) -> Unit raise Error {
  measures(name, b, volume, area, 1.0e-7)
  let c = @counts.merged(b)
  assert_eq((c.faces, c.edges, c.vertices), counted)
}

///|
test "half a ball opened" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [
    @primitives.make_box(v3(-40.0, -40.0, -40.0), v3(80.0, 80.0, 40.0)).brep,
  ])
  let made = shell(b, FacePicks::at([v3(1.0, 2.0, 0.0)]), 2.0).body
  between_as("half-open", made, 1022.06480997, 1143.53972591, (3, 4, 4))
}

///|
test "half a ball hollowed" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [
    @primitives.make_box(v3(-40.0, -40.0, -40.0), v3(80.0, 80.0, 40.0)).brep,
  ])
  let made = shell(b, FacePicks::at([]), 1.5).body
  between_as("half-shut", made, 1145.11052223, 1536.23880761, (4, 4, 4))
}

///|
test "half a ball with walls to both sides" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [
    @primitives.make_box(v3(-40.0, -40.0, -40.0), v3(80.0, 80.0, 40.0)).brep,
  ])
  let made = shell(b, FacePicks::at([v3(1.0, 2.0, 0.0)]), 2.0, side=Both).body
  between_as("half-both", made, 1260.82585164, 1394.86713819, (3, 4, 4))
}

///|
test "a ball hollowed" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [])
  let made = shell(b, FacePicks::at([]), 2.0).body
  between_as("ball-shut", made, 2044.12961994, 2060.88478075, (2, 2, 4))
}

///|
test "a cut ball opened at two flats that meet" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [
    @primitives.make_box(v3(-40.0, -40.0, -43.0), v3(80.0, 80.0, 40.0)).brep,
    @primitives.make_box(v3(4.0, -40.0, -40.0), v3(40.0, 80.0, 80.0)).brep,
  ])
  let made = shell(
      b,
      FacePicks::at([v3(1.0, 2.0, -3.0), v3(4.0, 1.0, 2.0)]),
      1.0,
    ).body
  between_as("corner-both", made, 517.945828661, 1112.14572199, (4, 10, 8))
}

///|
test "a bored ball opened round its bore" {
  let b = cut_by(@primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep, [
    @primitives.make_box(v3(-40.0, -40.0, -44.0), v3(80.0, 80.0, 40.0)).brep,
    @primitives.make_cylinder(v3(0.0, 0.0, -20.0), v3(0.0, 0.0, 1.0), 3.0, 40.0).brep,
  ])
  let made = shell(b, FacePicks::at([v3(6.0, 2.0, -4.0)]), 1.0).body
  between_as("bored-open", made, 1047.27696993, 2172.86023414, (6, 12, 8))
}

///|
test "a cylinder cut along, opened at an end" {
  let b = cut_by(
    @primitives.make_cylinder(
      v3(-0.0, 0.0, -40.0),
      v3(0.0, 0.0, 1.0),
      12.75,
      80.0,
    ).brep,
    [
      @primitives.make_box(v3(-60.0, -60.0, -69.82), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(-60.0, -60.0, 9.82), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(8.74, -60.0, -60.0), v3(60.0, 120.0, 120.0)).brep,
    ],
  )
  let made = shell(b, FacePicks::at([v3(5.4767, 10.3422, 9.82)]), 0.48).body
  between_as("t012", made, 922.616450477, 3881.60825494, (7, 12, 8))
}

///|
test "a cylinder cut aslant with walls outside" {
  let b = cut_by(
    @primitives.make_cylinder(
      v3(-24.565099438578144, 0.0, -31.568273465186017),
      v3(0.6141274859644537, 0.0, 0.7892068366296504),
      10.26,
      80.0,
    ).brep,
    [
      @primitives.make_box(v3(-60.0, -60.0, -69.715), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(-60.0, -60.0, 9.715), v3(120.0, 120.0, 60.0)).brep,
    ],
  )
  let made = shell(
      b,
      FacePicks::at([v3(-4.2641, -6.3633, -9.715)]),
      1.42,
      side=Outside,
    ).body
  between_as("t002", made, 3180.80543842, 4612.05212945, (5, 6, 4))
}

///|
test "a bored D with walls to both sides" {
  let b = cut_by(
    @primitives.make_cylinder(
      v3(-0.0, 0.0, -40.0),
      v3(0.0, 0.0, 1.0),
      11.28,
      80.0,
    ).brep,
    [
      @primitives.make_box(v3(-60.0, -60.0, -71.83), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(-60.0, -60.0, 11.83), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(4.76, -60.0, -60.0), v3(60.0, 120.0, 120.0)).brep,
      @primitives.make_cylinder(
        v3(0.0, -60.0, -0.57),
        v3(0.0, 1.0, 0.0),
        2.14,
        120.0,
      ).brep,
    ],
  )
  let made = shell(
      b,
      FacePicks::at([v3(3.2841, -9.0793, 11.83)]),
      1.41,
      side=Both,
    ).body
  between_as("t058", made, 3001.272454, 4341.81332055, (9, 18, 12))
}

///|
test "where the app moves a seam or keeps an edge" {
  // the app: 12 edges, its cavity's seam on the other side of the hole
  let b = cut_by(
    @primitives.make_cylinder(
      v3(0.0, 0.0, -40.0),
      v3(0.0, 0.0, 1.0),
      10.62,
      80.0,
    ).brep,
    [
      @primitives.make_box(v3(-60.0, -60.0, -66.97), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_box(v3(-60.0, -60.0, 6.97), v3(120.0, 120.0, 60.0)).brep,
      @primitives.make_cylinder(
        v3(0.0, -60.0, 0.53),
        v3(0.0, 1.0, 0.0),
        2.92,
        120.0,
      ).brep,
    ],
  )
  let draft = Draft::of(b)
  let floor = resolve_faces(
    draft,
    FacePicks::at([v3(-2.5451, 5.7923, -6.97)]),
    [],
  )
  let made = draft.hollowed_between(b, floor, 0.0, 1.68) catch {
    NotCovered(m) => {
      assert_eq(m, "walls whose edges meet otherwise once moved")
      return
    }
    e => fail("\{e}")
  }
  fail("built: \{made is Some(_)}")
}
