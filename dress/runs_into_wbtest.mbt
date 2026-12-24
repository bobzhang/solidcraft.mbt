// New in this port, not ported: rounds of `canal_build.mbt` that end where their wall runs
// smoothly into the face they end on (`Draft::smooth_end`), and `beside_arc`. The bodies'
// sizes are the original application's (0.70.0) for the same designs.

///|
/// A ring about the X axis with a rounded tip, and a rib of 16 degrees on it whose side goes on
/// from the tip's; `bent`: the ring's own side bends away from there.
fn ribbed(bent : Bool) -> @brep.Brep raise Error {
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let low = v2(0.5000000000000001, 29.133974596215563)
  let far = v2(5.696152422706632, 32.133974596215566)
  let tip : @values.Seg2 = Arc(
    center=v2(0.0, 30.0),
    radius=1.0,
    start=PI,
    sweep=2.0 * PI / 3.0,
  )
  let sides : Array[@values.Seg2] = if bent {
    [
      Line(a=far, b=v2(-1.7165506286992596, 35.94256566067836)),
      Arc(center=v2(-26.0, 30.0), radius=25.0, start=0.24, sweep=-0.24),
    ]
  } else {
    [Line(a=far, b=v2(-1.0, 36.0)), Line(a=v2(-1.0, 36.0), b=v2(-1.0, 30.0))]
  }
  let turned = (segs : Array[@values.Seg2], angle : Double, start : Double) => {
    let region : @values.Region2 = { outer: { segs, }, holes: [], }
    @primitives.revolve_region(
      plane,
      region,
      v2(0.0, 0.0),
      v2(1.0, 0.0),
      angle,
      start~,
    ).brep
  }
  let ring = turned([tip, Line(a=low, b=far), ..sides], 2.0 * PI, 0.0)
  let top = v2(3.098076211353316, 30.633974596215563)
  let rib = turned(
    [
      tip,
      Line(a=low, b=top),
      Line(a=top, b=v2(1.0, 28.0)),
      Line(a=v2(1.0, 28.0), b=v2(-1.0, 28.0)),
      Line(a=v2(-1.0, 28.0), b=v2(-1.0, 30.0)),
    ],
    16.0 * PI / 180.0,
    -8.0 * PI / 180.0,
  )
  guard @boolean.boolean(ring, rib, Union).body is Some(made) else {
    raise Broken("no ribbed ring")
  }
  made
}

///|
test "a round that ends where its wall runs on smoothly" {
  // along the ring's cone and round its tip
  let picks = at_points([
    (1.799038105676658, -4.1590454135671395, 29.593145809716535),
    (-0.49999999999999994, -4.05466558784709, 28.850444758160357),
  ])
  let bent = fillet(ribbed(true), picks, 0.5).body
  measures("bent", bent, 5100.22656038, 4590.24411243, 1.0e-8)
  assert_eq(sizes(bent), (11, 28, 17))
  let plain = fillet(ribbed(false), picks, 0.5).body
  measures("plain", plain, 5133.8637663, 4463.46891156, 1.0e-8)
  assert_eq(sizes(plain), (10, 25, 16))
}

///|
test "an arc's contact on a wall with an uneven parameter" {
  let frame : @brep.Frame = {
    origin: v3(0.0, 0.0, 0.0),
    x_axis: v3(1.0, 0.0, 0.0),
    y_axis: v3(0.0, 1.0, 0.0),
  }
  let wall : @brep.Surface = Cylinder(frame~, radius=8.0)
  let arc = (z : Double) => {
    let e : DEdge = {
      curve: Circle(frame={ ..frame, origin: v3(0.0, 0.0, z), }, radius=8.0),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (0, 1),
      tolerance: 1.0e-7,
    }
    e
  }
  // the wall's parameter is a + a^2 / 4 at the angle a
  let (knots, points) = fitted(t => v3(t + 0.25 * t * t, 5.0, 0.0))
  let old : @brep.Curve2 = Spline(knots~, points=points.map(p => v2(p.x, p.y)))
  let made = beside_arc(
    wall,
    arc(5.0),
    old,
    arc(4.0),
    v2(0.0, 4.0),
    v2(1.25, 4.0),
  )
  for i in 0..<=20 {
    let t = i.to_double() / 20.0
    let (p, _) = pcurve_at(made, t)
    assert_true((p.x - (t + 0.25 * t * t)).abs() < 1.0e-9)
    assert_true((p.y - 4.0).abs() < 1.0e-12)
  }
  // one that rises isn't an arc of the wall
  let (knots, points) = fitted(t => v3(t + 0.25 * t * t, 5.0 + 0.1 * t, 0.0))
  let rising : @brep.Curve2 = Spline(
    knots~,
    points=points.map(p => v2(p.x, p.y)),
  )
  let refused = beside_arc(
    wall,
    arc(5.0),
    rising,
    arc(4.0),
    v2(0.0, 4.0),
    v2(1.25, 4.0),
  ) catch {
    NotCovered(_) => return
    e => raise e
  }
  fail("not refused: \{pcurve_breaks(refused).length()}")
}
