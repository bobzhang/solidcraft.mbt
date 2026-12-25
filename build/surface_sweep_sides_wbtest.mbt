// Which way swept sheets face: the volumes are the original's app's (0.70.0) for the same
// designs, thickened to one side.

///|
/// The curves `profile` (points and curves as a sketch keeps them) on a plane through the origin with
/// the axes `axes`, swept along the curves `path` standing on the x axis, and the walls thickened.
fn swept_side(
  axes : String,
  profile : (String, String),
  path : (String, String),
  thickness : String,
) -> Model raise {
  let sketch = (id : Int32, plane : String, s : (String, String)) => {
    "{\"type\":\"sketch\",\"id\":\{id},\"name\":\"S\{id}\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\{plane}}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":99,\"c\":99,\"l\":99,\"a\":99},\"points\":[\{s.0}],\"curves\":[\{s.1}]}}"
  }
  let names = (s : (String, String)) => {
    let out = []
    for i, _ in s.1.split("},{") {
      out.push("\"c\{i + 1}\"")
    }
    out.join(",")
  }
  trim_model([
    sketch(1, axes, profile),
    sketch(2, "\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]", path),
    "{\"type\":\"surface_sweep\",\"sketch\":1,\"curves\":[\{names(profile)}],\"stays_surface\":true,\"whole_curves\":true,\"path_sketch\":2,\"path\":[\{names(path)}],\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
    "{\"type\":\"thicken\",\"bodies\":[\"A\"],\"thickness\":\"\{thickness}\",\"operation\":\"new_body\",\"body_names\":[\"K\"],\"id\":4,\"name\":\"S4\"}",
  ])
}

///|
fn is_side(model : Model, volume : Double) -> Unit raise {
  all_made(model)
  guard body_named(model, "K").shape.brep is Some(brep) else {
    fail("no record")
  }
  let made = @tess.measure(brep).volume
  assert_true((made - volume).abs() <= 1.0e-8 * volume)
}

///|
test "round an arc a wall faces out from the axis whichever way its curve runs" {
  is_side(
    swept_side(
      "\"x_dir\":[1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-1.899,2.956]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-1.899,-2.122]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-39.519,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-5.522044039691,20.148408037183]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-10.620454433978,28.75109432993]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4}",
      ),
      "0.4",
    ),
    61.41069144,
  )
  is_side(
    swept_side(
      "\"x_dir\":[1, 0, 0],\"y_dir\":[0, -1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-0.648,-2.909]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-0.648,3.901]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-37.925,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-17.465958077212,31.933262103982]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-25.886066740095,37.327867752707]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4}",
      ),
      "-0.4",
    ),
    128.338745748,
  )
}

///|
test "most of the walls decide, those along lines facing by the path" {
  is_side(
    swept_side(
      "\"x_dir\":[-1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0.298,2.142]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.298,-4.442]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,7.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[34.864,7.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[8.722129266602,30.067316501022]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[15.338500452072,37.565558450711]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5}",
      ),
      "0.4",
    ),
    112.103729594,
  )
  is_side(
    swept_side(
      "\"x_dir\":[-1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[3.0,4.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-3.0,4.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,7.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-20.703,7.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-9.956095745889,24.695147864682]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[-18.50323764063,29.886136733016]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5}",
      ),
      "0.4",
    ),
    94.4447323823,
  )
  is_side(
    swept_side(
      "\"x_dir\":[-1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-0.067,2.213]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-0.067,-3.134]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,7.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[31.371,7.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[15.059543729106,33.796940782909]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[23.601490362273,38.996474196218]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5}",
      ),
      "0.4",
    ),
    105.357493325,
  )
}

///|
test "of as many either way the last wall of a closed outline decides" {
  is_side(
    swept_side(
      "\"x_dir\":[-1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-2.128,-3.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-2.128,2.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[2.249,2.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[2.249,-3.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":1}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[32.334,-0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[11.238086904384,24.504081428656]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-13.394037268682,53.115669548204]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[24.359962731318,53.115669548204]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":2,\"b\":5}",
      ),
      "-0.4",
    ),
    413.587605888,
  )
  is_side(
    swept_side(
      "\"x_dir\":[-1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[2.798,-3.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[2.798,2.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-4.826,2.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-4.826,-3.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":1}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[24.068,-0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[9.602273474349,19.235679870623]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[25.528516680128,-1.942109942065]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[23.168125193397,24.45055108386]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":5,\"b\":2}",
      ),
      "-0.4",
    ),
    335.867004692,
  )
  is_side(
    swept_side(
      "\"x_dir\":[1, 0, 0],\"y_dir\":[0, -1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-4.735,-3.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-4.735,2.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[2.396,2.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[2.396,-3.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":1}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[25.645,-0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[10.582083550299,20.755109564378]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-6.265828145673,43.969754241494]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[22.418171854327,43.969754241494]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":2,\"b\":5}",
      ),
      "0.4",
    ),
    464.410072606,
  )
}

///|
test "of as many either way the first wall of an open outline decides" {
  is_side(
    swept_side(
      "\"x_dir\":[1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[2.263,4.605]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[2.263,0.605]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-2.152,0.605]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-22.031,0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[-2.623517296103,10.426628222869]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-21.565875817364,0.2498869639]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[-6.412771224637,15.506440644266]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":3,\"b\":5}",
      ),
      "-0.4",
    ),
    57.6339330928,
  )
  is_side(
    swept_side(
      "\"x_dir\":[1, 0, 0],\"y_dir\":[0, 1, 0]",
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[4.375,0.017]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[-4.012,0.017]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[4.375,4.017]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":1}",
      ),
      (
        "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0.0,0.0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[33.44,-0.0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[4.621599313824,16.962705618238]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[0.0,0.0]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[-13.679463992744,27.734835298528]},{\"id\":\"p5\",\"fixed\":false,\"pos\":[7.556536007256,27.734835298528]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":2,\"b\":5}",
      ),
      "-0.4",
    ),
    148.777420154,
  )
}

///|
test "a sheet is swept from where its curve is drawn, not from the path's start" {
  // app 0.70.0: from z = 0 to 15, for a path from -5 to 10
  let model = swept_side(
    "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]",
    (
      "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[-3,1]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[4,2]}",
      "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
    ),
    (
      "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0,-5]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0,10]}",
      "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}",
    ),
    "1",
  )
  all_made(model)
  guard body_named(model, "A").shape.brep is Some(brep) else {
    fail("no record")
  }
  let heights = brep.vertices.map(v => v.point.z.round().to_int())
  heights.sort()
  assert_eq(heights, [0, 0, 15, 15])
}

///|
test "a sheet that starts ahead of its path is mitred at the path's corner and ends as far on" {
  // app 0.70.0: 386 mm2, from z = 0 to 12 and on to x = 25, for a path that starts at z = -10 and
  // ends at x = 15
  let model = swept_side(
    "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]",
    (
      "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0,0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[6,0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[6,8]}",
      "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}",
    ),
    (
      "{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"fixed\":false,\"pos\":[0,-10]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[0,12]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[15,12]}",
      "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}",
    ),
    "1",
  )
  guard body_named(model, "A").shape.brep is Some(brep) else {
    fail("no record")
  }
  assert_true((@tess.measure(brep).area - 386.0).abs() < 1.0e-6)
  let ends = brep.vertices.map(v => (v.point.x + 100.0 * v.point.z).round())
  ends.sort()
  // (x, z): (0, 0), (6, 0) twice, (6, 6) twice, (25, 6) twice, (0, 12), (25, 12)
  assert_eq(ends, [0.0, 6.0, 6.0, 606.0, 606.0, 625.0, 625.0, 1200.0, 1225.0])
}
