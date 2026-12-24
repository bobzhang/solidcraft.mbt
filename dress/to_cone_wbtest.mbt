// New in this port, not ported: rounds that meet beside a curved face, and chamfers that end at a
// boss's own chamfer, with the numbers SolidCraft's own app gives for the same designs.

///|
fn counted(b : @brep.Brep) -> (Int32, Int32, Int32) raise {
  let c = @counts.merged(b)
  (c.faces, c.edges, c.vertices)
}

///|
test "two rounds meet beside a bulging wall" {
  // the example fuzz_seed_73_boolean_join: a block whose end is an arc
  let segs : Array[@values.Seg2] = [
    Line(a=v2(0.0, 0.0), b=v2(45.0, 0.0)),
    Line(a=v2(45.0, 0.0), b=v2(45.0, 25.0)),
    Line(a=v2(45.0, 25.0), b=v2(0.0, 25.0)),
    Arc(
      center=v2(2.8125, 12.5),
      radius=12.8125,
      start=@det.atan2(12.5, -2.8125),
      sweep=2.0 * @det.atan2(12.5, 2.8125),
    ),
  ]
  let block = @extrude.extrude_region(
      flat_xy,
      { outer: { segs, }, holes: [], },
      0.0,
      27.5,
    ).brep
  let edges = at_points([(0.0, 25.0, 13.75), (22.5, 25.0, 0.0)])
  let made = fillet(block, edges, 3.0)
  measures("3", made.body, 35972.084978099, 6672.52705601, 2.0e-9)
  assert_eq(counted(made.body), (8, 18, 12))
  assert_eq(made.faces.iter().filter(f => f is Blend(_)).count(), 2)
  let made = fillet(block, edges, 1.0)
  measures("1", made.body, 36052.967958976, 6716.13867331, 2.0e-9)
}

///|
/// A post with a chamfer round its foot, and an arm from it as low as that.
fn armed(
  post : (Double, Double),
  arm : (Double, Double, Double),
  foot : Double,
) -> @brep.Brep raise {
  let (r, h) = post
  let (length, half, high) = arm
  let box_ = @primitives.make_box(
      v3(0.0, -half, 0.0),
      v3(length, 2.0 * half, high),
    ).brep
  let body = with_pin(pin(r, h, 0.0, 0.0, 0.0), box_, Union)
  chamfer(body, at_points([(-r, 0.0, 0.0)]), foot, tangent_chain=true).body
}

///|
test "chamfers that end at a boss's chamfer" {
  let body = armed((16.1, 18.5), (28.1, 5.2, 12.7), 5.7)
  let edges = at_points([(19.25, -5.2, 0.0), (19.25, 5.2, 0.0)])
  let made = chamfer(body, edges, 4.1).body
  measures("beside", made, 15125.3973693787, 3677.45095824514, 4.0e-9)
  assert_eq(counted(made), (10, 24, 16))
}

///|
test "a chamfer higher than the one it ends at is refused" {
  let body = armed((22.7, 21.2), (55.7, 9.2, 12.1), 1.7)
  let edges = at_points([(38.35, -9.2, 0.0), (38.35, 9.2, 0.0)])
  let made = Some(chamfer(body, edges, 4.7)) catch {
    NotCovered(why) => {
      assert_true(why.contains(BESIDE_CURVED))
      None
    }
    e => raise e
  }
  assert_true(made is None)
}
