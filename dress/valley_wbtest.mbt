// New in this port, not ported: a post as wide as the bar it stands on, blended round its foot
// and along the bar. The first numbers are those of the body in the design SolidCraft 0.67.1 saved
// (crates/engine/src/tests/fixtures/chamfer-post-seam-0.67.1.sc), the others its app's for
// designs made from it.

///|
/// A bar with round ends, a post on one of them: its seam comes down on the bar's edge.
fn bar_and_post() -> @brep.Brep raise {
  let bar = @primitives.make_box(v3(-25.0, -10.0, 0.0), v3(50.0, 20.0, 10.0)).brep
  let one = with_pin(bar, pin(10.0, 10.0, -25.0, 0.0, 0.0), Union)
  let both = with_pin(one, pin(10.0, 10.0, 25.0, 0.0, 0.0), Union)
  let post = pin(10.0, 20.0, 25.0, 0.0, 0.0)
  with_pin(post, both, Union)
}

///|
test "a foot chamfered with the edges it ends at" {
  let body = bar_and_post()
  let all = at_points([
    (0.0, -10.0, 10.0),
    (0.0, 10.0, 10.0),
    (-35.0, 0.0, 10.0),
    (15.0, 0.0, 10.0),
  ])
  let made = chamfer(body, all, 1.0).body
  measures("all", made, 16230.6539244410, 4799.48702688, 4.0e-9)
  // the foot alone, and after the edges
  let foot = at_points([(15.0, 0.0, 10.0)])
  let made = chamfer(body, foot, 1.0).body
  measures("foot", made, 16296.972916842, 4870.69989397, 4.0e-9)
  assert_eq(counted(made).0, 8)
  let edges = at_points([
    (0.0, -10.0, 10.0),
    (0.0, 10.0, 10.0),
    (-35.0, 0.0, 10.0),
  ])
  let made = chamfer(chamfer(body, edges, 1.0).body, foot, 1.0).body
  measures("turns", made, 16230.6539244410, 4799.48702688, 4.0e-9)
}
