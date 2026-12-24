// The original's own tests: `crates/doc/src/joints.rs` and `joints_relations.rs`.

///|
fn close_to(a : Mat, b : Mat) -> Bool {
  a
  .columns()
  .iter()
  .zip(b.columns().iter())
  .all(pair => {
    pair.0.iter().zip(pair.1.iter()).all(v => (v.0 - v.1).abs() < 1.0e-9)
  })
}

///|
fn at_origin(occurrence : UInt64) -> Origin {
  Origin::new(occurrence, Point(point=@values.vec3_zero, z=None, x=None))
}

///|
/// `n` revolute joints, each turning twice as far as the one before it, the links stored from the
/// end; the third stops at 50.
fn chain(n : Int32, first : Double) -> Assembly {
  let joints = Array::makei(n, i => {
    let id = (i + 1).to_uint64()
    {
      ..Joint::new(id, "J\{id}", Revolute, at_origin(id - 1), at_origin(id)),
      values: [if i == 0 { first } else { 0.0 }],
      limits: [if i == 2 { Some((-50.0, 50.0)) } else { None }],
    }
  })
  let links = Array::makei(n - 1, k => {
    let b = (n - k).to_uint64()
    MotionLink::{
      a: b - 1,
      ia: 0,
      b,
      ib: 0,
      ratio: 2.0,
      offset: 0.0,
      offset_expr: None,
      coupling: None,
      lift: [],
      carried_cam: false,
    }
  })
  { ..Assembly::empty(), joints, links, }
}

///|
test "links settle whatever order they are stored in" {
  let first = (vals : Values, id : UInt64) => vals.get(id).unwrap()[0]
  let vals = chain(8, 10).joint_values()
  assert_eq([1UL, 2, 3, 4, 8].map(id => first(vals, id)), [
    10.0, 20, 40, 80, 1280,
  ])
  let assembly = chain(8, 40)
  let vals = assembly.joint_values()
  assert_eq([3UL, 4, 8].map(id => first(vals, id)), [50.0, 100, 1600])
  let again = copy_values(vals)
  assembly.apply_links(again)
  assert_eq(again, vals)
}

///|
test "motions compose" {
  assert_true(close_to(Kind::Revolute.motion([HALF_PI]), rot_z(HALF_PI)))
  assert_eq(Kind::Cylindrical.motion([0, 5]).at(3, 2), 5.0)
  assert_eq(Kind::PinSlot.motion([0, 3]).at(3, 0), 3.0)
  assert_eq(Kind::Ball.count(), 3)
  assert_true(Kind::parse("Pin Slot") is Some(PinSlot))
  assert_true(Kind::parse("nope") is None)
  let f = frame({ x: 1, y: 2, z: 3, }, @values.vec3_z, None).unwrap()
  assert_true(close_to(f.times(f.inverse().unwrap()), Mat::identity()))
}

///|
test "mismatch resolves tiny turns" {
  assert_true(
    (mismatch(rot_z(1.0e-9), Mat::identity()).1 - 1.0e-9).abs() < 1.0e-15,
  )
  assert_true((mismatch(rot_z(3), Mat::identity()).1 - 3).abs() < 1.0e-12)
}

///|
test "relations keep what they tie" {
  let at = (kind : Kind) => {
    let j = {
      ..Joint::new(1, "R", kind, at_origin(0), at_origin(1)),
      angle: 0.6,
    }
    j.link([13.0, -7, 21, 0.7, -1.9][:kind.count()].to_owned())
  }
  let z = (kind : Kind) => at(kind).axis(2).z
  assert_true((z(Parallel) + 1.0).abs() < 1.0e-12)
  assert_true(z(Perpendicular).abs() < 1.0e-12)
  assert_true((z(Angle) + @det.cos(0.6)).abs() < 1.0e-12)
  assert_true(at(PointOnPlane).at(3, 2).abs() < 1.0e-12)
  let m = at(PointOnLine)
  assert_true(m.at(3, 0).abs() < 1.0e-12 && m.at(3, 1).abs() < 1.0e-12)
  let m = at(LineOnPlane)
  assert_true(m.at(3, 2).abs() < 1.0e-12 && m.axis(2).z.abs() < 1.0e-12)
}

///|
test "a closing revolute joint names the axial gap and the flip" {
  let want = Mat::identity()
  let hint = (kind : Kind, got : Mat) => unclosable_hint(kind, want, got)
  let apart = hint(Revolute, shift(0, 0, 1)).unwrap()
  assert_true(apart.contains("1.0000 mm apart along the pin axis"))
  assert_true(!apart.contains("Flip"))
  let flipped = hint(Revolute, rot_x(PI)).unwrap()
  assert_true(flipped.contains("Flip") && !flipped.contains("pin axis"))
  assert_true(hint(Revolute, rot_z(PI)) is None)
  assert_true(hint(Revolute, want) is None)
  assert_true(hint(Slider, shift(0, 0, 1)) is None)
}

///|
test "a gap is told with the decimals it takes to exceed its limit" {
  let turn = gap_words(0, 1.001e-6)
  assert_true(
    turn.contains("1.001e-6 rad") && turn.contains("over the 1e-6 rad limit"),
  )
  let shift = gap_words(1.001e-4, 0)
  assert_true(
    shift.contains("1.001e-4 mm") && shift.contains("over the 1e-4 mm limit"),
  )
  assert_true(gap_words(0, 5.0e-6).contains("5.00e-6 rad"))
}

///|
test "a solution places nested parts in their moved parents" {
  // The deeper the occurrence, the lower its id.
  let part = (id : UInt64, component : UInt64, parent : UInt64) => Part::{
    id,
    name: "O\{id}",
    component,
    parent,
    grounded: false,
    transform: Mat::identity(),
  }
  let setting = parts_only([part(5, 3, 2), part(7, 2, 1), part(10, 1, 0)])
  let w10 = shift(10, 0, 0)
  let w7 = w10.times(rot_z(0.4))
  let w5 = w7.times(shift(0, 3, 0).times(rot_x(0.2)))
  let sol = setting.solve(Assembly::empty())
  for at in [(5UL, w5), (7, w7), (10, w10)][:] {
    sol.world[at.0] = at.1
  }
  let now = setting.moved(setting.write(Assembly::empty(), sol))
  for at in [(5UL, w5), (7, w7), (10, w10)][:] {
    assert_true(close_to(now.world(at.0), at.1))
  }
  assert_true(now.write(Assembly::empty(), sol).transforms.is_empty())
}

///|
test "a plane of a placement is read by its key" {
  assert_eq(
    Datum::parse("o:2/3/origin/xy").map(d => d.key()),
    Some("o:2/3/origin/XY"),
  )
  for bad in ["c0/origin", "o:01/origin/X", "o:0/origin/X", "o:2/origin/Q"] {
    assert_true(Datum::parse(bad) is None)
  }
}
