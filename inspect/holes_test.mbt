// Ported from crates/engine/tests/unit/cmd/holes_tests.rs. The numbers follow from each design: a
// plate of 60 × 40 × 10 from the origin, holed from its top.

///|
/// The plate with the steps `more` after it.
fn holed(more : Array[String]) -> @build.Model raise {
  let plate = "{\"id\":1,\"name\":\"Box1\",\"body_names\":[\"Plate\"],\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"60\",\"width\":\"40\",\"height\":\"10\",\"operation\":\"new_body\"}"
  let steps = [plate, ..more].join(",")
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{steps}]}",
    ),
  )
}

///|
/// A hole down from the top at `x`, 20; `more` are its other fields.
fn drilled(
  id : Int32,
  name : String,
  x : Double,
  d : String,
  more~ : String = "\"hole\":{\"type\":\"simple\"}",
) -> String {
  "{\"id\":\{id},\"name\":\"\{name}\",\"type\":\"hole\",\"position\":[\{x},20,10],\"direction\":[0,0,-1],\"diameter\":\"\{d}\",\{more}}"
}

///|
/// A round cut along z.
fn drill(id : Int32, x : Double, r : String, z~ : Double = 0.0) -> String {
  "{\"id\":\{id},\"name\":\"Drill\{id}\",\"participants\":[\"Plate\"],\"type\":\"cylinder\",\"base\":[\{x},20,\{z}],\"axis\":[0,0,1],\"radius\":\"\{r}\",\"height\":\"10\",\"operation\":\"cut\"}"
}

///|
/// To a thousandth of a millimetre.
fn short(x : Double) -> Double {
  (x * 1000.0).round() / 1000.0 + 0.0
}

///|
/// A hole in a line: where it starts, its size and depth, whether it goes through, its step, and
/// what is special about it.
fn line_of(h : @inspect.Hole) -> String {
  let c = h.center
  let a = h.axis
  let out = [
    "\{h.body} at \{short(c.x)},\{short(c.y)},\{short(c.z)} along \{short(a.x)},\{short(a.y)},\{short(a.z)}: \{short(h.diameter)} x \{short(h.depth)}",
  ]
  if h.through {
    out.push("through")
  }
  if h.source is Some((_, name)) {
    out.push("by \{name}")
  }
  if h.thread is Some(t) {
    let hand = match t.hand {
      RightHand => "right"
      LeftHand => "left"
      BothHands => "both"
    }
    out.push("\{t.designation} \{hand}\{if t.modeled { " cut" } else { "" }}")
  }
  if h.counterbore is Some(b) {
    out.push("bored \{short(b.diameter)} x \{short(b.depth)}")
  }
  if h.countersink is Some(s) {
    out.push("sunk \{short(s.diameter)} at \{short(s.angle)}")
  }
  if h.lean is Some(l) && l > @inspect.USUAL_LEAN {
    out.push("leans \{short(l)}")
  }
  out.join(", ")
}

///|
test "a through hole and a tapped one with their sizes" {
  let model = holed([
    drilled(2, "Through", 15.0, "6"),
    drilled(
      3,
      "Tapped",
      45.0,
      "5 mm",
      more="\"depth\":\"8\",\"hole\":{\"type\":\"simple\"},\"thread\":\"M6\"",
    ),
  ])
  let found = @inspect.holes_of(model)
  debug_inspect(
    found.holes.map(line_of),
    content=(
      #|[
      #|  "Plate at 15,20,10 along 0,0,-1: 6 x 10, through, by Through",
      #|  "Plate at 45,20,10 along 0,0,-1: 5 x 8, by Tapped, M6 right",
      #|]
    ),
  )
  debug_inspect(found.groups.map(g => g.holes), content="[[0], [1]]")
  debug_inspect((found.unchecked, found.unsure), content="([], [])")
  assert_eq(@inspect.holes_of(model, names=["Plate"]).holes.length(), 2)
  let missing = Some(@inspect.holes_of(model, names=["Nope"])) catch {
    _ => None
  }
  assert_true(missing is None)
}

///|
test "a cut thread leaves its hole whole, until a wider drill takes it" {
  let thread = "{\"id\":3,\"name\":\"Thread1\",\"type\":\"thread\",\"face\":[16.65,20,5],\"designation\":\"M4x0.7\",\"modeled\":true,\"continuous_flanks\":true,\"cone_tip\":true,\"start_on_face\":true}"
  // The least diameter of an M4 nut, 4 - 1.25 * 0.7 * sqrt(3) / 2.
  debug_inspect(
    @inspect.holes_of(holed([drill(2, 15.0, "1.65"), thread])).holes.map(
      line_of,
    ),
    content=(
      #|["Plate at 15,20,10 along 0,0,-1: 3.242 x 10, through, by Drill2, M4 right cut"]
    ),
  )
  debug_inspect(
    @inspect.holes_of(
      holed([drill(2, 15.0, "1.65"), thread, drill(4, 15.0, "3")]),
    ).holes.map(line_of),
    content=(
      #|["Plate at 15,20,10 along 0,0,-1: 6 x 10, through, by Drill4"]
    ),
  )
}

///|
test "only the holes that start in a box" {
  let model = holed([
    drilled(2, "A", 10.0, "6"),
    drilled(3, "B", 30.0, "6"),
    drilled(4, "C", 50.0, "4"),
  ])
  let of = (lo : @values.Vec3, hi : @values.Vec3) => {
    let found = @inspect.holes_of(model, within=(lo, hi))
    (found.holes.length(), found.groups.map(g => g.holes), found.outside)
  }
  let zero = @values.vec3(0.0, 0.0, 0.0)
  debug_inspect(
    of(@values.vec3(5.0, 0.0, 0.0), @values.vec3(35.0, 40.0, 20.0)),
    content="(2, [[0, 1]], 1)",
  )
  // They start on the top, over this one.
  debug_inspect(of(zero, @values.vec3(60.0, 40.0, 9.0)), content="(0, [], 3)")
  let turned = Some(of(@values.vec3(9.0, 0.0, 0.0), zero)) catch { _ => None }
  assert_true(turned is None)
}

///|
test "a mirror turns the thread of its copy the other way" {
  let tapped = "\"depth\":\"8\",\"hole\":{\"type\":\"simple\"},\"thread\":"
  let model = holed([
    drilled(2, "Right", 15.0, "5 mm", more=tapped + "\"M6\""),
    "{\"id\":4,\"name\":\"Mirror1\",\"body_names\":[\"Plate (2)\"],\"type\":\"mirror\",\"features\":[],\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"},\"bodies\":[\"Plate\"]}",
  ])
  let found = @inspect.holes_of(model)
  debug_inspect(
    found.holes.map(line_of),
    content=(
      #|[
      #|  "Plate at 15,20,10 along 0,0,-1: 5 x 8, by Right, M6 right",
      #|  "Plate (2) at -15,20,10 along 0,0,-1: 5 x 8, by Right, M6 left",
      #|]
    ),
  )
  assert_eq(found.groups.length(), 2)
}

///|
test "copies of a hole are one line of the table" {
  let model = holed([
    drilled(2, "Through", 15.0, "6"),
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[2],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"3\",\"spacing1\":\"8\"},\"blend_copies_together\":true}",
    drilled(4, "Small", 45.0, "4"),
  ])
  debug_inspect(
    @inspect.holes_of(model).groups.map(g => {
      (short(g.like.diameter), g.holes.length())
    }),
    content="[(6, 3), (4, 1)]",
  )
}

///|
test "how far a hole leans from its face" {
  let tilted = "{\"id\":2,\"name\":\"Tilted\",\"type\":\"hole\",\"position\":[30,20,10],\"direction\":[0.2588190451025208,0,-0.9659258262890684],\"diameter\":\"4\",\"hole\":{\"type\":\"simple\"}}"
  let holes = @inspect.holes_of(
      holed([tilted, drilled(3, "Square", 10.0, "4")]),
    ).holes
  debug_inspect(
    holes.map(h => h.lean.map(short)),
    content="[Some(0), Some(15)]",
  )
}

///|
test "counterbores, countersinks and a drill's point" {
  let seat = (text : String) => "\"depth\":\"8\",\"hole\":{\{text}}"
  let model = holed([
    drilled(
      2,
      "Bored",
      10.0,
      "5",
      more=seat(
        "\"type\":\"counterbore\",\"cb_diameter\":\"9\",\"cb_depth\":\"4\"",
      ),
    ),
    drilled(
      3,
      "Sunk",
      25.0,
      "5",
      more=seat(
        "\"type\":\"countersink\",\"cs_diameter\":\"10\",\"cs_angle\":\"90 deg\"",
      ),
    ),
    drilled(
      5,
      "Drilled",
      52.0,
      "6",
      more="\"depth\":\"6\",\"hole\":{\"type\":\"drilled\",\"tip_angle\":\"118 deg\"}",
    ),
  ])
  debug_inspect(
    @inspect.holes_of(model).holes.map(line_of),
    content=(
      #|[
      #|  "Plate at 10,20,10 along 0,0,-1: 5 x 8, by Bored, bored 9 x 4",
      #|  "Plate at 25,20,10 along 0,0,-1: 5 x 8, by Sunk, sunk 10 at 90",
      #|  "Plate at 52,20,10 along 0,0,-1: 6 x 6, by Drilled",
      #|]
    ),
  )
}

///|
test "a hole broken by a keyway or an edge counts, a notch doesn't" {
  let model = holed([
    drill(2, 30.0, "3"),
    drill(3, 1.5, "3"),
    drill(4, 60.0, "3"),
    "{\"id\":5,\"name\":\"Key\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[29,20,-1],\"length\":\"2\",\"width\":\"5\",\"height\":\"12\",\"operation\":\"cut\"}",
  ])
  debug_inspect(
    @inspect.holes_of(model).holes.map(h => (short(h.center.x), h.through)),
    content="[(1.5, true), (30, true)]",
  )
}

///|
test "a hole through two fins is two holes, both through" {
  let model = holed([
    "{\"id\":2,\"name\":\"Gap\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[10,-1,4],\"length\":\"70\",\"width\":\"50\",\"height\":\"2\",\"operation\":\"cut\"}",
    drill(3, 30.0, "3"),
  ])
  let found = @inspect.holes_of(model)
  debug_inspect(
    found.holes.map(h => (short(h.depth), h.through)),
    content="[(4, true), (4, true)]",
  )
}

///|
test "a hole that scaling left on a spline face is found" {
  let model = holed([
    drilled(2, "Hole", 20.0, "4"),
    "{\"id\":3,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"Plate\"],\"origin\":[0,0,0],\"factor\":\"1\",\"factors\":[\"1.5\",\"1.5\",\"1\"]}",
  ])
  debug_inspect(
    @inspect.holes_of(model).holes.map(line_of),
    content=(
      #|["Plate at 30,30,10 along 0,0,-1: 6 x 10, through, by Hole"]
    ),
  )
}

///|
/// A step's hole of 6 across at x = 30, of which a later cut takes all beyond `x`.
test "a hole step of which less than half is left is named, not passed over" {
  let cut = (x : Double) => {
    holed([
      drilled(2, "Edge", 30.0, "6"),
      drilled(3, "Inner", 10.0, "6"),
      "{\"id\":4,\"name\":\"Trim\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[\{x},-1,-1],\"length\":\"60\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"cut\"}",
    ])
  }
  let less = @inspect.holes_of(cut(29.0))
  assert_eq(less.holes.map(h => h.source.map(s => s.1)), [Some("Inner")])
  guard less.broken is [left] else { fail("not named") }
  assert_eq(left.source.1, "Edge")
  assert_eq(short(left.diameter), 6.0)
  assert_eq((short(left.at.x), short(left.at.y)), (30.0, 20.0))
  // The stacks name it too.
  let stacked = @inspect.stacks_among(cut(29.0))
  assert_eq((stacked.lone.length(), stacked.broken.length()), (1, 1))
  let more = @inspect.holes_of(cut(31.0))
  assert_eq((more.holes.length(), more.broken.length()), (2, 0))
}

///|
test "a hole closed at both ends is named apart" {
  let model = holed([
    drilled(2, "Open", 10.0, "4"),
    drilled(
      3,
      "Lidded",
      30.0,
      "4",
      more="\"hole\":{\"type\":\"simple\"},\"depth\":\"6\"",
    ),
    "{\"id\":4,\"name\":\"Lid\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[20,10,10],\"length\":\"20\",\"width\":\"20\",\"height\":\"5\",\"operation\":\"join\"}",
  ])
  let found = @inspect.holes_of(model)
  assert_eq(found.holes.map(h => h.source.map(s => s.1)), [Some("Open")])
  guard found.closed is [shut] else { fail("not named") }
  assert_eq(shut.source.map(s => s.1), Some("Lidded"))
  assert_eq((short(shut.diameter), short(shut.at.x)), (4.0, 30.0))
  // Outside the box asked for it isn't named.
  let near = @inspect.holes_of(
    model,
    within=(@values.vec3(0, 0, 0), @values.vec3(20, 40, 20)),
  )
  assert_eq((near.holes.length(), near.closed.length()), (1, 0))
}

///|
test "a hole of a perforation that a counterbore nicks is named" {
  let sheet = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[{\"name\":\"M\",\"thickness\":\"2 mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.4\",\"gap\":\"Thickness\",\"relief_width\":\"2 mm\",\"relief_depth\":\"1 mm\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}]},\"features\":[{\"id\":1,\"name\":\"Outline\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"points\":[{\"id\":\"q0\",\"pos\":[30,20]},{\"id\":\"q1\",\"pos\":[70,20]},{\"id\":\"q2\",\"pos\":[70,50]},{\"id\":\"q3\",\"pos\":[30,50]}],\"curves\":[{\"id\":\"l0\",\"type\":\"line\",\"a\":0,\"b\":1},{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"l2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"l3\",\"type\":\"line\",\"a\":3,\"b\":0}]}},{\"id\":2,\"name\":\"Sheet\",\"type\":\"sheet_base\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"P\"]},{\"id\":4,\"name\":\"Rows\",\"type\":\"sheet_perforate\",\"diameter\":\"4\",\"pitch\":\"8\",\"margin\":\"2\",\"cut\":\"model\"},"
  // 7.856 mm lie between the middles of the two.
  for case in [("11", 16, 0), ("12", 15, 1), ("16", 15, 1)] {
    let (d, whole, nicked) = case
    let seat = "{\"id\":5,\"name\":\"Seat\",\"type\":\"hole\",\"position\":[50,30,2],\"direction\":[0,0,-1],\"diameter\":\"5\",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"\{d}\",\"cb_depth\":\"0.9\"}}]}"
    let found = @inspect.holes_of(
      @build.Model::open(@utf8.encode(sheet + seat)),
    )
    assert_eq((found.holes.length(), found.broken.length()), (whole, nicked))
    for h in found.broken {
      assert_eq(
        (h.source.1, short(h.at.x), short(h.at.y)),
        ("Rows", 50.0, 37.856),
      )
      assert_eq(short(h.diameter), 4.0)
    }
  }
}

///|
/// Round walls that no hole step and no single cut made are named too: one of a body cut out of
/// another, and one of two cuts together.
test "what is left of a round wall is named, whatever made it" {
  let tool = holed([
    "{\"id\":2,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[30,20,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Tool\"]}",
    "{\"id\":3,\"name\":\"Combine\",\"type\":\"combine\",\"target\":\"Plate\",\"tools\":[\"Tool\"],\"keep_tools\":false,\"operation\":\"cut\"}",
    "{\"id\":4,\"name\":\"Slit\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[30,19,-1],\"length\":\"60\",\"width\":\"2\",\"height\":\"20\",\"operation\":\"cut\"}",
  ])
  let found = @inspect.holes_of(tool)
  let named = (table : @inspect.HoleTable) => {
    table.holes.length() + table.broken.length()
  }
  assert_eq(named(found), 1)
  // Half of it by one step, the other half by another in what was filled in between.
  let round = (id : Int32) => {
    "{\"id\":\{id},\"name\":\"Round\{id}\",\"participants\":[\"Plate\"],\"type\":\"cylinder\",\"base\":[30,20,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"12\",\"operation\":\"cut\"}"
  }
  let two = @inspect.holes_of(
    holed([
      round(2),
      "{\"id\":3,\"name\":\"Fill\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[30,10,0],\"length\":\"10\",\"width\":\"20\",\"height\":\"10\",\"operation\":\"join\"}",
      round(4),
      "{\"id\":5,\"name\":\"Slit\",\"participants\":[\"Plate\"],\"type\":\"box\",\"corner\":[32,19,-1],\"length\":\"60\",\"width\":\"2\",\"height\":\"20\",\"operation\":\"cut\"}",
    ]),
  )
  assert_eq(named(two), 1)
}

///|
/// Scaling takes a cut thread's size away, and with it what tells that the strips it left are a hole.
test "the hole of a cut thread is named after scaling" {
  let steps = [
    "{\"id\":2,\"name\":\"Bore\",\"participants\":[\"Plate\"],\"type\":\"cylinder\",\"base\":[30,20,-1],\"axis\":[0,0,1],\"radius\":\"4.4585\",\"height\":\"40\",\"operation\":\"cut\"}",
    "{\"id\":3,\"name\":\"Thread\",\"type\":\"thread\",\"face\":[34.4585,20,5],\"modeled\":true,\"designation\":\"M10x1\",\"tip\":\"end\"}",
    "{\"id\":4,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"Plate\"],\"origin\":[0,0,0],\"factor\":\"1.5\"}",
  ]
  let before = @inspect.holes_of(holed(steps[:2].to_owned()))
  assert_eq((before.holes.length(), before.broken.length()), (1, 0))
  let after = @inspect.holes_of(holed(steps))
  assert_eq(after.holes.length(), 0)
  guard after.broken is [left] else { fail("not named") }
  assert_eq(left.source.1, "Bore")
}
