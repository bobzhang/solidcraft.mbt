///|
test "a body gets a look, another, and none; the others keep theirs" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"A\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[],\"appearances\":{\"bodies\":{\"Lid\":{\"name\":\"Steel\",\"color\":[1,2,3],\"opacity\":1.0}},\"faces\":[]}}",
  )
  let looks = () => {
    guard @json.parse(@utf8.decode(design.save())) is Object(root) &&
      root.get("appearances") is Some(Object(looks)) &&
      looks.get("bodies") is Some(Object(bodies)) else {
      fail("no looks")
    }
    bodies
  }
  design.set_body_look("Box", Some((255, 128, 0)), opacity=0.5)
  assert_eq(
    looks().get("Box"),
    Some({ "name": "Custom", "color": [255, 128, 0], "opacity": 0.5 }),
  )
  assert_true(looks().get("Lid") is Some(Object({ "name": "Steel", .. })))
  design.set_body_look("Box", Some((0, 0, 9)))
  assert_eq(looks().length(), 2)
  design.set_body_look("Box", None)
  assert_eq(looks().keys().to_array(), ["Lid"])
  let refused = try {
    design.set_body_look("Box", Some((256, 0, 0)))
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}

///|
test "a design without looks gets a place for them" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"A\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
  )
  design.set_body_look("Box", Some((255, 128, 0)))
  guard @json.parse(@utf8.decode(design.save()))
    is Object({ "appearances": Object({ "bodies": Object(bodies), .. }), .. }) else {
    fail("no looks")
  }
  assert_eq(bodies.length(), 1)
}
