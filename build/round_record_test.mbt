// The faces constant rounds made go on to the next Fillet (`Body::rounds` of
// crates/kernel-solidcore/src/body.rs). Volumes and counts are the web app 0.70.0's.

///|
test "a corner of earlier rounds is rounded anew only while they are the last change" {
  let block = boxed(1, "Body1", "0,0,0", "30 20 16")
  let round = (id : Int32, radius : String, edges : String) => {
    step_of(
      id,
      "fillet",
      "\"radius\":\"\{radius}\",\"edges\":[\{edges}],\"body\":\"Body1\"",
    )
  }
  let rims = round(2, "1", "[15,0,16],[0,10,16]")
  let measured = fn(model : @build.Model) -> (Double, Int32) raise {
    guard body(model, "Body1").shape.brep is Some(brep) else {
      fail("no record")
    }
    (@dress.measure(brep).0, brep.faces.length())
  }
  let model = opened([block, rims, round(3, "2", "[0,0,8]")])
  made(model, 2)
  let (volume, faces) = measured(model)
  assert_true((volume - 9575.79490281).abs() < 1.0e-9 * volume, msg="\{volume}")
  assert_eq(faces, 10)
  // a chamfer elsewhere since: the app refuses it, and so it is here
  let bevel = step_of(
    3, "chamfer", "\"distance\":\"1\",\"edges\":[[15,20,0]],\"body\":\"Body1\"",
  )
  let model = opened([block, rims, bevel, round(4, "2", "[0,0,8]")])
  made(model, 2)
  assert_true(!(model.features()[3].outcome is Made), msg=reason(model, 3))
  let (volume, faces) = measured(model)
  assert_true((volume - 9574.36577851).abs() < 1.0e-9 * volume, msg="\{volume}")
  assert_eq(faces, 9)
}
