///|
test "a hole that touches the line two parts of a flat meet in, or only just crosses it, is one hole" {
  let strip = (from : Double, to : Double) => {
    polygon([v2(from, 0.0), v2(to, 0.0), v2(to, 100.0), v2(from, 100.0)])
  }
  let (panel, bend) = (strip(0.0, 195.0), strip(195.0, 200.0))
  for start in [0.0, 1.0, 3.0] {
    for past in [0.0, 1.0e-10, -1.0e-8, 1.0e-6, -1.0e-6, 1.0e-5, 1.0e-3, 0.1] {
      let disc : @values.Region2 = {
        outer: {
          segs: [
            Arc(
              center=v2(192.0 + past, 50.0),
              radius=3.0,
              start~,
              sweep=2.0 * PI,
            ),
          ],
        },
        holes: [],
      }
      assert_eq(common(bend, disc).length(), if past >= 1.0e-6 { 1 } else { 0 })
      let apart = [..minus([panel], [disc]), ..minus([bend], [disc])]
      let ways = [union_all(apart), minus(union_all([panel, bend]), [disc])]
      if past <= 0.0 {
        ways.push(union_all([..minus([panel], [disc]), bend]))
      }
      for parts in ways {
        guard parts is [{ outer, holes: [_], }] else { fail("not one hole") }
        assert_eq(outer.segs.length(), 4)
      }
    }
  }
}

///|
/// The ellipse about `c` with the half axes `rx` and `ry`, of four conics.
fn ellipse_round(c : @values.Vec2, rx : Double, ry : Double) -> @values.Region2 {
  let w = 0.5.sqrt()
  let ways = [v2(1, 0), v2(0, 1), v2(-1, 0), v2(0, -1)]
  let at = (p : @values.Vec2) => v2(c.x + rx * p.x, c.y + ry * p.y)
  let segs = ways.mapi((i, p) => {
    let q = ways[(i + 1) % 4]
    (Conic(a=at(p), apex=at(p + q), b=at(q), w~) : @values.Seg2)
  })
  { outer: { segs, }, holes: [], }
}

///|
test "an ellipse that only touches a line within its run is cut there once" {
  // the corner of the cell (0 to 3, 0 to 3) lies on the ellipse, which touches the line there
  let round = ellipse_round(v2(1.5, 1.5), 4.5.sqrt(), 4.5.sqrt())
  let line : @values.Seg2 = Line(a=v2(-2, 2), b=v2(2, -2))
  let met = []
  for s in round.outer.segs {
    met.append(meetings(line, s))
  }
  guard met is [p] else { fail("\{met.length()} meetings") }
  assert_true(p.dist2(v2(0, 0)) < 1.0e-8)
}

///|
test "two ellipses that only touch meet once" {
  let (a, b) = (
    ellipse_round(v2(1.5, 1), 4.5.sqrt(), 2.0.sqrt()),
    ellipse_round(v2(-1.5, -1), 4.5.sqrt(), 2.0.sqrt()),
  )
  let met = []
  for s in a.outer.segs {
    for t in b.outer.segs {
      met.append(meetings(s, t))
    }
  }
  guard met is [p] else { fail("\{met.length()} meetings") }
  assert_true(p.dist2(v2(0, 0)) < 1.0e-7)
}

///|
test "a point beside a conic lies on its own side of it" {
  let round = ellipse_round(v2(0, 0), 3, 2)
  for i in 0..<40 {
    let (s, c) = @det.sin_cos(TAU * (i.to_double() + 0.3) / 40.0)
    assert_true(round.has(v2(3.0 * c, 2.0 * s).scale(1.0 - 1.0e-9)))
    assert_false(round.has(v2(3.0 * c, 2.0 * s).scale(1.0 + 1.0e-9)))
  }
}
