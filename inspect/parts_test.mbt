// The original's tests of what parts weigh (`component_properties_tests.rs` and
// `mass_properties_tests.rs` of crates/engine/src/cmd), with their numbers.

///|
fn placed(
  id : Int32,
  component : Int32,
  parent : Int32,
  at : String,
  more : String,
) -> String {
  "{\"id\":\{id},\"component\":\{component},\"parent\":\{parent},\"name\":\"O\{id}\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{at},1]]\{more}}"
}

///|
/// A design of parts, each a component with an id, its parent and what is said of it.
fn assembled(
  parts : Array[(Int32, Int32, String)],
  occurrences : Array[String],
  features : Array[String],
  more~ : String = "",
) -> @build.Model raise {
  let parts = parts.map(p => {
    "{\"id\":\{p.0},\"name\":\"C\{p.0}\",\"parent\":\{p.1},\"identification_color_index\":0\{p.2}}"
  })
  opened(
    "\"components\":[\{parts.join(",")}],\"occurrences\":[\{occurrences.join(",")}],\"features\":[\{features.join(",")}],\"next_component_color_index\":1\{more}",
  )
}

///|
fn near_to(a : Double, b : Double) -> Unit raise {
  if (a - b).abs() > 1.0e-9 * (1.0 + b.abs()) {
    fail("\{a} is not \{b}")
  }
}

///|
fn tensor_near(
  a : Array[Array[Double]]?,
  b : Array[Array[Double]],
) -> Unit raise {
  guard a is Some(a) else { fail("no inertia") }
  for r in 0..<3 {
    for c in 0..<3 {
      near_to(a[r][c], b[r][c])
    }
  }
}

///|
/// Why the parts can't be measured together.
fn not_measured(m : @build.Model, paths : Array[Array[UInt64]]) -> String {
  try @inspect.part_properties(m, paths) |> ignore catch {
    Refused(why) => why
  } noraise {
    _ => ""
  }
}

///|
test "placements add up, and turn together by parallel axes about any point" {
  let m = assembled(
    [(10, 0, "")],
    [placed(11, 10, 0, "0,0,0", ""), placed(12, 10, 0, "20,0,0", "")],
    [boxed(1, "0,0,0", "10,10,10", 10)],
    more=",\"materials\":{\"Body1\":\"Steel\"}",
  )
  let all = @inspect.part_properties(m, [[]])
  assert_eq((all.bodies.length(), all.placements), (2, 3))
  near_to(all.mass.mass, 15.7)
  near_to(all.mass.volume, 2000.0)
  near_to(all.area, 1200.0)
  near_to(all.mass.centre.x, 15.0)
  assert_eq((all.faces, all.edges, all.vertices), (12, 24, 16))
  let own = 7.85 * 200.0 / 12.0
  let far = 2.0 * own + 2.0 * 7.85 * 100.0
  tensor_near(all.mass.inertia, [
    [2.0 * own, 0.0, 0.0],
    [0.0, far, 0.0],
    [0.0, 0.0, far],
  ])
  tensor_near(all.mass.about(@values.vec3(0.0, 0.0, 0.0)), [
    [2.0 * own + 15.7 * 50.0, -15.7 * 75.0, -15.7 * 75.0],
    [-15.7 * 75.0, far + 15.7 * 250.0, -15.7 * 25.0],
    [-15.7 * 75.0, -15.7 * 25.0, far + 15.7 * 250.0],
  ])
  let second = @inspect.part_properties(m, [[12]])
  near_to(second.mass.centre.x, 25.0)
  assert_eq(second.mass.bodies[0].material, "Steel")
  near_to(second.rows[0].frame.columns[3][0], 20.0)
}

///|
test "what is inside a part is left out when asked" {
  let m = assembled(
    [(10, 0, ""), (20, 10, "")],
    [
      placed(11, 10, 0, "0,0,0", ""),
      placed(21, 20, 10, "0,0,0", ""),
      placed(12, 10, 0, "100,0,0", ""),
    ],
    [boxed(1, "0,0,0", "10,10,10", 20)],
  )
  near_to(@inspect.part_properties(m, [[12, 21]]).mass.centre.x, 105.0)
  assert_eq(@inspect.part_properties(m, [[11]]).bodies.length(), 1)
  let alone = @inspect.part_properties(m, [[11]], descendants=false)
  assert_eq((alone.bodies.length(), alone.bounds is None), (0, true))
  assert_true(alone.mass.about(@values.vec3(0.0, 0.0, 0.0)) is None)
  assert_eq(not_measured(m, [[21]]), "The part is not placed there.")
}

///|
/// A block, a fixture at 20 and in it a pin at 40.
fn fixture(
  kind : String,
  place : String,
  pin : String,
  more~ : Array[String] = [],
) -> @build.Model raise {
  assembled(
    [(10, 0, ""), (20, 0, kind), (30, 20, "")],
    [
      placed(11, 10, 0, "0,0,0", ""),
      placed(21, 20, 0, "0,0,0", place),
      placed(31, 30, 20, "0,0,0", pin),
      ..more,
    ],
    [
      boxed(1, "0,0,0", "10,10,10", 10),
      boxed(2, "20,0,0", "10,10,10", 20),
      boxed(3, "40,0,0", "10,10,10", 30),
    ],
    more=",\"materials\":{\"Body1\":\"Steel\"}",
  )
}

///|
test "a part kept for reference below the one measured adds nothing" {
  let counted = (m : @build.Model, path : Array[UInt64]) => {
    let found = @inspect.part_properties(m, [path])
    (found.bodies.length(), found.placements, rounded(found.mass.mass))
  }
  let kept = ",\"metadata\":{\"bom_type\":\"reference\"}"
  let here = ",\"bom_type\":\"reference\""
  let all = @inspect.part_properties(fixture("", "", ""), [[]])
  near_to(all.mass.centre.x, (5.0 * 7.85 + 25.0 * 1.29 + 45.0 * 1.29) / 10.43)
  assert_eq(counted(fixture("", "", ""), []), (3, 4, 10.43))
  let m = fixture(kept, "", "")
  assert_eq(counted(m, []), (1, 2, 7.85))
  // Asked for, it counts with the pin it holds.
  assert_eq(counted(m, [21]), (2, 2, 2.58))
  assert_eq(counted(m, [21, 31]), (1, 1, 1.29))
  // The placement's own type counts, not its component's.
  let normal = ",\"bom_type\":\"normal\""
  assert_eq(counted(fixture(kept, normal, ""), []), (3, 4, 10.43))
  assert_eq(counted(fixture("", here, ""), []), (1, 2, 7.85))
  assert_eq(counted(fixture("", "", here), [21]), (1, 1, 1.29))
  // The same pin placed again outside the fixture counts there.
  let m = fixture("", "", here, more=[placed(32, 30, 0, "20,0,0", "")])
  assert_eq(counted(m, [32]), (1, 1, 1.29))
  assert_eq(counted(m, []), (3, 4, 10.43))
}

///|
test "several parts are measured together with a row for each" {
  let m = assembled(
    [(10, 0, ""), (20, 0, ""), (30, 20, "")],
    [
      placed(11, 10, 0, "0,0,0", ""),
      placed(21, 20, 0, "0,0,0", ""),
      placed(31, 30, 20, "0,0,0", ""),
    ],
    [
      boxed(1, "0,0,0", "100,50,20", 10),
      boxed(2, "0,0,0", "40,40,40", 20),
      boxed(3, "0,0,0", "10,10,80", 30),
    ],
  )
  let both = @inspect.part_properties(m, [[11], [21], [21], [11]])
  near_to(both.mass.volume, 172000.0)
  assert_eq(both.rows.map(r => (r.path, r.bodies)), [([11], 1), ([21], 2)])
  near_to(both.rows[0].volume, 100000.0)
  near_to(both.rows[1].volume, 72000.0)
  near_to(both.rows[0].area, 2.0 * (100.0 * 50.0 + 100.0 * 20.0 + 50.0 * 20.0))
  near_to(both.rows[0].mass + both.rows[1].mass, both.mass.mass)
  assert_eq(
    not_measured(m, [[21], [21, 31]]),
    "O31 is inside another of the parts measured, so its bodies would count twice.",
  )
}

///|
test "a rigid group is one body, and other parts are their own" {
  let m = assembled(
    [(10, 0, ""), (20, 0, ""), (30, 0, ""), (40, 30, "")],
    [
      placed(11, 10, 0, "0,0,0", ""),
      placed(21, 20, 0, "0,0,40", ""),
      placed(31, 30, 0, "100,0,0", ",\"grounded\":true"),
      placed(41, 40, 30, "0,0,0", ""),
    ],
    [
      boxed(1, "0,0,0", "10,10,10", 10),
      boxed(2, "0,0,0", "10,10,10", 20),
      boxed(3, "0,0,0", "10,10,10", 40),
    ],
    more=",\"materials\":{\"Body1\":\"Steel\",\"Body2\":\"Steel\"},\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Rigid\",\"kind\":\"rigid\",\"a\":{\"occurrence\":11,\"snap\":{\"type\":\"frame\",\"origin\":[0,0,40],\"z\":[0,0,1],\"x\":[1,0,0]}},\"b\":{\"occurrence\":21,\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}}}]}",
  )
  let found = @inspect.assembly_masses(m)
  assert_eq(found.ungrouped, None)
  // What no joint places moves with the part it is in.
  assert_eq(found.groups.map(g => (g.occurrences, g.fixed)), [
    ([0], true),
    ([11, 21], false),
    ([31, 41], true),
  ])
  assert_eq(found.parts.map(p => p.group), [0, 1, 1, 2, 2])
  assert_true(found.parts[3].mass is None)
  guard found.groups[1].mass is Some(held) else { fail("no mass") }
  near_to(held.mass, 15.7)
  near_to(held.centre.z, 25.0)
  let own = 2.0 * 7.85 / 12.0 * 200.0
  let off = 2.0 * 7.85 * 400.0
  tensor_near(held.inertia, [
    [own + off, 0.0, 0.0],
    [0.0, own + off, 0.0],
    [0.0, 0.0, own],
  ])
  guard found.parts[4].local_centre is Some(at) else { fail("no centre") }
  near_to(at.x, 5.0)
}
