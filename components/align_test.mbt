// Aligning parts, and moving them where joints hold others. SolidCraft puts the same parts to the
// same places.

///|
/// Three parts beside a box of the design; a revolute joint holds `Side:1` on `Outer:1`.
let jointed : String =
  #|{"format":"solidcraft/99","name":"rev","units":"mm","params":[{"name":"k","expr":"15 mm","unit":"mm","model":false}],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["e1","e2","e3"],"type":"box","corner":[0,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},
  #|{"id":2,"name":"Box2","suppressed":false,"body_names":["Body2"],"param_names":["e4","e5","e6"],"component":20,"type":"box","corner":[50,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},
  #|{"id":3,"name":"Box3","suppressed":false,"body_names":["Body3"],"param_names":["e7","e8","e9"],"component":30,"type":"box","corner":[0,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},
  #|{"id":4,"name":"Box4","suppressed":false,"body_names":["Body4"],"param_names":["e10","e11","e12"],"component":40,"type":"box","corner":[5,5,5],"length":"10","width":"8","height":"6","operation":"new_body"}],"next_id":202,"reserved_body_names":["Body1","Body2","Body3","Body4"],"components":[{"id":20,"identification_color_index":0,"name":"Outer","parent":0},
  #|{"id":30,"identification_color_index":1,"name":"Inner","parent":0},
  #|{"id":40,"identification_color_index":2,"name":"Side","parent":0}],"next_component_color_index":3,"occurrences":[{"id":21,"component":20,"parent":0,"name":"Outer:1","transform":[[0.8775825618903728,0.479425538604203,0,0],[-0.479425538604203,0.8775825618903728,0,0],[0,0,1,0],[100,0,5,1]],"grounded":true},
  #|{"id":31,"component":30,"parent":0,"name":"Inner:1","transform":[[0.955336489125606,-0.29552020666133955,0,0],[0.29552020666133955,0.955336489125606,0,0],[0,0,1,0],[0,40,0,1]],"grounded":false},
  #|{"id":41,"component":40,"parent":0,"name":"Side:1","transform":[[-0.8775825618903728,-0.479425538604203,0,0],[-0.479425538604203,0.8775825618903728,0,0],[0,0,-1,0],[159.43999421589524,26.77474719982133,22,1]],"grounded":false}],"assembly":{"joints":[{"id":200,"name":"J","kind":"revolute","a":{"occurrence":41,"snap":{"type":"face_center","pick":[10.000000000000004,9,11],"face":"F4:+z","x":[0,1,0]}},"b":{"occurrence":21,"snap":{"type":"face_center","pick":[55,4.000000000000007,6],"face":"F2:+z","x":[0,1,0]}},"values":[0],"limits":[null],"offset":0,"offset_xy":[0,0],"angle":0}]}}

///|
/// Where the parts stand.
fn places(model : @build.Model) -> String raise {
  guard model.design.root().get("occurrences") is Some(Array(list)) else {
    return ""
  }
  let near = (json : Json) => {
    match json {
      Number(x, ..) => (x * 10000.0).round() / 10000.0 + 0.0
      _ => 0.0
    }
  }
  list
  .map(o => {
    match o {
      { "name": String(name), "transform": [_, _, _, [x, y, z, ..]], .. } =>
        "\{name} \{near(x)},\{near(y)},\{near(z)}"
      _ => "?"
    }
  })
  .join(" ")
}

///|
fn posed(
  model : @build.Model,
  values : Array[Double],
  exprs : Array[String?],
) -> UInt64 raise {
  @components.capture_position(model, @components.Active::design(), [], joints=[
    { joint: 200, values, exprs, },
  ])
}

///|
test "a joint's position is captured" {
  let m = @build.Model::open(@utf8.encode(jointed))
  let before = places(m)
  inspect(
    before,
    content=(
      #|Outer:1 100,0,5 Inner:1 0,40,0 Side:1 159.44,26.7747,22
    ),
  )
  // It follows the parameter, and so does what is built after it.
  let id = posed(m, [], [Some("k / 1 mm * 1 deg")])
  inspect(
    places(m),
    content=(
      #|Outer:1 100,0,5 Inner:1 0,40,0 Side:1 159.7973,30.2686,22
    ),
  )
  m.design.set_parameter("k", "30 mm") |> ignore
  m.update()
  let after = places(m)
  inspect(
    after,
    content=(
      #|Outer:1 100,0,5 Inner:1 0,40,0 Side:1 159.2382,33.7359,22
    ),
  )
  assert_eq(places(@build.Model::open(m.save())), after)
  // A number holds from its own step on.
  let second = posed(m, [0.3], [])
  inspect(
    places(m),
    content=(
      #|Outer:1 100,0,5 Inner:1 0,40,0 Side:1 159.7726,30.7819,22
    ),
  )
  m.design.delete_feature(second) |> ignore
  m.update()
  assert_eq(places(m), after)
  m.design.delete_feature(id) |> ignore
  m.update()
  m.solve_joints() |> ignore
  assert_eq(places(m), before)
}

///|
test "what can't be captured of a joint" {
  let m = @build.Model::open(@utf8.encode(jointed))
  let before = m.save()
  let tries : Array[(Array[Double], Array[String?])] = [
    ([1.0e10], []),
    ([], [Some(" ")]),
    ([], [Some("nope")]),
    ([], [Some("3 mm")]),
    ([@double.not_a_number], []),
  ]
  let said = tries.map(t => {
    try {
      posed(m, t.0, t.1) |> ignore
      "done"
    } catch {
      e => @timeline.said(e)
    }
  })
  inspect(
    said.join("\n"),
    content=(
      #|joint values must be finite and within range
      #|joint expressions must be non-empty and at most 4096 characters
      #|the design's joints can't be worked out here with the position captured
      #|the design's joints can't be worked out here with the position captured
      #|joint values must be finite and within range
    ),
  )
  assert_eq(m.save(), before)
}

///|
test "a move holds where no joint puts the part back" {
  let m = @build.Model::open(@utf8.encode(jointed))
  let by = (x : Double, y : Double, z : Double) => @components.Motion::{
    by: (x, y, z),
    origin: (0, 0, 0),
    axis: (0, 0, 1),
    angle: 0,
  }
  @components.move_occurrence(m, 31, by(5, 6, 7), world=true)
  inspect(
    places(m),
    content=(
      #|Outer:1 100,0,5 Inner:1 5,46,7 Side:1 159.44,26.7747,22
    ),
  )
  let before = m.save()
  inspect(
    refused(() => @components.move_occurrence(m, 41, by(0, 0, 9), world=true)),
    content=(
      #|Joints on Side:1: J. The joints put Side:1 back where they hold it. To move it, change the joint or its value, or move what it is held to
    ),
  )
  assert_eq(m.save(), before)
}

///|
test "a part is brought to another" {
  let m = nested()
  let spot = (at : (Double, Double, Double), way : (Double, Double, Double)?) => @components.Spot::{
    at,
    way,
  }
  // The top of Inner against the left side of the design's box, straight along its normal.
  @components.align(
    m,
    31,
    spot((95, 5, 50), Some((0, 0, 1))),
    spot((0, 5, 5), Some((-1, 0, 0))),
    onto=true,
  )
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at -10,0,45
    ),
  )
  // The same way round, corner to corner.
  @components.align(m, 21, spot((100, 0, 0), None), spot((0, 0, 0), None))
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at -10,50,0, Body3 of 30 at -110,0,45
    ),
  )
  inspect(
    refused(() => {
      @components.align(
        m,
        21,
        spot((0, 0, 0), None),
        spot((1, 0, 0), None),
        flip=true,
      )
    }),
    content=(
      #|flip needs a face, a face centre, a circle centre, a plane or a frame on one side: two points face no way to turn over
    ),
  )
  inspect(
    refused(() => {
      @components.align(
        m,
        21,
        spot((@double.not_a_number, 0, 0), None),
        spot((1, 0, 0), None),
      )
    }),
    content=(
      #|non-finite alignment transform
    ),
  )
}
