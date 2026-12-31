// Ported from the tests in `crates/engine/src/cmd/point_cloud_deviation.rs`.

///|
fn box_only() -> @brep.Brep raise {
  let s = steps()
  s.block("Box", [20.0, 20.0, 10.0], [0.0, 0.0, 0.0])
  only(s)
}

///|
fn scanned(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
  faces? : ArrayView[Int32],
  tolerance~ : Double = 0.1,
  samples~ : Int32 = 100_000,
) -> @inspect.ScanDeviation raise {
  @inspect.scan_deviation(
    brep,
    points.length(),
    i => points[i],
    faces?,
    tolerance~,
    samples~,
  )
}

///|
fn is_far(a : Double?, b : Double) -> Unit raise {
  guard a is Some(a) && (a - b).abs() <= 1.0e-9 else {
    fail("\{a.unwrap_or(-1.0)} is not \{b}")
  }
}

///|
test "points off a block's faces give how far" {
  // Above the top by 0.05, 0.1 and 0.3; one inside by 0.2; one on it.
  let points = [
    at(5.0, 5.0, 10.05),
    at(10.0, 10.0, 10.1),
    at(15.0, 5.0, 10.3),
    at(10.0, 15.0, 9.8),
    at(1.0, 1.0, 10.0),
  ]
  let r = scanned(box_only(), points)
  assert_eq((r.signed, r.sampled, r.measured, r.failed), (true, 5, 5, 0))
  for i, want in [0.05, 0.1, 0.3, -0.2, 0.0] {
    is_far(r.distances[i], want)
  }
  is_far(r.mean_abs, 0.65 / 5.0)
  is_far(r.mean_signed, 0.25 / 5.0)
  is_far(r.rms, ((0.0025 + 0.01 + 0.09 + 0.04) / 5.0).sqrt())
  is_far(r.max_abs, 0.3)
  assert_eq((r.outside, r.inside, r.on_boundary), (Some(3), Some(1), Some(1)))
  assert_eq(r.worst.map(w => w.index), [2, 3, 1, 0, 4])
  same(r.worst[0].closest, at(15.0, 5.0, 10.0))
  assert_eq(scanned(box_only(), points, tolerance=0.1001).within, 3)
  assert_eq(scanned(box_only(), points, tolerance=0.0999).within, 2)
}

///|
test "a point past an edge is measured to the edge" {
  // Past the edge x = 20, z = 10 by 3 and 4.
  let points = [at(23.0, 10.0, 14.0)]
  let brep = box_only()
  let r = scanned(brep, points)
  is_far(r.max_abs, 5.0)
  same(r.worst[0].closest, at(20.0, 10.0, 10.0))
  // Against the top alone it is the same, and has no side.
  let top = @inspect.place_points(brep, [at(5.0, 5.0, 10.0)])[0].face
  let r = scanned(brep, points, faces=[top])
  assert_eq((r.signed, r.inside, r.mean_signed), (false, None, None))
  is_far(r.max_abs, 5.0)
  // Against the bottom alone it is farther.
  let bottom = @inspect.place_points(brep, [at(5.0, 5.0, 0.0)])[0].face
  is_far(scanned(brep, points, faces=[bottom]).max_abs, (9.0 + 196.0).sqrt())
}

///|
test "a rod gives its radial distance" {
  let s = steps()
  s.rod("Rod", 10.0, 40.0, [0.0, 0.0, 0.0])
  let r = scanned(only(s), [
    at(10.5, 0.0, 20.0),
    at(0.0, -9.0, 20.0),
    at(0.0, 0.0, 42.0),
    at(6.0, 8.0, 20.0),
  ])
  for i, want in [0.5, -1.0, 2.0, 0.0] {
    guard r.distances[i] is Some(d) && (d - want).abs() < 2.0e-5 else {
      fail("point \{i}")
    }
  }
}

///|
test "every so many points are measured, and counted" {
  let points = Array::makei(10, i => at(1.0 + i.to_double(), 5.0, 11.0))
  let r = scanned(box_only(), points, samples=4)
  assert_eq((r.step, r.sampled, r.distances.length()), (3, 4, 4))
  json_inspect(r.said, content=[
    "The cloud has 10 points, more than the 4 to be measured: one point in every 3 was measured, 4 in all.",
  ])
  let none = scanned(box_only(), [])
  assert_eq(
    (none.sampled, none.mean_abs, none.rms, none.max_abs, none.mean_signed),
    (0, None, None, None, None),
  )
}

///|
test "what can't be measured is refused in words" {
  let brep = box_only()
  let one = [at(5.0, 5.0, 11.0)]
  let why = (f : () -> @inspect.ScanDeviation raise) => {
    let _ = f() catch {
      @inspect.Refused(why) => return why
      _ => return "another error"
    }
    "done"
  }
  json_inspect(
    [
      why(() => scanned(brep, one, faces=[99])),
      why(() => scanned(brep, one, faces=[])),
      why(() => scanned(brep, one, tolerance=0.0)),
      why(() => scanned(brep, one, samples=0)),
      why(() => {
        @inspect.scan_deviation(brep, 1, _ => one[0], faces=[0], signed=true)
      }),
    ],
    content=[
      "The body has no face 99.", "Choose at least one face.", "The tolerance must be a number from 0.0001 to 1000.",
      "The most points measured must be 1 to 2000000.", "Inside and outside need every face of the body: a set of faces has no inside.",
    ],
  )
  let r = scanned(brep, [at(0.0 / 0.0, 0.0, 0.0), one[0]])
  assert_eq((r.failed, r.measured), (1, 1))
}
