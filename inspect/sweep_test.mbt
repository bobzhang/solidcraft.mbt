// Ported from crates/engine/tests/unit/cmd/parameter_sweep_tests.rs.

///|
/// A plate with a hole at x = `hx`, 20 mm, and a pin that a rigid joint holds on it; written by
/// SolidCraft.
let pinned : String =
  #|{"format":"solidcraft/99","name":"pin","units":"mm","params":[{"name":"hx","expr":"20 mm","unit":"mm",
  #|"model":false}],"features":[{"id":3,"name":"Box1","suppressed":false,"body_names":["Body1"],
  #|"param_names":["d1","d2","d3"],"component":1,"type":"box","corner":[0.0,0.0,0.0],"length":"40",
  #|"width":"30","height":"5","operation":"new_body"},{"id":4,"name":"Hole1","suppressed":false,
  #|"param_names":["d4"],"component":1,"face_names":["F3:+z"],"name_kept_by":[],"type":"hole","position":[20.0,
  #|15.0,5.0],"at":["hx",15.0,5.0],"direction":[-0.0,0.0,-1.0],"diameter":"6","hole":{"type":"simple"}},
  #|{"id":7,"name":"Cylinder1","suppressed":false,"body_names":["Body2"],"param_names":["d5","d6"],
  #|"component":5,"type":"cylinder","base":[100.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"3","height":"12",
  #|"operation":"new_body"}],"next_id":9,"components":[{"id":1,"name":"Plate","parent":0},{"id":5,
  #|"name":"Pin","parent":0}],"occurrences":[{"id":2,"component":1,"parent":0,"name":"Plate:1",
  #|"transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":true},
  #|{"id":6,"component":5,"parent":0,"name":"Pin:1","transform":[[1.0,-1.2246467991473532e-16,0.0,
  #|0.0],[1.2246467991473532e-16,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[-80.0,15.000000000000012,5.0,1.0]],
  #|"grounded":false}],"assembly":{"joints":[{"id":8,"name":"Seat","kind":"rigid","a":{"occurrence":2,
  #|"snap":{"type":"circle_center","pick":[23.0,15.0,4.5],"face":"F4:bore:side:0","end":"F3:+z",
  #|"x":[0.0,1.0,0.0]}},"b":{"occurrence":6,"snap":{"type":"circle_center","pick":[103.0,0.0,1.0],
  #|"face":"F7:side","end":"F7:bottom","x":[0.0,-1.0,0.0]}},"values":[],"limits":[],"offset":0.0,
  #|"offset_xy":[0.0,0.0],"angle":3.141592653589793}]}}

///|
/// A sketch on a plane that leans by `tilt`; written by SolidCraft.
let tilted : String =
  #|{"format":"solidcraft/99","name":"tilt","units":"mm","params":[{"name":"tilt","expr":"30 deg",
  #|"unit":"deg","model":false}],"features":[{"id":1,"name":"Tilted","suppressed":false,"param_names":["d1"],
  #|"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},
  #|"axis_origin":[0.0,0.0,0.0],"axis_dir":[1.0,0.0,0.0],"angle":"tilt"}},{"id":2,"name":"OnTilted",
  #|"suppressed":false,"type":"sketch","plane":{"type":"construction","feature":1},"sketch":{"points":[{"id":"origin",
  #|"pos":[0.0,0.0],"fixed":true},{"id":"c1.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"c1",
  #|"type":"circle","c":1,"r":5.0,"construction":false}],"constraints":[{"id":"k1","type":"coincident",
  #|"p":0,"q":1}],"counters":{"c":1,"k":1}}}],"next_id":3}

///|
fn model_of(text : String) -> @build.Model raise {
  @build.Model::open(@utf8.encode(text))
}

///|
/// What is wrong at each value: `ok`, or the kinds of the faults.
fn swept(tried : Array[@inspect.Tried]) -> Array[String] {
  tried.map(t => {
    if t.is_ok() {
      return "ok"
    }
    if t.refused is Some(_) {
      return "refused"
    }
    let kinds = t.faults.filter_map(f => {
      match f.kind {
        Failed(_) => Some("\{f.name} fails")
        Warned(_) => None
        JointLost(first~, _) => Some("\{f.name} lost \{first is Some(true)}")
        JointFlipped(_, ..) => Some("\{f.name} over")
        SketchFlipped(turn) => Some("\{f.name} over by \{turn}")
        SketchFailed(_) => Some("\{f.name} unmet")
      }
    })
    (kinds + t.unsure.map(u => "\{u.0}: \{u.1}")).join(", ")
  })
}

///|
test "a hole and its joint that are lost" {
  let model = model_of(pinned)
  let before = model.save()
  let found = @inspect.parameter_sweep(model, "hx", ["10", "30 mm", "80"])
  // Off the plate the joint has no hole to seat on.
  assert_eq(swept(found), ["ok", "ok", "Seat lost true"])
  assert_true(
    found[2].faults.any(f => f.kind is Warned(_) && f.name == "Hole1"),
  )
  // The design is as it was.
  assert_eq(model.save(), before)
  assert_true(model.features().iter().all(f => f.reason() is None))
  assert_eq(swept(@inspect.parameter_sweep(model, "hx", ["20"])), ["ok"])
}

///|
test "a sketch plane that turns over" {
  let values = @inspect.even_values(30.0, 150.0, steps=2)
  assert_eq(values, [30.0, 90.0, 150.0])
  let found = @inspect.parameter_sweep(
    model_of(tilted),
    "tilt",
    values.map(v => v.to_string()),
  )
  assert_eq(swept(found), ["ok", "ok", "OnTilted over by 120"])
}

///|
test "sweeps that are refused" {
  let model = model_of(pinned)
  let refused = (name : String, values : Array[String]) => {
    try @inspect.parameter_sweep(model, name, values) catch {
      Refused(_) => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused("nope", ["1"]))
  assert_true(refused("hx", []))
  assert_true(refused("hx", [" "]))
  assert_true(refused("hx", Array::make(201, "1")))
  for steps in [0, 200, 500] {
    assert_true(
      try @inspect.even_values(1.0, 2.0, steps~) catch {
        _ => true
      } noraise {
        _ => false
      },
    )
  }
  // A value that can't be set is told at its place.
  assert_eq(swept(@inspect.parameter_sweep(model, "hx", ["1 +", "12"])), [
    "refused", "ok",
  ])
}

///|
fn spanned() -> @build.Model raise {
  model_of(
    "{\"format\":\"solidcraft/99\",\"name\":\"box\",\"units\":\"mm\",\"next_id\":2,\"params\":[{\"name\":\"span\",\"expr\":\"40 mm\",\"unit\":\"mm\"},{\"name\":\"depth\",\"expr\":\"10 mm\",\"unit\":\"mm\"}],\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"span\",\"width\":\"depth\",\"height\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"A\"]}]}",
  )
}

///|
test "variants are changed together, each from the design as it is" {
  let model = spanned()
  let before = model.save()
  let (now, found) = @inspect.parameter_variants(model, [
    ("Wide", [("span", "60"), ("depth", "span / 2")]),
    ("Invalid", [("span", "1 +")]),
    ("Broken", [("span", "0")]),
    ("Deep", [("depth", "20 mm")]),
  ])
  assert_eq(swept(found), ["ok", "refused", "Box1 fails", "ok"])
  let volume = (sizes : @inspect.Sizes?) => {
    match sizes {
      Some(s) if s.bodies == 1 && s.sheets == 0 && s.unmeasured.is_empty() =>
        s.volume.round()
      _ => -1.0
    }
  }
  assert_eq(volume(Some(now)), 2000.0)
  assert_true((now.mass - 2.58).abs() < 1.0e-9)
  assert_eq(found.map(t => volume(t.sizes)), [9000.0, -1.0, -1.0, 4000.0])
  assert_eq(model.save(), before)
}

///|
test "variants that are refused" {
  let model = spanned()
  let wide = ("Wide", [("span", "60")])
  let long = String::make(1001, '1')
  for
    variants in [
      [],
      Array::make(13, wide),
      [wide, (" Wide ", [("span", "70")])],
      [wide, ("Unknown", [("missing", "2")])],
      [("Blank", [("span", " ")])],
      [("Long", [("span", long)])],
      [("None", [])],
      [("", [("span", "60")])],
    ] {
    assert_true(
      try @inspect.parameter_variants(model, variants) catch {
        Refused(_) => true
      } noraise {
        _ => false
      },
    )
  }
}
