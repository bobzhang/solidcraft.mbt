// The wall between a cone and the end of a turned part deleted. The shapes are the app's
// (0.70.0, pack 453800), the numbers closed forms.

///|
fn stepped(
  points : Array[(Double, Double)],
  angle : Double,
) -> @brep.Brep raise {
  let front : @values.Plane = { origin: ground.origin, x: ground.x, y: up, }
  @primitives.revolve_region(
    front,
    {
      outer: @values.Loop2::polygon(
        points.map(p => @values.Vec2::{ x: p.0, y: p.1, }),
      ),
      holes: [],
    },
    { x: 0.0, y: 0.0, },
    { x: 0.0, y: 1.0, },
    angle,
  ).brep
}

///|
/// A cylinder of radius 12 up to z = 6, a cone at 45° up to radius `r`, a neck to z = `top`.
fn necked(r : Double, top : Double, angle : Double) -> @brep.Brep raise {
  stepped(
    [(0.0, 0.0), (12.0, 0.0), (12.0, 6.0), (r, 18.0 - r), (r, top), (0.0, top)],
    angle,
  )
}

///|
test "a neck deleted all round: the cone runs on to its tip" {
  // 144π·6 and a cone 12 high, its tip at z = 18
  let whole = 144.0 * PI * (6.0 + 4.0)
  for top in [13.0, 25.0] {
    // the end before the tip and past it
    let b = necked(9.0, top, @values.TAU)
    let r = deleted(b, [(9.0, 0.0, 11.0)])
    check(r, whole, faces=3)
    let k = pick(r.body, 6.0, 0.0, 12.0)
    assert_eq(r.faces[k], [pick(b, 10.0, 0.0, 8.0)])
  }
  check(
    deleted(necked(9.0, 25.0, @values.TAU), [(9.0, 0.0, 11.0), (1.0, 0.0, 25.0)]),
    whole,
    faces=3,
  )
  // with a hole in the end there is no tip to run to
  let holed = cut(
    necked(9.0, 13.0, @values.TAU),
    rod((0.0, 0.0, 10.0), (0.0, 0.0, 1.0), 2.0, 9.0),
  )
  ignore(not_deleted(holed, [(9.0, 0.0, 11.0)]))
}

///|
test "a neck deleted in part of a turn: the end gets smaller" {
  // the cone from radius 12 at z = 6 to radius 5 at z = 13
  let full = 144.0 * PI * 6.0 + PI * (1728.0 - 125.0) / 3.0
  for angle in [PI / 4.0, PI / 2.0, 2.5] {
    let mid = (9.0 * @det.cos(angle / 2.0), -9.0 * @det.sin(angle / 2.0), 11.0)
    check(
      deleted(necked(9.0, 13.0, angle), [mid]),
      full * angle / (2.0 * PI),
      faces=6,
    )
    // past the tip nothing is left of the end: refused, as there
    ignore(not_deleted(necked(9.0, 25.0, angle), [mid]))
  }
  let mid = (-9.0 * 0.5.sqrt(), -9.0 * 0.5.sqrt(), 11.0)
  let most = necked(9.0, 13.0, 1.5 * PI)
  ignore(not_deleted(most, [(mid.0, mid.1, mid.2)]))
}
