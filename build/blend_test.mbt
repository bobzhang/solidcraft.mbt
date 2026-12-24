// Blends and scales against SolidCraft 0.70.0: what it says and the numbers it gives for the
// same designs.

///|
fn all_built(features : Array[String]) -> @build.Model raise {
  let model = @build.Model::open(design(features))
  for i in 0..<features.length() {
    made(model, i)
  }
  model
}

///|
fn measured(
  model : @build.Model,
  name : String,
  volume : Double,
  area : Double,
  counts_ : (Int32, Int32, Int32),
) -> Unit raise {
  let found = body(model, name)
  guard found.shape.brep is Some(brep) else { fail("no record") }
  let (v, a) = @boolean.measure(brep)
  if (v - volume).abs() > 1.0e-7 * volume || (a - area).abs() > 1.0e-7 * area {
    fail("\{name}: \{v} \{a}, not \{volume} \{area}")
  }
  assert_eq(counts(found), counts_)
}

///|
fn blend(id : Int32, kind : String, size : String, edges : String) -> String {
  "{\"id\":\{id},\"name\":\"\{kind}\{id}\",\"type\":\"\{kind}\",\{size},\{edges}}"
}

///|
test "an edge whose faces meet tangentially has nothing to round" {
  let block = box(1, "0,0,0", "27 22 8", "new_body")
  let round = blend(
    2, "fillet", "\"radius\":\"1\"", "\"edges\":[[13.5,0,8]],\"edge_names\":[\"F1:+z|F1:-y\"]",
  )
  // fuzz f2059: alone it is refused
  let alone = @build.Model::open(
    design([
      block,
      round,
      blend(
        3, "fillet", "\"radius\":\"5\"", "\"edges\":[[13.5,0,7]],\"edge_names\":[\"F1:-y|F2:blend(F1:+z|F1:-y)\"]",
      ),
    ]),
  )
  assert_eq(
    alone.features()[2].reason(),
    Some(
      "invalid input: the edge at (13.500, 0.000, 7.000) is smooth: its faces meet tangentially, so there is nothing to round",
    ),
  )
  // among others it is left out
  let model = all_built([
    block,
    round,
    blend(
      3, "chamfer", "\"distance\":\"1\"", "\"edges\":[[13.5,0,7],[13.5,22,0]],\"edge_names\":[\"F1:-y|F2:blend(F1:+z|F1:-y)\",\"F1:+y|F1:-z\"]",
    ),
  ])
  assert_eq(model.features()[2].notes, [
    "1 edge skipped: its faces meet tangentially, so there is nothing to blend (the edge at (13.5, 0, 7))",
  ])
  let pi = @values.TAU / 2.0
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no block") }
  let (volume, _) = @boolean.measure(brep)
  assert_true(
    (volume - (27.0 * 22.0 * 8.0 - 27.0 * (1.0 - pi / 4.0) - 27.0 * 0.5)).abs() <
    1.0e-7,
  )
}

///|
test "a round on a scaled body has the radius asked for" {
  // fuzz f1059
  let scale = "{\"id\":2,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"Body1\"],\"factor\":\"0.5\",\"origin\":[0,0,0]}"
  let model = all_built([
    box(1, "0,0,0", "50 38 15", "new_body"),
    scale,
    blend(
      3, "fillet", "\"radius\":\"0.5\"", "\"edges\":[[12.5,19,7.5],[12.5,19,0]],\"edge_names\":[\"F1:+y|F1:+z\",\"F1:+y|F1:-z\"]",
    ),
  ])
  measured(model, "Body1", 3559.81747704, 1599.05530633, (8, 18, 12))
}

///|
test "copies that stay apart when joined are bodies of their own" {
  let two = [
    box(1, "0,0,0", "5 5 5", "new_body"),
    box(2, "20,0,0", "3 3 3", "new_body"),
  ]
  let row = (more : String, spacing : String) => {
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\",\"Body2\"],\"join\":true,\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"\{spacing}\"}\{more}}"
  }
  let model = all_built([..two, row("", "40")])
  assert_eq(model.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)", "Body1 (4)",
  ])
  measured(model, "Body1", 125.0, 150.0, (6, 12, 8))
  measured(model, "Body1 (2)", 125.0, 150.0, (6, 12, 8))
  measured(model, "Body1 (3)", 27.0, 54.0, (6, 12, 8))
  let named = all_built(
    [..two, row(",\"body_names\":[\"P\",\"Q\",\"R\"]", "40")],
  )
  assert_eq(named.bodies().map(b => b.name), ["Body1", "P", "Q", "R"])
  // One copy touches the other body.
  let touching = all_built([..two, row("", "18")])
  assert_eq(touching.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)",
  ])
}

///|
test "a copied pattern of bodies copies all of them" {
  let row = "{\"id\":2,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"20\"}}"
  let again = (more : String) => {
    "{\"id\":3,\"name\":\"Again\",\"type\":\"pattern\",\"features\":[2],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"2\",\"spacing1\":\"8\"}\{more}}"
  }
  let block = box(1, "0,0,0", "10 10 10", "new_body")
  let model = all_built([block, row, again("")])
  assert_eq(model.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)", "Body1 (2) (2)",
  ])
  measured(model, "Body1 (2) (2)", 1000.0, 600.0, (6, 12, 8))
  let joined = all_built([block, row, again(",\"join\":true")])
  assert_eq(joined.bodies().map(b => b.name), ["Body1", "Body1 (2)"])
  measured(joined, "Body1 (2)", 1800.0, 920.0, (6, 12, 8))
}

///|
/// A solid turned from arcs and lines that run into each other tangentially, then one blend.
/// SolidCraft 0.70.0 gave the volumes, areas, counts and messages.
fn turned_blend(
  features : String,
  volume : Double,
  area : Double,
  counts_ : (Int32, Int32, Int32),
  said : String?,
) -> Unit raise {
  let text = "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}"
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [shown] && shown.brep is Some(brep)
  let m = @tess.measure(brep)
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-7 * b
  if !(near(m.volume, volume) && near(m.area, area)) {
    fail("\{m.volume} \{m.area}")
  }
  assert_eq(
    (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    counts_,
  )
  let last = model.features()[2]
  assert_eq(
    match last.outcome {
      Failed(why) | NotCovered(why) => Some(why)
      _ => last.notes.get(0)
    },
    said,
  )
}

///|
test "a torus that runs into a cone or a plane tangentially has nothing to round" {
  // a ring whose arc runs into a cone
  turned_blend(
    (
      #|{"type":"sketch","plane":{"type":"flipped","base":{"type":"origin","name":"XZ"}},"sketch":{"constraints":[],"counters":{},"curves":[{"construction":false,"id":"c0","type":"arc","c":1,"a":2,"b":3},{"construction":false,"id":"c1","type":"line","a":3,"b":4},{"construction":false,"id":"c2","type":"line","a":4,"b":5},{"construction":false,"id":"c3","type":"arc","c":6,"a":5,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,30.0]},{"fixed":false,"id":"p2","pos":[-1.9951281005196484,30.13951294748825]},{"fixed":false,"id":"p3","pos":[1.4862896509547885,28.66173878728228]},{"fixed":false,"id":"p4","pos":[6.6289735705588875,34.37326790820544]},{"fixed":false,"id":"p5","pos":[-0.2740363227231979,35.542958075309976]},{"fixed":false,"id":"p6","pos":[9.97564050259824,29.302435262558745]}]},"id":1,"suppressed":false,"name":"S1"}
      #|{"type":"revolve","angle":"360 deg","axis":{"axis":"X","type":"world"},"convention":"sketch_normal","operation":"new_body","sketch":1,"profiles":{"type":"all"},"id":2,"suppressed":false,"name":"S2","body_names":["P"]}
      #|{"type":"fillet","edges":[[1.4862896509547885,-7.394377964878846,27.691486865513664]],"radius":"0.2","overflow":"roll_past","id":6,"suppressed":false,"name":"S6"}
    ),
    7743.160275877,
    5134.231216102,
    (4, 8, 4),
    Some(
      "invalid input: the edge at (1.486, -0.000, -28.662) is smooth: its faces meet tangentially, so there is nothing to round",
    ),
  )
  // alone it is refused
  turned_blend(
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,12],"fixed":false},{"id":"q1","pos":[19.063613474466806,12.0],"fixed":false},{"id":"q2","pos":[22.0,14.936386525533196],"fixed":false},{"id":"q3","pos":[19.063613474466806,14.936386525533194],"fixed":false},{"id":"q4","pos":[22.0,17.38344979295001],"fixed":false},{"id":"q5","pos":[19.78344979295001,19.6],"fixed":false},{"id":"q6","pos":[19.78344979295001,17.38344979295001],"fixed":false},{"id":"q7","pos":[14.264499904470583,19.6],"fixed":false},{"id":"q8","pos":[12.100000000000001,21.764499904470583],"fixed":false},{"id":"q9","pos":[14.264499904470581,21.764499904470583],"fixed":false},{"id":"q10","pos":[12.100000000000001,31],"fixed":false},{"id":"q11","pos":[4.147471591745025,31.0],"fixed":false},{"id":"q12","pos":[0.0,26.852528408254976],"fixed":false},{"id":"q13","pos":[4.147471591745024,26.852528408254976],"fixed":false}],"curves":[{"id":"c0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"c1","construction":false,"type":"arc","c":6,"a":4,"b":5},{"id":"c2","construction":false,"type":"arc","c":9,"a":8,"b":7},{"id":"c3","construction":false,"type":"arc","c":13,"a":11,"b":12},{"id":"c4","construction":false,"type":"line","a":0,"b":1},{"id":"c5","construction":false,"type":"line","a":2,"b":4},{"id":"c6","construction":false,"type":"line","a":5,"b":7},{"id":"c7","construction":false,"type":"line","a":8,"b":10},{"id":"c8","construction":false,"type":"line","a":10,"b":11},{"id":"c9","construction":false,"type":"line","a":12,"b":0}]},"suppressed":false}
      #|{"id":2,"name":"S2","type":"revolve","sketch":1,"profiles":{"type":"drawn_material"},"axis":{"axis":"X","type":"world"},"angle":"360 deg","convention":"sketch_normal","operation":"new_body","body_names":["P"],"suppressed":false}
      #|{"id":5,"name":"S5","type":"fillet","edges":[[12.100000000000001,7.343753475261325,-20.488112186980214]],"radius":"0.3","suppressed":false}
    ),
    37681.8759249,
    9690.89766601,
    (10, 17, 10),
    Some(
      "invalid input: the edge at (12.100, -21.764, 0.000) is smooth: its faces meet tangentially, so there is nothing to round",
    ),
  )
  // among others it is skipped
  turned_blend(
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0.0,15.61768992688748],"fixed":false},{"id":"q1","pos":[2.6176899268874796,13.0],"fixed":false},{"id":"q2","pos":[2.617689926887479,15.61768992688748],"fixed":false},{"id":"q3","pos":[30.468521861618953,13.0],"fixed":false},{"id":"q4","pos":[33.0,15.531478138381049],"fixed":false},{"id":"q5","pos":[30.468521861618953,15.531478138381049],"fixed":false},{"id":"q6","pos":[33,22.6],"fixed":false},{"id":"q7","pos":[16.5,29],"fixed":false},{"id":"q8","pos":[3.593055474564,29.0],"fixed":false},{"id":"q9","pos":[0.0,25.406944525436],"fixed":false},{"id":"q10","pos":[3.5930554745639998,25.406944525436],"fixed":false}],"curves":[{"id":"c0","construction":false,"type":"arc","c":2,"a":0,"b":1},{"id":"c1","construction":false,"type":"arc","c":5,"a":3,"b":4},{"id":"c2","construction":false,"type":"arc","c":10,"a":8,"b":9},{"id":"c3","construction":false,"type":"line","a":1,"b":3},{"id":"c4","construction":false,"type":"line","a":4,"b":6},{"id":"c5","construction":false,"type":"line","a":6,"b":7},{"id":"c6","construction":false,"type":"line","a":7,"b":8},{"id":"c7","construction":false,"type":"line","a":9,"b":0}]},"suppressed":false}
      #|{"id":2,"name":"S2","type":"revolve","sketch":1,"profiles":{"type":"drawn_material"},"axis":{"axis":"X","type":"world"},"angle":"360 deg","convention":"sketch_normal","operation":"new_body","body_names":["P"],"suppressed":false}
      #|{"id":5,"name":"S5","type":"fillet","edges":[[16.5,-13.682814297588079,-25.569133596931266],[30.468521861618953,-6.1336753747808626,-11.462025405520913]],"radius":"0.5","suppressed":false}
    ),
    60021.1991091,
    11293.9688508,
    (9, 16, 9),
    Some(
      "1 edge skipped: its faces meet tangentially, so there is nothing to blend (the edge at (30.468522, -6.133675, -11.462025))",
    ),
  )
  // a sharp rim beside such faces is rounded
  turned_blend(
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[50,0],"fixed":false},{"id":"q2","pos":[50.0,11.028955648250335],"fixed":false},{"id":"q3","pos":[45.02895564825033,16.0],"fixed":false},{"id":"q4","pos":[45.02895564825033,11.028955648250335],"fixed":false},{"id":"q5","pos":[35.0,16],"fixed":false},{"id":"q6","pos":[25.0,8.0],"fixed":false},{"id":"q7","pos":[15.0,16],"fixed":false},{"id":"q8","pos":[3.532588973764331,16.0],"fixed":false},{"id":"q9","pos":[0.0,12.46741102623567],"fixed":false},{"id":"q10","pos":[4.569085903259868,11.430914096740132],"fixed":false}],"curves":[{"id":"c0","construction":false,"type":"arc","c":4,"a":2,"b":3},{"id":"c1","construction":false,"type":"arc","c":10,"a":8,"b":9},{"id":"c2","construction":false,"type":"line","a":0,"b":1},{"id":"c3","construction":false,"type":"line","a":1,"b":2},{"id":"c4","construction":false,"type":"line","a":3,"b":5},{"id":"c5","construction":false,"type":"line","a":5,"b":6},{"id":"c6","construction":false,"type":"line","a":6,"b":7},{"id":"c7","construction":false,"type":"line","a":7,"b":8},{"id":"c8","construction":false,"type":"line","a":9,"b":0}]},"suppressed":false}
      #|{"id":2,"name":"S2","type":"revolve","sketch":1,"profiles":{"type":"drawn_material"},"axis":{"axis":"X","type":"world"},"angle":"360 deg","convention":"sketch_normal","operation":"new_body","body_names":["P"],"suppressed":false}
      #|{"id":5,"name":"S5","type":"fillet","edges":[[25.0,-7.746910299953391,-1.9963418556139303]],"radius":"0.5","suppressed":false}
    ),
    32656.2654222,
    6135.27720755,
    (9, 15, 8),
    None,
  )
}
