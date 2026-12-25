// Ported from crates/feature-holes/src/hole_stacks_tests.rs and
// crates/engine/tests/unit/cmd/hole_stacks_tests.rs.

///|
fn hole(
  at : (Double, Double, Double),
  t : Double,
  d : Double,
  slot? : (Double, @values.Vec3),
) -> @inspect.Bore {
  @inspect.Bore::new(
    @values.vec3(at.0, at.1, at.2),
    @values.vec3(0.0, 0.0, 1.0),
    d,
    (0.0, t),
    slot?,
  )
}

///|
let across : @values.Vec3 = @values.vec3(1.0, 0.0, 0.0)

///|
/// What was found, a line for each stack and each lone hole.
fn said(
  found : (Array[@inspect.Stack], Array[@inspect.LoneHole]),
  names? : Array[String],
) -> Array[String] {
  let name = (i : Int32) => {
    match names {
      Some(names) => names[i]
      None => i.to_string()
    }
  }
  let at = (p : @values.Vec3) => {
    "\{rounded(p.x)} \{rounded(p.y)} \{rounded(p.z)}"
  }
  let slot = (s : @inspect.Slot?) => {
    match s {
      Some(s) => " slot \{rounded(s.length)}"
      None => ""
    }
  }
  let out = []
  for s in found.0 {
    let layers = s.layers
      .map(l => {
        "\{name(l.body)} \{rounded(l.d)}\{slot(l.slot)} \{rounded(l.t.0)}…\{rounded(l.t.1)}"
      })
      .join(", ")
    out.push(
      "from \{at(s.start)} along \{at(s.axis)}, \{rounded(s.grip)}: \{layers}",
    )
  }
  for h in found.1 {
    out.push(
      "lone \{name(h.body)} \{rounded(h.d)}\{slot(h.slot)} at \{at(h.at)}, \{rounded(h.depth)}",
    )
  }
  out
}

///|
test "coaxial holes of touching bodies are one stack" {
  let three = @inspect.hole_stacks([
    [hole((20.0, 15.0, 0.0), 2.0, 5.2)],
    [hole((20.0, 15.0, 2.0), 3.0, 5.2)],
    [hole((20.0, 15.0, 5.0), 2.0, 5.2)],
  ])
  debug_inspect(
    said(three),
    content=(
      #|["from 20 15 7 along 0 0 -1, 7: 2 5.2 0…2, 1 5.2 2…5, 0 5.2 5…7"]
    ),
  )
  let off = [
    [hole((0.0, 0.0, 0.0), 2.0, 5.0)],
    [hole((0.2, 0.0, 2.0), 2.0, 5.0)],
  ]
  debug_inspect(
    said(@inspect.hole_stacks(off)),
    content=(
      #|["lone 0 5 at 0 0 2, 2", "lone 1 5 at 0.2 0 4, 2"]
    ),
  )
  let rules = @inspect.StackRules::usual()
  debug_inspect(
    said(@inspect.hole_stacks(off, rules={ ..rules, offset: 0.3, })),
    content=(
      #|["from 0 0 4 along 0 0 -1, 4: 1 5 0…2, 0 5 2…4"]
    ),
  )
  // A counterbore and its hole are one layer.
  let counterbored = [
    [hole((0.0, 0.0, 0.0), 0.8, 5.0), hole((0.0, 0.0, 0.8), 1.2, 9.0)],
    [hole((0.0, 0.0, 2.0), 2.0, 5.5)],
  ]
  debug_inspect(
    said(@inspect.hole_stacks(counterbored)),
    content=(
      #|["from 0 0 4 along 0 0 -1, 4: 1 5.5 0…2, 0 5 2…4"]
    ),
  )
  let apart = [
    [hole((0.0, 0.0, 0.0), 2.0, 5.0)],
    [hole((0.0, 0.0, 3.0), 2.0, 5.0)],
  ]
  debug_inspect(
    said(@inspect.hole_stacks(apart)),
    content=(
      #|["lone 0 5 at 0 0 2, 2", "lone 1 5 at 0 0 5, 2"]
    ),
  )
  debug_inspect(
    said(@inspect.hole_stacks(apart, rules={ ..rules, touching: 1.0, })),
    content=(
      #|["from 0 0 5 along 0 0 -1, 5: 1 5 0…2, 0 5 3…5"]
    ),
  )
  let two = [
    [hole((0.0, 0.0, 0.0), 2.0, 5.0), hole((0.0, 0.0, 10.0), 2.0, 5.0)],
    [hole((0.0, 0.0, 2.0), 2.0, 5.0), hole((0.0, 0.0, 12.0), 2.0, 5.0)],
  ]
  debug_inspect(
    said(@inspect.hole_stacks(two)),
    content=(
      #|[
      #|  "from 0 0 4 along 0 0 -1, 4: 1 5 0…2, 0 5 2…4",
      #|  "from 0 0 14 along 0 0 -1, 4: 1 5 0…2, 0 5 2…4",
      #|]
    ),
  )
}

///|
test "slots" {
  let along_y = @values.vec3(0.0, 1.0, 0.0)
  debug_inspect(
    said(
      @inspect.hole_stacks([
        [hole((20.0, 15.0, 0.0), 3.0, 6.0, slot=(12.0, along_y))],
        [hole((20.0, 17.0, 3.0), 2.0, 6.0)],
      ]),
    ),
    content=(
      #|["from 20 17 5 along 0 0 -1, 5: 1 6 0…2, 0 6 slot 12 2…5"]
    ),
  )
  // Through the middle of the length they share.
  let slot = (x : Double) => hole((x, 10.0, 0.0), 3.0, 6.0, slot=(12.0, across))
  debug_inspect(
    said(@inspect.hole_stacks([[slot(10.0)], [slot(11.0)]])),
    content=(
      #|["from 10.5 10 3 along 0 0 -1, 3: 0 6 slot 12 0…3, 1 6 slot 12 0…3"]
    ),
  )
  // No one axis runs through a chain.
  let chain = [slot(0.0), slot(5.0), slot(10.0), slot(15.0)]
  debug_inspect(
    said(@inspect.hole_stacks([chain, chain])),
    content=(
      #|[
      #|  "from 2.5 10 3 along 0 0 -1, 3: 0 6 slot 12 0…3, 1 6 slot 12 0…3, 0 6 slot 12 0…3, 1 6 slot 12 0…3",
      #|  "from 12.5 10 3 along 0 0 -1, 3: 0 6 slot 12 0…3, 1 6 slot 12 0…3, 0 6 slot 12 0…3, 1 6 slot 12 0…3",
      #|]
    ),
  )
  // A hole far along the axis holds no slot.
  let low = (y : Double, z : Double) => {
    hole((0.0, y, z), 2.0, 6.0, slot=(12.0, across))
  }
  debug_inspect(
    said(
      @inspect.hole_stacks([
        [low(10.0, 0.0), hole((0.0, 9.94, 100.0), 2.0, 6.0)],
        [low(10.09, 2.0)],
      ]),
    ),
    content=(
      #|[
      #|  "from 0 10 4 along 0 0 -1, 4: 1 6 slot 12 0…2, 0 6 slot 12 2…4",
      #|  "lone 0 6 at 0 9.94 102, 2",
      #|]
    ),
  )
  // Slot under slot under hole, in either order; and two thousand of them.
  let top = hole((0.0, 0.0, 4.0), 2.0, 6.0)
  for order in [(2.0, 0.0), (0.0, 2.0)] {
    let (stacks, lone) = @inspect.hole_stacks([
      [top],
      [low(0.0, order.0)],
      [low(0.0, order.1)],
    ])
    assert_eq((stacks.length(), lone.length()), (1, 0))
    assert_eq(stacks[0].layers.length(), 3)
    close(stacks[0].grip, 6.0)
  }
  let many = [
    [hole((0.0, 0.0, 4000.0), 2.0, 6.0)],
    ..Array::makei(2000, k => [low(0.0, 2.0 * k.to_double())]),
  ]
  let (stacks, lone) = @inspect.hole_stacks(many)
  assert_eq((stacks.length(), lone.length()), (1, 0))
  assert_eq(stacks[0].layers.length(), 2001)
  close(stacks[0].grip, 4002.0)
}

///|
test "too many holes nearly on one axis are refused" {
  let rod = (x : Double) => {
    Array::makei(2000, i => hole((x, 0.0, i.to_double()), 0.1, 5.0))
  }
  let refused = try @inspect.hole_stacks([rod(0.0), rod(0.1)]) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
/// A 40 × 30 plate, with a hole through it.
fn Steps::plate(
  self : Steps,
  name : String,
  z : Double,
  t : Double,
  hole : (Double, Double, Double)?,
  sunk? : Double,
) -> Unit {
  self.block(name, [40.0, 30.0, t], [0.0, 0.0, z])
  if hole is Some((x, y, d)) {
    self.drill(name, (x, y, z + t), d, t, sunk?)
  }
}

///|
fn Steps::drill(
  self : Steps,
  name : String,
  at : (Double, Double, Double),
  d : Double,
  depth : Double,
  sunk? : Double,
) -> Unit {
  let id = self.steps.length() + 1
  let kind = match sunk {
    Some(d) =>
      "{\"type\":\"countersink\",\"cs_diameter\":\"\{d}\",\"cs_angle\":\"90 deg\"}"
    None => "{\"type\":\"simple\"}"
  }
  self.steps.push(
    "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"hole\",\"position\":[\{at.0},\{at.1},\{at.2}],\"direction\":[0,0,-1],\"diameter\":\"\{d}\",\"depth\":\"\{depth}\",\"participants\":[\"\{name}\"],\"hole\":\{kind}}",
  )
}

///|
fn of_model(
  model : @build.Model,
  names~ : Array[String] = [],
  rules~ : @inspect.StackRules = @inspect.StackRules::usual(),
) -> Array[String] raise {
  let found = @inspect.stacks_among(model, names~, rules~)
  [
    ..said((found.stacks, found.lone), names=found.titles),
    ..found.unchecked.map(u => "\{u.0} unchecked: \{u.1}"),
  ]
}

///|
test "the holes of plates" {
  let hole = Some((20.0, 15.0, 5.0))
  let s = steps()
  s.plate("Bottom", 0.0, 2.0, hole)
  s.plate("Middle", 2.0, 3.0, hole, sunk=8.0)
  s.plate("Top", 5.0, 2.0, hole)
  let model = s.model()
  debug_inspect(
    of_model(model),
    content=(
      #|["from 20 15 7 along 0 0 -1, 7: Top 5 0…2, Middle 5 2…5, Bottom 5 5…7"]
    ),
  )
  let rules = @inspect.StackRules::usual()
  debug_inspect(
    of_model(model, names=["Top", "Middle"], rules={
      ..rules,
      diameters: [(4.5, 5.5)],
    }),
    content=(
      #|["from 20 15 7 along 0 0 -1, 5: Top 5 0…2, Middle 5 2…5"]
    ),
  )
  assert_eq(of_model(model, rules={ ..rules, diameters: [(6.0, 7.0)], }), [])
  // From the face the countersink opens in.
  let s = steps()
  s.plate("Bottom", 0.0, 2.0, hole)
  s.plate("Top", 2.0, 2.0, hole, sunk=8.0)
  debug_inspect(
    of_model(s.model()),
    content=(
      #|["from 20 15 4 along 0 0 -1, 4: Top 5 0…2, Bottom 5 2…4"]
    ),
  )
  // A hole that ends inside, under a plate with none.
  let s = steps()
  s.plate("Plate", 0.0, 4.0, None)
  s.drill("Plate", (10.0, 10.0, 4.0), 4.2, 2.5)
  s.plate("Cover", 4.0, 2.0, None)
  // The outside of a rod is no hole.
  s.rod("Pin", 2.5, 10.0, [100.0, 0.0, 0.0])
  debug_inspect(
    of_model(s.model()),
    content=(
      #|["lone Plate 4.2 at 10 10 4, 2.5"]
    ),
  )
}

///|
test "holes that something interrupts" {
  // One with a keyway, one that breaks out of the edge, and half a hole, which is a notch.
  let s = steps()
  s.plate("Plate", 0.0, 4.0, None)
  for x in [20.0, 1.5, 40.0] {
    s.rod("Plate", 2.0, 6.0, [x, 15.0, -1.0], operation="cut")
  }
  s.block("Plate", [1.0, 4.0, 6.0], [19.5, 15.0, -1.0], operation="cut")
  debug_inspect(
    of_model(s.model()),
    content=(
      #|["lone Plate 4 at 20 15 4, 4", "lone Plate 4 at 1.5 15 4, 4"]
    ),
  )
}

///|
test "a slot cut in a plate" {
  let at = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let corners = [at(0.0, 0.0), at(40.0, 0.0), at(40.0, 30.0), at(0.0, 30.0)]
  let outer : @values.Loop2 = {
    segs: Array::makei(4, i => Line(a=corners[i], b=corners[(i + 1) % 4])),
  }
  let slot : @values.Loop2 = {
    segs: [
      Line(a=at(17.0, 18.0), b=at(23.0, 18.0)),
      Arc(center=at(23.0, 15.0), radius=3.0, start=pi / 2.0, sweep=-pi),
      Line(a=at(23.0, 12.0), b=at(17.0, 12.0)),
      Arc(center=at(17.0, 15.0), radius=3.0, start=-pi / 2.0, sweep=-pi),
    ],
  }
  let round : @values.Loop2 = {
    segs: [Arc(center=at(22.0, 15.0), radius=3.0, start=0.0, sweep=-2.0 * pi)],
  }
  let plate = (hole : @values.Loop2, z0 : Double, z1 : Double) => {
    @inspect.bores(
      @extrude.extrude_region(xy, { outer, holes: [hole], }, z0, z1).brep,
    )
  }
  let bodies = [plate(slot, 0.0, 3.0), plate(round, 3.0, 5.0)]
  debug_inspect(
    said(@inspect.hole_stacks(bodies)),
    content=(
      #|["from 22 15 5 along 0 0 -1, 5: 1 6 0…2, 0 6 slot 12 2…5"]
    ),
  )
  let rules = @inspect.StackRules::usual()
  debug_inspect(
    said(@inspect.hole_stacks(bodies, rules={ ..rules, slots: false, })),
    content=(
      #|["lone 1 6 at 22 15 5, 2"]
    ),
  )
}

///|
test "a channel drilled through both of its sides has a stack at each" {
  let s = steps()
  s.block("Channel", [60.0, 30.0, 25.0], [0.0, 0.0, 0.0])
  s.block("Channel", [57.0, 30.0, 23.5], [1.5, 0.0, 1.5], operation="cut")
  s.block("Left", [1.5, 30.0, 25.0], [-1.5, 0.0, 0.0])
  s.block("Right", [1.5, 30.0, 25.0], [60.0, 0.0, 0.0])
  for name in ["Channel", "Left", "Right"] {
    s.rod(name, 2.1, 80.0, [-10.0, 15.0, 15.0], axis="[1,0,0]", operation="cut")
  }
  debug_inspect(
    of_model(s.model()),
    content=(
      #|[
      #|  "from 1.5 15 15 along -1 0 0, 3: Channel 4.2 0…1.5, Left 4.2 1.5…3",
      #|  "from 61.5 15 15 along -1 0 0, 3: Right 4.2 0…1.5, Channel 4.2 1.5…3",
      #|]
    ),
  )
}

///|
test "axes that point either way on a slant are one line" {
  let s = steps()
  let k = 0.7071067811865476
  for each in [("A", "[1,0,-1.00001]", 0.0), ("B", "[1.00001,0,-1]", 1.5)] {
    let (name, axis, at) = each
    s.rod(name, 6.0, 1.5, [at * k, 0.0, -at * k], axis~)
    s.rod(name, 1.7, 3.5, [at * k - k, 0.0, k - at * k], axis~, operation="cut")
  }
  let found = @inspect.stacks_among(s.model())
  assert_eq((found.stacks.length(), found.lone.length()), (1, 0))
  close(found.stacks[0].grip, 3.0, by=1.0e-3)
}

///|
test "a hole names the faces that make it" {
  let s = steps()
  s.plate("Plate", 0.0, 4.0, Some((10.0, 10.0, 4.0)), sunk=6.0)
  let model = s.model()
  guard model.bodies()[0].brep is Some(brep) else { fail("no body") }
  let bores = @inspect.bores(brep)
  assert_eq(bores.length(), 1)
  // The wall and the countersink.
  assert_eq(bores[0].faces.length(), 2)
  close(bores[0].t.1 - bores[0].t.0, 4.0)
}
