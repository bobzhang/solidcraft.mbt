// The numbers wanted are those of the tests of crates/feature-fabrication/src/overhang.rs and
// crates/engine/tests/unit/schema/surface_analysis_tests.rs.

///|
let quarter_pi : Double = 0.7853981633974483

///|
let up : @values.Vec3 = v3(0.0, 0.0, 1.0)

///|
fn radians(degrees : Double) -> Double {
  degrees * quarter_pi / 45.0
}

///|
/// The faces past the limit, where every face could be measured.
fn leaning(
  body : @brep.Brep,
  up : @values.Vec3,
  limit : Double,
  plate : Double,
) -> Array[@inspect.Leaning] raise {
  let (faces, unchecked) = @inspect.leaning_faces(body, up, limit, plate)
  assert_eq(unchecked, [])
  faces
}

///|
fn area_of(faces : Array[@inspect.Leaning]) -> Double {
  faces.fold(init=0.0, (sum, f) => sum + f.area)
}

///|
fn flat_region(points : Array[(Double, Double)]) -> @values.Loop2 {
  @values.Loop2::polygon(points.map(p => @values.vec2(p.0, p.1)))
}

///|
test "a face at the angle limit doesn't count" {
  for
    row in [
      (45.0, 45.0, 0),
      (45.01, 45.0, 1),
      (45.01, 45.05, 0),
      (45.05, 45.05, 0),
      (45.06, 45.05, 1),
    ] {
    let (slope, limit, wanted) = row
    let turn = @primitives.motion(
      v3(0.0, 0.0, 5.0),
      v3(0.0, 0.0, 0.0),
      v3(1.0, 0.0, 0.0),
      radians(slope),
    )
    let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(12.0, 10.0, 8.0))
    let body = @primitives.transform(box, turn).brep
    let faces = leaning(body, up, limit, -100.0)
    // The other face under it leans by what is left of a right angle.
    let other = if 90.0 - slope > limit { 1 } else { 0 }
    assert_eq(faces.length(), wanted + other)
  }
}

///|
test "a small raised face counts whole, one on the plate not at all" {
  let lip = @primitives.make_box(v3(0.0, 0.0, 3.0), v3(540.0, 0.2, 1.0)).brep
  guard! leaning(lip, up, 45.0, 0.0) is [face]
  assert_true(near(face.area, 108.0, 1.0e-7))
  assert_eq(face.steepest, 90.0)
  assert_true(near(face.lowest_at.z, 3.0, 1.0e-8))
  assert_true(leaning(lip, up, 45.0, 3.0).is_empty())
}

///|
test "a round counts as far as it leans, and not where it rises" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(60.0, 40.0, 20.0)).brep
  let picks = @dress.EdgePicks::at([v3(0.0, 20.0, 20.0)])
  let rounded = @dress.fillet(block, picks, 5.0).body
  guard! leaning(rounded, v3(0.0, 0.0, -1.0), 45.0, -20.0) is [face]
  // Less the arc within a ten-thousandth of the plate.
  let on_plate = @det.acos(1.0 - 1.0e-4 / 5.0)
  assert_true(near(face.area, 200.0 * (quarter_pi - on_plate), 1.0e-3))
  assert_true(leaning(rounded, up, 45.0, 0.0).is_empty())
}

///|
test "a round about a rim" {
  let disc = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 10.0, 10.0).brep
  let rounded = (z : Double) => {
    @dress.fillet(disc, @dress.EdgePicks::at([v3(10.0, 0.0, z)]), 2.0).body
  }
  assert_true(leaning(rounded(10.0), up, 45.05, 0.0).is_empty())
  guard! leaning(rounded(0.0), up, 45.05, 0.0) is [face]
  assert_true(near(face.area, 85.208, 0.01))
}

///|
test "a quarter of a tube, each way up" {
  let tube = (radius : Double) => {
    @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(1.0, 0.0, 0.0),
      radius,
      200.0,
    ).brep
  }
  let (outer, inner) = (120.0, 117.6)
  let corner = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(200.0, 130.0, 130.0)).brep
  let cut = @boolean.boolean(tube(outer), tube(inner), Difference).body
  guard! cut is Some(cut)
  guard! @boolean.boolean(cut, corner, Intersection).body is Some(bend)
  let inside = inner * 200.0 * quarter_pi
  let on_plate = @det.acos(1.0 - 1.0e-4 / outer)
  let outside = outer * 200.0 * (quarter_pi - on_plate)
  for
    row in [
      (up, 0.0, 1, inside),
      (v3(0.0, 1.0, 0.0), 0.0, 2, inside),
      (v3(0.0, 0.0, -1.0), -outer, 1, outside),
    ] {
    let faces = leaning(bend, row.0, 45.0, row.1)
    assert_eq(faces.length(), row.2)
    assert_true(near(area_of(faces), row.3, 0.1))
  }
}

///|
test "a hole in a leaning face is left out" {
  let (s, c) = @det.sin_cos(radians(30.0))
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 5.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, c, s),
  }
  let outer = flat_region([(-5.0, -5.0), (5.0, -5.0), (5.0, 5.0), (-5.0, 5.0)])
  let hole = @values.Loop2::circle(@values.vec2(0.0, 0.0), 2.0)
  let plate = @extrude.extrude_region(
      plane,
      { outer, holes: [hole], },
      0.0,
      1.0,
    ).brep
  guard! leaning(plate, up, 45.0, 0.0) is [face]
  assert_true(near(face.area, 100.0 - 16.0 * quarter_pi, 1.0e-9))
  assert_true(near(face.lowest_at.z, 2.5, 1.0e-7))
  assert_true(near(face.steepest, 60.0, 1.0e-9))
}

///|
test "only the part of a curved roof past the limit" {
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 200.0),
    x: v3(1.0, 0.0, 0.0),
    y: up,
  }
  let (start, end) = (radians(-59.0), radians(-30.0))
  let at = (angle : Double) => {
    let (s, c) = @det.sin_cos(angle)
    @values.vec2(100.0 * c, 100.0 * s)
  }
  let nought = @values.vec2(0.0, 0.0)
  let (a, b) = (at(start), at(end))
  let sector : @values.Region2 = {
    outer: {
      segs: [
        Line(a=nought, b=a),
        Arc(center=nought, radius=100.0, start~, sweep=end - start),
        Line(a=b, b=nought),
      ],
    },
    holes: [],
  }
  let body = @extrude.extrude_region(plane, sector, 0.0, 385.0).brep
  let faces = leaning(body, up, 45.05, 0.0)
  guard! faces.filter(f => near(f.steepest, 59.0, 1.0e-4)) is [roof]
  assert_true(near(roof.area, 38500.0 * radians(59.0 - 45.05), 0.1))
  for p in [roof.steepest_at, roof.lowest_at] {
    assert_true(near(p.x, a.x, 1.0e-5) && near(p.z - 200.0, a.y, 1.0e-5))
  }
}

///|
test "part of a spline face, and one shown to stay within the limit" {
  // z = 0.05 (y - 4)² seen from below: it leans by less than 80° where 0.1 |y - 4| > tan 10°.
  let bowl = graph(whole(10), [], (2.0, 7.0))
  let down = v3(0.0, 0.0, -1.0)
  guard! leaning(bowl, down, 80.0, -100.0) is [face]
  let t = @det.tan(radians(10.0))
  let length = (t * (1.0 + t * t).sqrt() + @det.asinh(t)) / 0.1
  assert_true(near(face.area, 5.0 * length, 1.0e-4))
  assert_true(near(face.steepest, 90.0, 1.0e-3))
  assert_true(leaning(bowl, up, 45.0, -100.0).is_empty())
  // From the side no part leans further than the bowl is steep: atan 0.4 is 21.8°.
  assert_true(leaning(bowl, v3(0.0, 1.0, 0.0), 22.0, -100.0).is_empty())
}

///|
/// What the report of all shown bodies says.
fn said_of(r : @inspect.Overhangs) -> Json {
  let at = (p : @values.Vec3) => {
    Json::array([p.x, p.y, p.z].map(x => Json::number(rounded(x))))
  }
  {
    "plate": match r.plate {
      Some(x) => Json::number(rounded(x))
      None => Json::null()
    },
    "area": Json::number((r.area * 1.0e3).round() / 1.0e3),
    "faces": Json::array(
      r.faces.map(f => {
        [
          Json::string(f.0),
          Json::number((f.1.area * 1.0e3).round() / 1.0e3),
          at(f.1.lowest_at),
        ]
      }),
    ),
    "unchecked": Json::array(
      r.unchecked.map(u => Json::string("\{u.0}: \{u.2}")),
    ),
  }
}

///|
test "the report of a design" {
  let model = opened(
    "\"features\":[\{boxed(1, "\"0\",\"0\",\"0\"", "10,10,5", 0)},\{boxed(2, "\"0\",\"10\",\"6\"", "0.2,10,1", 0)}]",
  )
  json_inspect(said_of(@inspect.overhangs(model)), content={
    "plate": 0,
    "area": 2,
    "faces": [["Body2", 2, [0.19375, 15, 6]]],
    "unchecked": [],
  })
  json_inspect(said_of(@inspect.overhangs(model, body="Body2")), content={
    "plate": 6,
    "area": 0,
    "faces": [],
    "unchecked": [],
  })
  let level = @inspect.overhangs(model, angle=90.0)
  assert_true(level.faces.is_empty() && level.area == 0.0)
  for
    wrong in [
      () => @inspect.overhangs(model, body="missing"),
      () => @inspect.overhangs(model, direction=v3(0.0, 0.0, 0.0)),
      () => @inspect.overhangs(model, angle=-1.0),
      () => @inspect.overhangs(model, angle=0.0 / 0.0),
      () => @inspect.overhangs(model, tolerance=-0.05),
    ] {
    let refused = try wrong() catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}
