// Path flanges of a sheet in the timeline: the tests of `crates/engine/src/cmd/sheet_tests.rs`.

///|
/// A 150 x 100 base with a wall 40 high up its edge at x = 0.
fn wall_bracket() -> Array[String] {
  [
    ..plate_of(corners_of((0.0, 0.0), (150.0, 100.0))),
    wall_at(3, "[0,50,2]", "40"),
  ]
}

///|
/// The bracket and a path through these points, across the wall's end edge at half its height,
/// followed by a path flange along these of its lines.
fn path_flap(
  points : Array[(Double, Double)],
  curves : String,
  more~ : String = "",
  axes~ : String = "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]",
) -> @build.Model raise {
  let ps = points.mapi((i, p) => {
    "{\"id\":\"q\{i}\",\"fixed\":false,\"pos\":[\{p.0},\{p.1}]}"
  })
  let cs = Array::makei(points.length() - 1, i => {
    "{\"id\":\"p\{i + 1}\",\"type\":\"line\",\"construction\":false,\"a\":\{i},\"b\":\{i + 1}}"
  })
  tab_model(
    [
      ..wall_bracket(),
      "{\"id\":4,\"name\":\"Path\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,20],\{axes}}},\"sketch\":{\"constraints\":[],\"counters\":{},\"curves\":[\{cs.join(",")}],\"points\":[\{ps.join(",")}]}}",
      "{\"id\":5,\"name\":\"Flap\",\"type\":\"sheet_path\",\"suppressed\":false,\"edge\":[1,0,20],\"sketch\":4,\"curves\":[\{curves}]\{more}}",
    ],
    gap="0.5 mm",
  )
}

///|
/// The bracket with a flange 40 high at 45° on the same edge, and one of `height` on that one's
/// far edge.
fn bent_by_hand(height : String, flip~ : Bool = false) -> @build.Model raise {
  let flange = (id : Int32, at : String, height : String, flip : Bool) => {
    "{\"id\":\{id},\"name\":\"Flange\{id}\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[\{at}],\"height\":\"\{height}\",\"angle\":\"45 deg\",\"position\":\"inside\",\"flip\":\{flip}}"
  }
  let steps = [
    ..wall_bracket(),
    flange(4, "[1,0,20]", "40", flip && height == ""),
  ]
  let one = tab_model(steps, gap="0.5 mm")
  if height == "" {
    return one
  }
  let points = corner_points(one)
  // the wall across the flange's end, and that one's edge on the inside of the bend
  let mut out = 0.0
  for p in points {
    if p.y < 0.0 {
      out = out.max(p.x - p.y)
    }
  }
  let end = points.filter(p => p.y < 0.0 && p.x - p.y > out - 1.0e-6)
  let mut high = -@double.infinity
  for p in end {
    high = high.max(p.y)
  }
  let far = end.filter(p => p.y > high - 1.0e-6)
  assert_eq(far.length(), 2)
  let at = (far[0] + far[1]).scale(0.5)
  steps.push(flange(5, "[\{at.x},\{at.y},\{at.z}]", height, flip))
  tab_model(steps, gap="0.5 mm")
}

///|
/// The corners of the model's only body.
fn corner_points(model : @build.Model) -> Array[@values.Vec3] raise {
  for f in model.features() {
    assert_eq(f.reason(), None)
  }
  guard! model.bodies() is [one]
  guard! one.brep is Some(brep)
  brep.vertices.map(v => v.point)
}

///|
/// The two models' bodies are the same, wherever they lie.
fn same_place(a : @build.Model, b : @build.Model) -> Unit raise {
  let (p, q) = (corner_points(a), corner_points(b))
  assert_eq(p.length(), q.length())
  for x in p {
    assert_true(
      q.any(y => {
        let d = x - y
        d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-9
      }),
    )
  }
  let (v, w) = (volume(body(a, "Body1")), volume(body(b, "Body1")))
  assert_true((v - w).abs() < 1.0e-9 * w)
}

///|
test "a path flange follows its path" {
  let a = 40.0 / 2.0.sqrt()
  let path = [(0.0, 0.0), (a, -a), (a + 80.0, -a)]
  let chained = bent_by_hand("80")
  same_place(path_flap(path, "\"p1\",\"p2\""), chained)
  // drawn from its far end, or its lines given in another order, the path is the same
  same_place(path_flap(path.rev(), "\"p1\",\"p2\""), chained)
  same_place(path_flap(path, "\"p2\",\"p1\""), chained)
}

///|
test "a path flange turns the way its path turns" {
  let a = 40.0 / 2.0.sqrt()
  same_place(
    path_flap([(0.0, 0.0), (a, -a), (a, -a - 60.0)], "\"p1\",\"p2\""),
    bent_by_hand("60", flip=true),
  )
  same_place(
    path_flap([(0.0, 0.0), (-a, -a)], "\"p1\""),
    bent_by_hand("", flip=true),
  )
}

///|
test "a path flange refuses a path it can't bend" {
  let says = (model : @build.Model, what : String) => {
    let why = reason(model, 4)
    if !why.contains(what) {
      fail(why)
    }
  }
  let on = [(0.0, 0.0), (0.0, -40.0)]
  says(path_flap(on, "\"p1\""), "straight on")
  let out = [(0.0, 0.0), (20.0, -20.0)]
  says(path_flap(out, "\"p1\"", more=",\"radius\":\"200 mm\""), "line 1: ")
  says(path_flap(out, ""), "must have 1…64 lines")
  says(path_flap(out, "\"nope\""), "nknown curve `nope`")
  says(
    path_flap(
      [(0.0, 10.0), (-20.0, 30.0)],
      "\"p1\"",
      axes="\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]",
    ),
    "across the edge",
  )
  for
    c in [
      ("-1", "the bend radius must not be negative"),
      ("-0.001 mm", "the bend radius must not be negative"),
      ("0", "the bend radius must be more than 0"),
    ] {
    says(path_flap(out, "\"p1\"", more=",\"radius\":\"\{c.0}\""), c.1)
  }
}
