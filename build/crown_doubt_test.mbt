// Crowned loops whose slope hangs on rounding say so (new in this port: how far the net under a
// crown is refined asks on which side of a knot the middle of the loop's box lies, and here it
// lies on that knot). The sketches are of random designs measured in SolidCraft 0.70.0.

///|
let four_arcs : String =
  #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":13,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false},{"type":"arc","c":4,"a":5,"b":6,"id":"c2","construction":false},{"type":"arc","c":7,"a":8,"b":9,"id":"c3","construction":false},{"type":"arc","c":10,"a":11,"b":12,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[18.240333165532224,11.88550532846058]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[33.17,-3.96]},{"fixed":false,"id":"p4","pos":[12.12670950433078,16.977332263337622]},{"fixed":false,"id":"p5","pos":[33.17,-3.96]},{"fixed":false,"id":"p6","pos":[39.21,29.13]},{"fixed":false,"id":"p7","pos":[19.34308092141789,11.332075683925826]},{"fixed":false,"id":"p8","pos":[39.21,29.13]},{"fixed":false,"id":"p9","pos":[-3.3,25.43]},{"fixed":false,"id":"p10","pos":[-21.15543218896672,10.183819259788038]},{"fixed":false,"id":"p11","pos":[0.0,0.0]},{"fixed":false,"id":"p12","pos":[-3.3,25.43]}]},"id":1,"suppressed":false,"name":"S1"}

///|
let three_arcs : String =
  #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[5,-3,7],"x_dir":[0,1,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":10,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false},{"type":"arc","c":4,"a":5,"b":6,"id":"c2","construction":false},{"type":"arc","c":7,"a":8,"b":9,"id":"c3","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[15.754339165263167,13.154526074136797]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[33.51,2.86]},{"fixed":false,"id":"p4","pos":[41.448484301939715,25.65866613273745]},{"fixed":false,"id":"p5","pos":[17.46,28.37]},{"fixed":false,"id":"p6","pos":[33.51,2.86]},{"fixed":false,"id":"p7","pos":[-30.669812170459824,38.43317485006093]},{"fixed":false,"id":"p8","pos":[0.0,0.0]},{"fixed":false,"id":"p9","pos":[17.46,28.37]}]},"id":1,"suppressed":false,"name":"S1"}

///|
let lines_and_arcs : String =
  #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":11,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false},{"type":"arc","c":3,"a":4,"b":5,"id":"c2","construction":false},{"type":"line","a":6,"b":7,"id":"c3","construction":false},{"type":"arc","c":8,"a":9,"b":10,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[32.63,-3.19]},{"fixed":false,"id":"p3","pos":[-41.62458722683229,-11.162484897241388]},{"fixed":false,"id":"p4","pos":[32.63,-3.19]},{"fixed":false,"id":"p5","pos":[25.55,21.47]},{"fixed":false,"id":"p6","pos":[25.55,21.47]},{"fixed":false,"id":"p7","pos":[-3.86,20.39]},{"fixed":false,"id":"p8","pos":[22.1378940593906,14.751256550723282]},{"fixed":false,"id":"p9","pos":[-3.86,20.39]},{"fixed":false,"id":"p10","pos":[0.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"}

///|
fn crowned_loop(
  sketch : String,
  curves : Int32,
  crown : String,
) -> @build.Model raise {
  let names = Array::makei(curves, i => "c\{i + 1}")
  opened([sketch, boundary(2, names, more=",\"crown\":\{crown}")])
}

///|
let doubt : String = "SolidCraft may shape the slope of this crown differently: it hangs on rounding here."

///|
test "a crown whose slope hangs on rounding says so" {
  // 0.70.0 gives this one 4114.366 mm²: it refines once more.
  let model = crowned_loop(four_arcs, 4, "-0.5")
  made(model, 1)
  assert_eq(body(model, "Net").not_final, [doubt])
  // Without a crown there is nothing to refine.
  let flat = crowned_loop(four_arcs, 4, "0")
  made(flat, 1)
  assert_eq(body(flat, "Net").not_final, [])
}

///|
test "a crown that only rounding would refuse is built and says so" {
  let model = crowned_loop(three_arcs, 3, "0.5")
  made(model, 1)
  about(net_area(model), 1579.17749482, 1.0e-6)
  assert_eq(body(model, "Net").not_final, [doubt])
}

///|
test "a crown clear of rounding says nothing" {
  let model = crowned_loop(lines_and_arcs, 4, "1")
  made(model, 1)
  about(net_area(model), 3807.955640246762, 1.0e-6)
  assert_eq(body(model, "Net").not_final, [])
}

///|
test "what is made of a doubtful crown is in doubt too" {
  let names = Array::makei(4, i => "c\{i + 1}")
  let model = opened([
    four_arcs,
    boundary(2, names, more=",\"crown\":-0.5"),
    reverse_normal(3, "Net"),
  ])
  made(model, 2)
  assert_eq(body(model, "Net").not_final, [doubt])
}
