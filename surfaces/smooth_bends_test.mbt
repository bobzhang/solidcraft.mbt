// New in this port, not ported: skins of two cones or two tori that run smoothly into one
// another, thickened, against Pappus' rule: each part's volume is its angle times the first
// moment of its profile about its own axis.

///|
const DEG : Double = 0.017453292519943295

///|
/// `chain` turned from its own plane about the line through `at` along `way`.
fn turned_about(
  chain : @values.Seg2,
  axis : (@values.Vec2, @values.Vec2),
  sweep : Double,
) -> @brep.Brep raise {
  @surfaces.revolve_sheet(
    @values.plane_xy,
    [[chain]],
    axis.0,
    axis.1,
    0.0,
    sweep * DEG,
    one_curve=(_, _) => true,
  ).body
}

///|
/// The first moment about `axis` of the band between `c` and `c` moved by `by` to its left (an
/// arc: outwards).
fn moment(
  c : @values.Seg2,
  by : Double,
  axis : (@values.Vec2, @values.Vec2),
) -> Double raise {
  let n = v(-axis.1.y, axis.1.x)
  let off = (p : @values.Vec2) => {
    (p.x - axis.0.x) * n.x + (p.y - axis.0.y) * n.y
  }
  match c {
    Line(a~, b~) => {
      let along = b - a
      let long = @det.hypot(along.x, along.y)
      let left = v(-along.y / long, along.x / long)
      let mid = (a + b).scale(0.5) + left.scale(0.5 * by)
      long * by * off(mid)
    }
    Arc(center~, radius~, start~, sweep~) => {
      let (from, to) = (radius, radius + by)
      let area = sweep * (to * to - from * from) / 2.0
      let out = (to * to * to - from * from * from) / 3.0
      let end = start + sweep
      let mean = v(
        @det.sin(end) - @det.sin(start),
        @det.cos(start) - @det.cos(end),
      )
      area * off(center) + out * (mean.x * n.x + mean.y * n.y)
    }
    _ => fail("a line or an arc")
  }
}

///|
/// The volumes of the thickened skin of both sides, whichever way it faces.
fn thickens_to(
  body : @brep.Brep,
  t : Double,
  seen : Array[Int32],
  want : (Double) -> Double raise,
) -> Unit raise {
  let one = tuple(@surfaces.thicken(body, t, false))
  let other = tuple(@surfaces.thicken(body, -t, false))
  assert_eq(one.2, seen)
  assert_eq(other.2, seen)
  let (x, y) = (one.0.unwrap(), other.0.unwrap())
  let (a, b) = (want(t).abs(), want(-t).abs())
  if !((near(x, a) && near(y, b)) || (near(x, b) && near(y, a))) {
    fail("\{x} \{y}, not \{a} \{b}")
  }
}

///|
test "two bends of a line or an arc, one after another, thickened" {
  let chains : Array[@values.Seg2] = [
    Line(a=v(0.0, 40.0), b=v(12.0, 44.0)),
    Arc(center=v(4.0, 30.0), radius=12.0, start=65.0 * DEG, sweep=65.0 * DEG),
  ]
  let first = (v(0.0, 0.0), v(1.0, 0.0))
  for tilt in [0.0, 12.0] {
    let way = v(@det.cos(tilt * DEG), @det.sin(tilt * DEG))
    // the second about an axis on the other side, and about one farther off on the same side
    for from in [v(0.0, 90.0), v(0.0, -35.0)] {
      let axis = (from, way)
      for c in chains {
        let body = @surfaces.stitch(
            [turned_about(c, first, 70.0), turned_about(c, axis, -50.0)],
            0.0,
          ).body
        thickens_to(body, 1.5, [10, 20, 12], s => {
          (moment(c, s, first).abs() * 70.0 + moment(c, s, axis).abs() * 50.0) *
          DEG
        })
      }
    }
  }
}

///|
test "two arcs that run into one another, turned about one axis, thickened" {
  // a bend and a counter-bend, and a bend that opens out
  let to = v(10.0 * @det.cos(-30.0 * DEG), 30.0 + 10.0 * @det.sin(-30.0 * DEG))
  let way = v(@det.cos(-30.0 * DEG), @det.sin(-30.0 * DEG))
  let one = @values.Seg2::Arc(
    center=v(0.0, 30.0),
    radius=10.0,
    start=-90.0 * DEG,
    sweep=60.0 * DEG,
  )
  let axis = (v(0.0, 0.0), v(1.0, 0.0))
  for
    next in [
      (
        @values.Seg2::Arc(
          center=to + way.scale(7.0),
          radius=7.0,
          start=150.0 * DEG,
          sweep=-55.0 * DEG,
        ),
        -1.0,
      ),
      (
        Arc(
          center=to - way.scale(25.0),
          radius=25.0,
          start=-30.0 * DEG,
          sweep=40.0 * DEG,
        ),
        1.0,
      ),
      (
        Arc(
          center=to - way.scale(6.0),
          radius=6.0,
          start=-30.0 * DEG,
          sweep=70.0 * DEG,
        ),
        1.0,
      ),
    ] {
    let (two, side) = next
    let body = turned([one, two], 100.0 * DEG).body
    assert_eq(body.faces.length(), 2)
    thickens_to(body, 1.5, [8, 18, 12], s => {
      (moment(one, s, axis).abs() + moment(two, s * side, axis).abs()) *
      100.0 *
      DEG
    })
  }
}
