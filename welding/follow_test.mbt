// Welds found again on their parts by the names of their picks. Ported from
// `crates/doc/src/weld_follow_tests.rs`: separate parts made by features, changed, and the weld
// saved in between.

///|
fn boxed(
  id : Int32,
  corner : (Double, Double, Double),
  size : (Double, Double, Double),
) -> Map[String, Json] {
  {
    "id": id,
    "name": "Box\{id}",
    "type": "box",
    "suppressed": false,
    "corner": [corner.0, corner.1, corner.2],
    "length": size.0.to_string(),
    "width": size.1.to_string(),
    "height": size.2.to_string(),
    "body_names": ["P\{id}"],
  }
}

///|
/// A plate from x = -30, `plate` long, and a web standing on it with its left face at `web`.
fn tee(web : Double, plate : Double) -> Array[Map[String, Json]] {
  [
    boxed(1, (-30.0, -20.0, 0.0), (plate, 40.0, 8.0)),
    boxed(2, (web, -20.0, 8.0), (8.0, 40.0, 32.0)),
  ]
}

///|
fn features(all : Array[Map[String, Json]]) -> Json {
  Json::array(all.map(f => Json::object(f)))
}

///|
/// The features with a cut from P1 after them.
fn with_cut(
  all : Array[Map[String, Json]],
  corner : (Double, Double, Double),
  size : (Double, Double, Double),
) -> Array[Map[String, Json]] {
  let cut = boxed(3, corner, size)
  cut["operation"] = "cut"
  cut["participants"] = ["P1"]
  cut["body_names"] = []
  [..all, cut]
}

///|
fn index_of(
  model : @build.Model,
  part : String,
  normal : (Double, Double, Double),
  at : Double,
) -> Int32 raise {
  let n = @values.vec3(normal.0, normal.1, normal.2)
  for body in model.bodies() {
    guard body.title == part && body.brep is Some(brep) else { continue }
    for i, face in brep.faces {
      let own = @beads.Part::new(part, brep)
      ignore(face)
      let here = own.middle(i)
      let level = here.x * n.x + here.y * n.y + here.z * n.z
      if (level - at).abs() < 1.0e-6 {
        return i
      }
    }
  }
  fail("no face of \{part}")
}

///|
/// A 5 mm fillet left of the web, laid; the picks' names dropped where `named` is false.
fn fillet_on_tee(web : Double, plate : Double) -> @build.Model raise {
  let model = model_of({ "features": features(tee(web, plate)) })
  let up = index_of(model, "P2", (1.0, 0.0, 0.0), web)
  let top = index_of(model, "P1", (0.0, 0.0, 1.0), 8.0)
  let asked : Map[String, Json] = {
    "weld_type": "fillet",
    "size": { "z": 5 },
    "face": "flat",
    "picks": {
      "line": [
        { "body": "P2", "index": up, "face": [web, 0, 20] },
        { "body": "P1", "index": top, "face": [-15, 0, 8] },
      ],
    },
  }
  let laid = @welding.create_weld(model, asked)
  assert_eq(laid.beads.length(), 1)
  assert_eq(laid.number, 1)
  model
}

///|
/// The welds saved in `from`, on other parts.
fn onto(
  from : @build.Model,
  parts : Array[Map[String, Json]],
  marker? : Int32,
) -> @build.Model raise {
  guard saved(from, "welds") is Some(welds) else { fail("no welds") }
  let root : Map[String, Json] = { "features": features(parts), "welds": welds }
  if marker is Some(marker) {
    root["marker"] = Json::number(marker.to_double())
  }
  model_of(Json::object(root))
}

///|
fn stand(model : @build.Model) -> @welding.Stand raise {
  guard @welding.weld_status(model) is [one] else { fail("not one weld") }
  one
}

///|
fn told(model : @build.Model) -> String raise {
  let one = stand(model)
  assert_eq(one.beads.is_empty(), !(one.status is Built))
  let (status, why) = one.status.told()
  match why {
    Some(why) => "\{status}: \{why}"
    None => status
  }
}

///|
fn volume(bead : @brep.Brep) -> Double raise {
  @boolean.measure(bead).0
}

///|
fn line_of(model : @build.Model) -> Array[@weld.Pick] raise {
  @welding.welds(model)[0].settings.picks["line"]
}

///|
/// The picks where they are now.
fn followed(model : @build.Model) -> Array[@weld.Pick]? raise {
  @welding.followed_settings(model, @welding.welds(model)[0].id).map(s => {
    s.picks["line"]
  })
}

///|
test "a fillet follows its named faces when its parts change" {
  let before = fillet_on_tee(-4.0, 60.0)
  let names = line_of(before).map(p => p.name.unwrap())
  assert_true(names[0].has_prefix("F2:") && names[1].has_prefix("F1:"))
  // the web 10 mm along the plate, which grows 20 mm
  let after = onto(before, tee(6.0, 80.0))
  let one = stand(after)
  assert_true(one.status is Built)
  let fresh = stand(fillet_on_tee(6.0, 80.0))
  assert_eq(one.beads.length(), fresh.beads.length())
  for i, bead in one.beads {
    assert_true((volume(bead) - volume(fresh.beads[i])).abs() < 1.0e-9)
  }
  guard followed(after) is Some([web, plate]) else { fail("not two picks") }
  assert_true((web.face.unwrap().x - 6.0).abs() < 1.0e-6)
  assert_eq(plate.face, Some(@values.vec3(-15.0, 0.0, 8.0)))
  // the design keeps them as they were picked
  assert_eq(line_of(after), line_of(before))
}

///|
test "a weld whose face or part is gone is lost" {
  let before = fillet_on_tee(-4.0, 60.0)
  let cut = onto(
    before,
    with_cut(tee(-4.0, 60.0), (-31.0, -21.0, 6.0), (62.0, 42.0, 4.0)),
  )
  inspect(
    told(cut),
    content=(
      #|lost: face `F1:+z` of part `P1` is gone
    ),
  )
  assert_true(followed(cut) is None)
  let alone = onto(before, tee(-4.0, 60.0)[:1].to_owned())
  inspect(
    told(alone),
    content=(
      #|lost: part `P2` is gone
    ),
  )
}

///|
test "a fillet follows its parts moved and turned by a feature" {
  let before = fillet_on_tee(-4.0, 60.0)
  let moved : Map[String, Json] = {
    "id": 3,
    "name": "Move",
    "type": "move",
    "suppressed": false,
    "bodies": ["P1", "P2"],
    "translate": ["10", "-20", "5"],
    "rotate_axis": [0, 0.6, 0.8],
    "angle": "37",
  }
  let after = onto(before, [..tee(-4.0, 60.0), moved])
  let (here, there) = (stand(before), stand(after))
  assert_true(there.status is Built)
  guard (here.beads, there.beads) is ([a], [b]) else { fail("not one bead") }
  assert_true((volume(a) - volume(b)).abs() < 1.0e-6 * volume(a))
}

///|
test "a fillet whose web is moved off its plate is not built" {
  let before = fillet_on_tee(-4.0, 60.0)
  let lifted : Map[String, Json] = {
    "id": 3,
    "name": "Move",
    "type": "move",
    "suppressed": false,
    "bodies": ["P2"],
    "translate": ["0", "0", "10"],
  }
  assert_false(stand(onto(before, [..tee(-4.0, 60.0), lifted])).status is Built)
}

///|
test "a weld whose face is split offers the pieces" {
  let before = fillet_on_tee(-4.0, 60.0)
  let after = onto(
    before,
    with_cut(tee(-4.0, 60.0), (15.0, -21.0, 4.0), (4.0, 42.0, 6.0)),
  )
  guard stand(after).status is Ambiguous(why~, part~, faces~) else {
    fail(told(after))
  }
  assert_eq(part, "P1")
  assert_eq(faces.length(), 2)
  inspect(
    why,
    content=(
      #|face `F1:+z` of part `P1` is split into 2 pieces
    ),
  )
}

///|
test "a weld on a suppressed or rolled back part is suppressed and comes back with it" {
  let before = fillet_on_tee(-4.0, 60.0)
  let off = tee(-4.0, 60.0)
  off[1]["suppressed"] = true
  inspect(
    told(onto(before, off)),
    content=(
      #|suppressed: part `P2` is made by `Box2`, which is suppressed
    ),
  )
  inspect(
    told(onto(before, tee(-4.0, 60.0), marker=1)),
    content=(
      #|suppressed: part `P2` is made by `Box2`, which is rolled back
    ),
  )
  inspect(told(onto(before, tee(-4.0, 60.0))), content="built")
}

///|
/// The saved weld with the plate's pick changed.
fn with_plate_pick(
  from : @build.Model,
  change : (Map[String, Json]) -> Unit,
) -> @build.Model raise {
  guard saved(from, "welds")
    is Some([Object({ "settings": Object(settings), .. } as weld)]) &&
    settings.get("picks") is Some({ "line": [web, Object(plate)], .. }) else {
    fail("not such a weld")
  }
  let plate = plate.copy()
  change(plate)
  let settings = settings.copy()
  settings["picks"] = { "line": [web, Json::object(plate)] }
  let weld = weld.copy()
  weld["settings"] = Json::object(settings)
  model_of({
    "features": features(tee(-4.0, 60.0)),
    "welds": [Json::object(weld)],
  })
}

///|
test "a pick saved without a name is lost where its index is not under its point" {
  let before = fillet_on_tee(-4.0, 60.0)
  let past = with_plate_pick(before, p => {
    p.remove("name")
    p["index"] = 999
  })
  inspect(
    told(past),
    content=(
      #|lost: face 999 of part `P1` is gone
    ),
  )
  let under = index_of(before, "P1", (0.0, 0.0, 1.0), 0.0)
  let other = with_plate_pick(before, p => {
    p.remove("name")
    p["index"] = Json::number(under.to_double())
  })
  assert_eq(
    told(other),
    "lost: face \{under} of part `P1` is not where it was picked",
  )
  // the right index is enough
  let unnamed = with_plate_pick(before, p => p.remove("name"))
  inspect(told(unnamed), content="built")
}

///|
test "a weld lost on a part that is gone before its suppressed one is lost" {
  let before = fillet_on_tee(-4.0, 60.0)
  let gone = with_plate_pick(before, p => p["body"] = "Gone")
  inspect(
    told(gone),
    content=(
      #|lost: part `Gone` is gone
    ),
  )
}

///|
test "a fillet that no longer fits names the size that does" {
  let before = fillet_on_tee(-4.0, 60.0)
  // the web 3 mm in from the plate's end
  let after = stand(onto(before, tee(-27.0, 60.0)))
  guard after.status is NoLongerFits(size~, fits~, ..) else {
    fail(after.status.told().0)
  }
  assert_eq(size, "z")
  assert_eq(fits, 2.9)
}

///|
test "a weld laid is refused twice in one place, and replaced with its number kept" {
  let model = fillet_on_tee(-4.0, 60.0)
  let settings = @welding.welds(model)[0].settings
  let asked : Map[String, Json] = {
    "weld_type": "fillet",
    "size": { "z": 4 },
    "face": "flat",
    "picks": {
      "line": Json::array(
        settings.picks["line"].map(p => {
          let v = p.face.unwrap()
          {
            "body": Json::string(p.body.unwrap()),
            "index": Json::number(p.index.unwrap().to_double()),
            "face": [v.x, v.y, v.z],
          }
        }),
      ),
    },
  }
  inspect(
    refusal(() => @welding.create_weld(model, asked) |> ignore),
    content=(
      #|weld W1 is already here, on the same side: edit it instead
    ),
  )
  asked["replace"] = 99
  inspect(
    refusal(() => @welding.create_weld(model, asked) |> ignore),
    content=(
      #|the weld to replace does not exist
    ),
  )
  let id = @welding.welds(model)[0].id
  asked["replace"] = Json::number(id.to_double())
  let laid = @welding.create_weld(model, asked)
  assert_eq((laid.id, laid.number), (id, 1))
  assert_eq(@welding.welds(model).length(), 1)
  assert_true((volume(laid.beads[0]) - 320.0).abs() < 1.0e-9)
}

///|
/// The original's test (`crates/engine/src/tests.rs`); the look of the process isn't drawn here.
test "a weld converted to a body lays no bead of its own until that body is gone" {
  let plate = boxed(1, (-50.0, -30.0, -8.0), (100.0, 60.0, 8.0))
  plate["body_names"] = ["Plate"]
  let stem = boxed(2, (-50.0, -4.0, 0.0), (100.0, 8.0, 40.0))
  stem["body_names"] = ["Stem"]
  let model = model_of({ "features": features([plate, stem]) })
  let top = index_of(model, "Plate", (0.0, 0.0, 1.0), 0.0)
  let fillet = (side : Double, more : Map[String, Json]) => {
    let asked : Map[String, Json] = {
      "weld_type": "fillet",
      "picks": {
        "line": [
          { "body": "Plate", "index": top, "face": [0, 20.0 * side, 0] },
          {
            "body": "Stem",
            "index": index_of(model, "Stem", (0.0, 1.0, 0.0), 4.0 * side),
            "face": [0, 4.0 * side, 20],
          },
        ],
      },
    }
    for key, value in more {
      asked[key] = value
    }
    @welding.create_weld(model, asked).id
  }
  let id = fillet(-1.0, {
    "process": "135",
    "size": { "a": 4 },
    "bead_colour": [200, 30, 30],
  })
  let other = fillet(1.0, {})
  ignore(@welding.suppress_welds(model, [other], true))
  let bead = () => @welding.weld_status(model, id~)[0]
  let own = volume(bead().beads[0])
  let (made, skipped) = @welding.beads_to_bodies(model, [])
  debug_inspect(
    skipped,
    content="[{ id: \{other}, name: \"W2\", why: \"it is suppressed\" }]",
  )
  assert_eq(made.map(b => (b.weld, b.body)), [(id, "W1 fillet 1")])
  assert_eq(@welding.welds(model).length(), 2)
  assert_true(bead().status is Converted(_) && bead().beads.is_empty())
  let bodies = model.bodies()
  assert_eq(bodies.map(b => b.title), ["Plate", "Stem", "W1 fillet 1"])
  assert_true((volume(bodies[2].brep.unwrap()) - own).abs() <= 1.0e-6 * own)
  assert_eq(bodies[2].color, Some((200, 30, 30)))
  assert_eq(
    refusal(() => ignore(@welding.beads_to_bodies(model, [id]))),
    "W1: it is converted already",
  )
  assert_eq(
    refusal(() => ignore(@welding.beads_to_bodies(model, []))),
    "W1: it is converted already; W2: it is suppressed",
  )
  // The body deleted: the weld lays its bead again, and is converted again.
  ignore(model.design.delete_feature(made[0].feature))
  model.update()
  assert_true(bead().status is Built)
  let (again, _) = @welding.beads_to_bodies(model, [id])
  assert_eq(again.length(), 1)
  assert_eq(model.bodies().length(), 3)
  assert_true(
    saved(model, "weld_bodies")
    is Some([{ "weld": Number(a, ..), "feature": Number(b, ..), .. }]) &&
    a.to_uint64() == id &&
    b.to_uint64() == again[0].feature,
  )
}

///|
test "the welds' symbols stand at their joints and follow the parts" {
  let model = fillet_on_tee(-4.0, 60.0)
  let id = @welding.welds(model)[0].id
  let run = () => {
    guard @welding.symbol_stands(model) is [{ id: of, ties: [tie], why: None, }] &&
      of == id else {
      fail("no one symbol")
    }
    (tie.at(0.5), tie.side)
  }
  let (middle, side) = run()
  assert_true(
    (middle.x + 4.0).abs() < 1.0e-6 && (middle.z - 8.0).abs() < 1.0e-6,
  )
  assert_true(side.x < -0.1 && side.z > 0.1)
  ignore(@welding.show_symbols(model, [id], false))
  assert_eq(@welding.symbol_stands(model).length(), 1)
  ignore(@welding.delete_symbols(model, [id]))
  assert_true(@welding.symbol_stands(model).is_empty())
}

///|
/// Two 40 mm sheets one on the other, slid `x` along x.
fn slid(x : Double) -> Array[Map[String, Json]] {
  [
    boxed(1, (x - 20.0, -20.0, 0.0), (40.0, 40.0, 1.5)),
    boxed(2, (x - 20.0, -20.0, 1.5), (40.0, 40.0, 1.0)),
  ]
}

///|
/// A 5 mm spot on the upper sheet, 5 mm in from its right edge and 19 in from its front.
fn spot_on_sheets() -> @build.Model raise {
  let model = model_of({ "features": features(slid(0.0)) })
  let top = index_of(model, "P2", (0.0, 0.0, 1.0), 2.5)
  let asked : Map[String, Json] = {
    "weld_type": "spot",
    "size": { "d": 5 },
    "picks": {
      "point": [{ "body": "P2", "index": top, "face": [15, -1, 2.5] }],
    },
  }
  assert_false(@welding.create_weld(model, asked).beads.is_empty())
  model
}

///|
fn spot_place(model : @build.Model) -> (@values.Vec3, @weld.FromEdges) raise {
  let id = @welding.welds(model)[0].id
  guard @welding.followed_settings(model, id) is Some(settings) &&
    settings.picks["point"] is [{ face: Some(at), from_edges: Some(from), .. }] else {
    fail("no place kept by two edges")
  }
  (at, from)
}

///|
test "a spot kept by its edges slides with its sheets" {
  let before = spot_on_sheets()
  let (at, from) = spot_place(before)
  assert_eq(at, @values.vec3(15.0, -1.0, 2.5))
  assert_true((from.inward.0 - 5.0).abs() < 1.0e-9)
  assert_true((from.inward.1 - 19.0).abs() < 1.0e-9)
  let after = onto(before, slid(10.0))
  assert_true(stand(after).status is Built)
  let (now, kept) = spot_place(after)
  assert_true((now.x - 25.0).abs() < 1.0e-9 && (now.y + 1.0).abs() < 1.0e-9)
  assert_eq(kept, from)
}

///|
test "a spot whose edge is cut away stays and takes the next edge" {
  let before = spot_on_sheets()
  let (_, from) = spot_place(before)
  let cut = boxed(3, (18.0, -21.0, 1.0), (5.0, 42.0, 3.0))
  cut["operation"] = "cut"
  cut["participants"] = ["P2"]
  cut["body_names"] = []
  let after = onto(before, [..slid(0.0), cut])
  assert_true(stand(after).status is Built)
  let (now, kept) = spot_place(after)
  assert_eq(now, @values.vec3(15.0, -1.0, 2.5))
  assert_true(kept.edges != from.edges && kept.edges.0.contains("F3"))
  assert_true((kept.inward.0 - 3.0).abs() < 1.0e-9)
}
