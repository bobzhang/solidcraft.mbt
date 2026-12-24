// A solve with geometry held moves the rest as little as it can. Ported from
// `crates/sketch/src/least_motion_tests.rs`.

///|
/// A level construction line from the origin to (`length`, 0) and a line to
/// (10, 10) at 45 degrees from it.
fn angled(length : Double) -> (@sketch.Sketch, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let reference = sk.add_line(v(0.0, 0.0), v(length, 0.0), a=0)
  sk.curves[reference].construction = true
  let line = sk.add_line(v(0.0, 0.0), v(10.0, 10.0), a=0)
  hold_all(sk, [
    Horizontal(l=reference),
    Angle(a=reference, b=line, value=PI / 4.0, flip=false),
  ])
  |> ignore
  (sk, reference, line)
}

///|
test "an existing short angular reference still solves" {
  solved(angled(1.0e-7).0) |> ignore
}

///|
test "dragging an angular constrained line keeps its construction reference" {
  let from = v(10.0, 10.0)
  let near_target = v(11.0, 11.0)
  for
    target in [
      near_target,
      v(10.0, 20.0),
      v(-10.0, 20.0),
      v(-10.0, -10.0),
      v(10.0, -10.0),
    ] {
    let (sk, reference, line) = angled(20.0)
    solved(sk) |> ignore
    let end = ends(sk, line).1
    for step in 1..<=20 {
      let before = positions(sk)
      sk.points[end].pos = from + (target - from).scale(step.to_double() / 20.0)
      let report = sk.solve_with(
        hold={ points: [end], radii: [], },
        reference=before,
        analysis=StatusOnly,
      )
      if target == near_target {
        assert_true(report.ok(), msg="a compatible drag must still solve")
      }
      if report.ok() {
        let (a, b) = line_pts(sk, reference)
        assert_true(dist(a, b) > 1.0e-4, msg="collapsed at step \{step}")
      }
    }
  }
}

///|
/// A rectangle with a divider whose ends are held on the bottom and top sides: the
/// corners and the divider's two ends.
fn divided() -> (@sketch.Sketch, Array[Int32], Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let c = []
  for p in [v(0.0, 0.0), v(40.0, 0.0), v(40.0, 30.0), v(0.0, 30.0)] {
    c.push(sk.add_point(p))
  }
  let sides = []
  for i in 0..<4 {
    sides.push(sk.add_line_pts(c[i], c[(i + 1) % 4]))
  }
  let bottom = sk.add_point(v(20.0, 0.0))
  let top = sk.add_point(v(20.0, 30.0))
  sk.add_line_pts(bottom, top) |> ignore
  hold_all(sk, [
    PointOnCurve(p=bottom, c=sides[0]),
    PointOnCurve(p=top, c=sides[2]),
  ])
  |> ignore
  (sk, c, bottom, top)
}

///|
fn drag_to(sk : @sketch.Sketch, p : Int32, to : @values.Vec2) -> Unit raise {
  let reference = positions(sk)
  sk.points[p].pos = to
  let rep = sk.solve_with(
    hold={ points: [p], radii: [], },
    reference~,
    analysis=StatusOnly,
  )
  assert_true(rep.ok(), msg=@debug.to_string(rep))
}

///|
/// Dragging the top-left corner tilts the top side: the divider's top end slides
/// along with it, the far corner stays.
test "a point held on a line slides instead of swinging the line" {
  let (sk, c, bottom, top) = divided()
  let before = positions(sk)
  drag_to(sk, c[3], v(1.0, 31.0))
  fn moved(i : Int32) {
    dist(at(sk, i), before[i])
  }

  // The top side through (1, 31) and (40, 30) passes x = 20 at y ≈ 30.51: the
  // divider's end needs about half a millimetre. The far corner needs nothing.
  assert_true(moved(top) < 0.6, msg="divider end moved \{moved(top)}")
  assert_true(moved(c[2]) < 0.3, msg="far corner moved \{moved(c[2])}")
  assert_true(
    moved(c[1]) < 1.0e-6 && moved(bottom) < 1.0e-6,
    msg="the bottom has no reason to move",
  )
}

///|
/// Dragging the top-right corner down: the top side turns about its other corner,
/// which stays, and the divider's end slides down with it.
test "the far corner stays when the side a point is held on turns" {
  let (sk, c, _, top) = divided()
  // Down in steps, as a live drag goes: each solve starts from the last.
  for k in 1..<=10 {
    drag_to(sk, c[2], v(40.0, 30.0 - k.to_double()))
  }
  let corner = at(sk, c[3])
  near2(corner, v(0.0, 30.0), 0.1, what="the far corner")
  // On the turned side, near where it was.
  let end = at(sk, top)
  let side = at(sk, c[2]) - corner
  let off = dot(perp(side), end - corner) / len(side)
  near(off, 0.0, 1.0e-6)
  near(end.x, 20.0, 1.0)
}
