// Patterns and mirrors of features, extents that run to the model, bodies cut in pieces,
// leaning extrudes and blends along chains. The volumes are worked out by hand.

///|
fn cylinder(
  id : Int32,
  base : String,
  radius : String,
  height : String,
  operation : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Peg\{id}\",\"type\":\"cylinder\",\"base\":[\{base}],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\"operation\":\"\{operation}\"}"
}

///|
fn row(id : Int32, features : String, more~ : String = "") -> String {
  "{\"id\":\{id},\"name\":\"Row\{id}\",\"type\":\"pattern\",\"features\":[\{features}],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"3\",\"spacing1\":\"10\"}\{more}}"
}

///|
fn all_made(model : @build.Model) -> Unit raise {
  for i in 0..<model.features().length() {
    if !(model.features()[i].outcome is Sketch(..)) {
      made(model, i)
    }
  }
}

///|
fn names(model : @build.Model) -> Array[String] {
  model.own_bodies().map(b => b.name)
}

///|
const PI : Double = 3.141592653589793

///|
test "a cut and a boss are repeated, and a pattern of the pattern repeats them all" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 30 5", "new_body"),
      cylinder(2, "5,5,0", "2", "5", "cut"),
      cylinder(3, "5,15,5", "2", "3", "join"),
      row(4, "2,3"),
      "{\"id\":5,\"name\":\"Up\",\"type\":\"pattern\",\"features\":[4],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"2\",\"spacing1\":\"10\"}}",
    ]),
  )
  made(model, 3)
  model.set_marker(4)
  guard model.features()[3].bodies is [one, ..] else { fail("no body") }
  // Three holes of 5 and three pegs of 3, 2 round.
  near(volume(one), 6000.0 + 3.0 * 4.0 * PI * (3.0 - 5.0))
  assert_eq(counts(one).0, 6 + 3 + 3 * 2)
}

///|
test "a mirrored cut is named after its mirror" {
  let model = @build.Model::open(
    design([
      box(1, "-20,0,0", "40 30 5", "new_body"),
      cylinder(2, "12,10,0", "2", "5", "cut"),
      "{\"id\":3,\"name\":\"Mirror1\",\"type\":\"mirror\",\"features\":[2],\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"}}",
    ]),
  )
  all_made(model)
  let one = body(model, "Body1")
  near(volume(one), 6000.0 - 2.0 * 4.0 * PI * 5.0)
  let bores = one.shape.faces.filter(n => n.name.has_prefix("F2:"))
  assert_eq(bores.length(), 2)
  assert_true(bores.any(n => n.name.contains("@F3.")))
}

///|
test "designs before format 40 name the features they repeat" {
  let bytes = (format : Int32, features : String) => {
    let steps = [
      box(1, "0,0,0", "40 30 5", "new_body"),
      cylinder(2, "5,5,0", "2", "5", "cut"),
      row(3, features),
    ]
    @utf8.encode(
      "{\"format\":\"solidcraft/\{format}\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{steps.join(",")}]}",
    )
  }
  for name in ["\"Peg2\"", "\"peg2\"", "\"2\""] {
    let model = @build.Model::open(bytes(39, name))
    made(model, 2)
    near(volume(body(model, "Body1")), 6000.0 - 3.0 * 4.0 * PI * 5.0)
  }
  let model = @build.Model::open(bytes(39, "\"Gone\""))
  assert_true(model.features()[2].outcome is Failed(_))
}

///|
test "a cut through a bar leaves two bodies, the larger with the name" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 10 5", "new_body"),
      "{\"id\":2,\"name\":\"Slot\",\"type\":\"box\",\"corner\":[10,-1,-1],\"length\":\"2\",\"width\":\"12\",\"height\":\"7\",\"operation\":\"cut\",\"name_kept_by\":[]}",
      box(3, "30,2,5", "5 5 5", "join"),
    ]),
  )
  made(model, 1)
  assert_eq(names(model).length(), 2)
  assert_eq(model.features()[1].notes, [
    "the cut split `Body1` into 2 bodies: `Body1` (1400 mm³), `Body1 (1)` (500 mm³)",
  ])
  near(volume(body(model, "Body1 (1)")), 500.0)
  assert_eq(body(model, "Body1 (1)").feature, 2UL)
  // What comes after finds the piece it stands on.
  made(model, 2)
  near(volume(body(model, "Body1")), 1400.0 + 125.0)
}

///|
test "pieces take the names stored for them, and their faces keep theirs" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 10 5", "new_body"),
      "{\"id\":2,\"name\":\"Slot\",\"type\":\"box\",\"corner\":[19,-1,-1],\"length\":\"2\",\"width\":\"12\",\"height\":\"7\",\"operation\":\"cut\",\"body_names\":[\"Other half\"]}",
    ]),
  )
  made(model, 1)
  let names = names(model)
  names.sort()
  assert_eq(names.length(), 2)
  assert_true(names.contains("Body1") && names.contains("Other half"))
  let sides = ["Body1", "Other half"].map(n => {
    body(model, n).shape.faces
    .filter(f => f.name == "F1:-x" || f.name == "F1:+x")
    .length()
  })
  assert_eq(sides, [1, 1])
}

///|
test "a repeated cut leaves several pieces" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 10 5", "new_body"),
      box(2, "8,-1,-1", "2 12 7", "cut"),
      row(3, "2"),
    ]),
  )
  // The first cut has split the body already: its pieces are cut again by the copies.
  made(model, 1)
  made(model, 2)
  let total = model
    .own_bodies()
    .iter()
    .map(b => volume(b) catch { _ => 0.0 })
    .fold(init=0.0, (a, b) => a + b)
  near(total, 2000.0 - 3.0 * 2.0 * 10.0 * 5.0)
  assert_eq(names(model).length(), 4)
}

///|
test "through all reaches past the bodies and to a face stops there" {
  let cut = (extent : String) => {
    @build.Model::open(
      design([
        box(1, "-20,-20,0", "40 40 8", "new_body"),
        box(2, "-20,-20,8", "40 40 4", "join"),
        outline(3, "XY", [(0.0, 0.0), (4.0, 0.0), (4.0, 3.0), (0.0, 3.0)]),
        "{\"id\":4,\"name\":\"Extrude4\",\"type\":\"extrude\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\{extent}}}",
      ]),
    )
  }
  let through = cut("\"distance\":\"1\",\"through_all\":true")
  made(through, 3)
  near(volume(body(through, "Body1")), 40.0 * 40.0 * 12.0 - 12.0 * 12.0)
  // Leaning in by 45 degrees over 1: a frustum from 4 x 3 to 2 x 1.
  let leaning = cut("\"distance\":\"1\",\"taper\":\"-45 deg\"")
  made(leaning, 3)
  // (The two sections and four times the one between them.)
  near(
    volume(body(leaning, "Body1")),
    40.0 * 40.0 * 12.0 - (12.0 + 4.0 * 6.0 + 2.0) / 6.0,
  )
  // The sides meet at 1.5, in a ridge of 1: 12z - 7z² + 4z³/3 there.
  let closed = cut("\"distance\":\"2\",\"taper\":\"-45 deg\"")
  made(closed, 3)
  near(volume(body(closed, "Body1")), 40.0 * 40.0 * 12.0 - 6.75)
}

///|
test "a fillet goes on along smooth edges" {
  let fillet = (
    id : Int32,
    edge : String,
    at : String,
    radius : String,
    more : String,
  ) => {
    "{\"id\":\{id},\"name\":\"Fillet\{id}\",\"type\":\"fillet\",\"edges\":[[\{at}]],\"edge_names\":[\"\{edge}\"],\"radius\":\"\{radius}\"\{more}}"
  }
  let model = (more : String) => {
    @build.Model::open(
      design([
        box(1, "0,0,0", "40 30 10", "new_body"),
        fillet(2, "F1:-x|F1:-y", "0,0,5", "6", ""),
        fillet(3, "F1:+z|F1:-y", "20,0,10", "2", more),
      ]),
    )
  }
  let chained = model("")
  all_made(chained)
  // The front edge, the round corner and the left edge.
  assert_eq(counts(body(chained, "Body1")).0, 6 + 1 + 3)
  // A radius that fits is built whatever is to be done with one that doesn't.
  let reduced = model(",\"fit\":\"reduce\"")
  all_made(reduced)
  assert_eq(counts(body(reduced, "Body1")), counts(body(chained, "Body1")))
}

///|
fn parts(count : String, stored : String, first~ : String = "Part:1") -> Bytes {
  let place = (id : Int32, name : String, x : Int32) => {
    "{\"id\":\{id},\"name\":\"\{name}\",\"component\":1,\"parent\":0,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{x},0,0,1]]}"
  }
  let steps = [
    "{\"id\":2,\"name\":\"Box\",\"type\":\"box\",\"component\":1,\"corner\":[0,0,0],\"length\":\"2\",\"width\":\"2\",\"height\":\"2\",\"operation\":\"new_body\"}",
    "{\"id\":4,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"components\":[1],\"occurrences\":[\{stored}],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"\{count}\",\"spacing1\":\"10\"}}",
    "{\"id\":5,\"name\":\"Rows\",\"type\":\"pattern\",\"features\":[4],\"occurrences\":[],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"2\",\"spacing1\":\"10\"}}",
  ]
  @utf8.encode(
    "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":20,\"params\":[],\"components\":[{\"id\":1,\"name\":\"Part\",\"parent\":0}],\"occurrences\":[\{place(3, first, 5)},\{place(10, "Part:2", 77)},\{place(11, "Part:5", 88)}],\"features\":[\{steps.join(",")}]}",
  )
}

///|
fn corners(model : @build.Model) -> Array[(Double, Double)] {
  model
  .bodies()
  .map(b => {
    let mut low = (1.0e9, 1.0e9)
    if b.brep is Some(brep) {
      for v in brep.vertices {
        if (v.point.x, v.point.y) < low {
          low = (v.point.x, v.point.y)
        }
      }
    }
    low
  })
}

///|
test "copies of components stand where their pattern puts them" {
  // Stored where they no longer belong: shown there until the design changes, which moves both
  // and copies the row.
  let model = @build.Model::open(parts("3", "10,11"))
  all_made(model)
  assert_eq(corners(model), [(5.0, 0.0), (77.0, 0.0), (88.0, 0.0)])
  model.update()
  all_made(model)
  let shown = model.bodies()
  assert_eq(corners(model), [
    (5.0, 0.0),
    (15.0, 0.0),
    (25.0, 0.0),
    (5.0, 10.0),
    (15.0, 10.0),
    (25.0, 10.0),
  ])
  assert_eq(shown.map(b => b.path), [[3], [10], [11], [20], [21], [22]])
  assert_true(shown.all(b => b.not_final is None))
  assert_true(shown.all(b => b.own_revision == shown[0].own_revision))
  // Before the second pattern its copies are not there, before the first only the seed is.
  model.set_marker(2)
  assert_eq(model.bodies().length(), 3)
  model.set_marker(1)
  assert_eq(corners(model), [(5.0, 0.0)])
  // The file has them there, and the same ones.
  model.set_marker(3)
  let again = @build.Model::open(model.save())
  assert_eq(corners(again), corners(model))
  assert_eq(again.bodies().map(b => b.path), shown.map(b => b.path))
  // Fewer than were stored.
  let model = @build.Model::open(parts("2", "10,11"))
  model.update()
  assert_eq(corners(model), [(5.0, 0.0), (15.0, 0.0), (5.0, 10.0), (15.0, 10.0)])
  // One that can't be worked out keeps what it had, marked, and so does its copy.
  let model = @build.Model::open(parts("none", "10,11"))
  model.update()
  assert_true(model.features()[1].outcome is Failed(_))
  assert_eq(corners(model), [(5.0, 0.0), (77.0, 0.0), (88.0, 0.0)])
  assert_eq(model.bodies().map(b => b.not_final is Some(_)), [false, true, true])
}

///|
test "a copy that a joint may hold elsewhere stays there, marked after a change" {
  let joined = (x : Int32, joint : String) => {
    let text = @utf8.decode_lossy(parts("3", "10,11"))
      .replace(old="[77,0,0,1]", new="[\{x},0,0,1]")
      .replace(old="[88,0,0,1]", new="[25,0,0,1]")
    let assembly = "\"assembly\":{\"joints\":[{\"id\":15,\"name\":\"J\",\"kind\":\"rigid\",\"a\":{\"occurrence\":0},\"b\":{\"occurrence\":10}\{joint}}]},\"features\""
    let model = @build.Model::open(
      @utf8.encode(text.replace(old="\"features\":[{", new="\{assembly}:[{")),
    )
    assert_true(model.bodies().all(b => b.not_final is None))
    model.update()
    let shown = model.bodies()[1]
    (corners(model)[1].0, shown.not_final is Some(_))
  }
  assert_eq(joined(77, ""), (77.0, true))
  assert_eq(joined(15, ""), (15.0, false))
  assert_eq(joined(77, ",\"suppressed\":true"), (15.0, false))
}

///|
fn turn(
  id : Int32,
  sketch : Int32,
  angle : String,
  operation : String,
  more : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Revolve\{id}\",\"type\":\"revolve\",\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"},\"angle\":\"\{angle}\",\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"convention\":\"sketch_normal\",\"operation\":\"\{operation}\"\{more}}"
}

///|
test "a part of a turn is a wedge of the ring" {
  // A square of 2 centred 5 from the axis: a full ring holds 4 * 10 pi.
  let square = outline(1, "XZ", [(4.0, 0.0), (6.0, 0.0), (6.0, 2.0), (4.0, 2.0)])
  let ring = 40.0 * PI
  for
    turned in [
      ("90 deg", "", 0.25),
      ("-120 deg", "", 1.0 / 3.0),
      ("90 deg", ",\"symmetric\":true", 0.25),
      ("30 deg", ",\"angle2\":\"60 deg\"", 0.25),
    ] {
    let model = @build.Model::open(
      design([square, turn(2, 1, turned.0, "new_body", turned.1)]),
    )
    made(model, 1)
    let one = body(model, "Body1")
    near(volume(one), ring * turned.2)
    assert_eq(counts(one).0, 6)
  }
  // Symmetric about the sketch's plane, y = 0.
  let model = @build.Model::open(
    design([square, turn(2, 1, "90 deg", "new_body", ",\"symmetric\":true")]),
  )
  let ys = body(model, "Body1").shape.brep.unwrap().vertices.map(v => v.point.y)
  let far = 6.0 * 2.0.sqrt() / 2.0
  assert_true(ys.any(y => (y - far).abs() < 1.0e-9))
  assert_true(ys.any(y => (y + far).abs() < 1.0e-9))
}

///|
test "a round body is scaled more one way" {
  let model = @build.Model::open(
    design([
      cylinder(1, "0,0,0", "2", "5", "new_body"),
      "{\"id\":2,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"Body1\"],\"factor\":\"1\",\"factors\":[\"3\",\"1\",\"2\"]}",
    ]),
  )
  made(model, 1)
  near(volume(body(model, "Body1")), 4.0 * PI * 5.0 * 6.0)
}

///|
test "placed copies are called after their occurrences" {
  // `Plate (Plate:2)` in the app's own large assembly. New copies take the next number that
  // is free: 4, then 1 as 5 is taken, then 6.
  let model = @build.Model::open(parts("3", "10,11", first="Part"))
  model.update()
  assert_eq(model.bodies().map(b => b.title), [
    "Body1", "Body1 (Part:2)", "Body1 (Part:5)", "Body1 (Part:4)", "Body1 (Part:1)",
    "Body1 (Part:6)",
  ])
  assert_true(model.bodies().all(b => b.name == "Body1"))
  // Two occurrences of one name don't tell the places apart: their ids do.
  let model = @build.Model::open(parts("3", "10,11", first="Part:2"))
  assert_eq(model.bodies().map(b => b.title)[:3].to_owned(), [
    "Body1", "\"Body1\"@occ[10]", "Body1 (Part:5)",
  ])
  // Nor does a name with a slash.
  let model = @build.Model::open(parts("3", "10,11", first="a/b"))
  assert_eq(model.bodies()[2].title, "\"Body1\"@occ[11]")
}

///|
test "copies left out of a pattern keep their numbers" {
  // The rows of `rectangular_pattern_skips_occurrences`: seven holes, the third and sixth out.
  let plate = box(1, "0,0,0", "200 40 10", "new_body")
  let seed = cylinder(2, "10,20,-1", "2.5", "12", "cut")
  let row = (skip : String) => {
    @build.Model::open(
      design([
        plate,
        seed,
        "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[2],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"7\",\"spacing1\":\"30\",\"skip\":[\{skip}]}}",
      ]),
    )
  }
  let some = row("[[0,2,0]],[[0,5,0]]")
  made(some, 2)
  let sides = body(some, "Body1").shape.faces
    .map(n => n.name)
    .filter(n => n.has_prefix("F2:side"))
  sides.sort()
  assert_eq(sides, [
    "F2:side", "F2:side@F3.1", "F2:side@F3.3", "F2:side@F3.4", "F2:side@F3.6",
  ])
  assert_eq(row("[[0,9,0]]").features()[2].notes, [
    "1 saved exclusion is outside the current pattern.",
  ])
  // In a grid of 2 by 3 the copy in row 1, place 1 is the fourth; the others keep their names.
  let grid = @build.Model::open(
    design([
      box(1, "0,0,0", "1 1 1", "new_body"),
      "{\"id\":2,\"name\":\"Grid\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"10\",\"dir2\":[0,1,0],\"count2\":\"3\",\"spacing2\":\"5\",\"skip\":[[[0,1,1]]]}}",
    ]),
  )
  made(grid, 1)
  assert_eq(names(grid), [
    "Body1", "Body1 (2)", "Body1 (3)", "Body1 (4)", "Body1 (6)",
  ])
}

///|
test "a row spaced by its extent or by a list" {
  let xs = (row : String) => {
    let model = @build.Model::open(
      design([
        box(1, "0,0,0", "1 1 1", "new_body"),
        "{\"id\":2,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"5\",\"spacing1\":\"10\",\{row}}}",
      ]),
    )
    made(model, 1)
    corners(model).map(p => p.0.round().to_int().to_string()).join(" ")
  }
  assert_eq(
    xs("\"distance1\":\"spacing_extent\",\"extent1\":\"25\""),
    "0 10 20",
  )
  assert_eq(
    xs(
      "\"distance1\":\"spacing_extent\",\"extent1\":\"25\",\"copy_at_end1\":true",
    ),
    "0 10 20 25",
  )
  assert_eq(
    xs(
      "\"distance1\":\"spacing_extent\",\"extent1\":\"30\",\"copy_at_end1\":true,\"alignment\":\"center\"",
    ),
    "0 10 -10 15 -15",
  )
  assert_eq(
    xs("\"distance1\":\"count_list\",\"spacing_list1\":[\"10\",\"20\",\"30\"]"),
    "0 10 30 60 70",
  )
}

///|
test "copies joined to their body are one body" {
  let row = (more : String, spacing : String) => {
    "{\"id\":2,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"3\",\"spacing1\":\"\{spacing}\"}\{more}}"
  }
  let block = box(1, "0,0,0", "10 10 10", "new_body")
  let model = @build.Model::open(design([block, row(",\"join\":true", "8")]))
  all_made(model)
  assert_eq(names(model), ["Body1"])
  let joined = body(model, "Body1")
  near(volume(joined), 2600.0)
  assert_eq(counts(joined), (6, 12, 8))
  assert_true(joined.changed == [0, 1])
  let faces = joined.shape.faces.map(n => n.name)
  assert_true(faces.contains("F1:-x"))
  assert_true(faces.contains("F1:+x@F2.2"))
  // Copies that stay apart are bodies of their own, as in SolidCraft 0.70.0.
  let apart = @build.Model::open(design([block, row(",\"join\":true", "30")]))
  assert_eq(names(apart), ["Body1", "Body1 (2)", "Body1 (3)"])
  // Named by a template.
  let named = @build.Model::open(
    design([
      block,
      row(",\"body_name_template\":\"Leg {i}\",\"body_name_start\":4", "30"),
    ]),
  )
  all_made(named)
  assert_eq(names(named), ["Body1", "Leg 4", "Leg 5"])
  let legs = @build.Model::open(
    design([
      block,
      row(",\"body_name_template\":\"Leg {i}\"", "30").replace(
        old="\"features\":[],\"bodies\":[\"Body1\"]",
        new="\"features\":[1]",
      ),
    ]),
  )
  all_made(legs)
  assert_eq(names(legs), ["Body1", "Leg 1", "Leg 2"])
  let failing = @build.Model::open(
    design([block, row(",\"body_name_template\":\"Leg\"", "30")]),
  )
  assert_eq(
    reason(failing, 1),
    "body_name_template must contain {i} when creating more than one copy",
  )
}

///|
test "a mirror joins the copy to its body" {
  let mirror = "{\"id\":3,\"name\":\"Mirror\",\"type\":\"mirror\",\"features\":[],\"bodies\":[\"Body1\"],\"combine\":true,\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"}}"
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "10 10 10", "new_body"),
      cylinder(2, "5,5,0", "2", "10", "cut"),
      mirror,
    ]),
  )
  all_made(model)
  assert_eq(names(model), ["Body1"])
  let joined = body(model, "Body1")
  near(volume(joined), 2000.0 - 2.0 * 4.0 * PI * 10.0)
  let faces = joined.shape.faces.map(n => n.name)
  assert_true(faces.contains("F2:side:0") || faces.contains("F2:side"))
  assert_true(faces.any(n => n.has_suffix("@F3.1")))
}
