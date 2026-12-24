// New in this port, not ported: blends of part of a rim, with the numbers SolidCraft's own app
// gives for the same designs.

///|
fn bosses(other : (Double, Double, Double, Double)) -> @brep.Brep raise {
  let block = @primitives.make_box(v3(-40.0, -40.0, 0.0), v3(80.0, 80.0, 20.0)).brep
  let one = with_pin(block, pin(8.0, 10.0, 0.0, 0.0, 20.0), Union)
  let (r, h, x, y) = other
  with_pin(one, pin(r, h, x, y, 20.0), Union)
}

///|
test "blends at the foot and the top of a boss that another stands against" {
  let b = bosses((3.0, 10.0, 0.0, 6.0))
  let foot = at_points([(0.0, -8.0, 20.0)])
  let top = at_points([(0.0, -8.0, 30.0)])
  measures("a", fillet(b, foot, 0.6).body, 130050.944053, 19700.0188153, 1.0e-9)
  measures("b", chamfer(b, foot, 0.6).body, 130055.793025, 19695.839986, 1.0e-9)
  measures("c", fillet(b, top, 1.2).body, 130034.078119, 19688.5562577, 2.0e-9)
  let made = chamfer(b, top, 1.2)
  measures("d", made.body, 130017.089925, 19679.7605688, 2.0e-9)
  // every face of the body is there, and the blend, in the two pieces of its arc
  assert_eq(made.faces.iter().filter(f => f is Blend(_)).count(), 2)
  // as large as the other stands out, and no larger; made to fit
  let most = fillet(b, foot, 1.0).body
  measures("most", most, 130057.460934, 19692.1494401, 4.0e-9)
  refused_too_large(() => fillet(b, foot, 1.2))
  let made = fillet_to_fit(b, foot, 1.5)
  measures("made to fit", made.body, 130057.460934, 19692.1494401, 4.0e-9)
  assert_eq(
    made.warning,
    "the radius is reduced to 1 mm, the largest that fits these edges",
  )
}

///|
test "a blend whose edge on the top misses the other boss" {
  let b = bosses((3.0, 10.0, 9.5, 0.0))
  let top = at_points([(-8.0, 0.0, 30.0)])
  measures(
    "within",
    fillet(b, top, 1.4).body,
    130225.999145,
    19762.0459036,
    3.0e-9,
  )
  refused_too_large(() => fillet(b, top, 2.0))
}
