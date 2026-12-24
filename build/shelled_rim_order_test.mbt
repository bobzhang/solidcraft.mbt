// A shell whose rim lies in two pieces, and a box joined to it: the boolean takes only records in
// canonical order. New in this port.

///|
test "a box joined to a shell with a hole through it" {
  let made = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"mix1108\",\"units\":\"mm\",\"next_id\":9000,\"params\":[],\"features\":[{\"id\":1001,\"name\":\"Sketch1_1\",\"suppressed\":false,\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"a\":99,\"l\":99,\"c\":99,\"w\":99},\"curves\":[{\"construction\":false,\"id\":\"c1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"construction\":false,\"id\":\"c2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"construction\":false,\"id\":\"c3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"construction\":false,\"id\":\"c4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"construction\":false,\"id\":\"c5\",\"type\":\"circle\",\"c\":5,\"r\":8}],\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[11,-2],\"fixed\":false},{\"id\":\"p2\",\"pos\":[39,-2],\"fixed\":false},{\"id\":\"p3\",\"pos\":[39,22],\"fixed\":false},{\"id\":\"p4\",\"pos\":[11,22],\"fixed\":false},{\"id\":\"p5\",\"pos\":[25,10],\"fixed\":false}]}},{\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"7\"},\"operation\":\"new_body\",\"type\":\"extrude\",\"id\":1005,\"name\":\"Extrude1_1\",\"suppressed\":false,\"body_names\":[\"P1\"],\"sketch\":1001},{\"faces\":[[17.072,7.181,7]],\"thickness\":\"1.5\",\"type\":\"shell\",\"id\":1006,\"name\":\"Shell1_1\",\"suppressed\":false},{\"id\":4000,\"name\":\"Cc\",\"type\":\"box\",\"corner\":[10,-10,2],\"length\":\"40\",\"width\":\"4\",\"height\":\"2\",\"operation\":\"new_body\",\"body_names\":[\"Q\"]},{\"type\":\"combine\",\"id\":3001,\"name\":\"Combine1\",\"suppressed\":false,\"target\":\"P1\",\"tools\":[\"Q\"],\"keep_tools\":false,\"operation\":\"join\"}]}",
    ),
  )
  guard body(made, "P1").shape.brep is Some(brep) else { fail("no record") }
  brep.validate_built()
  // what the web app 0.70.0 gave
  let m = @tess.measure(brep)
  about(m.volume, 2288.47454462, 1.0e-9)
  about(m.area, 3352.03094984, 1.0e-9)
}
