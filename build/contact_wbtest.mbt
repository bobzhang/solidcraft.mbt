// New in this port, not ported: how much is looked at to tell whether two bodies touch.

///|
/// A rod with a thread cut into it, thousands of triangles on a few faces.
fn threaded_rod() -> @brep.Brep raise {
  let model = Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[{\"id\":1,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[\"0\",\"0\",\"0\"],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"8\",\"operation\":\"new_body\"},{\"id\":9,\"name\":\"Thread\",\"type\":\"thread\",\"face\":[5,0,4],\"modeled\":true,\"start_on_face\":true,\"cone_tip\":true,\"continuous_flanks\":true,\"designation\":\"M10\"}]}",
    ),
  )
  guard! model.own_bodies() is [{ shape: { brep: Some(brep), .. }, .. }]
  brep
}

///|
/// A ball beside a modelled thread took a minute when every triangle of the one was held
/// against every one of the other.
test "telling bodies apart looks at little of them" {
  let rod = threaded_rod()
  let faces = NearBody::of(rod, Ref(0)).faces
  let triangles = faces.fold(init=0, (n, f) => n + f.mesh.corners.length())
  assert_true(triangles > 5000)
  let ball = (x : Double, y : Double, z : Double, r : Double) => {
    @primitives.make_sphere(@values.vec3(x, y, z), r).brep
  }
  // in the corner of the rod's box, well clear of it
  let work = Ref(0)
  assert_true(!come_within(rod, ball(5.0, -5.75, 8.0, 1.75), 1.0e-3, work~))
  assert_true(work.val < 20000, msg="\{work.val}")
  // it touches the end of the rod: told at once
  let work = Ref(0)
  assert_true(come_within(rod, ball(1.0, 1.0, 9.0, 1.0), 1.0e-3, work~))
  assert_true(work.val < 200000, msg="\{work.val}")
}
