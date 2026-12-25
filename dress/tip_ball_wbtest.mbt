// New in this port, not ported: shells whose walls go round the point of a drilled hole. The
// volumes and areas are SolidCraft's.

///|
fn drilled_block(
  size : @values.Vec3,
  at_ : (Double, Double),
  diameter : Double,
  depth : Double,
) -> @brep.Brep raise {
  hole(block_of(size.x, size.y, size.z), {
    position: v3(at_.0, at_.1, size.z),
    direction: v3(0.0, 0.0, -1.0),
    diameter,
    depth: Some(depth),
    kind: Drilled(tip_angle=118.0 * PI / 180.0),
  }).body
}

///|
test "a shell round a drilled hole's point" {
  let body = drilled_block(
    v3(57.310893, 36.329094, 18.60594),
    (21.576216, 18.469714),
    8.976091,
    10.049216,
  )
  let made = shell(body, FacePicks::at([]), 1.891749)
  measures("closed", made.body, 13567.0224189, 14369.2745357, 1.0e-9)
}

///|
test "a drilled hole's point that comes out at the opening" {
  let body = drilled_block(
    v3(53.775612, 42.486168, 14.431141),
    (16.624092, 16.277555),
    7.913826,
    10.68395,
  )
  let made = shell(body, FacePicks::at([v3(1.5, 1.5, 0.0)]), 2.143884)
  measures("open", made.body, 10458.3947287, 10167.9266971, 1.0e-9)
  let body = drilled_block(
    v3(66.059709, 37.510965, 15.456811),
    (20.199391, 18.568893),
    9.502802,
    9.066721,
  )
  let made = shell(
    body,
    FacePicks::at([v3(63.059709, 34.510965, 0.0)]),
    2.719355,
  )
  measures("the ball alone", made.body, 14470.6094864, 11200.3494665, 1.0e-9)
}
