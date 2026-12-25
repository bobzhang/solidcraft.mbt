// Ruled Surface: the tests of crates/kernel-solidcore/src/surface_ruled.rs. The handles of a strip off a curved
// face and the skins with a repeated knot are in ruled_wbtest.mbt.

///|
/// How a surface is ruled, and a point on the face it leaves.
fn ruled_as(
  mode : @surfaces.RuledMode,
  distance : Double,
  face : @values.Vec3,
  corners~ : @surfaces.RuledCorners = Mitre,
  flip~ : Bool = false,
) -> (@surfaces.Ruled, @values.Vec3) {
  ({ distance, mode, flip, corners, face: [], }, face)
}

///|
fn ruled_on(
  b : @brep.Brep,
  picks : Array[@values.Vec3],
  r : (@surfaces.Ruled, @values.Vec3),
) -> @brep.Brep raise {
  let made = @surfaces.ruled_surface(
    b,
    picks,
    { ..r.0, face: one_face(b, r.1), },
    [],
  )
  made.body.validate_built()
  assert_eq(made.faces.length(), made.body.faces.length())
  made.body
}

///|
/// The edges of `b` two faces use, by another count than the original's: the faces' own uses.
fn shared_edges(b : @brep.Brep) -> Int32 {
  let uses = b.edges.map(_ => 0)
  for f in b.faces {
    for l in f.loops {
      if l is Edges(edges~) {
        for u in edges {
          uses[u.edge] += 1
        }
      }
    }
  }
  uses.filter(n => n == 2).length()
}

///|
fn ten_box() -> @brep.Brep raise {
  block(rect(0.0, 0.0, 10.0, 10.0), 0.0, 10.0)
}

///|
test "a_straight_edge_in_every_mode" {
  let b = ten_box()
  let edge = [p3(5.0, 0.0, 10.0)]
  let top = p3(5.0, 5.0, 10.0)
  let front = p3(5.0, 0.0, 5.0)
  let (s30, c30) = @det.sin_cos(PI / 6.0)
  let (s10, c10) = @det.sin_cos(PI / 18.0)
  let h = 4.0 * (0.5 : Double).sqrt()
  let cases = [
    (ruled_as(Normal, 4.0, top), p3(0.0, 0.0, 10.0), p3(10.0, 0.0, 14.0)),
    (ruled_as(Tangent, 4.0, top), p3(0.0, -4.0, 10.0), p3(10.0, 0.0, 10.0)),
    (
      ruled_as(Angle(PI / 6.0, None), 4.0, top),
      p3(0.0, -4.0 * s30, 10.0),
      p3(10.0, 0.0, 10.0 + 4.0 * c30),
    ),
    (
      ruled_as(Angle(PI / 18.0, Some(p3(0.0, 0.0, 1.0))), 4.0, front),
      p3(0.0, -4.0 * s10, 10.0),
      p3(10.0, 0.0, 10.0 + 4.0 * c10),
    ),
    (
      ruled_as(Direction(p3(0.0, -3.0, 3.0)), 4.0, top),
      p3(0.0, -h, 10.0),
      p3(10.0, 0.0, 10.0 + h),
    ),
    (ruled_as(Normal, 4.0, front), p3(0.0, -4.0, 10.0), p3(10.0, 0.0, 10.0)),
    (
      ruled_as(Normal, 4.0, top, flip=true),
      p3(0.0, 0.0, 6.0),
      p3(10.0, 0.0, 10.0),
    ),
  ]
  for c in cases {
    let s = ruled_on(b, edge, c.0)
    assert_eq(s.faces.length(), 1)
    has_area(s, 40.0, 1.0e-9)
    let (lo, hi) = corners(s)
    assert_true(lo.dist(c.1) < 1.0e-9 && hi.dist(c.2) < 1.0e-9)
    assert_true(s.faces[0].surface is Plane(..))
  }
}

///|
/// A cylinder's rim is one circle: picked all round, off its end, where the wall's own seam stands.
test "a_circle_in_every_mode" {
  let c = block(
    { outer: @values.Loop2::circle(v(0.0, 0.0), 10.0), holes: [], },
    0.0,
    20.0,
  )
  let rim = [0.3, 1.9, 3.4, 5.0].map(a => {
    p3(10.0 * @det.cos(a), 10.0 * @det.sin(a), 20.0)
  })
  let top = p3(0.0, 0.0, 20.0)
  let side = p3(10.0 * @det.cos(0.3), 10.0 * @det.sin(0.3), 10.0)
  let tube = 2.0 * PI * 10.0 * 4.0
  let ring = PI * (14.0 * 14.0 - 100.0)
  let cases = [
    (ruled_as(Normal, 4.0, top), tube),
    (ruled_as(Tangent, 4.0, top), ring),
    (ruled_as(Angle(PI / 6.0, None), 4.0, top), PI * 4.0 * 22.0),
    (ruled_as(Direction(p3(0.0, 0.0, 2.0)), 4.0, top), tube),
    (ruled_as(Normal, 4.0, side), ring),
    (ruled_as(Tangent, 4.0, side), tube),
  ]
  for c0 in cases {
    let s = ruled_on(c, rim, c0.0)
    has_area(s, c0.1, 2.0e-3)
    // each strip shares its sides with the next: the strip closes round
    assert_eq(shared_edges(s), s.faces.length())
  }
}

///|
test "a_closed_chain_round_a_box_top" {
  let b = ten_box()
  let rim = [
    p3(5.0, 0.0, 10.0),
    p3(10.0, 5.0, 10.0),
    p3(5.0, 10.0, 10.0),
    p3(0.0, 5.0, 10.0),
  ]
  let top = p3(5.0, 5.0, 10.0)
  let h = 2.0 * (0.5 : Double).sqrt()
  let angle : @surfaces.RuledMode = Angle(PI / 4.0, None)
  let cases = [
    (ruled_as(Normal, 2.0, top), 80.0, 4),
    (ruled_as(Tangent, 2.0, top), 96.0, 4),
    (ruled_as(Tangent, 2.0, top, corners=Round), 80.0 + PI * 4.0, 8),
    (ruled_as(angle, 2.0, top), 80.0 + 4.0 * 2.0 * h, 4),
    (ruled_as(angle, 2.0, top, corners=Round), 80.0 + PI * h * 2.0, 8),
  ]
  for c in cases {
    let s = ruled_on(b, rim, c.0)
    has_area(s, c.1, 2.0e-3)
    assert_eq((s.faces.length(), shared_edges(s)), (c.2, c.2))
    let sewn = @surfaces.stitch([s], 0.0).body
    assert_eq((sewn.faces.length(), shared_edges(sewn)), (c.2, c.2))
  }
}

///|
test "an_inside_corner_is_cut_back" {
  let outer = profile_of([
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 10.0),
    (10.0, 10.0),
    (10.0, 20.0),
    (0.0, 20.0),
  ])
  let ell = block(outer, 0.0, 10.0)
  let rim = [
    p3(10.0, 0.0, 10.0),
    p3(20.0, 5.0, 10.0),
    p3(15.0, 10.0, 10.0),
    p3(10.0, 15.0, 10.0),
    p3(5.0, 20.0, 10.0),
    p3(0.0, 10.0, 10.0),
  ]
  let top = p3(5.0, 5.0, 10.0)
  has_area(ruled_on(ell, rim, ruled_as(Tangent, 2.0, top)), 176.0, 1.0e-9)
  has_area(
    ruled_on(ell, rim, ruled_as(Tangent, 2.0, top, corners=Round)),
    156.0 + 5.0 * PI,
    2.0e-3,
  )
}

///|
/// The box side a cylinder cut, in the original's test by a boolean: here the cup's outline raised along y.
test "an_edge_a_cut_left" {
  let (r, half) = (40.0, 14.0)
  let z = (x : Double) => 50.0 - (r * r - x * x).sqrt()
  let a = @det.asin(half / r)
  let plane : @values.Plane = {
    origin: p3(0.0, 14.0, 0.0),
    x: p3(1.0, 0.0, 0.0),
    y: p3(0.0, 0.0, 1.0),
  }
  // x across z points along -y
  let outline : Array[@values.Seg2] = [
    Line(a=v(-half, 0.0), b=v(half, 0.0)),
    Line(a=v(half, 0.0), b=v(half, z(half))),
    Arc(center=v(0.0, 50.0), radius=r, start=-PI / 2.0 + a, sweep=-2.0 * a),
    Line(a=v(-half, z(half)), b=v(-half, 0.0)),
  ]
  let cup = @extrude.extrude_region(
      plane,
      { outer: { segs: outline, }, holes: [], },
      0.0,
      28.0,
    ).brep
  let rim = [p3(0.0, -14.0, 10.0)]
  let want = 3.0 * 80.0 * a
  for
    x in [
      ruled_as(Normal, 3.0, p3(0.0, -14.0, 5.0)),
      ruled_as(Tangent, 3.0, p3(0.0, 0.0, 10.0)),
    ] {
    let s = ruled_on(cup, rim, x)
    has_area(s, want, 2.0e-3)
    let (lo, hi) = corners(s)
    assert_true((lo.y + 17.0).abs() < 1.0e-6 && (hi.y + 14.0).abs() < 1.0e-6)
  }
}

///|
test "strips_come_from_their_edges" {
  let b = ten_box()
  let rim = [p3(5.0, 0.0, 10.0), p3(10.0, 5.0, 10.0)]
  let r = ruled_as(Tangent, 2.0, p3(5.0, 5.0, 10.0), corners=Round)
  let made = @surfaces.ruled_surface(b, rim, r.0, [])
  let counts = made.faces.map(f => {
    f.origins.filter(o => o is Edge(operand=0, ..)).length()
  })
  assert_eq(counts.filter(n => n == 1).length(), 2)
  assert_true(counts.all(n => n == 1 || n == 2))
}

///|
test "hostile_ruled_settings_are_refused" {
  let b = ten_box()
  let edge = [p3(5.0, 0.0, 10.0)]
  let top = p3(5.0, 5.0, 10.0)
  let face = one_face(b, top)
  let why = (picks, r : (@surfaces.Ruled, @values.Vec3)) => {
    refusal(() => @surfaces.ruled_surface(b, picks, { ..r.0, face, }, []))
  }
  for d in [0.0, -1.0, @double.not_a_number, @double.infinity, 1.0e300] {
    assert_eq(
      why(edge, ruled_as(Normal, d, top)),
      "the ruled surface distance must be positive and finite",
    )
  }
  let x = p3(1.0, 0.0, 0.0)
  for
    c in (
      [
        (
          Angle(@double.not_a_number, None),
          "the ruled surface angle must be finite, a full turn at most",
        ),
        (
          Angle(0.5, Some(p3(0.0, 0.0, 0.0))),
          "the reference direction has no length",
        ),
        (Angle(0.5, Some(x)), "the reference direction runs along an edge"),
        (Direction(p3(0.0, 0.0, 0.0)), "the direction has no length"),
        (
          Direction(x),
          "the strip would run along an edge: pick another direction",
        ),
        (
          Direction(p3(@double.not_a_number, 0.0, 1.0)),
          "the direction has no length",
        ),
      ] : Array[(@surfaces.RuledMode, String)]) {
    assert_eq(why(edge, ruled_as(c.0, 2.0, top)), c.1)
  }
  let r = ruled_as(Normal, 2.0, top)
  let corner = [p3(5.0, 0.0, 10.0), p3(0.0, 5.0, 10.0), p3(0.0, 0.0, 5.0)]
  assert_eq(why(corner, r), "the edges branch: pick one chain")
  assert_eq(why([], r), "pick the edges of a chain")
  assert_true(why([p3(500.0, 0.0, 0.0)], r).has_prefix("no edge at "))
}
