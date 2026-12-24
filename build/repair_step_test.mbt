// The holes of open parts patched; the volumes are worked out by hand. The web app 0.70.0 gives
// the same but where a hole has holes of its own, which it covered; SolidCraft's test
// `repair_flat_face_with_a_hole_saved.rs` has that part as it is here.

///|
fn repair(id : Int32, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Repair\{id}\",\"type\":\"repair\",\"body\":\"Body1\",\"gap\":\"0.2\"\{more}}"
}

///|
fn without(id : Int32, points : String) -> String {
  "{\"id\":\{id},\"name\":\"Open\{id}\",\"type\":\"delete_face\",\"faces\":[\{points}],\"heal\":false}"
}

///|
const PATCH : String = ",\"patch_holes\":true"

///|
test "flat holes are patched and the part is solid" {
  let block = box(1, "0,0,0", "20 20 10", "new_body")
  near(after([block, without(2, "[1,1,10]"), repair(3, PATCH)]), 4000.0)
  near(after([block, without(2, "[1,1,10],[1,1,0]"), repair(3, PATCH)]), 4000.0)
  // A floor with a bore through it is one face with a hole.
  let bore = cylinder(4, "10,10,-1", "3", "19", "cut")
  let model = opened([block, bore, without(2, "[1,1,0]"), repair(3, PATCH)])
  made(model, 3)
  let part = body(model, "Body1")
  near(volume(part), 4000.0 - 90.0 * PI)
  assert_false(part.is_surface())
  // Seven faces, the bore in two halves.
  guard! part.shape.brep is Some(brep)
  assert_eq(brep.faces.filter(f => f.loops.length() == 2).length(), 2)
}

///|
test "what a repair says when it can't" {
  let block = box(1, "0,0,0", "20 20 10", "new_body")
  let open = [block, without(2, "[1,1,10]")]
  assert_eq(
    reason(opened([..open, repair(3, "")]), 2),
    "invalid input: nothing sewn: the free edges bound holes (a loop of 4 edges around faces 1, 2, 3, 4); patch them to close the part",
  )
  let rod = cylinder(1, "0,0,0", "3", "9", "new_body")
  let model = opened([rod, without(2, "[1,1,9]"), repair(3, PATCH)])
  assert_true(model.features()[2].outcome is NotCovered(_))
  let slab = box(1, "0,0,0", "20 20 0.1", "new_body")
  let model = opened([slab, without(2, "[20,1,0.05]"), repair(3, PATCH)])
  assert_true(model.features()[2].outcome is NotCovered(_))
}
