// New in this port: lofts along guide rails, against bodies SolidCraft's app built (its test
// design lofts-through-curved-sections-0.69.0.sc) and forms known exactly.

///|
/// The spline through points (x, z) of the plane y = 0, as the app's rails sample it.
fn upright_rail(pts : Array[(Double, Double)]) -> Array[@values.Vec3] raise {
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  rail_through(
    @fit.fit_beziers(pts.map(p => v2(p.0, p.1))).map(s => {
      @geom.PathSpan::Curve(plane~, seg=s)
    }),
  )
}

///|
fn three_circles() -> Array[Profile] {
  [
    profile_on(up(0.0), ring_at(0.0, 0.0, 20.0)),
    profile_on(up(40.0), ring_at(0.0, 0.0, 30.0)),
    profile_on(up(100.0), ring_at(0.0, 0.0, 12.0)),
  ]
}

///|
/// The rails of `three_circles`, to the right and to the left.
fn two_rails() -> (Array[@values.Vec3], Array[@values.Vec3]) raise {
  (
    upright_rail([(20.0, 0.0), (30.0, 40.0), (12.0, 100.0)]),
    upright_rail([(-20.0, 0.0), (-30.0, 40.0), (-12.0, 100.0)]),
  )
}

///|
test "circles along one and two rails" {
  let (right, left) = two_rails()
  for rails in [[right], [right, left], [left, right], [right.rev()]] {
    let s = loft(three_circles(), rails~)
    checked(s, 196757.065474, 17745.6050041, (3, 3, 2))
    all_named(s, [0])
  }
  // the sections from the far end on: the same body, its caps the other way round
  let s = loft(three_circles().rev(), rails=[right])
  let m = sound(s)
  close_to(m.volume, 196757.065474, 1.0e-9)
  all_named(s, [0])
}

///|
test "circles along a centerline" {
  let s = loft_along_centerline(three_circles(), [
    Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 0.0, 100.0)),
  ])
  checked(s, 205931.282729, 18187.9622372, (3, 3, 2))
}

///|
fn drawn_rails(sketches : String) -> Array[Array[@values.Vec3]] raise {
  guard unpacked(sketches) is Object(all) &&
    all.get("rails") is Some(Array(rails)) else {
    fail("no rails")
  }
  let out = []
  for r in rails {
    guard r is Array(pts) else { fail("not a rail") }
    let row = []
    for p in pts {
      row.push(numbers_of(p))
    }
    out.push(row)
  }
  out
}

///|
test "circles along three rails" {
  let s = loft(
    through(three_rail_sketches, [1, 2]),
    rails=drawn_rails(three_rail_sketches),
    fit=LeaningWarp,
  )
  checked(s, 337166.153861, 28198.2759007, (3, 3, 2))
}

///|
test "ellipses along four rails" {
  let s = loft(
    through(four_rail_sketches, [1, 2, 3]),
    rails=drawn_rails(four_rail_sketches),
    fit=LeaningWarp,
  )
  checked(s, 446908.254513, 44056.1747899, (3, 3, 2))
}

///|
/// Straight rails between two rings of points.
fn straight_rails(
  points : Array[(Double, Double)],
  from : Double,
  to : Double,
  height : Double,
) -> Array[Array[@values.Vec3]] {
  points.map(p => {
    [v3(p.0 * from, p.1 * from, 0.0), v3(p.0 * to, p.1 * to, height)]
  })
}

///|
test "straight rails keep a cone and a pyramid" {
  let ring = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0), (0.6, 0.8)]
  for n in 1..<6 {
    let s = loft(
      [
        profile_on(up(0.0), ring_at(0.0, 0.0, 10.0)),
        profile_on(up(30.0), ring_at(0.0, 0.0, 20.0)),
      ],
      rails=straight_rails(ring[:n].to_owned(), 10.0, 20.0, 30.0),
    )
    let m = sound(s)
    close_to(m.volume, 7000.0 * PI, 1.0e-9)
    close_to(m.area, PI * 30.0 * 1000.0.sqrt() + PI * 500.0, 1.0e-9)
    assert_eq(counted(s), (3, 3, 2))
  }
  let corners = [(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)]
  for n in 3..<5 {
    let s = loft(
      [profile_on(up(0.0), sq(10.0)), profile_on(up(30.0), sq(20.0))],
      rails=straight_rails(corners[:n].to_owned(), 10.0, 20.0, 30.0),
    )
    let m = sound(s)
    close_to(m.volume, 28000.0, 1.0e-9)
    assert_eq(counted(s), (6, 12, 8))
  }
}

///|
test "circles square to an arc are a piece of a ring" {
  let end : @values.Plane = {
    origin: v3(40.0, 0.0, 40.0),
    x: v3(0.0, 0.0, -1.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let s = loft_along_centerline(
    [
      profile_on(up(0.0), ring_at(0.0, 0.0, 5.0)),
      profile_on(end, ring_at(0.0, 0.0, 5.0)),
    ],
    [
      Arc(
        a=v3(0.0, 0.0, 0.0),
        center=v3(40.0, 0.0, 0.0),
        axis=v3(0.0, 1.0, 0.0),
        angle=PI / 2.0,
      ),
    ],
  )
  let m = sound(s)
  close_to(m.volume, PI * 25.0 * 20.0 * PI, 1.0e-7)
  close_to(m.area, 10.0 * PI * 20.0 * PI + 50.0 * PI, 1.0e-7)
  assert_eq(counted(s), (3, 3, 2))
}

///|
fn rail_refusal(
  sections : Array[Profile],
  rails : Array[Array[@values.Vec3]],
) -> String raise {
  let made : Result[Solid, LoftError] = Ok(loft(sections, rails~)) catch {
    e => Err(e)
  }
  match made {
    Ok(_) => fail("built")
    Err(e) => e.to_string()
  }
}

///|
test "rails a loft can't follow are refused" {
  let (right, left) = two_rails()
  let circles = three_circles()
  let has = (said : String, text : String) => {
    guard said.contains(text) else { fail(said) }
  }
  // short of the last section, and away from the outlines
  has(rail_refusal(circles, [right[:20].to_owned()]), "does not reach section")
  has(
    rail_refusal(circles, [[v3(5.0, 0.0, 0.0), v3(5.0, 0.0, 100.0)]]),
    "from its curves",
  )
  has(rail_refusal(circles, [right, right]), "same point")
  has(rail_refusal(circles, [right, left, right]), "same point")
  has(
    rail_refusal(circles, [
      [v3(20.0, 0.0, 0.0), v3(@double.not_a_number, 0.0, 1.0)],
    ]),
    "finite points",
  )
  has(rail_refusal(circles, [[v3(20.0, 0.0, 0.0)]]), "finite points")
  has(rail_refusal(circles, Array::make(17, right)), "16 guide rails")
  // three rails on one line
  has(
    rail_refusal(
      [profile_on(up(0.0), sq(10.0)), profile_on(up(30.0), sq(10.0))],
      straight_rails([(1.0, -0.5), (1.0, 0.0), (1.0, 0.5)], 10.0, 10.0, 30.0),
    ),
    "along one line",
  )
  has(
    rail_refusal(
      [profile_on(up(0.0), sq(10.0)), profile_on(up(30.0), sq(20.0))],
      straight_rails([(1.0, 1.0)], 10.0, 20.0, 30.0),
    ),
    "flat sides",
  )
  let said = try {
    ignore(
      loft(
        circles,
        rails=[right, left, upright_rail([(0.0, 0.0), (0.0, 100.0)])],
        continuity=(G1, G0),
      ),
    )
    "built"
  } catch {
    e => e.to_string()
  }
  has(said, "above g0")
}
