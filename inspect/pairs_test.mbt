// Ported from crates/engine/src/cmd/clearance_tests.rs and interference_tests.rs.

///|
/// The features of a design, each body called by its feature's name.
priv struct Steps {
  steps : Array[String]
}

///|
fn Steps::add(
  self : Steps,
  kind : String,
  name : String,
  fields : String,
  operation~ : String = "new_body",
) -> Unit {
  let id = self.steps.length() + 1
  let of = if operation == "new_body" {
    "\"body_names\":[\"\{name}\"]"
  } else {
    "\"participants\":[\"\{name}\"]"
  }
  self.steps.push(
    "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"\{kind}\",\{fields},\"operation\":\"\{operation}\",\{of}}",
  )
}

///|
fn Steps::block(
  self : Steps,
  name : String,
  size : Array[Double],
  corner : Array[Double],
  operation? : String,
) -> Unit {
  self.add(
    "box",
    name,
    "\"corner\":\{@debug.to_string(corner)},\"length\":\"\{size[0]}\",\"width\":\"\{size[1]}\",\"height\":\"\{size[2]}\"",
    operation?,
  )
}

///|
fn Steps::cube(
  self : Steps,
  name : String,
  size : Double,
  corner : Array[Double],
) -> Unit {
  self.block(name, [size, size, size], corner)
}

///|
fn Steps::rod(
  self : Steps,
  name : String,
  radius : Double,
  height : Double,
  base : Array[Double],
  axis~ : String = "[0,0,1]",
  operation? : String,
) -> Unit {
  self.add(
    "cylinder",
    name,
    "\"base\":\{@debug.to_string(base)},\"axis\":\{axis},\"radius\":\"\{radius}\",\"height\":\"\{height}\"",
    operation?,
  )
}

///|
fn Steps::ball(
  self : Steps,
  name : String,
  radius : Double,
  centre : Array[Double],
) -> Unit {
  self.add(
    "sphere",
    name,
    "\"center\":\{@debug.to_string(centre)},\"radius\":\"\{radius}\"",
  )
}

///|
fn Steps::model(self : Steps, rest~ : String = "") -> @build.Model raise {
  let model = opened("\"features\":[\{self.steps.join(",")}]\{rest}")
  assert_eq(model.features().iter().filter_map(f => f.reason()).collect(), [])
  model
}

///|
let pi : Double = 3.141592653589793

///|
fn steps() -> Steps {
  { steps: [], }
}

///|
fn close(a : Double, b : Double, by~ : Double = 1.0e-6) -> Unit raise {
  if !((a - b).abs() <= by) {
    fail("\{a} against \{b}")
  }
}

///|
/// What was found, in a line each.
fn lines(c : @inspect.Clearance) -> Array[String] {
  let out = []
  for o in c.overlaps {
    out.push("\{o.a} \{o.b} share \{rounded(o.volume)}")
  }
  for n in c.near {
    let from = if n.exact { "" } else { " by the meshes" }
    out.push("\{n.a} \{n.b} at \{rounded(n.distance)}\{from}")
  }
  for i in c.intended {
    out.push("\{i.a} \{i.b} meant: \{i.why}")
  }
  for u in c.unchecked {
    out.push("\{u.a} \{u.b.unwrap_or("")} unchecked: \{u.why}")
  }
  for list in c.nearest {
    for n in list.1 {
      out.push("\{n.0} is \{rounded(n.1)} from \{list.0}")
    }
  }
  out
}

///|
fn among(
  bodies : Array[String],
  against? : Array[String],
  skip? : @inspect.Within,
) -> @inspect.Among {
  { bodies, against, skip_within: skip, }
}

///|
test "an overlap of one cubic millimetre is reported" {
  let s = steps()
  s.cube("A", 10.0, [0.0, 0.0, 0.0])
  s.cube("B", 10.0, [9.0, 9.0, 9.0])
  s.cube("Far", 10.0, [100.0, 0.0, 0.0])
  let model = s.model()
  let c = @inspect.clearance(model)
  assert_eq(lines(c), ["A B share 1"])
  close(c.overlaps[0].area, 6.0)
  close(c.overlaps[0].centre.x, 9.5)
  assert_eq(c.pairs, 1)
  let c = @inspect.clearance(model, least=2.0, gap=0.1)
  assert_eq(lines(c), ["A B at 0"])
  close(c.near[0].overlap, 1.0)
  let i = @inspect.interference(model)
  assert_eq(i.overlaps.map(o => (o.a, o.b)), [("A", "B")])
  assert_eq(i.intended, [None])
}

///|
test "pairs closer than the clearance are near" {
  let s = steps()
  s.cube("A", 10.0, [0.0, 0.0, 0.0])
  s.cube("B", 10.0, [10.5, 2.0, 3.0])
  s.cube("C", 10.0, [-12.0, 0.0, 0.0])
  let model = s.model()
  let c = @inspect.clearance(model, gap=1.0)
  assert_eq(lines(c), ["A B at 0.5"])
  close(c.near[0].from.x, 10.0, by=1.0e-9)
  close(c.near[0].to.x, 10.5, by=1.0e-9)
  assert_eq(lines(@inspect.clearance(model)), [])
  assert_eq(lines(@inspect.clearance(model, gap=2.5)), [
    "A B at 0.5", "A C at 2",
  ])
}

///|
test "distances are exact on edges and curved faces" {
  let s = steps()
  s.cube("A", 10.0, [0.0, 0.0, 0.0])
  s.cube("B", 10.0, [12.0, 13.0, 0.0])
  s.rod("Pin", 5.0, 10.0, [-30.0, 5.0, 0.0])
  s.ball("Ball", 500.0, [5.0, 5.0, 510.7])
  let model = s.model()
  let want = ["A Ball at 0.7", "A B at 3.605551", "A Pin at 25"]
  assert_eq(
    lines(
      @inspect.clearance(
        model,
        among=among(["B", "Pin", "Ball"], against=["A"]),
        gap=50.0,
      ),
    ),
    want,
  )
  assert_eq(
    lines(@inspect.clearance(model, among=among([], against=["A"]), gap=50.0)),
    want,
  )
}

///|
test "a pin in a hole is as far as the hole's wall" {
  let s = steps()
  s.block("Plate", [100.0, 60.0, 2.0], [0.0, 0.0, 0.0])
  s.rod("Plate", 3.2, 4.0, [10.0, 10.0, -1.0], operation="cut")
  s.rod("Pin", 3.0, 12.0, [10.0, 10.0, -5.0])
  let model = s.model()
  assert_eq(lines(@inspect.clearance(model, gap=1.0)), ["Plate Pin at 0.2"])
  assert_eq(lines(@inspect.clearance(model, gap=0.15)), [])
}

///|
test "nearest distances of three balls" {
  let s = steps()
  s.ball("S1", 5.0, [0.0, 0.0, 0.0])
  s.ball("S2", 3.0, [12.0, 0.0, 0.0])
  s.ball("S3", 2.0, [3.0, 20.0, 4.0])
  let model = s.model()
  // √425 − 7 and √497 − 5.
  assert_eq(lines(@inspect.clearance(model, nearest=2)), [
    "S2 is 4 from S1", "S3 is 13.615528 from S1", "S1 is 4 from S2", "S3 is 17.293497 from S2",
    "S1 is 13.615528 from S3", "S2 is 17.293497 from S3",
  ])
  assert_eq(@inspect.clearance(model, nearest=1, among=among(["S3"])).nearest, [
    ("S3", []),
  ])
  assert_eq(
    lines(
      @inspect.clearance(
        model,
        nearest=1,
        among=among(["S3"], against=["S1", "S2"]),
      ),
    ),
    ["S1 is 13.615528 from S3"],
  )
}

///|
test "pairs inside one component left out, and those that are meant to meet" {
  let boxes = [
    boxed(1, "0,0,0", "10,10,10", 1),
    boxed(2, "8,3,3", "4,4,4", 1),
    boxed(3, "-9.5,0,0", "10,10,10", 2),
  ].join(",")
  let place = "\"parent\":0,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":false"
  let parts = "\"components\":[{\"id\":1,\"name\":\"Bought\",\"parent\":0,\"identification_color_index\":0},{\"id\":2,\"name\":\"Bracket\",\"parent\":0,\"identification_color_index\":1}],\"occurrences\":[{\"id\":7,\"component\":1,\"name\":\"Bought:1\",\{place}},{\"id\":8,\"component\":2,\"name\":\"Bracket:1\",\{place}}],\"next_component_color_index\":2,\"features\":[\{boxes}]"
  let model = opened(parts)
  assert_eq(lines(@inspect.clearance(model)), [
    "Body1 Body2 share 32", "Body1 Body3 share 50",
  ])
  for skip in [@inspect.Within::Component, Occurrence] {
    assert_eq(lines(@inspect.clearance(model, among=among([], skip~))), [
      "Body1 Body3 share 50",
    ])
  }
  let model = opened(
    "\{parts},\"assembly\":{\"intended_contacts\":[{\"a\":{\"occurrence\":8},\"b\":{\"body\":\"Body1\"},\"reason\":\"press fit\"}]}",
  )
  assert_eq(lines(@inspect.clearance(model)), [
    "Body1 Body2 share 32", "Body1 Body3 meant: press fit",
  ])
  assert_eq(@inspect.interference(model).intended, [
    None,
    Some("declared (press fit)"),
  ])
}

///|
test "bad parameters are refused" {
  let s = steps()
  s.cube("A", 10.0, [0.0, 0.0, 0.0])
  let model = s.model()
  let refused = (f : () -> @inspect.Clearance raise @inspect.Refused) => {
    try f() catch {
      _ => ()
    } noraise {
      _ => fail("not refused")
    }
  }
  refused(() => @inspect.clearance(model, gap=-1.0))
  refused(() => @inspect.clearance(model, gap=0.0 / 0.0))
  refused(() => @inspect.clearance(model, least=-0.1))
  refused(() => @inspect.clearance(model, nearest=100000))
  refused(() => @inspect.clearance(model, touching=5.0))
  refused(() => @inspect.clearance(model, among=among(["Nope"])))
  refused(() => @inspect.clearance(model, among=among([], against=["Nope"])))
  let c = @inspect.clearance(model, nearest=3)
  assert_eq(c.nearest, [("A", [])])
  assert_true(c.note is Some(_))
}

///|
test "a thin overlap with a large plate is measured in full" {
  let ring = pi * (4.43 * 4.43 - 2.5 * 2.5) * 0.01
  for length in [100.0, 1700.0] {
    let s = steps()
    s.block("Plate", [length, length / 2.0, 5.0], [
      -length / 2.0,
      -length / 4.0,
      0.0,
    ])
    s.rod("Plate", 2.5, 9.0, [0.0, 0.0, -2.0], operation="cut")
    s.rod("Pin", 2.4, 7.0, [0.0, 0.0, -1.99])
    s.rod("Pin", 4.43, 2.0, [0.0, 0.0, 4.99], operation="join")
    let c = @inspect.clearance(s.model(), least=1.0e-4)
    assert_eq(c.unchecked.map(u => u.why), [])
    close(c.overlaps[0].volume, ring, by=1.0e-3 * ring)
    close(c.overlaps[0].centre.z, 4.995, by=1.0e-4)
    close(c.overlaps[0].centre.x, 0.0, by=1.0e-4)
  }
}

///|
test "a small gap past a corner is not contact" {
  let s = steps()
  s.block("A", [100.0, 100.0, 2.0], [0.0, 0.0, 0.0])
  s.block("B", [100.0, 100.0, 2.0], [10.0, 10.0, 2.2])
  s.block("C", [100.0, 100.0, 2.0], [0.0, 0.0, 10.0])
  s.block("D", [100.0, 100.0, 2.0], [100.2, 0.0, 10.0])
  s.block("E", [1000.0, 100.0, 2.0], [0.0, 300.0, 0.0])
  s.block("F", [1000.0, 100.0, 2.0], [1003.0, 300.0, 2.2])
  let model = s.model()
  for
    pair in [
      ("A", "B", 0.2),
      ("C", "D", 0.2),
      ("E", "F", (9.04 : Double).sqrt()),
    ] {
    let c = @inspect.clearance(
      model,
      among=among([pair.0], against=[pair.1]),
      gap=5.0,
      nearest=4,
    )
    close(c.near[0].distance, pair.2, by=1.0e-9)
    close(c.nearest[0].1[0].1, pair.2, by=1.0e-9)
  }
}

///|
test "a small gap in an inside corner is not contact" {
  for gap in [0.3, 0.0] {
    let s = steps()
    s.block("Block", [200.0, 200.0, 10.0], [-100.0, -100.0, 0.0])
    s.block("Block", [100.0, 100.0, 12.0], [0.0, 0.0, -1.0], operation="cut")
    s.block("Part", [90.0, 90.0, 10.0], [gap, gap, 0.0])
    let model = s.model()
    assert_eq(lines(@inspect.clearance(model, gap=1.0, nearest=1)), [
      "Block Part at \{gap}",
      "Part is \{gap} from Block",
      "Block is \{gap} from Part",
    ])
  }
}

///|
test "a pin seated line to line in its bushing" {
  let ring = pi * (49.0 - 16.0) * 0.2
  for sunk in [0.0, 0.2] {
    let s = steps()
    s.rod("Bush", 5.0, 12.0, [100.0, 0.0, 0.0])
    s.rod("Bush", 7.5, 1.0, [100.0, 0.0, 12.0], operation="join")
    s.rod("Bush", 4.0, 20.0, [100.0, 0.0, -3.0], operation="cut")
    let z = 13.0 - sunk
    s.rod("Pin", 4.0, z + 2.0, [100.0, 0.0, -2.0])
    s.rod("Pin", 7.0, 1.5, [100.0, 0.0, z], operation="join")
    let c = @inspect.clearance(s.model(), gap=1.0e-6)
    if sunk == 0.0 {
      assert_eq(lines(c), ["Bush Pin at 0"])
    } else {
      assert_eq(c.unchecked.map(u => u.why), [])
      close(c.overlaps[0].volume, ring, by=1.0e-3 * ring)
    }
  }
}

///|
test "a small overlap on a large plate" {
  let s = steps()
  s.block("Plate", [2000.0, 1000.0, 1.0], [0.0, 0.0, 0.0])
  s.cube("Box", 3.0, [700.0, 400.0, 0.4])
  assert_eq(lines(@inspect.clearance(s.model())), ["Plate Box share 5.4"])
  let s = steps()
  s.block("Plate", [2000.0, 1000.0, 3.0], [0.0, 0.0, 0.0])
  s.rod("Roller", 20.0, 10.0, [100.0, 50.0, 22.8], axis="[1,0,0]")
  let c = @inspect.clearance(s.model())
  assert_eq(c.unchecked.map(u => u.why), [])
  let want = (
      400.0 * @det.acos(19.8 / 20.0) -
      19.8 * (400.0 - 19.8 * 19.8 : Double).sqrt()
    ) *
    10.0
  close(c.overlaps[0].volume, want, by=1.0e-6 * want)
}

///|
test "curved bodies that stay apart, and two that meet" {
  let s = steps()
  s.rod("C1", 5.0, 10.0, [0.0, 0.0, 0.0])
  s.rod("C2", 5.0, 10.0, [9.0, 9.0, 0.0])
  s.add(
    "torus", "Torus", "\"center\":[60,0,0],\"major\":\"20\",\"minor\":\"3\"",
  )
  s.ball("Ball", 3.0, [80.0, 19.0, 1.0])
  let i = @inspect.interference(s.model())
  assert_eq(i.overlaps.length(), 0)
  assert_eq(i.unchecked.map(u => u.why), [])
  assert_eq(i.pairs, 2)
  s.rod("C3", 5.0, 10.0, [7.0, 0.0, 0.0])
  let i = @inspect.interference(s.model(), among=among(["C1", "C3"]))
  // The lens of two circles of radius 5, 7 apart.
  let lens = 50.0 * @det.acos(0.7) - 3.5 * (51.0 : Double).sqrt()
  close(i.overlaps[0].volume, 10.0 * lens, by=1.0e-6 * lens)
}

///|
test "a body inside another, and a piece of one" {
  let s = steps()
  s.block("Block", [40.0, 40.0, 40.0], [-20.0, -20.0, -20.0])
  s.ball("Ball", 5.0, [3.0, -2.0, 1.0])
  let i = @inspect.interference(s.model())
  close(i.overlaps[0].volume, pi * 500.0 / 3.0)
  let s = steps()
  s.block("Block", [20.0, 20.0, 20.0], [0.0, 0.0, 0.0])
  s.cube("Pieces", 2.0, [5.0, 5.0, 5.0])
  s.block("Pieces", [2.0, 2.0, 2.0], [30.0, 5.0, 5.0], operation="join")
  let i = @inspect.interference(s.model())
  assert_eq(i.unchecked.map(u => u.why), [])
  close(i.overlaps[0].volume, 8.0)
}

///|
test "overlaps too small to count are told apart from none" {
  for
    row in [
      ([1999.5, 1999.5, 1999.5], 1, 0),
      ([1995.0, 1995.0, 1995.0], 0, 1),
      ([2000.0, 0.0, 0.0], 0, 0),
      ([2001.0, 2001.0, 2001.0], 0, 0),
    ] {
    let s = steps()
    s.cube("A", 2000.0, [0.0, 0.0, 0.0])
    s.cube("B", 2000.0, row.0)
    let i = @inspect.interference(s.model())
    assert_eq((i.below, i.overlaps.length()), (row.1, row.2))
    assert_eq(i.unchecked.map(u => u.why), [])
  }
}

///|
test "a slot through the bore clears an eccentric pin" {
  let s = steps()
  s.block("Plate", [20.0, 20.0, 5.0], [-10.0, -10.0, 0.0])
  s.rod("Plate", 3.0, 9.0, [0.0, 0.0, -2.0], operation="cut")
  s.rod("Pin", 3.0, 9.0, [0.1, 0.0, -2.0])
  let i = @inspect.interference(s.model())
  assert_eq(i.unchecked.map(u => u.why), [])
  close(i.overlaps[0].volume, 2.9998611053235, by=1.0e-6)
  let s = steps()
  s.block("Plate", [20.0, 20.0, 5.0], [-10.0, -10.0, 0.0])
  s.rod("Plate", 3.0, 9.0, [0.0, 0.0, -2.0], operation="cut")
  s.block("Plate", [4.0, 8.0, 7.0], [0.0, -4.0, -1.0], operation="cut")
  s.rod("Pin", 3.0, 9.0, [0.1, 0.0, -2.0])
  let i = @inspect.interference(s.model())
  assert_eq(i.overlaps.length(), 0)
  assert_eq(i.unchecked.map(u => u.why), [])
}

///|
test "two rings that touch where one goes through the other" {
  let s = steps()
  s.add("torus", "A", "\"center\":[0,0,0],\"major\":\"30\",\"minor\":\"15\"")
  s.add("torus", "B", "\"center\":[0,0,0],\"major\":\"30\",\"minor\":\"15\"")
  s.steps.push(
    "{\"id\":3,\"name\":\"S3\",\"type\":\"move\",\"bodies\":[\"B\"],\"translate\":[\"30\",\"0\",\"0\"],\"rotate_axis\":[1,0,0],\"angle\":\"90 deg\"}",
  )
  let model = s.model()
  // No boolean of two such rings yet, so the pair is told as not checked.
  let i = @inspect.interference(model)
  assert_eq(i.overlaps.length(), 0)
  assert_eq(i.unchecked.length(), 1)
  let c = @inspect.clearance(model, gap=100.0)
  assert_eq(c.overlaps.length() + c.near.length(), 0)
  assert_eq(c.unchecked.length(), 1)
}

///|
test "the nearest points on free surfaces are exact" {
  // A square wire of 2 round a ball and beside another: its walls have the radii 9.5 and 11.5.
  let s = steps()
  s.add(
    "coil", "Coil", "\"diameter\":\"21\",\"turns\":\"1.5\",\"pitch\":\"5\",\"section_size\":\"2\",\"section\":\"square\",\"base\":[0,0,0],\"axis\":[0,0,1]",
  )
  s.add("sphere", "In", "\"center\":[0,0,5],\"radius\":\"8\"")
  s.add("sphere", "Out", "\"center\":[20,0,5.25],\"radius\":\"3\"")
  let c = @inspect.clearance(s.model(), gap=7.0)
  assert_eq(c.unchecked.length(), 0)
  assert_eq(lines(c), ["Coil In at 1.5", "Coil Out at 5.5"])
  for near in c.near {
    assert_true(near.exact)
  }
  close(c.near[1].from.x, 11.5, by=1.0e-9)
  close(c.near[1].to.x, 17.0, by=1.0e-9)
}

///|
test "steps that are not built are named" {
  let s = steps()
  s.cube("A", 10.0, [0.0, 0.0, 0.0])
  assert_eq(@inspect.unbuilt(s.model()), [])
  s.steps.push("{\"id\":2,\"name\":\"Odd\",\"type\":\"no_such_step\"}")
  let missing = @inspect.unbuilt(opened("\"features\":[\{s.steps.join(",")}]"))
  assert_eq(missing.map(step => step.0), ["Odd"])
  assert_true(missing[0].1 != "")
}
