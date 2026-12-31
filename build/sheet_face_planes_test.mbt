// A sketch on every flat face of a sheet: `every_flat_face_of_a_sheet_takes_an_attached_sketch`
// and `every_flat_face_of_a_folded_round_sheet_takes_an_attached_sketch` of
// `crates/engine/src/cmd/sheet_tests.rs`, by the plane such a sketch saves and where it lies when
// the design is opened again.

///|
fn across(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
/// The planes sketches on the flat faces of the first body save, each with the middle of its face.
fn planes_on(
  model : @build.Model,
) -> Array[(@json.Json, @values.Vec3, @values.Vec3)] raise {
  guard! model.bodies() is [shown, ..] && shown.brep is Some(brep)
  let out = []
  for i, face in brep.faces {
    guard face.surface is Plane(u_axis~, v_axis~, ..) else { continue }
    let (_, middle) = @tess.face_centre(brep, i)
    out.push((model.plane_of_face(shown, i), middle, across(u_axis, v_axis)))
  }
  out
}

///|
/// A sketch, step 60, on the face a saved plane names, as it was before faces had anchors.
fn on_that_face(saved : @json.Json) -> String {
  guard! saved is Object(fields)
  let plane : @json.Json = {
    "type": "face",
    "plane": fields["plane"],
    "at": fields["at"],
    "name": fields["name"],
  }
  "{\"id\":60,\"name\":\"On\",\"type\":\"sketch\",\"plane\":\{plane.stringify()},\"sketch\":{\"counters\":{},\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}],\"curves\":[],\"constraints\":[]}}"
}

///|
/// Where that sketch lies, without a word about it.
fn drawn_plane(model : @build.Model) -> @values.Plane raise {
  guard! model.features() is [.., on]
  @debug.assert_eq(on.reason(), None)
  assert_true(on.notes.is_empty())
  guard! on.outcome is Sketch(plane~, stored=false)
  plane
}

///|
/// Draws on every flat face; each sketch lies on its face. Gives how many there are.
fn drawn_on_all(make : (Array[String]) -> @build.Model raise) -> Int32 raise {
  let planes = planes_on(make([]))
  for one in planes {
    let (saved, middle, normal) = one
    let plane = drawn_plane(make([on_that_face(saved)]))
    let own = across(plane.x, plane.y)
    let along = own.x * normal.x + own.y * normal.y + own.z * normal.z
    assert_true(along.abs() > 1.0 - 1.0e-9)
    let off = middle - plane.origin
    assert_true((off.x * own.x + off.y * own.y + off.z * own.z).abs() < 1.0e-6)
  }
  planes.length()
}

///|
fn flanged_plate(w : String, more : Array[String]) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/98\",\"units\":\"mm\",\"next_id\":90,\"params\":[{\"name\":\"W\",\"expr\":\"\{w}\",\"unit\":\"mm\"}],\"sheet\":{\"active\":\"R\",\"rules\":[{\"name\":\"R\",\"thickness\":\"2.5\",\"k_factor\":\"0.44\",\"bend_radius\":\"2.5\"}]},\"features\":[{\"id\":1,\"name\":\"Base\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"counters\":{\"l\":5,\"p\":5},\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p2\",\"fixed\":false,\"pos\":[100,0]},{\"id\":\"p3\",\"fixed\":false,\"pos\":[100,60]},{\"id\":\"p4\",\"fixed\":false,\"pos\":[0,60]}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":2,\"b\":3,\"construction\":false},{\"id\":\"l3\",\"type\":\"line\",\"a\":3,\"b\":4,\"construction\":false},{\"id\":\"l4\",\"type\":\"line\",\"a\":4,\"b\":1,\"construction\":false}],\"constraints\":[{\"id\":\"k1\",\"type\":\"horizontal\",\"l\":0},{\"id\":\"k2\",\"type\":\"vertical\",\"l\":1},{\"id\":\"k3\",\"type\":\"horizontal\",\"l\":2},{\"id\":\"k4\",\"type\":\"vertical\",\"l\":3},{\"id\":\"d1\",\"type\":\"distance\",\"p\":1,\"q\":2,\"value\":100,\"param\":\"W\"}]}},{\"id\":2,\"name\":\"Plate\",\"type\":\"sheet_base\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"flip\":false,\"body_names\":[\"Body1\"]},{\"id\":3,\"name\":\"Flange\",\"type\":\"sheet_flange\",\"edges\":[[50,0,2.5]],\"height\":\"20\",\"angle\":\"90 deg\",\"position\":\"inside\"}\{more.map(f => "," + f).join("")}]}",
    ),
  )
}

///|
test "every flat face of a sheet takes a sketch, which follows it" {
  // The base: its two faces and three rims (the fourth edge bends); the flange: its two faces, its
  // far rim and two sides; the two ends of the bend.
  @debug.assert_eq(drawn_on_all(more => flanged_plate("100", more)), 12)
  guard! planes_on(flanged_plate("100", [])).filter(p => {
      (p.1.x - 100.0).abs() < 1.0e-6 && p.1.y > 10.0
    })
    is [(saved, _, _)]
  // The base's rim along x = W moves with it.
  let plane = drawn_plane(flanged_plate("120", [on_that_face(saved)]))
  assert_true((plane.origin.x - 120.0).abs() < 1.0e-9)
  assert_true((across(plane.x, plane.y).x - 1.0).abs() < 1.0e-9)
}

///|
test "every flat face of a folded round sheet takes a sketch" {
  let count = drawn_on_all(more => {
    round_plate([-20.0], [folded_at(30, 1, -20.0, "left"), ..more])
  })
  // Each piece's two caps.
  @debug.assert_eq(count, 4)
}
