// Tests of the original's `crates/engine/src/cmd/joints_coupling_tests.rs`, on parts without
// geometry: a gear train turns by the ratio of its radii, a rack travels r·θ, a screw advances
// its pitch per turn.

///|
/// A grounded base (occurrence 1) and a part on it for each kind, at x = 0, 30, 60 and so on,
/// joined to it by joints 11, 12 and so on.
fn on_a_base(kinds : Array[Kind]) -> (Setting, Assembly) raise JointError {
  let parts = Array::makei(kinds.length() + 1, i => {
    let id = (i + 1).to_uint64()
    Part::{
      id,
      name: "P\{id}",
      component: id,
      parent: 0,
      grounded: i == 0,
      transform: Mat::identity(),
    }
  })
  let setting = parts_only(parts)
  let mut now = setting
  let mut assembly = Assembly::empty()
  for i, kind in kinds {
    let at = AtFrame(
      origin={ x: 30.0 * i.to_double(), y: 0.0, z: 0.0, },
      z=@values.vec3_z,
      x=None,
    )
    let made = now.create(
      assembly,
      (11 + i).to_uint64(),
      NewJoint::new(kind, now.pick(1, at), now.pick((i + 2).to_uint64(), at)),
    )
    assembly = made.placed.written.assembly
    now = now.moved(made.placed.written)
  }
  (now, assembly)
}

///|
/// A joint's value in degrees or mm.
fn value_shown(assembly : Assembly, id : UInt64, i : Int32) -> Double {
  let j = assembly.joint(id).unwrap()
  let v = value_at(assembly.joint_values(), (id, i)).unwrap()
  if j.kind.is_angle(i) {
    v * 360.0 / TAU
  } else {
    v
  }
}

///|
fn driven(
  setting : Setting,
  assembly : Assembly,
  id : UInt64,
  to : String,
) -> Assembly raise JointError {
  setting.drive_to(assembly, id, Index(0, to)).placed.written.assembly
}

///|
fn is_about(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
fn refusal(act : () -> Linked raise JointError) -> String {
  try {
    ignore(act())
    ""
  } catch {
    e => e.message()
  }
}

///|
test "a gear train of three turns by its radii" {
  let (s, a) = on_a_base([Revolute, Revolute, Revolute])
  let gears = (ra : Double, rb : Double, internal : Bool) => {
    Gears(ra=Some(Length(ra)), rb=Some(Length(rb)), internal~)
  }
  let made = s.couple(a, 11, 12, gears(10, 20, false))
  assert_true(made.link == 0 && is_about(made.ratio, -0.5))
  let made = s.couple(
    made.placed.written.assembly,
    12,
    13,
    gears(20, 15, false),
  )
  let a = driven(s, made.placed.written.assembly, 11, "90")
  assert_true(is_about(value_shown(a, 12, 0), -45))
  assert_true(is_about(value_shown(a, 13, 0), 60))
  // An internal gear turns its mate the same way, from where that is.
  let made = s.couple(a, 12, 13, gears(20, 15, true), replace=1)
  let a = made.placed.written.assembly
  assert_true(made.link == 1 && is_about(value_shown(a, 13, 0), 60))
  let a = driven(s, a, 11, "120")
  assert_true(is_about(value_shown(a, 12, 0), -60))
  assert_true(is_about(value_shown(a, 13, 0), 40))
  // A second writer, a cycle, the joint itself, and what doesn't slide.
  assert_true(
    refusal(() => s.couple(a, 11, 13, gears(1, 1, false))).contains(
      "already follows",
    ),
  )
  assert_true(
    refusal(() => s.couple(a, 13, 11, gears(1, 1, false))).contains(
      "already drives",
    ),
  )
  assert_true(
    refusal(() => s.couple(a, 11, 11, gears(1, 1, false))).contains(
      "two different",
    ),
  )
  assert_true(
    refusal(() => s.couple(a, 11, 13, Rack(radius=Some(Length(5))))).contains(
      "slides",
    ),
  )
  for bad in [-3.0, 0, 1.0e300] {
    assert_true(
      refusal(() => s.couple(a, 11, 12, gears(1, bad, false), replace=0)).contains(
        "positive length",
      ),
    )
  }
  assert_true(
    refusal(() => s.couple(a, 11, 12, gears(1, 1, false), replace=2)).contains(
      "no such motion link",
    ),
  )
}

///|
test "a redefined gear stays in mesh where it is" {
  let (s, a) = on_a_base([Revolute, Revolute])
  let a = driven(s, driven(s, a, 11, "30"), 12, "40")
  let made = s.couple(
    a,
    11,
    12,
    Gears(ra=Some(Length(10)), rb=Some(Length(20)), internal=false),
  )
  let a = made.placed.written.assembly
  assert_true(is_about(a.links[0].offset * 360.0 / TAU, 55))
  // It keeps the sizes it isn't given.
  let made = s.couple(
    a,
    11,
    12,
    Gears(ra=None, rb=None, internal=false),
    reverse=true,
    replace=0,
  )
  let a = made.placed.written.assembly
  assert_true(is_about(made.ratio, 0.5))
  assert_true(is_about(a.links[0].offset * 360.0 / TAU, 25))
  assert_true(is_about(value_shown(a, 12, 0), 40))
  assert_true(is_about(value_shown(driven(s, a, 11, "0"), 12, 0), 25))
  assert_eq(Assembly::read(a.to_json()).links, a.links)
}

///|
test "a rack travels r times theta, driven from either side" {
  let (s, a) = on_a_base([Revolute, Slider])
  let made = s.couple(a, 11, 12, Rack(radius=Some(Length(8))))
  assert_true(is_about(made.ratio, 8.0 * TAU / 360.0))
  let a = driven(s, made.placed.written.assembly, 11, "45")
  assert_true(is_about(value_shown(a, 12, 0), TAU))
  let (s, a) = on_a_base([Revolute, Slider])
  let made = s.couple(
    a,
    12,
    11,
    Rack(radius=Some(Expression("8 mm"))),
    reverse=true,
  )
  let a = driven(s, made.placed.written.assembly, 12, "5")
  assert_true(is_about(value_shown(a, 11, 0), -5.0 / 8.0 * 360.0 / TAU))
}

///|
test "a screw advances its pitch per turn" {
  let (s, a) = on_a_base([Cylindrical])
  let made = s.couple(a, 11, 11, Thread(pitch=Some(Length(1.5))))
  assert_eq(made.placed.solution.dof.get(2), Some(1))
  let a = driven(s, made.placed.written.assembly, 11, "720")
  assert_true(is_about(value_shown(a, 11, 1), 3))
  // A left-hand thread goes the other way, from where the nut is.
  let made = s.couple(a, 11, 11, Thread(pitch=None), reverse=true, replace=0)
  let a = driven(s, made.placed.written.assembly, 11, "1080")
  assert_true(is_about(value_shown(a, 11, 1), 1.5))
}

///|
test "a plain link is given in degrees and mm" {
  let (s, a) = on_a_base([Revolute, Slider])
  let made = s.link(a, (11, 0), (12, 0), 0.1, offset="2 mm")
  assert_true(is_about(made.ratio, 0.1))
  let a = driven(s, made.placed.written.assembly, 11, "90")
  assert_true(is_about(value_shown(a, 12, 0), 11))
  assert_true(
    refusal(() => s.link(a, (11, 1), (12, 0), 1)).contains(
      "moving values at those indices",
    ),
  )
  assert_eq(parts_only([]).without_link(a, 0).links.length(), 0)
}
