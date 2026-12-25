// Ported from `crates/engine/src/cmd/component_link_tree_tests.rs`.

///|
/// The designs of a folder.
priv struct Files(Map[String, Bytes])

///|
fn Files::read(self : Files, path : String) -> Bytes raise {
  guard self.0.get(path) is Some(bytes) else { fail("no \{path}") }
  bytes
}

///|
fn empty() -> @build.Model raise {
  opened("\"features\":[]")
}

///|
/// A part: one box with a corner at the origin, and a part number.
fn Files::part(
  self : Files,
  path : String,
  size : (Int32, Int32, Int32),
  body : String,
  number : String,
) -> Unit raise {
  let model = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"\{size.0}\",\"width\":\"\{size.1}\",\"height\":\"\{size.2}\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\",\"c\"],\"component\":0,\"body_names\":[\"\{body}\"]}],\"metadata\":{\"part_number\":\"\{number}\"}",
  )
  self.0[path] = model.save()
}

///|
fn Files::insert(
  self : Files,
  model : @build.Model,
  path : String,
  at~ : (Double, Double, Double) = (0.0, 0.0, 0.0),
  structure~ : Bool = false,
  flexible~ : Bool = false,
) -> @components.Inserted raise {
  @components.insert_design(
    model,
    @components.Active::design(),
    self.read(path),
    path~,
    place=@joints.Mat::from_columns([
      [1.0, 0.0, 0.0, 0.0],
      [0.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0],
      [at.0, at.1, at.2, 1.0],
    ]).unwrap(),
    structure=structure || flexible,
    flexible~,
  )
}

///|
/// `unit.sc`: a rail of its own, a linked plate, and a linked pin placed twice, the second turned a
/// quarter turn about Z through its corner at (30, 5).
fn Files::unit(self : Files) -> @build.Model raise {
  self.part("plate.sc", (40, 20, 5), "Plate", "PL-1")
  self.part("pin.sc", (4, 6, 10), "Pin", "PN-1")
  let model = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,22,0],\"length\":\"40\",\"width\":\"2\",\"height\":\"2\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\",\"c\"],\"component\":0,\"body_names\":[\"Rail\"]}],\"metadata\":{\"part_number\":\"UNIT-1\"}",
  )
  self.insert(model, "plate.sc", structure=true) |> ignore
  let pin = self.insert(model, "pin.sc", at=(5.0, 5.0, 5.0), structure=true)
  let second = @components.copy_occurrence(
    model,
    @components.Active::design(),
    pin.occurrence,
    by=(25.0, 0.0, 0.0),
  )
  @components.move_occurrence(model, second, {
    by: (0.0, 0.0, 0.0),
    axis: (0.0, 0.0, 1.0),
    angle: @math.PI / 2.0,
    origin: (30.0, 5.0, 0.0),
  })
  self.0["unit.sc"] = model.save()
  model
}

///|
/// The box around every body the design shows, in millimetres, sorted.
fn boxes(model : @build.Model) -> Array[Array[Double]] raise {
  let out = model
    .bodies()
    .map(b => {
      guard b.brep is Some(brep) else { fail("no shape for \{b.name}") }
      let lo = [1.0e9, 1.0e9, 1.0e9]
      let hi = [-1.0e9, -1.0e9, -1.0e9]
      for v in brep.vertices {
        for i, x in [v.point.x, v.point.y, v.point.z] {
          lo[i] = Double::min(lo[i], x)
          hi[i] = Double::max(hi[i], x)
        }
      }
      [..lo, ..hi].map(x => (x * 1000.0).round() / 1000.0 + 0.0)
    })
  in_order(out)
}

///|
fn in_order(boxes : Array[Array[Double]]) -> Array[Array[Double]] {
  let out = boxes.copy()
  out.sort_by((a, b) => {
    for i, x in a {
      if x != b[i] {
        return x.compare(b[i])
      }
    }
    0
  })
  out
}

///|
fn shifted(
  boxes : Array[Array[Double]],
  by : Array[Double],
) -> Array[Array[Double]] {
  in_order(boxes.map(b => b.mapi((i, x) => x + by[i % 3])))
}

///|
fn names(model : @build.Model) -> Array[String] {
  model.components().map(c => c.name)
}

///|
fn named(model : @build.Model, name : String) -> UInt64 raise {
  match model.components().filter(c => c.name == name) {
    [c] => c.id
    all => fail("\{all.length()} components named \{name}")
  }
}

///|
/// The placements of a component, in the design's order.
fn placed(
  model : @build.Model,
  component : UInt64,
) -> Array[Map[String, Json]] raise {
  guard model.design.root().get("occurrences") is Some(Array(all)) else {
    return []
  }
  all.filter_map(o => {
    if o is Object(o) &&
      o.get("component") is Some(Number(c, ..)) &&
      c.to_uint64() == component {
      Some(o)
    } else {
      None
    }
  })
}

///|
fn id_of(o : Map[String, Json]) -> UInt64 {
  if o.get("id") is Some(Number(id, ..)) {
    id.to_uint64()
  } else {
    0
  }
}

///|
/// The design without what `gone` picks from its lists, by their names.
fn without(
  model : @build.Model,
  gone : (String, Map[String, Json]) -> Bool,
) -> @build.Model raise {
  guard @json.parse(@utf8.decode(model.save())) is Object(root) else {
    fail("no design")
  }
  for list in ["features", "components", "occurrences"] {
    if root.get(list) is Some(Array(all)) {
      root[list] = Json::array(
        all.filter(o => !(o is Object(o) && gone(list, o))),
      )
    }
  }
  if root.get("links") is Some(Object(links)) {
    links.retain((id, _) => !gone("links", { "id": Json::string(id) }))
  }
  @build.Model::open(@utf8.encode(Json::object(root).stringify()))
}

///|
test "a linked assembly comes in as a subassembly" {
  let files = Files(Map([]))
  let source = files.unit()
  let unit = boxes(source)
  assert_eq(unit, [
    [0, 0, 0, 40, 20, 5],
    [0, 22, 0, 40, 24, 2],
    [5, 5, 5, 9, 11, 15],
    [24, 5, 5, 30, 9, 15],
  ])
  let model = empty()
  let made = files.insert(
    model,
    "unit.sc",
    at=(100.0, 0.0, 0.0),
    structure=true,
  )
  assert_eq(names(model), ["unit", "plate", "pin"])
  assert_eq(made.components, 2)
  assert_eq(made.joints, 0)
  assert_eq(placed(model, named(model, "plate")).length(), 1)
  assert_eq(placed(model, named(model, "pin")).length(), 2)
  assert_eq(boxes(model), shifted(unit, [100.0, 0.0, 0.0]))
  // Each body belongs to its part: the rail to the unit itself.
  let owner = (name : String) => {
    model
    .own_bodies()
    .iter()
    .find_first(b => b.name == name)
    .map(b => b.component)
  }
  assert_eq(owner("Rail"), Some(made.component))
  assert_eq(owner("Plate"), Some(named(model, "plate")))
  assert_eq(owner("Pin"), Some(named(model, "pin")))
  assert_eq(model.own_bodies().length(), 3)
  // It opens again as it is.
  assert_eq(boxes(@build.Model::open(model.save())), boxes(model))
}

///|
test "an update follows the parts an assembly gains, moves, renames and loses" {
  let files = Files(Map([]))
  let mut source = files.unit()
  let model = empty()
  let top = files.insert(model, "unit.sc", structure=true).component
  let (plate, pin) = (named(model, "plate"), named(model, "pin"))
  let pins = placed(model, pin).map(id_of)
  let update = (source : @build.Model) => {
    files.0["unit.sc"] = source.save()
    @components.update_link(model, top, files.read("unit.sc"))
  }
  assert_false(update(source).changed)
  // A third pin: the parts it had are the same components and placements here.
  let theirs = named(source, "pin")
  let first = id_of(placed(source, theirs)[0])
  let active = @components.Active::design()
  let third = @components.copy_occurrence(
    source,
    active,
    first,
    by=(10.0, 0.0, 0.0),
  )
  assert_true(update(source).changed)
  assert_eq(boxes(model), boxes(source))
  assert_eq((named(model, "plate"), named(model, "pin")), (plate, pin))
  assert_eq(placed(model, pin).map(id_of)[:2].to_owned(), pins)
  assert_false(update(source).changed)
  // The second goes, the third moves, the plate is thicker and the pin has another name.
  files.part("plate.sc", (40, 20, 8), "Plate", "PL-1")
  @components.update_link(
    source,
    named(source, "plate"),
    files.read("plate.sc"),
  )
  |> ignore
  let second = id_of(placed(source, theirs)[1])
  source = without(source, (list, o) => {
    list == "occurrences" && id_of(o) == second
  })
  @components.move_occurrence(source, third, {
    by: (0.0, 0.0, 20.0),
    axis: (0.0, 0.0, 1.0),
    angle: 0.0,
    origin: (0.0, 0.0, 0.0),
  })
  @components.rename(source, theirs, "dowel")
  assert_true(update(source).changed)
  assert_eq(boxes(model), boxes(source))
  assert_eq(named(model, "dowel"), pin)
  let now = placed(model, pin)
  assert_eq(now.length(), 2)
  assert_eq(id_of(now[0]), pins[0])
  assert_false(now.any(o => id_of(o) == pins[1]))
  for o in now {
    guard o.get("name") is Some(String(name)) else { fail("no name") }
    assert_true(name.has_prefix("dowel:"))
  }
  // It loses the pin altogether: its component goes here too.
  source = without(source, (list, o) => {
    match list {
      "components" => id_of(o) == theirs
      "links" => o.get("id") == Some(Json::string(theirs.to_string()))
      _ => o.get("component") is Some(Number(c, ..)) && c.to_uint64() == theirs
    }
  })
  update(source) |> ignore
  assert_eq(names(model), ["unit", "plate"])
  assert_eq(boxes(model), boxes(source))
}

///|
test "a link keeps the assembly in one component unless asked" {
  let files = Files(Map([]))
  let source = files.unit()
  let model = empty()
  let made = files.insert(model, "unit.sc")
  let top = made.component
  assert_eq(model.components().length(), 1)
  assert_eq(made.bodies.length(), 4)
  assert_eq(boxes(model), boxes(source))
  let pin = id_of(placed(source, named(source, "pin"))[0])
  @components.copy_occurrence(
    source,
    @components.Active::design(),
    pin,
    by=(10.0, 0.0, 0.0),
  )
  |> ignore
  files.0["unit.sc"] = source.save()
  assert_true(
    @components.update_link(model, top, files.read("unit.sc")).changed,
  )
  assert_eq(model.components().length(), 1)
  assert_eq(boxes(model), boxes(source))
  // Kept as a subassembly, and back.
  let read = (path : String) => files.read(path)
  @components.set_link_mode(model, top, read, structure=true) |> ignore
  assert_eq(names(model), ["unit", "plate", "pin"])
  assert_eq(boxes(model), boxes(source))
  assert_eq(model.own_bodies().length(), 3)
  @components.set_link_mode(model, top, read, structure=false) |> ignore
  assert_eq(model.components().length(), 1)
  assert_eq(boxes(model), boxes(source))
  assert_eq(model.own_bodies().length(), 5)
  let root = model.design.root()
  assert_false(
    root.contains("body_components") || root.contains("body_offsets"),
  )
}

///|
test "a part becomes a subassembly when its design gets components" {
  let files = Files(Map([]))
  files.part("bracket.sc", (40, 20, 5), "Bracket", "BR-1")
  files.part("pin.sc", (4, 6, 10), "Pin", "PN-1")
  let model = empty()
  let made = files.insert(model, "bracket.sc", structure=true)
  assert_eq((model.components().length(), made.components), (1, 0))
  let source = @build.Model::open(files.read("bracket.sc"))
  files.insert(source, "pin.sc", at=(5.0, 5.0, 5.0), structure=true) |> ignore
  files.0["bracket.sc"] = source.save()
  @components.update_link(model, made.component, files.read("bracket.sc"))
  |> ignore
  assert_eq(names(model), ["bracket", "pin"])
  assert_eq(boxes(model), boxes(source))
}

///|
/// `hinge.sc`: a base and an arm that turns about Z at (0, 10) between -90 and 90 degrees.
fn Files::hinge(self : Files) -> @build.Model raise {
  self.part("base.sc", (40, 20, 5), "Base", "BS-1")
  self.part("arm.sc", (30, 4, 4), "Arm", "AR-1")
  let model = empty()
  let base = self.insert(model, "base.sc", structure=true).occurrence
  let arm = self.insert(model, "arm.sc", at=(0.0, 8.0, 5.0), structure=true).occurrence
  let side = (occurrence : UInt64, origin : Array[Double], z : Double) => {
    let origin : Json = {
      "occurrence": @json.to_json(occurrence.to_double()),
      "snap": {
        "type": "frame",
        "origin": @json.to_json(origin),
        "z": [0, 0, @json.to_json(z)],
        "x": [1, 0, 0],
      },
    }
    @joints.Origin::read(origin)
  }
  model.create_joint({
    ..@joints.NewJoint::new(
      Revolute,
      side(base, [0.0, 10.0, 7.0], 1.0),
      side(arm, [0.0, 2.0, 2.0], 1.0),
    ),
    name: Some("Hinge"),
    limits: [Some(("-90", "90"))],
  })
  |> ignore
  self.0["hinge.sc"] = model.save()
  model
}

///|
fn joint_ids(model : @build.Model) -> Array[(UInt64, String)] raise {
  model.joints().joints.map(j => (j.id, j.name))
}

///|
fn drive(model : @build.Model, joint : UInt64, to : String) -> Unit raise {
  model.drive_joint(joint, Values([to])) |> ignore
}

///|
fn together(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] {
  in_order([..a, ..b])
}

///|
test "each occurrence of a subassembly is rigid or flexible and has its own pose" {
  let files = Files(Map([]))
  let read = (path : String) => files.read(path)
  let source = files.hinge()
  let saved = boxes(source)
  assert_eq(saved, [[0, 0, 0, 40, 20, 5], [0, 8, 5, 30, 12, 9]])
  let model = empty()
  let made = files.insert(
    model,
    "hinge.sc",
    at=(0.0, 0.0, 50.0),
    structure=true,
  )
  let (top, first) = (made.component, made.occurrence)
  assert_true(joint_ids(model).is_empty())
  // Flexible: the hinge is a joint here, on this occurrence's own copy of the design's parts.
  let mode = @components.set_link_mode(model, top, read, flexible=true)
  assert_eq((mode.flexible, mode.joints), ([first], 1))
  let (base, arm) = (
    id_of(placed(model, named(model, "base"))[0]),
    id_of(placed(model, named(model, "arm"))[0]),
  )
  let hinge = model.joints().joints[0]
  assert_eq(hinge.name, "Hinge")
  assert_eq((hinge.a.occurrence, hinge.a.inside), (first, [base]))
  assert_eq((hinge.b.occurrence, hinge.b.inside), (first, [arm]))
  assert_eq(boxes(model), shifted(saved, [0.0, 0.0, 50.0]))
  // Driven here, it takes the pose the design takes when driven itself.
  drive(model, hinge.id, "90")
  let driven = @build.Model::open(read("hinge.sc"))
  drive(driven, driven.joints().joints[0].id, "90")
  let up = boxes(driven)
  assert_eq(up, [[-2, 10, 5, 2, 40, 9], [0, 0, 0, 40, 20, 5]])
  let up = shifted(up, [0.0, 0.0, 50.0])
  assert_eq(boxes(model), up)
  drive(model, hinge.id, "120")
  assert_eq(boxes(model), up)
  // Another occurrence is rigid, until it is made flexible: then it has the joint for itself.
  let second = @components.copy_occurrence(
    model,
    @components.Active::design(),
    first,
    by=(0.0, 100.0, 0.0),
  )
  let mode = @components.set_link_mode(
    model,
    top,
    read,
    occurrence=second,
    flexible=true,
  )
  assert_eq(mode.flexible, [first, second])
  let other = joint_ids(model)[1]
  assert_eq(joint_ids(model)[0], (hinge.id, "Hinge"))
  assert_eq(other.1, "hinge:2: Hinge")
  let at_second = shifted(saved, [0.0, 100.0, 50.0])
  assert_eq(boxes(model), together(up, at_second))
  @components.ground(model, second, true)
  drive(model, other.0, "-90")
  let down = shifted([[-2, -20, 5, 2, 10, 9], [0, 0, 0, 40, 20, 5]], [
    0.0, 100.0, 50.0,
  ])
  assert_eq(boxes(model), together(up, down))
  // The design's change comes in (wider limits), and each keeps its joint and its pose.
  source.limit_joint(source.joints().joints[0].id, 0, Some(("-120", "120")))
  |> ignore
  files.0["hinge.sc"] = source.save()
  assert_true(
    @components.update_link(model, top, files.read("hinge.sc")).changed,
  )
  assert_eq(boxes(model), together(up, down))
  assert_eq(joint_ids(model), [(hinge.id, "Hinge"), other])
  drive(model, hinge.id, "110")
  assert_true(
    (model.joints().joints[0].values[0] * 180.0 / @math.PI - 110.0).abs() <
    1.0e-6,
  )
  drive(model, hinge.id, "90")
  assert_eq(boxes(@build.Model::open(model.save())), together(up, down))
  // Made rigid again it shows the design as saved; the other keeps its pose.
  let no_file = (path : String) => files.read("no \{path}")
  let mode = @components.set_link_mode(
    model,
    top,
    no_file,
    occurrence=first,
    flexible=false,
  )
  assert_eq(mode.flexible, [second])
  assert_eq(boxes(model), together(shifted(saved, [0.0, 0.0, 50.0]), down))
  let mode = @components.set_link_mode(model, top, no_file, flexible=false)
  assert_eq((mode.flexible, mode.joints), ([], 0))
  assert_true(joint_ids(model).is_empty())
  assert_false(model.design.root().contains("assembly"))
  assert_eq(boxes(model), together(shifted(saved, [0.0, 0.0, 50.0]), at_second))
}

///|
test "an update takes back the pose of what the design no longer moves" {
  let files = Files(Map([]))
  let source = files.hinge()
  let saved = boxes(source)
  let model = empty()
  let made = files.insert(model, "hinge.sc", flexible=true)
  assert_eq(made.joints, 1)
  drive(model, joint_ids(model)[0].0, "90")
  assert_true(boxes(model) != saved)
  source.delete_joints([source.joints().joints[0].id]) |> ignore
  files.0["hinge.sc"] = source.save()
  @components.update_link(model, made.component, files.read("hinge.sc"))
  |> ignore
  assert_true(joint_ids(model).is_empty())
  assert_eq(boxes(model), saved)
}

///|
/// A box `Block` in a component `Base` of its own, and the unit linked at x = 100.
fn Files::with_base(self : Files) -> (@build.Model, @components.Inserted) raise {
  let model = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[-50,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\",\"c\"],\"component\":20,\"body_names\":[\"Block\"]}],\"components\":[{\"id\":20,\"name\":\"Base\",\"parent\":0}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Base:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":true}]",
  )
  let made = self.insert(model, "unit.sc", at=(100.0, 0.0, 0.0), structure=true)
  (model, made)
}

///|
test "an update keeps the joint of a part its design moves into another component" {
  let files = Files(Map([]))
  let source = files.unit()
  let unit = boxes(source)
  let (model, made) = files.with_base()
  let top = made.component
  let pin = named(model, "pin")
  let pins = placed(model, pin).map(id_of)
  // Both at the world's origin.
  let origin = (occurrence : UInt64, point : Array[Double]) => {
    @joints.Origin::read({
      "occurrence": @json.to_json(occurrence.to_double()),
      "snap": { "type": "point", "point": @json.to_json(point), "z": [0, 0, 1] },
    })
  }
  model.create_joint({
    ..@joints.NewJoint::new(
      Slider,
      origin(21, [0.0, 0.0, 0.0]),
      origin(pins[0], [-105.0, -5.0, -5.0]),
    ),
    name: Some("Lift"),
    flip: true,
  })
  |> ignore
  let with_block = (unit : Array[Array[Double]]) => {
    together(unit, [[-50, 0, 0, -40, 10, 10]])
  }
  assert_eq(boxes(model), with_block(shifted(unit, [100.0, 0.0, 0.0])))
  let active = @components.Active::design()
  let (_, cell) = @components.create(source, active, name="Cell")
  let first = id_of(placed(source, named(source, "pin"))[0])
  let cell_there = named(source, "Cell")
  ignore(cell)
  @components.reparent(source, active, first, cell_there) |> ignore
  files.0["unit.sc"] = source.save()
  assert_eq(boxes(source), unit)
  let updated = @components.update_link(model, top, files.read("unit.sc"))
  assert_true(updated.changed)
  assert_false(updated.said.any(said => said.contains("Lift")))
  let cell_here = placed(model, named(model, "Cell"))
  assert_eq(cell_here.length(), 1)
  assert_eq(placed(model, pin).map(id_of), pins)
  let lift = model.joints().joints[0]
  assert_eq(
    (lift.b.occurrence, lift.b.inside),
    (made.occurrence, [id_of(cell_here[0]), pins[0]]),
  )
  assert_eq(boxes(model), with_block(shifted(unit, [100.0, 0.0, 0.0])))
  drive(model, lift.id, "10")
  assert_eq(boxes(model), with_block(shifted(unit, [100.0, 0.0, 10.0])))
}

///|
test "a joint stays where it is when its link starts to keep components" {
  let files = Files(Map([]))
  files.unit() |> ignore
  let (model, made) = files.with_base()
  let read = (path : String) => files.read(path)
  @components.set_link_mode(model, made.component, read, structure=false)
  |> ignore
  let side = (occurrence : UInt64, point : Array[Double]) => {
    @joints.Origin::read({
      "occurrence": @json.to_json(occurrence.to_double()),
      "snap": { "type": "point", "point": @json.to_json(point), "z": [0, 0, 1] },
    })
  }
  model.create_joint({
    ..@joints.NewJoint::new(
      Slider,
      side(21, [-45.0, 5.0, 10.0]),
      side(made.occurrence, [20.0, 10.0, 5.0]),
    ),
    name: Some("Lift"),
    flip: true,
  })
  |> ignore
  let before = boxes(model)
  assert_eq(before.length(), 5)
  let kept = @components.set_link_mode(
    model,
    made.component,
    read,
    structure=true,
  )
  assert_eq(kept.components, 2)
  assert_eq(boxes(model), before)
  let block = [[-50.0, 0.0, 0.0, -40.0, 10.0, 10.0]]
  let unit = (all : Array[Array[Double]]) => all.filter(b => b != block[0])
  let from = unit(before)
  drive(model, joint_ids(model)[0].0, "10")
  let moved = unit(boxes(model))
  let rise = moved[0][2] - from[0][2]
  assert_eq(rise.abs(), 10)
  assert_eq(moved, shifted(from, [0.0, 0.0, rise]))
}

///|
test "a part renamed in its design keeps a placement name of its own" {
  let files = Files(Map([]))
  let source = files.unit()
  let model = empty()
  let top = files.insert(model, "unit.sc", structure=true).component
  let pin = named(model, "pin")
  let (_, own) = @components.create(
    model,
    @components.Active::design(),
    name="dowel",
  )
  @components.rename(source, named(source, "pin"), "dowel")
  files.0["unit.sc"] = source.save()
  @components.update_link(model, top, files.read("unit.sc")) |> ignore
  let name_of = (o : Map[String, Json]) => {
    guard o.get("name") is Some(String(name)) else { "" }
    name
  }
  guard model.design.root().get("occurrences") is Some(Array(all)) else {
    fail("no occurrences")
  }
  let names = all.filter_map(o => {
    if o is Object(o) {
      Some((id_of(o), name_of(o)))
    } else {
      None
    }
  })
  assert_eq(Set::from_iter(names.iter().map(n => n.1)).length(), names.length())
  assert_true(names.contains((own, "dowel:1")))
  let renamed = placed(model, pin).map(name_of)
  assert_eq(renamed.length(), 2)
  assert_true(renamed.all(n => n.has_prefix("dowel:") && n != "dowel:1"))
}

///|
test "what an update changes in a part's own notes" {
  let files = Files(Map([]))
  files.part("plate.sc", (40, 20, 5), "Plate", "PL-1")
  let model = empty()
  let top = files.insert(model, "plate.sc").component
  let number = () => {
    guard model.components().iter().find_first(c => c.id == top) is Some(_) &&
      model.design.root().get("components") is Some(Array([Object(c), ..])) &&
      c.get("metadata") is Some(Object(notes)) else {
      return None
    }
    notes.get("part_number")
  }
  assert_eq(number(), Some("PL-1"))
  // The design's own change comes in.
  files.part("plate.sc", (40, 20, 5), "Plate", "PL-2")
  @components.update_link(model, top, files.read("plate.sc")) |> ignore
  assert_eq(number(), Some("PL-2"))
  // What was written here stays.
  @components.set_properties(model, @components.Active::design(), top, {
    "part_number": "MINE",
  })
  |> ignore
  files.part("plate.sc", (40, 20, 6), "Plate", "PL-3")
  assert_true(
    @components.update_link(model, top, files.read("plate.sc")).changed,
  )
  assert_eq(number(), Some("MINE"))
  assert_eq(boxes(model), [[0, 0, 0, 40, 20, 6]])
}

///|
test "what a link refuses" {
  let files = Files(Map([]))
  let model = empty()
  let why = (f : () -> Unit raise) => {
    try {
      f()
      "done"
    } catch {
      @timeline.Refused(why) => why
      e => e.to_string()
    }
  }
  files.0["none.sc"] = b"{}"
  assert_true(
    why(() => files.insert(model, "none.sc") |> ignore).contains("none"),
  )
  assert_eq(model.components().length(), 0)
  files.part("plate.sc", (40, 20, 5), "Plate", "PL-1")
  let made = files.insert(model, "plate.sc")
  let read = (path : String) => files.read(path)
  let mode = (flexible : Bool) => {
    why(() => {
      @components.set_link_mode(
        model,
        made.component,
        read,
        occurrence=made.occurrence,
        flexible~,
      )
      |> ignore
    })
  }
  assert_eq(
    mode(true),
    "`flexible` needs the design's components (`structure: true`)",
  )
  assert_eq(
    mode(false),
    "`occurrence` is for a link that keeps its design's components (`structure`): this one keeps the design in one component",
  )
}

///|
test "a rounded part is linked where it is placed" {
  // A cylinder with a rounded rim, turned and moved in its design.
  let source = opened(
    "\"features\":[{\"id\":4,\"name\":\"Cylinder4\",\"type\":\"cylinder\",\"base\":[0,5,-2],\"axis\":[1,0,0],\"radius\":\"9\",\"height\":\"49\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\"],\"component\":3,\"body_names\":[\"Body1\"]},{\"id\":5,\"name\":\"Fillet5\",\"type\":\"fillet\",\"param_names\":[\"c\"],\"component\":3,\"edge_names\":[\"F4:top|F4:side\"],\"edges\":[[49,5,7]],\"radius\":\"1\",\"turn\":\"auto\",\"overflow\":\"keep_edges\"}]," +
    "\"components\":[{\"id\":3,\"name\":\"Pin\",\"parent\":0}],\"occurrences\":[{\"id\":6,\"component\":3,\"parent\":0,\"name\":\"Pin:1\",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[100,20,3,1]],\"grounded\":false}]",
  )
  let files = Files(Map([]))
  files.0["pin.sc"] = source.save()
  let model = empty()
  files.insert(model, "pin.sc") |> ignore
  assert_eq(boxes(model), boxes(source))
  let round = (model : @build.Model) => {
    guard model.bodies()[0].brep is Some(brep) else { fail("no shape") }
    let found = []
    for f in brep.faces {
      if f.surface is Blend(definition=Object({ "exact_round": Object(d), .. })) &&
        d.get("inputs") is Some(Object({ "centre": centre, .. })) {
        found.push(centre.stringify())
      }
    }
    found
  }
  assert_eq(round(model).length(), 1)
  assert_eq(round(model), round(@build.Model::open(model.save())))
}

///|
test "a design that is linked already is placed once more" {
  let files = Files(Map([]))
  let source = files.hinge()
  let saved = boxes(source)
  let model = empty()
  let again = (at : Double, structure : Bool?, flexible : Bool) => {
    @components.insert_design(
      model,
      @components.Active::design(),
      files.read("hinge.sc"),
      path="hinge.sc",
      place=@joints.Mat::from_columns([
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, at, 1.0],
      ]).unwrap(),
      structure?,
      flexible~,
      reuse=true,
    )
  }
  let first = again(0.0, Some(true), false)
  let second = again(100.0, None, false)
  assert_eq(second.component, first.component)
  assert_eq(second.said, [])
  assert_eq(again(200.0, Some(false), false).said, [
    "the design is linked with its components kept already, and this occurrence is one more of that link: `structure: false` (in one component) is not applied (component.link_mode changes a link)",
  ])
  let last = again(300.0, None, true)
  assert_eq(last.joints, 1)
  assert_eq(model.components().length(), 3)
  let hinge = model.joints().joints[0]
  assert_eq(hinge.a.occurrence, last.occurrence)
  @components.ground(model, last.occurrence, true)
  drive(model, hinge.id, "90")
  let rigid = together(
    together(saved, shifted(saved, [0.0, 0.0, 100.0])),
    shifted(saved, [0.0, 0.0, 200.0]),
  )
  assert_eq(
    boxes(model),
    together(rigid, [[-2, 10, 305, 2, 40, 309], [0, 0, 300, 40, 20, 305]]),
  )
  // A changed design is not read for one placement alone.
  source.limit_joint(source.joints().joints[0].id, 0, None) |> ignore
  files.0["hinge.sc"] = source.save()
  let why = try {
    again(400.0, None, true) |> ignore
    ""
  } catch {
    @timeline.Refused(why) => why
    _ => "?"
  }
  assert_eq(
    why, "the linked design has changed since this design last read it: Update Links (component.update_links) first, then insert the flexible occurrence",
  )
  assert_eq(boxes(model).length(), 8)
}
