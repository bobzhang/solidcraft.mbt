// The test is solidcore-ops/tests/blend.rs's `a_round_is_split_where_a_mitred_end_turns_its_
// rail`; what the rounds take is worked out from their shape: the space between the bar's edge
// and a ball that rolls along it, the bar's top going on straight past its ends.

///|
fn point(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// The tests' `bar_with_a_bending_top`: a bar along x under a top that is flat up to y = 0 and a
/// parabola from there, one smooth face; its end on x = z tan(lean) + y tan(skew).
fn bending_bar(lean : Double, skew : Double) -> @brep.Brep raise {
  let at = @values.vec2
  let segs : Array[@values.Seg2] = [
    Line(a=at(-8.0, 0.0), b=at(8.0, 0.0)),
    Line(a=at(8.0, 0.0), b=at(8.0, 4.0)),
    Conic(a=at(8.0, 4.0), apex=at(4.0, 10.0), b=at(0.0, 10.0), w=1.0),
    Conic(a=at(0.0, 10.0), apex=at(-4.0, 10.0), b=at(-8.0, 10.0), w=1.0),
    Line(a=at(-8.0, 10.0), b=at(-8.0, 0.0)),
  ]
  let across = point(0.0, 1.0, 0.0)
  let up = point(0.0, 0.0, 1.0)
  let section = (x : Double) => {
    @loft.Profile::new(
      { origin: point(x, 0.0, 0.0), x: across, y: up, },
      { outer: { segs, }, holes: [], },
      joins=[[false, false, false, true, false]],
    )
  }
  let bar = @loft.loft([section(-20.0), section(20.0)]).brep
  let turn = (lean + skew) * 0.017453292519943295
  let (s, c) = (@det.sin(turn), @det.cos(turn))
  let (x, y) = if lean == 0.0 {
    (point(s, c, 0.0), up)
  } else {
    (across, point(s, 0.0, c))
  }
  let far = 60.0
  let square : Array[@values.Seg2] = [
    Line(a=at(-far, -far), b=at(far, -far)),
    Line(a=at(far, -far), b=at(far, far)),
    Line(a=at(far, far), b=at(-far, far)),
    Line(a=at(-far, far), b=at(-far, -far)),
  ]
  let beyond = @extrude.extrude_region(
      { origin: point(0.0, 0.0, 0.0), x, y, },
      { outer: { segs: square, }, holes: [], },
      0.0,
      far,
    ).brep
  @boolean.boolean(bar, beyond, Difference).body.unwrap()
}

///|
test "a round is split where a mitred end turns its rail" {
  for
    row in [
      (0.0, 20.0, 0.3, 2, 0.499576636),
      (0.0, 20.0, 1.0, 2, 5.636796452),
      (30.0, 0.0, 1.0, 1, 11.283623674),
    ] {
    let (lean, skew, r, faces, taken) = row
    let bar = bending_bar(lean, skew)
    assert_eq(bar.faces.length(), 6)
    let slope = (degrees : Double) => {
      let (s, c) = @det.sin_cos(degrees * 0.017453292519943295)
      s / c
    }
    let edge = point(10.0 * slope(lean) - 4.0 * slope(skew), -4.0, 10.0)
    let made = @dress.fillet(bar, @dress.EdgePicks::at([edge]), r)
    let rounds = made.faces.iter().filter(f => f is Blend(..)).count()
    assert_eq((lean, skew, r, rounds), (lean, skew, r, faces))
    let (before, _) = @dress.measure(bar)
    let (after, _) = @dress.measure(made.body)
    guard (before - after - taken).abs() < 1.0e-7 * taken else {
      fail("\{lean} \{skew} \{r}: \{before - after}, want \{taken}")
    }
    // its parts lie on one surface, so they are shown as one face
    let shown = @counts.merged(made.body)
    assert_eq((shown.faces, shown.edges, shown.vertices), (7, 15, 10))
  }
}
