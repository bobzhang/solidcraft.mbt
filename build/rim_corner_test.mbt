// Picks on a round rim that a flush cut leaves in two pieces. New in this port. A box from z = 10 up
// touches the top of a cylinder of radius 5 and takes nothing away, but SolidCraft (0.70.0) keeps
// the point (3, 4, 10) on the rim, where the box's side x = 3 crosses it.

///|
fn apart(p : @values.Vec3, q : @values.Vec3) -> Double {
  let d = p - q
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
fn mirrored_through(
  pick : String,
  b : String,
  c : String,
) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        $|{"format":"solidcraft/98","name":"rim","units":"mm","next_id":9,"params":[],"features":[
        $|{"id":1,"name":"S1","suppressed":false,"type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"5","height":"10","operation":"new_body","body_names":["A"]},
        $|{"id":2,"name":"S2","suppressed":false,"type":"box","corner":["3","-30","10"],"length":"30","width":"60","height":"7","operation":"cut","body_names":[]},
        $|{"id":3,"name":"S3","suppressed":false,"type":"mirror","features":[],"bodies":["A"],"body_names":["Im"],"plane":{"type":"three_points","a":\{pick},"b":{"type":"point","p":\{b}},"c":{"type":"point","p":\{c}}}}]}
      ),
    ),
  )
}

///|
test "a corner on a cut rim is found where it was picked, or refused" {
  // The plane is x = 3, so that SolidCraft's image runs from x = 1 to 11. Without the point on the
  // rim the corner was taken at the seam, (4.089, 2.877, 10), and the image lay aslant.
  let model = mirrored_through(
    "{\"type\":\"vertex\",\"at\":[3,4,10],\"edges\":[\"F1:side|F1:top~1\",\"F1:side|F1:top~2\"]}",
    "[3,0,0]", "[3,9,0]",
  )
  guard! model.features() is [.., last]
  match last.reason() {
    Some(why) =>
      assert_true(
        why.contains("a corner whose edges are one here") ||
        why.contains("a corner picked on a rim that has it elsewhere here"),
      )
    None => {
      guard! model.bodies() is [_, image]
      guard! image.bounds() is Some((lo, hi))
      assert_true(apart(lo, @values.vec3(1, -5, 0)) < 1.0e-9)
      assert_true(apart(hi, @values.vec3(11, 5, 10)) < 1.0e-9)
    }
  }
}

///|
test "the centre of a cut rim doesn't depend on its pieces" {
  // The plane is x + z = 10: the image has its axis along x at y = 0, z = 10, from x = 0 to 10,
  // as SolidCraft has it from either piece.
  for
    pick in [
      "{\"type\":\"edge\",\"name\":\"F1:side|F1:top~1\",\"at\":[4,3,10]}", "{\"type\":\"edge\",\"name\":\"F1:side|F1:top~2\",\"at\":[-5,0,10]}",
    ] {
    let model = mirrored_through(pick, "[10,0,0]", "[10,5,0]")
    guard! model.features() is [.., last]
    assert_eq(last.reason(), None)
    guard! model.bodies() is [_, image]
    guard! image.bounds() is Some((lo, hi))
    assert_true(apart(lo, @values.vec3(0, -5, 5)) < 1.0e-9)
    assert_true(apart(hi, @values.vec3(10, 5, 15)) < 1.0e-9)
  }
}
