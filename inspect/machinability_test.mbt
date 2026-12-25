// Ported from crates/engine/tests/unit/cmd/machinability_tests.rs.

///|
/// Round the edges at these places of the body.
fn Steps::round(
  self : Steps,
  name : String,
  edges : Array[Array[Double]],
  radius : Double,
) -> Unit {
  let id = self.steps.length() + 1
  self.steps.push(
    "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"fillet\",\"body\":\"\{name}\",\"edges\":\{@debug.to_string(edges)},\"radius\":\"\{radius}\"}",
  )
}

///|
/// A plate from the origin.
fn sheet(length : Double, width : Double, height : Double) -> Steps {
  let s = steps()
  s.block("Plate", [length, width, height], [0.0, 0.0, 0.0])
  s
}

///|
/// A pocket down to `floor` through the top, its corners along the cutter rounded at the
/// height `at`.
fn Steps::pocket(
  self : Steps,
  corner : (Double, Double),
  size : (Double, Double),
  floor : Double,
  rounded? : (Double, Double),
) -> Unit {
  let (x, y) = corner
  let (dx, dy) = size
  self.block("Plate", [dx, dy, 100.0], [x, y, floor], operation="cut")
  if rounded is Some((radius, at)) {
    self.round(
      "Plate",
      [[x, y, at], [x + dx, y, at], [x + dx, y + dy, at], [x, y + dy, at]],
      radius,
    )
  }
}

///|
let all_sides : @inspect.MillRules = @inspect.MillRules::usual(all_sides=true)

///|
let from_above : @inspect.MillRules = @inspect.MillRules::usual()

///|
/// How often each fault was found.
fn counted(m : @inspect.Machinability) -> Array[(@inspect.MillFault, Int32)] {
  let out = []
  for
    fault in [
      @inspect.MillFault::SharpCorner,
      SmallRadius,
      DeepRadius,
      Undercut,
      ThinWall,
      NarrowGap,
      NoCutter,
    ] {
    if m.count(fault) > 0 {
      out.push((fault, m.count(fault)))
    }
  }
  out
}

///|
fn first(
  m : @inspect.Machinability,
  fault : @inspect.MillFault,
) -> @inspect.MillFinding {
  guard! m.findings.iter().find_first(f => f.fault == fault) is Some(found)
  found
}

///|
fn is_near(a : Double?, b : Double) -> Bool {
  a is Some(a) && (a - b).abs() < 1.0e-6
}

///|
test "a pocket with square corners" {
  let s = sheet(40.0, 30.0, 10.0)
  s.pocket((10.0, 8.0), (20.0, 14.0), 4.0)
  let m = @inspect.machinability(s.model())
  assert_eq(counted(m), [(SharpCorner, 4)])
  assert_eq(m.radii.length(), 0)
  assert_eq(m.bodies, ["Plate"])
  assert_true(m.setups is [up] && up == v3(0.0, 0.0, 1.0))
  let corner = first(m, SharpCorner)
  assert_true(corner.error && corner.edge is Some(_))
  assert_eq((corner.body, corner.setup), ("Plate", Some(0)))
  assert_true(is_near(corner.measured, 0.0) && is_near(corner.limit, 1.5))
  // The floor's edges run along setups too, but from above both faces of each are reached.
  let m = @inspect.machinability(s.model(), rules=all_sides)
  assert_eq(counted(m), [(SharpCorner, 4)])
  assert_eq((m.shadows, m.walls_checked), (true, true))
}

///|
test "a face no line is tried against leaves the corners as they are" {
  let s = sheet(80.0, 30.0, 10.0)
  s.pocket((10.0, 8.0), (20.0, 14.0), 4.0)
  s.rod("Plate", 5.0, 8.0, [60.0, 15.0, 10.0], operation="join")
  s.round("Plate", [[63.535534, 18.535534, 18.0]], 1.0)
  let m = @inspect.machinability(s.model(), rules=all_sides)
  assert_eq(m.shadows, false)
  assert_true(m.count(SharpCorner) >= 4)
}

///|
test "rounded pockets" {
  let s = sheet(40.0, 30.0, 20.0)
  s.pocket((10.0, 8.0), (20.0, 14.0), 5.0, rounded=(5.0, 12.0))
  let m = @inspect.machinability(s.model())
  assert_eq(counted(m), [])
  guard! m.radii is [g]
  assert_true(is_near(Some(g.radius), 5.0) && is_near(Some(g.depth), 15.0))
  assert_eq((g.count, g.faces.length(), g.cutter), (4, 4, None))
  // Slender ones.
  let s = sheet(40.0, 30.0, 30.0)
  s.pocket((10.0, 8.0), (20.0, 14.0), 10.0, rounded=(1.0, 20.0))
  let m = @inspect.machinability(s.model())
  assert_eq(counted(m), [(SmallRadius, 4), (DeepRadius, 4)])
  let deep = first(m, DeepRadius)
  assert_true(
    is_near(deep.ratio, 10.0) &&
    is_near(deep.measured, 20.0) &&
    is_near(deep.limit, 5.0) &&
    !deep.error,
  )
  let rules = { ..from_above, least_radius: 1.0, most_ratio: 10.0, }
  assert_eq(counted(@inspect.machinability(s.model(), rules~)), [])
}

///|
test "a groove in the side" {
  let s = sheet(40.0, 30.0, 20.0)
  s.block("Plate", [10.0, 40.0, 4.0], [35.0, -5.0, 8.0], operation="cut")
  let model = s.model()
  // The roof faces down, and the floor and the back lie in its shade.
  let m = @inspect.machinability(model)
  assert_eq(counted(m), [(Undercut, 3)])
  assert_true(
    m.findings
    .iter()
    .any(f => (f.at.z - 12.0).abs() < 1.0e-6 && f.at.x > 34.99 && f.at.x < 40.01),
  )
  let two = [v3(0.0, 0.0, 1.0), v3(2.0, 0.0, 0.0)]
  let m = @inspect.machinability(model, rules={ ..from_above, setups: two, })
  assert_eq(m.count(Undercut), 0)
  assert_true(m.setups is [_, side] && side == v3(1.0, 0.0, 0.0))
  assert_eq(counted(@inspect.machinability(model, rules=all_sides)), [])
}

///|
test "the cutters the corners ask for" {
  let s = sheet(80.0, 40.0, 20.0)
  s.pocket((5.0, 5.0), (30.0, 30.0), 5.0, rounded=(5.0, 12.0))
  s.pocket((50.0, 10.0), (20.0, 20.0), 5.0)
  s.round("Plate", [[50.0, 10.0, 12.0]], 2.2)
  let model = s.model()
  let with_cutters = (cutters : Array[Double]) => {
    @inspect.machinability(model, rules={ ..from_above, cutters, })
  }
  let m = with_cutters([10.0, 4.0, 6.0])
  assert_eq(m.radii.map(g => (g.radius, g.count, g.cutter)), [
    (2.2, 1, Some(4.0)),
    (5.0, 4, Some(10.0)),
  ])
  assert_eq(m.needed, [4.0, 10.0])
  guard! m.lone is [alone]
  assert_eq((alone.group.radius, alone.cutter, alone.next), (2.2, 4.0, 6.0))
  assert_eq(alone.group.faces.length(), 1)
  assert_eq(m.count(NoCutter), 0)
  let m = with_cutters([6.0, 10.0])
  assert_eq(m.count(NoCutter), 1)
  assert_eq(m.radii[0].cutter, None)
  assert_eq((m.needed, m.lone.length()), ([10.0], 0))
  let m = with_cutters([])
  assert_eq((m.needed, m.lone.length()), ([], 0))
}

///|
test "a thin plate" {
  let model = sheet(30.0, 20.0, 1.0).model()
  let m = @inspect.machinability(model)
  assert_eq(counted(m), [(ThinWall, 1)])
  let wall = first(m, ThinWall)
  assert_true(is_near(wall.measured, 1.0) && is_near(wall.limit, 1.5))
  assert_true(!wall.error)
  let rules = { ..from_above, least_wall: 0.5, }
  assert_eq(counted(@inspect.machinability(model, rules~)), [])
}

///|
test "which bodies are checked, and what is refused" {
  let s = sheet(40.0, 30.0, 10.0)
  s.cube("Block", 5.0, [100.0, 0.0, 0.0])
  let model = s.model()
  let of = (bodies : Array[String]) => {
    @inspect.machinability(model, bodies~).bodies
  }
  assert_eq(of([]), ["Plate", "Block"])
  assert_eq(of(["Block"]), ["Block"])
  assert_eq(of(["Block", "Plate", "Block"]), ["Block", "Plate"])
  let refused = (bodies : Array[String], rules : @inspect.MillRules) => {
    try @inspect.machinability(model, bodies~, rules~) |> ignore catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused(["Nope"], from_above))
  for
    rules in [
      { ..from_above, setups: [], },
      { ..from_above, setups: [v3(0.0, 0.0, 0.0)], },
      { ..from_above, least_radius: -1.0, },
      { ..from_above, most_ratio: 0.0, },
      { ..from_above, least_wall: 0.0 / 0.0, },
      { ..from_above, cutters: [4.0, 0.0], },
      { ..from_above, cutters: [4.0, -2.0], },
    ] {
    assert_true(refused([], rules))
  }
  let none = try @inspect.machinability(steps().model()) |> ignore catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(none)
}

///|
test "a groove narrower than the cutters" {
  let s = sheet(200.0, 100.0, 12.0)
  s.block("Plate", [202.0, 4.0, 7.0], [-1.0, 48.0, 6.0], operation="cut")
  let model = s.model()
  let by = (least_radius : Double, cutters : Array[Double]) => {
    @inspect.machinability(model, rules={ ..from_above, least_radius, cutters, })
  }
  let m = by(3.0, [6.0, 12.0])
  assert_eq(counted(m), [(NarrowGap, 1)])
  assert_true(m.gaps_checked)
  let gap = first(m, NarrowGap)
  assert_eq((gap.error, gap.setup, gap.faces.length()), (true, Some(0), 2))
  assert_true(is_near(gap.measured, 4.0) && is_near(gap.limit, 6.0))
  assert_eq(m.needed, [])
  let m = by(3.0, [4.0, 6.0, 12.0])
  assert_eq((counted(m), m.needed), ([], [4.0]))
  // Without cutters a gap is held to twice the smallest radius.
  let gap = first(by(3.0, []), NarrowGap)
  assert_true(is_near(gap.measured, 4.0) && is_near(gap.limit, 6.0))
  assert_true(!gap.error)
  assert_eq(counted(by(2.0, [])), [])
}

///|
test "gaps beside each other" {
  let rules = { ..from_above, cutters: [6.0, 12.0], }
  let s = sheet(100.0, 60.0, 12.0)
  s.block("Plate", [102.0, 4.0, 7.0], [-1.0, 10.0, 6.0], operation="cut")
  s.block("Plate", [102.0, 8.0, 7.0], [-1.0, 20.0, 6.0], operation="cut")
  s.block("Plate", [20.0, 10.0, 8.0], [10.0, 40.0, 12.0], operation="join")
  s.block("Plate", [20.0, 10.0, 8.0], [33.0, 40.0, 12.0], operation="join")
  let m = @inspect.machinability(s.model(), rules~)
  let widths = m.findings
    .filter(f => f.fault == NarrowGap)
    .filter_map(f => f.measured)
  widths.sort()
  assert_true(
    widths is [a, b] && is_near(Some(a), 3.0) && is_near(Some(b), 4.0),
  )
  // The rib between the grooves keeps their outer walls from being a gap.
  assert_eq(m.needed, [6.0])
  // A round that no line is tried against doesn't matter away from the gap.
  let s = sheet(120.0, 60.0, 12.0)
  s.block("Plate", [122.0, 4.0, 7.0], [-1.0, 10.0, 6.0], operation="cut")
  s.rod("Plate", 5.0, 8.0, [90.0, 45.0, 12.0], operation="join")
  s.round("Plate", [[93.535534, 48.535534, 20.0]], 1.0)
  let m = @inspect.machinability(s.model(), rules~)
  assert_eq(m.count(NarrowGap), 1)
  assert_true(is_near(first(m, NarrowGap).measured, 4.0))
}

///|
test "faces that aren't judged" {
  let s = steps()
  s.add(
    "cone", "Cone", "\"base\":[0,0,20],\"axis\":[0,0,-1],\"radius\":\"10\",\"top_radius\":\"0\",\"height\":\"15\"",
  )
  let m = @inspect.machinability(s.model())
  assert_eq(m.unjudged.map(u => (u.0, u.2)), [("Cone", "cone")])
  assert_eq(m.count(Undercut), 0)
  assert_eq(
    m.warning(),
    Some(
      "1 face was not judged for undercuts (1 cone): only planes and cylinders are.",
    ),
  )
  let s = steps()
  s.ball("Ball", 8.0, [0.0, 0.0, 0.0])
  let setups = [v3(0.0, 0.0, 1.0), v3(1.0, 0.0, 0.0)]
  let rules = { ..from_above, setups, }
  let m = @inspect.machinability(s.model(), rules~)
  assert_eq(m.unjudged.map(u => u.2), ["sphere"])
  let s = sheet(40.0, 30.0, 10.0)
  s.pocket((10.0, 8.0), (20.0, 14.0), 4.0)
  s.rod("Plate", 2.0, 20.0, [5.0, 5.0, -5.0], operation="cut")
  let m = @inspect.machinability(s.model(), rules~)
  assert_eq((m.unjudged.length(), m.warning()), (0, None))
}
