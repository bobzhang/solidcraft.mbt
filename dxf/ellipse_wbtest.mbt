// Conics as the ellipses they lie on, with the shapes of solidcore-sweep/src/prism/tests.rs.

///|
fn quarters(c : Vec2, u : Vec2, v : Vec2) -> Array[Seg2] {
  let axes = [u, v, -u, -v]
  Array::makei(4, i => {
    let (a, b) = (axes[i], axes[(i + 1) % 4])
    Conic(a=c + a, apex=c + a + b, b=c + b, w=HALF_ROOT_2)
  })
}

///|
fn reversed(path : Array[Seg2]) -> Array[Seg2] raise {
  let out = []
  for seg in path {
    guard seg is Conic(a~, apex~, b~, w~) else { fail("a conic") }
    out.push(Seg2::Conic(a=b, apex~, b=a, w~))
  }
  out.rev()
}

///|
/// The path from each of its pieces, and the other way round.
fn every_order(path : Array[Seg2]) -> Array[Array[Seg2]] raise {
  let n = path.length()
  let out = []
  for path in [path, reversed(path)] {
    for turn in 0..<n {
      out.push(Array::makei(n, i => path[(i + turn) % n]))
    }
  }
  out
}

///|
test "four quarters are one ellipse from any of them and either way round" {
  for
    shape in [
      (vec2(3.0, -2.0), vec2(5.0, 0.0), vec2(0.0, 2.0)),
      (vec2(17.0, -11.0), vec2(12.0, 9.0), vec2(-4.8, 6.4)),
    ] {
    let (c, u, v) = shape
    for path in every_order(quarters(c, u, v)) {
      let (centre, major, ratio) = path_ellipse(path)
      let far = (a : Double, b : Double) => (a - b).abs() >= 1.0e-12
      assert_eq(centre, c)
      assert_false(far(@det.hypot(major.x, major.y), @det.hypot(u.x, u.y)))
      assert_false(far(ratio, @det.hypot(v.x, v.y) / @det.hypot(u.x, u.y)))
    }
  }
}

///|
test "unequal pieces are one ellipse" {
  // x²/225 + y²/400 = 1 in three pieces and in four.
  let three = [
    (15.0, 0.0, 15.0, 40.0, 0.4472135954999579),
    (-9.0, 16.0, -25.0, 0.0, 0.6),
    (-9.0, -16.0, 15.0, -40.0, 0.4472135954999579),
  ]
  let four = [
    (9.0, -16.0, 25.0, 0.0, 0.6),
    (9.0, 16.0, 0.0, 25.0, 0.8),
    (-9.0, 16.0, -25.0, 0.0, 0.6),
    (-9.0, -16.0, 0.0, -25.0, 0.8),
  ]
  for pieces in [three, four] {
    let through = (place : (Vec2) -> Vec2) => {
      pieces.mapi((i, piece) => {
        let next = pieces[(i + 1) % pieces.length()]
        Seg2::Conic(
          a=place(vec2(piece.0, piece.1)),
          apex=place(vec2(piece.2, piece.3)),
          b=place(vec2(next.0, next.1)),
          w=piece.4,
        )
      })
    }
    for path in every_order(through(p => p)) {
      assert_eq(path_ellipse(path), (vec2(0.0, 0.0), vec2(0.0, 20.0), 0.75))
    }
    let far = vec2(4503599627370496.0, 4503599627370496.0)
    for path in every_order(through(p => far + p)) {
      assert_eq(path_ellipse(path), (far, vec2(0.0, 20.0), 0.75))
    }
    for
      path in every_order(
        through(p => vec2(3.0 * p.x - 4.0 * p.y, 4.0 * p.x + 3.0 * p.y)),
      ) {
      assert_eq(path_ellipse(path), (vec2(0.0, 0.0), vec2(80.0, -60.0), 0.75))
    }
    // A weight or a control a little off is another curve.
    let path = through(p => p)
    guard path[0] is Conic(a~, apex~, b~, w~) else { fail("a conic") }
    for
      other in [
        Seg2::Conic(a~, apex~, b~, w=w + 1.0e-8),
        Conic(a~, apex=apex + vec2(1.0e-8, 0.0), b~, w~),
      ] {
      path[0] = other
      for path in every_order(path) {
        assert_true(
          (try path_ellipse(path) catch {
            _ => None
          } noraise {
            v => Some(v)
          })
          is None,
        )
      }
    }
  }
}

///|
test "each quarter of a turned ellipse is a part of it" {
  for c in [vec2(0.0, 0.0), vec2(50.0, 30.0), vec2(-123.4, 87.6)] {
    for degrees = 0; degrees < 360; degrees = degrees + 5 {
      let turn = from_angle(degrees.to_double() * (PI / 180.0))
      let u = turn.scale(20.0)
      let v = turn.perp().scale(10.0)
      let there = quarters(c, u, v)
      for seg in [..there, ..reversed(there)] {
        guard seg is Conic(a~, apex~, b~, w~) else { fail("a conic") }
        let arc = conic_ellipse(a, apex, b, w)
        let off = (p : Vec2, q : Vec2) => @det.hypot(p.x - q.x, p.y - q.y)
        assert_true(off(arc.centre, c) < 1.0e-12)
        assert_true((arc.ratio - 0.5).abs() < 1.0e-12)
        for end in [(arc.start, a), (arc.end, b)] {
          let p = arc.centre +
            arc.major.scale(@det.cos(end.0)) +
            arc.major.perp().scale(arc.ratio * @det.sin(end.0))
          assert_true(off(p, end.1) < 1.0e-12)
        }
      }
    }
  }
}

///|
test "a path that isn't one ellipse isn't taken for one" {
  let refused = (path : Array[Seg2]) => {
    try path_ellipse(path) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  let whole = quarters(vec2(3.0, -2.0), vec2(5.0, 0.0), vec2(0.0, 2.0))
  assert_false(refused(whole))
  assert_true(refused([]))
  assert_true(refused(whole[:3].to_owned()))
  assert_true(refused([whole[0], whole[1], whole[2], whole[2]]))
  assert_true(refused([..whole, ..whole]))
  guard whole[1] is Conic(a~, apex~, b~, w~) else { fail("a conic") }
  let moved = (apex : Vec2, w : Double) => {
    [whole[0], Seg2::Conic(a~, apex~, b~, w~), whole[2], whole[3]]
  }
  assert_false(refused(moved(apex, w)))
  assert_true(refused(moved(apex + vec2(1.0e-9, 0.0), w)))
  assert_true(refused(moved(apex, 0.7)))
  assert_true(refused(moved(vec2(@double.not_a_number, 0.0), w)))
}

///|
test "curves are written as what they are" {
  let quarter = quarters(vec2(3.0, -2.0), vec2(5.0, 0.0), vec2(0.0, 2.0))
  assert_true(
    polylines(quarter, true) is [Ellipse(t0=0.0, t1~, ratio=0.4, ..)] &&
    t1 == TAU,
  )
  guard polylines([quarter[0]], false) is [Ellipse(t0~, t1~, ..)] else {
    fail("a part of an ellipse")
  }
  assert_true(t0.abs() < 1.0e-12 && (t1 - PI / 2.0).abs() < 1.0e-12)
  let p = [vec2(0.0, 0.0), vec2(1.0, 2.0), vec2(3.0, 0.0), vec2(4.0, 1.0)]
  let conic = (w : Double) => {
    polylines([Conic(a=p[0], apex=p[1], b=p[2], w~)], false)
  }
  assert_true(conic(1.0) is [Spline(controls=[_, _, _], weight=None)])
  assert_true(conic(3.0) is [Spline(controls=[_, _, _], weight=Some(3.0))])
  assert_true(
    try {
      conic(-1.0) |> ignore
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    polylines(
      [
        Line(a=vec2(9.0, 9.0), b=p[0]),
        Bezier(p),
        Line(a=p[3], b=vec2(9.0, 9.0)),
      ],
      true,
    )
    is [
      Polyline(closed=false, ..),
      Spline(controls=[_, _, _, _], weight=None),
      Polyline(closed=false, ..),
    ],
  )
}
