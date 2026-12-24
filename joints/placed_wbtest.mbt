// The original's tests of linked subassemblies (`joints_placed_tests.rs`).

///|
fn along_x(x : Double, z~ : Double = 0.0) -> Mat {
  shift(x, 0.0, z)
}

///|
fn placed_part(
  id : UInt64,
  component : UInt64,
  parent : UInt64,
  x : Double,
  grounded~ : Bool = false,
) -> Part {
  {
    id,
    name: "c\{component}:\{id}",
    component,
    parent,
    grounded,
    transform: along_x(x),
  }
}

///|
fn pose_at(
  occurrence : UInt64,
  inner : UInt64,
  x : Double,
  z~ : Double = 0.0,
) -> PlacedPose {
  { occurrence, through: [], inner, transform: along_x(x, z~), }
}

///|
fn side_in(occurrence : UInt64, inside : Array[UInt64]) -> Origin {
  {
    occurrence,
    inside,
    snap: Frame(
      origin=@values.vec3_zero,
      z=@values.vec3_z,
      x=Some(@values.vec3_x),
    ),
  }
}

///|
fn slider_in(id : UInt64, a : Origin, b : Origin, value : Double) -> Joint {
  { ..Joint::new(id, "J\{id}", Slider, a, b), values: [value], flip: true, }
}

///|
/// Component 1 placed twice, holding component 2 once.
fn two_of_one() -> Setting {
  parts_only([
    placed_part(10, 1, 0, 100),
    placed_part(11, 1, 0, 200),
    placed_part(20, 2, 1, 5),
  ])
}

///|
/// Component 1 is a linked subassembly placed twice, both flexible. In it are a base that its
/// design holds still (20), an arm (21), and component 4 twice with a pin (40) in it. Each has a
/// slider between base and arm; the first also one between base and the first pin.
fn two_flexible() -> (Setting, Assembly) {
  let setting = {
    ..parts_only([
      placed_part(10, 1, 0, 100, grounded=true),
      placed_part(11, 1, 0, 200, grounded=true),
      placed_part(20, 2, 1, 5),
      placed_part(21, 3, 1, 5),
      placed_part(30, 4, 1, 0),
      placed_part(31, 4, 1, 50),
      placed_part(40, 5, 4, 1),
    ]),
    trees: [
      {
        component: 1,
        occurrences: [20, 21, 30, 31, 40],
        flexible: Map([(10, [100, 102]), (11, [101])]),
        fixed: [20],
        nested: [],
      },
    ],
    names: Map([(1, "Unit")]),
  }
  let joints = [
    slider_in(100, side_in(10, [20]), side_in(10, [21]), 3),
    slider_in(101, side_in(11, [20]), side_in(11, [21]), 8),
    slider_in(102, side_in(10, [20]), side_in(10, [30, 40]), 2),
  ]
  (setting, { ..Assembly::empty(), joints, })
}

///|
/// Component 1 is a unit placed twice, flexible and rigid. In it is a hinge twice (20 and 21),
/// flexible in the unit's own design, each with an arm (31) on a slider.
fn two_hinges_in_a_unit() -> (Setting, Assembly) {
  let setting = {
    ..parts_only([
      placed_part(10, 1, 0, 100, grounded=true),
      placed_part(11, 1, 0, 200),
      placed_part(20, 2, 1, 5),
      placed_part(21, 2, 1, 50),
      placed_part(31, 3, 2, 1),
    ]),
    trees: [
      {
        component: 1,
        occurrences: [20, 21, 31],
        flexible: Map([(10, [100, 101])]),
        fixed: [20, 21],
        nested: [20, 21],
      },
    ],
    poses: [pose_at(20, 31, 1, z=4)],
  }
  let joints = [
    slider_in(100, side_in(10, [20]), side_in(10, [20, 31]), 3),
    slider_in(101, side_in(10, [21]), side_in(10, [21, 31]), 8),
  ]
  (setting, { ..Assembly::empty(), joints, })
}

///|
/// A unit with a base held still and a carriage (21) that moves on it, flexible in the unit's own
/// design, with an arm (31) that moves on it in turn.
fn an_arm_on_a_carriage() -> (Setting, Assembly) {
  let setting = {
    ..parts_only([
      placed_part(10, 1, 0, 100, grounded=true),
      placed_part(20, 2, 1, 5),
      placed_part(21, 3, 1, 50),
      placed_part(31, 4, 3, 1),
    ]),
    trees: [
      {
        component: 1,
        occurrences: [20, 21, 31],
        flexible: Map([(10, [100, 101])]),
        fixed: [20],
        nested: [21],
      },
    ],
    poses: [pose_at(21, 31, 1, z=2)],
  }
  let joints = [
    slider_in(100, side_in(10, [20]), side_in(10, [21]), 5),
    slider_in(101, side_in(10, [21]), side_in(10, [21, 31]), 4),
  ]
  (setting, { ..Assembly::empty(), joints, })
}

///|
/// Where a path shows its last occurrence: x and z, to a millionth.
fn shown_xz(setting : Setting, path : Array[UInt64]) -> (Double, Double)? {
  match setting.path_world(path) {
    Some(m) => Some(xz(m))
    None => None
  }
}

///|
fn xz(m : Mat) -> (Double, Double) {
  let round = (v : Double) => (v * 1.0e6).round() / 1.0e6
  (round(m.at(3, 0)), round(m.at(3, 2).abs()))
}

///|
test "the copies that joints move" {
  let c = (n : UInt64) => {
    let through : Array[UInt64] = []
    Some((through, n))
  }
  let ids = sides => moving(sides).map(c => c.1)
  assert_eq(ids([(None, c(1)), (c(1), c(2))]), [1, 2])
  assert_eq(ids([(c(2), c(1)), (c(1), None)]), [1, 2])
  // Nothing stays: the first side does.
  assert_eq(ids([(c(1), c(2)), (c(2), c(3))]), [2, 3])
  // What is joined only to each other stays, beside something held.
  assert_eq(ids([(None, c(1)), (c(5), c(6))]), [1])
  assert_true(ids([(None, None)]).is_empty())
  assert_true(ids([(c(4), c(4))]).is_empty())
  assert_true(ids([]).is_empty())
}

///|
test "a pose is for one occurrence" {
  let setting = { ..two_of_one(), poses: [pose_at(11, 20, 7)], }
  assert_eq(shown_xz(setting, [10, 20]), Some((105, 0)))
  assert_eq(shown_xz(setting, [11, 20]), Some((207, 0)))
  // The first occurrence's copy is what the inner id stands for.
  let setting = { ..setting, poses: [pose_at(10, 20, 9)], }
  assert_eq(xz(setting.world(20)), (109, 0))
  assert_eq(shown_xz(setting, [11, 20]), Some((205, 0)))
}

///|
test "poses in order, one for each copy" {
  let setting = {
    ..two_of_one(),
    poses: poses_in_order([
      pose_at(11, 20, 1),
      pose_at(10, 20, 2),
      pose_at(11, 20, 3),
    ]),
  }
  assert_eq(setting.poses, [pose_at(10, 20, 2), pose_at(11, 20, 1)])
  let copy = (occurrence, inner, world) => PlacedCopy::{
    occurrence,
    through: [],
    inner,
    world,
  }
  let there = along_x(250)
  guard setting.posed([copy(11, 20, there)]) is Some(poses) else {
    fail("no pose")
  }
  assert_eq(poses, [pose_at(10, 20, 2), pose_at(11, 20, 50)])
  let now = { ..setting, poses, }
  assert_true(now.posed([copy(11, 20, there)]) is None)
  assert_true(now.posed([copy(11, 20, along_x(@double.not_a_number))]) is None)
  let none = Mat::identity()
  assert_true(now.posed([copy(11, 99, none), copy(99, 20, none)]) is None)
}

///|
test "a side named by the inner occurrence" {
  let setting = {
    ..two_of_one(),
    trees: [
      {
        component: 1,
        occurrences: [20],
        flexible: Map([]),
        fixed: [],
        nested: [],
      },
    ],
  }
  let through = setting.through_subassembly(side_in(20, []))
  assert_eq(through, side_in(10, [20]))
  assert_eq(setting.through_subassembly(side_in(11, [])), side_in(11, []))
  assert_eq(setting.through_subassembly(through), through)
}

///|
test "each flexible occurrence has its own copies" {
  let (setting, assembly) = two_flexible()
  guard setting.expand(assembly) is Some(x) else { fail("flexible") }
  assert_eq(
    x.assembly.joints.map(j => {
      (j.a.occurrence, j.a.inside.length(), j.b.occurrence, j.b.inside.length())
    }),
    [(10, 1, 41, 0), (11, 1, 43, 0), (10, 1, 42, 0)],
  )
  let sol = setting.solve(assembly)
  assert_true(sol.errors.is_empty() && sol.conflicts.is_empty())
  assert_eq(sol.placed.map(c => (c.occurrence, c.inner, xz(c.world))), [
    (10, 21, (105, 3)),
    (10, 40, (105, 2)),
    (11, 21, (205, 8)),
  ])
  assert_true(sol.world.keys().iter().all(id => id <= 40))
  assert_true(sol.fixed.all(id => id <= 40))
  assert_eq(
    (sol.dof.get(20), sol.dof.get(21), sol.dof.get(40)),
    (Some(0), Some(1), Some(1)),
  )
  let written = setting.write(assembly, sol)
  guard written.poses is Some(poses) else { fail("no poses") }
  assert_eq(poses.map(p => (p.occurrence, p.inner, xz(p.transform))), [
    (10, 21, (5, 3)),
    (10, 40, (5, 2)),
    (11, 21, (5, 8)),
  ])
  // Kept in the design, and read again.
  assert_eq(read_poses(written.assembly.rest.get("poses")), poses)
  let now = setting.moved(written)
  assert_true(
    now
    .write(written.assembly, now.solve(written.assembly))
    .is_empty(written.assembly),
  )
}

///|
test "a side on a copy, on what carries it or on a second place" {
  let (setting, assembly) = two_flexible()
  assert_eq(
    setting.sides_inside(assembly, [
      side_in(11, [21]),
      side_in(11, [20]),
      side_in(10, [30, 40]),
      side_in(10, [31, 40]),
      side_in(21, []),
      side_in(10, []),
      side_in(11, [30, 40]),
    ]),
    [
      Moved(top=11, inner=21, copy=43),
      With(top=11),
      Moved(top=10, inner=40, copy=42),
      OtherPlace(top=10),
      Moved(top=10, inner=21, copy=41),
      Apart,
      With(top=11),
    ],
  )
  // A joint to a second place is left out, and said.
  let stray = slider_in(103, side_in(11, []), side_in(10, [31, 40]), 3)
  let sol = setting.solve({ ..assembly, joints: [..assembly.joints, stray], })
  assert_eq(sol.errors.map(e => e.joint), [103])
  assert_true(sol.errors[0].why.contains("second place"))
  assert_eq(sol.placed.length(), 3)
}

///|
test "what the solve moves for an occurrence inside" {
  let (setting, assembly) = two_flexible()
  let x = setting.expand(assembly)
  let stood = (o, path) => {
    let (id, carry) = setting.stand_in(x, o, path)
    (id, carry.at(3, 0))
  }
  assert_eq(stood(21, [10, 21]), (41, 0))
  assert_eq(stood(21, [11, 21]), (43, 0))
  assert_eq(stood(21, []), (41, 0))
  assert_eq(stood(20, [11, 20]), (11, 5))
  assert_eq(stood(20, []), (10, 5))
  assert_eq(stood(40, [10, 30, 40]), (42, 0))
  assert_eq(stood(40, [10, 31, 40]), (40, 0))
  assert_eq(stood(40, [11, 30, 40]), (11, 1))
  assert_eq(stood(10, [10]), (10, 0))
  // With rigid occurrences only the joints are solved as they are.
  let rigid = {
    ..setting,
    trees: setting.trees.map(t => { ..t, flexible: Map([]), }),
  }
  assert_true(rigid.expand(Assembly::empty()) is None)
  assert_eq(rigid.stand_in(None, 21, [11, 21]).0, 11)
}

///|
test "a pose of the linked design shows where none here says otherwise" {
  let (setting, _) = two_flexible()
  let setting = {
    ..setting,
    poses: poses_in_order([pose_at(10, 21, 6), pose_at(30, 40, 9)]),
  }
  assert_eq(shown_xz(setting, [10, 21]), Some((106, 0)))
  assert_eq(shown_xz(setting, [11, 21]), Some((205, 0)))
  assert_eq(shown_xz(setting, [10, 30, 40]), Some((109, 0)))
  assert_eq(shown_xz(setting, [11, 30, 40]), Some((209, 0)))
  assert_eq(shown_xz(setting, [10, 31, 40]), Some((151, 0)))
}

///|
test "a copy under each flexible occurrence inside" {
  let (setting, assembly) = two_hinges_in_a_unit()
  assert_eq(shown_xz(setting, [10, 20, 31]), Some((106, 4)))
  assert_eq(shown_xz(setting, [11, 20, 31]), Some((206, 4)))
  assert_eq(shown_xz(setting, [10, 21, 31]), Some((151, 0)))
  let sol = setting.solve(assembly)
  assert_true(sol.errors.is_empty() && sol.conflicts.is_empty())
  assert_eq(
    sol.placed.map(c => (c.occurrence, c.through, c.inner, xz(c.world))),
    [(10, [20], 31, (105, 3)), (10, [21], 31, (150, 8))],
  )
  let written = setting.write(assembly, sol)
  let now = setting.moved(written)
  assert_eq(shown_xz(now, [10, 20, 31]), Some((105, 3)))
  assert_eq(shown_xz(now, [10, 21, 31]), Some((150, 8)))
  assert_eq(shown_xz(now, [11, 20, 31]), Some((206, 4)))
  assert_eq(shown_xz(now, [11, 21, 31]), Some((251, 0)))
  assert_eq(now.poses.map(p => (p.occurrence, p.through, p.inner)), [
    (10, [20], 31),
    (10, [21], 31),
    (20, [], 31),
  ])
  assert_true(now.write(assembly, now.solve(assembly)).is_empty(assembly))
  let x = now.expand(assembly)
  assert_eq(now.stand_in(x, 31, [10, 20, 31]).0, 32)
  assert_eq(now.stand_in(x, 31, [10, 21, 31]).0, 33)
  assert_eq(now.stand_in(x, 31, [11, 20, 31]).0, 11)
  assert_eq(
    now.sides_inside(assembly, [
      side_in(10, [20, 31]),
      side_in(10, [21, 31]),
      side_in(10, [20]),
    ]),
    [
      Moved(top=10, inner=31, copy=32),
      Moved(top=10, inner=31, copy=33),
      With(top=10),
    ],
  )
}

///|
test "a copy inside a copy that moves again" {
  let (setting, assembly) = an_arm_on_a_carriage()
  let written = setting.write(assembly, setting.solve(assembly))
  let now = setting.moved(written)
  assert_eq(shown_xz(now, [10, 21]), Some((105, 5)))
  assert_eq(shown_xz(now, [10, 21, 31]), Some((105, 9)))
  let on = written.assembly.with_values(100, [10])
  let written = now.write(on, now.solve(on))
  let now = now.moved(written)
  assert_eq(shown_xz(now, [10, 21]), Some((105, 10)))
  assert_eq(shown_xz(now, [10, 21, 31]), Some((105, 14)))
  // The arm's pose is in the carriage.
  guard now.poses.iter().find_first(p => p.occurrence == 10 && p.inner == 31)
    is Some(arm) else {
    fail("no pose")
  }
  assert_eq(xz(arm.transform), (0, 4))
  assert_true(now.write(on, now.solve(on)).is_empty(on))
}

///|
test "a reach inside a flexible occurrence" {
  let (setting, assembly) = two_flexible()
  let setting = setting.moved(setting.write(assembly, setting.solve(assembly)))
  let ask = scope => {
    setting.reach(assembly, {
      ..Target::new(21, setting.world(21).axis(3), @values.vec3(105, 0, 7)),
      path: [10, 21],
      scope,
    })
  }
  let chain = ask(Chain)
  assert_eq(chain.joints, [100])
  assert_true(chain.reached || chain.moved)
  let within = ask(Subassembly)
  assert_eq(
    within.placed.written.assembly.joint(100).map(j => j.values),
    chain.placed.written.assembly.joint(100).map(j => j.values),
  )
}

///|
test "joints of a linked design are its own" {
  let (setting, assembly) = two_flexible()
  let why = (act : () -> Unit raise JointError) => {
    try act() catch {
      e => e.message()
    } noraise {
      _ => "done"
    }
  }
  inspect(
    why(() => ignore(setting.edit(assembly, 100, Change::none()))),
    content="joint J100 is the linked subassembly Unit's own: change it in that design (Open Linked Design), then use Update Links (component.update_links)",
  )
  assert_true(
    why(() => ignore(setting.delete(assembly, [101]))).contains(
      "delete it in that design",
    ),
  )
  assert_true(
    why(() => ignore(setting.link(assembly, (100, 0), (102, 0), 1))).contains(
      "that design says how they move together",
    ),
  )
  // Its own arm and base: they move as one, or a joint of the design moves both.
  let make = (a, b) => {
    why(() => ignore(setting.create(assembly, 200, NewJoint::new(Rigid, a, b))))
  }
  assert_true(
    make(side_in(10, [20]), side_in(10, [31])).contains(
      "joints of this flexible occurrence do not move",
    ),
  )
  assert_true(
    make(side_in(11, []), side_in(10, [31, 40])).contains("second place"),
  )
}
