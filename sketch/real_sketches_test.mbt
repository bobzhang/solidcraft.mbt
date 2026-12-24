// Sketches in designs that SolidCraft itself saved, from its test designs (MIT OR
// Apache-2.0): opened, saved, and the same again. Each says which design it is from.

///|
/// The sketch in `text` opens without a repair or a field left over, solves where it is
/// and is saved as it was: its text too where the design has it in the order it is
/// written in, and not sorted by name.
fn check_real(text : String, in_order~ : Bool = true) -> Unit raise {
  let opened = @sketch.Sketch::open(text)
  assert_true(opened.notes.is_empty() && opened.unknown.is_empty())
  let sk = opened.sketch
  assert_eq(saved(sk), @json.parse(text))
  if in_order {
    assert_eq(@jsontext.compact(sk.save()), text)
  }
  let places = sk.points.map(p => p.pos)
  assert_true(sk.solve().ok())
  for i, p in sk.points {
    assert_true(dist(p.pos, places[i]) < 1.0e-6)
  }
}

///|
/// A circle from the first format, whose one counter is no longer read.
/// `apps/solidcraft-cli/tests/corpus/m0-box-fillet-hole.solidcraft`
test "a real sketch: a circle from the first format, whose one counter is no longer read" {
  let text =
    #|{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"c1.center","pos":[20.0,15.0],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":1,"r":5.0,"construction":false}],"constraints":[],"next_id":2}
  let opened = @sketch.Sketch::open(text)
  assert_eq(opened.unknown, ["next_id"])
  let sk = opened.sketch
  sk.add_circle(v(0.0, 0.0), 1.0) |> ignore
  assert_eq(sk.curves.map(c => c.id), ["c1", "c2"])
  check_real(@jsontext.compact(sk.save()))
}

///|
/// An offset rectangle.
/// `crates/engine/src/tests/fixtures/sketch-offsets-0.46.2.sc`
test "a real sketch: an offset rectangle" {
  let text =
    #|{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[70.0,-20.0],"fixed":false},{"id":"p2","pos":[90.0,-20.0],"fixed":false},{"id":"p3","pos":[90.0,0.0],"fixed":false},{"id":"p4","pos":[70.0,0.0],"fixed":false},{"id":"p5","pos":[71.0,-19.0],"fixed":true},{"id":"p6","pos":[89.0,-19.0],"fixed":true},{"id":"p7","pos":[89.0,-1.0],"fixed":true},{"id":"p8","pos":[71.0,-1.0],"fixed":true}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":8,"construction":false},{"id":"l8","type":"line","a":8,"b":5,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"horizontal","l":2},{"id":"k3","type":"vertical","l":1},{"id":"k4","type":"vertical","l":3},{"id":"k5","type":"parallel","a":0,"b":4},{"id":"k6","type":"parallel","a":1,"b":5},{"id":"k7","type":"parallel","a":2,"b":6},{"id":"k8","type":"parallel","a":3,"b":7},{"id":"k9","type":"offset_distance","output":"l5","value":1.0,"reverse":false,"param":"d3"}],"offsets":[{"sources":[["l1",true],["l2",true],["l3",true],["l4",true]],"outputs":["l5","l6","l7","l8"],"distance":1.0,"closed":true}],"counters":{"k":9,"l":8,"p":8}}
  check_real(text)
}

///|
/// An ellipse with its axes.
/// `crates/engine/src/tests/fixtures/loft-ellipses-four-rails-0.69.0.sc`
test "a real sketch: an ellipse with its axes" {
  let text =
    #|{"constraints":[{"id":"k1","l":1,"p":1,"type":"midpoint"},{"id":"k2","l":2,"p":1,"type":"midpoint"},{"a":2,"b":1,"id":"k3","type":"perpendicular"},{"c":0,"id":"k4","p":4,"type":"point_on_curve"}],"counters":{"e":1,"k":4,"l":2,"p":5},"curves":[{"c":1,"construction":false,"id":"e1","m":2,"r":24.0,"type":"ellipse"},{"a":3,"b":2,"construction":true,"id":"l1","type":"line"},{"a":5,"b":4,"construction":true,"id":"l2","type":"line"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[40.0,0.0]},{"fixed":false,"id":"p3","pos":[-40.0,0.0]},{"fixed":false,"id":"p4","pos":[0.0,24.0]},{"fixed":false,"id":"p5","pos":[0.0,-24.0]}]}
  check_real(text, in_order=false)
}

///|
/// A conic.
/// `crates/engine/src/tests/fixtures/lofts-through-curved-sections-0.69.0.sc`
test "a real sketch: a conic" {
  let text =
    #|{"constraints":[],"counters":{"l":1,"n":1,"p":3},"curves":[{"a":1,"apex":3,"b":2,"construction":false,"id":"n1","rho":0.5,"type":"conic"},{"a":2,"b":1,"construction":false,"id":"l1","type":"line"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[20.0,0.0]},{"fixed":false,"id":"p2","pos":[-20.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,40.0]}]}
  check_real(text, in_order=false)
}

///|
/// A control spline, and a point placed by formulas.
/// `crates/engine/src/tests/fixtures/spline-corner-side-0.69.0.sc`
test "a real sketch: a control spline, and a point placed by formulas" {
  let text =
    #|{"constraints":[{"c":0,"id":"k1","p":4,"type":"point_on_curve"}],"counters":{"k":1,"p":3,"s":1},"curves":[{"construction":false,"control":true,"degree":1,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[3.055,4.053]},{"fixed":false,"id":"p2","pos":[-3.516,-3.571]},{"fixed":false,"id":"p3","pos":[0.436,-4.863]},{"exprs":{"x":"-3.516 mm + T * -2.992","y":"-3.571 mm + T * -1.962"},"fixed":true,"id":"q","pos":[-3.516,-3.571]}]}
  check_real(text, in_order=false)
}

///|
/// Two circles projected from a face.
/// `crates/engine/src/tests/fixtures/torus-rounds-used-0.69.0.sc`
test "a real sketch: two circles projected from a face" {
  let text =
    #|{"constraints":[],"counters":{"c":2,"j":1,"p":1},"curves":[{"c":1,"construction":false,"id":"c1","link":"j1","r":3.9999999999999964,"type":"circle"},{"c":1,"construction":false,"id":"c2","link":"j1","r":2.999999999999996,"type":"circle"}],"links":[{"curve_edges":["F3:+z|F7:blend(F3:+z|F5:side)","F5:side|F7:blend(F3:+z|F5:side)"],"face_name":"F7:blend(F3:+z|F5:side)","id":"j1","kind":"project","source":{"at":[33.28904008232,10.000266724914733,3.711836172123909],"body":"Plate","type":"face"}}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":true,"id":"p1","link":"j1","pos":[30.000000000000004,10.000000000000004]}]}
  check_real(text, in_order=false)
}

///|
/// 3D curves joined end to end.
/// `crates/ui-egui/tests/fixtures/sketch3d-0.69.0.sc`
test "a real sketch: 3D curves joined end to end" {
  let text =
    #|{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true}],"curves":[],"constraints":[],"wires":[{"id":"w1","pts":[[0.0,0.0,0.0],[30.0,0.0,0.0]],"space":"component","fit":[[0.0,0.0,0.0],[30.0,0.0,0.0]]},{"id":"w2","pts":[[30.0,0.0,0.0],[30.0,20.0,15.0]],"space":"component","fit":[[30.0,0.0,0.0],[30.0,20.0,15.0]]}],"wire_constraints":[{"id":"k1","type":"coincident","a":{"wire":"w2","index":0},"b":{"wire":"w1","index":1}}],"wires_joined":true,"counters":{"k":1,"w":2},"view":{"three_d":true}}
  check_real(text)
}
