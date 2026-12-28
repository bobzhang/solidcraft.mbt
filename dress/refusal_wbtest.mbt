// New in this port: what these operations refuse, and that no input ends in a panic.

///|
fn outcome(make : () -> Dressed raise DressError) -> String {
  let made = make() catch {
    Refused(m) => return "refused: \{m}"
    NotCovered(m) => return "not covered: \{m}"
    Broken(m) => return "broken: \{m}"
  }
  made.body.validate_built() catch {
    _ => return "invalid"
  }
  "made"
}

///|
fn block() -> @brep.Brep raise {
  record(f_one_in)
}

///|
test "sizes that aren't sizes" {
  let b = block()
  let edge = at_points([upright[0]])
  let face = FacePicks::at([v3(15.0, 10.0, 10.0)])
  let bad = [
    @double.not_a_number, @double.infinity, @double.neg_infinity, 0.0, -1.0,
  ]
  for r in bad {
    assert_true(outcome(() => fillet(b, edge, r)).has_prefix("refused"))
    assert_true(outcome(() => chamfer(b, edge, r)).has_prefix("refused"))
    assert_true(
      outcome(() => chamfer(b, edge, 1.0, side=Distance(r))).has_prefix(
        "refused",
      ),
    )
    assert_true(
      outcome(() => chamfer(b, edge, 1.0, side=Angle(r))).has_prefix("refused"),
    )
    assert_true(outcome(() => shell(b, face, r)) != "made")
    for
      kind in [
        HoleKind::Simple,
        Counterbore(diameter=r, depth=1.0),
        Counterbore(diameter=9.0, depth=r),
      ] {
      let spec : HoleSpec = {
        position: v3(12.0, 9.0, 10.0),
        direction: v3(0.0, 0.0, -1.0),
        diameter: if kind is Simple {
          r
        } else {
          5.0
        },
        depth: None,
        kind,
      }
      // (an infinitely wide or deep counterbore takes the whole body or more)
      assert_true(outcome(() => hole(b, spec)) != "made")
    }
    assert_true(outcome(() => coil({ ..spring, diameter: r, })) != "made")
    assert_true(outcome(() => coil({ ..spring, turns: r, })) != "made")
    assert_true(outcome(() => coil({ ..spring, section_size: r, })) != "made")
  }
}

///|
test "picks that aren't on the body" {
  let b = block()
  let nan = @double.not_a_number
  for
    p in [
      v3(nan, nan, nan),
      v3(@double.infinity, 0.0, 0.0),
      v3(1.0e300, 1.0e300, -1.0e300),
    ] {
    assert_true(outcome(() => fillet(b, EdgePicks::at([p]), 1.0)) != "invalid")
    assert_true(outcome(() => chamfer(b, EdgePicks::at([p]), 1.0)) != "invalid")
    assert_true(outcome(() => shell(b, FacePicks::at([p]), 1.0)) != "invalid")
    let spec : HoleSpec = {
      position: p,
      direction: p,
      diameter: 2.0,
      depth: None,
      kind: Simple,
    }
    assert_true(outcome(() => hole(b, spec)) != "made")
    assert_true(outcome(() => coil({ ..spring, base: p, })) != "made")
    assert_true(outcome(() => coil({ ..spring, axis: p, })) != "invalid")
    assert_true(
      outcome(() => sweep({ ..flat_xy, origin: p, }, disc(1.0), [])) != "made",
    )
    assert_true(
      outcome(() => {
        sweep(flat_xy, disc(1.0), [
          {
            plane: { ..flat_xz, origin: p, },
            seg: Line(a=v2(0.0, 0.0), b=v2(0.0, 5.0)),
          },
        ])
      }) !=
      "invalid",
    )
  }
}

///|
/// Records with numbers out of range or missing parts: an error, never a panic or a body.
test "broken bodies" {
  let good = block()
  let try_all = (b : @brep.Brep) => {
    for
      made in [
        () => fillet(b, at_points(upright), 1.0),
        () => chamfer(b, at_points(top), 1.0),
        () => shell(b, FacePicks::at([v3(15.0, 10.0, 10.0)]), 1.0),
        () => {
          hole(b, {
            position: v3(12.0, 9.0, 10.0),
            direction: v3(0.0, 0.0, -1.0),
            diameter: 5.0,
            depth: Some(4.0),
            kind: Simple,
          })
        },
      ] {
      assert_true(outcome(made) != "invalid")
    }
    ignore(measure(b)) catch {
      _ => ()
    }
  }
  try_all({ ..good, faces: [], })
  try_all({ ..good, edges: [], })
  try_all({ ..good, vertices: [], })
  try_all({ ..good, shells: [], })
  try_all({ ..good, regions: [], })
  for i in 0..<good.faces.length() {
    let faces = good.faces.copy()
    ignore(faces.remove(i))
    try_all({ ..good, faces, })
    faces.insert(i, { ..good.faces[i], loops: [], })
    try_all({ ..good, faces, })
    faces[i] = { ..good.faces[i], loops: [Edges(edges=[])], }
    try_all({ ..good, faces, })
    faces[i] = {
      ..good.faces[i],
      surface: RationalSpline(u_knots=[], v_knots=[0.0], homogeneous=[]),
    }
    try_all({ ..good, faces, })
    faces[i] = {
      ..good.faces[i],
      surface: Spline(
        u_knots=[0.0, 0.0, 1.0, 1.0],
        v_knots=[0.0, 0.0, 1.0, 1.0],
        points=[[], []],
      ),
    }
    try_all({ ..good, faces, })
  }
  for i, e in good.edges {
    let edges = good.edges.copy()
    edges[i] = { ..e, vertices: (99, -1), }
    try_all({ ..good, edges, })
    edges[i] = { ..e, interval: (@double.not_a_number, 1.0), }
    try_all({ ..good, edges, })
    edges[i] = { ..e, curve: RationalSpline(knots=[0.0, 1.0], homogeneous=[]), }
    try_all({ ..good, edges, })
  }
}

///|
test "a fillet too large for its faces says so as SolidCraft does" {
  let b = block()
  inspect(
    outcome(() => fillet(b, at_points(upright), 11.0)),
    content="refused: the fillet is larger than the faces beside its edges allow, at the edge at (0.000, 0.000, 5.000): one blend runs inside the band another takes off a face they share",
  )
  // SolidCraft makes this one: the rounds just meet, a plate 30 by 20 with round ends
  let (v, a) = measure(fillet(b, at_points(upright), 10.0).body)
  assert_true(close(v, 10.0 * (200.0 + 100.0 * PI), 1.0e-10))
  assert_true(
    close(a, 2.0 * (200.0 + 100.0 * PI) + 10.0 * (20.0 + 20.0 * PI), 1.0e-10),
  )
}

///|
fn spline_path(
  points : Array[(Double, Double)],
) -> Array[PathPiece] raise DressError {
  let curve = @fit.fit_beziers(points.map(p => v2(p.0, p.1))) catch {
    _ => raise Broken("path")
  }
  chain_path([(flat_xz, curve)], v3(0.0, 0.0, 0.0))
}

///|
test "sweeps of other profiles" {
  let gentle = spline_path([(0.0, 0.0), (4.0, 10.0), (15.0, 18.0), (30.0, 20.0)])
  let square = @values.Loop2::polygon([
    v2(-1.0, -1.0),
    v2(1.0, -1.0),
    v2(1.0, 1.0),
    v2(-1.0, 1.0),
  ])
  let bar = sweep(flat_xy, { outer: square, holes: [], }, gentle)
  assert_eq(bar.faces.length(), 6)
  bar.body.validate_built()
  let pipe = sweep(
    flat_xy,
    {
      outer: @values.Loop2::circle(v2(0.0, 0.0), 1.5),
      holes: [@values.Loop2::circle(v2(0.0, 0.0), 1.0)],
    },
    gentle,
  )
  assert_eq(pipe.faces.length(), 4)
  pipe.body.validate_built()
  // both have the length of the path along their centres
  let (rod, _) = measure(record(w_spl_out))
  let (v, _) = measure(bar.body)
  let (w, _) = measure(pipe.body)
  let length = rod / (PI * 2.25)
  assert_true(close(v, 4.0 * length, 1.0e-5))
  assert_true(close(w, PI * 1.25 * length, 1.0e-5))
}

///|
test "sweeps refused or not covered" {
  let line : PathPiece = {
    plane: flat_xz,
    seg: Line(a=v2(0.0, 0.0), b=v2(0.0, 5.0)),
  }
  let turned : PathPiece = {
    plane: flat_xz,
    seg: Line(a=v2(0.0, 5.0), b=v2(5.0, 5.0)),
  }
  let seen = [
    outcome(() => sweep(flat_xy, disc(1.0), [])),
    outcome(() => sweep(flat_xy, disc(1.0), [line, turned])),
    outcome(() => {
      sweep(flat_xy, disc(6.0), [
        {
          plane: flat_xz,
          seg: Arc(center=v2(5.0, 0.0), radius=5.0, start=PI, sweep=-PI / 2.0),
        },
      ])
    }),
    outcome(() => {
      sweep(
        flat_xy,
        disc(2.0),
        spline_path([
          (0.0, 0.0),
          (0.0, 30.0),
          (20.0, 30.0),
          (20.0, 5.0),
          (0.0, 0.5),
          (-20.0, 0.0),
        ]),
      )
    }),
    outcome(() => sweep(flat_xy, { outer: { segs: [], }, holes: [], }, [line])),
  ]
  let want = [
    "refused: the path needs 1…1000 curves", "not covered: a path with a corner",
    "refused: the profile reaches past the centre of a bend in the path: it must stay inside the radius of every bend it turns towards (the tightest bend here is 5 mm)",
    "refused: the sweep runs into itself: its walls cross where the path comes back past them",
    "refused: profile has no area",
  ]
  for i, s in seen {
    assert_eq(s, want[i])
  }
}

///|
/// The app finds the smooth edge too and says there is nothing to round; it never goes on to the
/// next sharp edge.
test "a pick on a smooth edge takes no other edge" {
  let boss = cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), 12.0, 30.0)
  let plate = plate_with(10.0, boss)
  let edged = fillet(plate, at_points([(-25.0, 30.0, 10.0)]), 2.0).body
  for at in [(-25.0, 28.0, 10.0), (-25.0, 27.0, 10.0)] {
    let said = try fillet(edged, at_points([at]), 1.0) |> ignore catch {
      NotCovered(why) => why
      e => fail("\{e}")
    } noraise {
      _ => "built"
    }
    assert_eq(said, "a pick that falls on a smooth edge")
  }
}

///|
/// f417094 and the app's answers to us-hole-030, -045 and -210: the seam of the hole's wall is
/// as near as its rim and is not counted; at 210 degrees an edge of the box is nearer than the rim.
test "a pick re-found on a rim, past the seam at it" {
  let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 36.0, 16.0)).brep
  let pin = @primitives.make_cylinder(
      v3(14.0, 17.0, -1.0),
      v3(0.0, 0.0, 1.0),
      1.62109,
      40.0,
    ).brep
  let body = less(box, pin)
  for
    case in [
      (30.13, 22907.3215798, 5456.38330947),
      (45.13, 22907.3215798, 5456.38330947),
      (210.13, 22905.974274, 5450.6249862),
    ] {
    let (degrees, volume, area) = case
    let a = degrees * PI / 180.0
    let r = 8.62109
    let pick = (14.0 + r * @det.cos(a), 17.0 + r * @det.sin(a), -5.0)
    let made = fillet(body, at_points([pick]), 0.5)
    assert_eq(made.warning, "1 edge reference(s) re-found on the nearest edge")
    measures("rim", made.body, volume, area, 1.0e-9)
  }
}
