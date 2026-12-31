// Not a port (see error.mbt): which of the points stay where a tool that lies flush with a flat
// face crosses its round rim. The original joins two edges only where both have the same
// parameter (`is_topological_vertex`), so a circle's pieces once; the points are the app's.

///|
/// The vertices off the rim's own start, to three places.
fn points_left(b : @brep.Brep, start : @values.Vec3) -> String {
  let round = (x : Double) => {
    (x * 1000.0 + (if x < 0.0 { -0.5 } else { 0.5 })).to_int().to_double() /
    1000.0
  }
  let at = b.vertices
    .map(v => v.point)
    .filter(p => {
      let (dx, dy) = (p.x - start.x, p.y - start.y)
      dx * dx + dy * dy > 1.0e-6
    })
    .map(p => "\{round(p.x)} \{round(p.y)} \{round(p.z)}")
  at.sort()
  at.join(", ")
}

///|
/// A post of radius 5 and height 10 as the app makes it: its seam is 0.6109 past the x axis.
fn rimmed() -> (Body, @values.Vec3) raise {
  let post = bar(at(0.0, 0.0, 0.0), still.z, 5.0, 10.0)
  (post, post.brep.vertices[0].point)
}

///|
test "one of two points where a flush tool crosses a rim stays" {
  let (post, start) = rimmed()
  let left = (corner : @values.Vec3, size : @values.Vec3) => {
    let r = run(post, block(corner, size), Difference)
    let (v, _) = @boolean.measure(r)
    assert_near(v, 250.0 * PI, 1.0e-9)
    points_left(r, start)
  }
  // below, over the post's half to the left and to the right
  inspect(
    left(at(-60.0, -50.0, -60.0), at(58.0, 100.0, 60.0)),
    content="-2 -4.583 0",
  )
  inspect(
    left(at(2.0, -50.0, -60.0), at(58.0, 100.0, 60.0)),
    content="2 -4.583 0",
  )
  inspect(
    left(at(-50.0, 2.0, -60.0), at(100.0, 58.0, 60.0)),
    content="4.583 2 0",
  )
  // above
  inspect(
    left(at(-50.0, 2.0, 10.0), at(100.0, 58.0, 60.0)),
    content="-4.583 2 10",
  )
  // a strip over half of it, and over all
  inspect(
    left(at(-60.0, -1.0, -60.0), at(60.0, 2.0, 60.0)),
    content="-4.899 -1 0",
  )
  inspect(
    left(at(-60.0, -1.0, -60.0), at(120.0, 2.0, 60.0)),
    content="4.899 1 0, -4.899 -1 0",
  )
  // a corner: one point, and none stays
  inspect(left(at(3.0, 4.0, -60.0), at(30.0, 30.0, 60.0)), content="")
}

///|
test "a point left on a rim stays in later steps" {
  let (post, start) = rimmed()
  let one = as_body(
    run(post, block(at(-60.0, -50.0, -60.0), at(58.0, 100.0, 60.0)), Difference),
  )
  // a cut somewhere else
  let two = run(
    one,
    block(at(-50.0, -50.0, 8.0), at(100.0, 45.5, 10.0)),
    Difference,
  )
  inspect(counts(two), content="5 10 7 1 1")
  assert_true(points_left(two, start).contains("-2 -4.583 0"))
  // and a flush one over the point itself, with an end on either side of it
  let three = run(
    one,
    block(at(-60.0, -60.0, -60.0), at(120.0, 57.0, 60.0)),
    Difference,
  )
  assert_true(points_left(three, start).contains("-2 -4.583 0"))
}

///|
test "the point that stays on a cone's rim" {
  // the app's cones are recorded with the axis turned round; so are these
  let cone = taper(at(0.0, 0.0, 0.0), 5.0, 4.0, 10.0)
  let left = (corner : @values.Vec3, size : @values.Vec3) => {
    let r = run(cone, block(corner, size), Difference)
    r.vertices
    .map(v => v.point)
    .filter(p => p.y.abs() > 1.0e-6)
    .map(p => {
      let round = (x : Double) => (x * 1000.0).round() / 1000.0
      "\{round(p.x)} \{round(p.y)} \{round(p.z)}"
    })
    .join(", ")
  }
  inspect(
    left(at(-31.0, -30.0, 10.0), at(32.0, 60.0, 7.0)),
    content="1 3.873 10",
  )
  inspect(
    left(at(-31.0, -30.0, -7.0), at(32.0, 60.0, 7.0)),
    content="1 4.899 0",
  )
}

///|
/// The kinds of the faces in the order they are recorded, with where each lies.
fn faces_in_order(b : @brep.Brep) -> String {
  let round = (x : Double) => (x * 1000.0).round() / 1000.0
  b.faces
  .map(f => {
    match f.surface {
      Plane(origin=o, ..) => "flat \{round(o.x)} \{round(o.y)} \{round(o.z)}"
      _ => "round"
    }
  })
  .join(", ")
}

///|
test "a face that lost part of its rim comes last, the tool's from the one that met it" {
  let (post, _) = rimmed()
  let one = run(post, block(at(1.0, 2.0, 10.0), at(8.0, 6.0, 3.0)), Union)
  // (the app's: the post's side, bottom and top, then the block's -z, -y, +z, +x, +y, -x)
  inspect(
    faces_in_order(one),
    content="round, flat 10.837 -10.837 0, flat 10.837 -10.837 10, flat 10.5 -0.5 10, flat 1 2 10, flat 10.5 -0.5 13, flat 9 2 10, flat 9 8 10, flat 1 8 10",
  )
}

///|
test "without a rim the faces stay in their order" {
  // (the pieces a later cut leaves are named by it in designs of before format 14)
  let plate = block(at(0.0, 0.0, 0.0), at(40.0, 30.0, 8.0))
  let normals = (b : @brep.Brep) => {
    b.faces.map(f => {
      guard! f.surface is Plane(u_axis=u, v_axis=v, ..)
      "\{u.y * v.z - u.z * v.y} \{u.z * v.x - u.x * v.z} \{u.x * v.y - u.y * v.x}"
    })
  }
  let slot = run(
    plate,
    block(at(15.0, -1.0, 4.0), at(6.0, 32.0, 9.0)),
    Difference,
  )
  let of_plate : Array[String] = []
  for n in normals(slot)[:7] {
    if !of_plate.contains(n) {
      of_plate.push(n)
    }
  }
  assert_eq(of_plate, normals(plate.brep))
}

///|
test "a rim in three pieces with angles of their own becomes one" {
  // (from f940750: the column's foot was cut flush with the plate's top before)
  let plate = block(at(0.0, 0.0, 0.0), at(40.0, 30.0, 8.0))
  let column = bar(at(20.0, 15.0, 4.0), still.z, 5.0, 14.0)
  let hole = bar(at(20.0, 10.0, 0.0), still.z, 4.0, 8.0)
  let sink = taper(at(20.0, 10.0, 6.0), 1.0e-3, 6.0, 2.0)
  let foot = as_body(
    run(as_body(run(column, hole, Difference)), sink, Difference),
  )
  let r = run(plate, foot, Union)
  let (v, _) = @boolean.measure(r)
  assert_near(v, 9600.0 + 250.0 * PI, 1.0e-9)
}

///|
test "which rims a point stayed on, and whether it is certainly the original's" {
  let told = (r : @boolean.Result) => {
    r.rims
    .map(c => {
      "\{c.center.x} \{c.center.y} \{c.center.z} r \{(c.radius * 1.0e9).round() / 1.0e9} \{c.proven}"
    })
    .join(", ")
  }
  let (post, _) = rimmed()
  let over = block(at(-50.0, -60.0, 10.0), at(100.0, 59.0, 60.0)).brep
  // a tool that only lies on a plate cuts the rim of its bore in two points: one of them stays.
  // Where the plate's flat face comes before the bore's wall it is the original's
  let plate = run(
    block(at(-20.0, -20.0, 0.0), at(40.0, 40.0, 10.0)),
    bar(at(0.0, 0.0, -1.0), still.z, 5.0, 12.0),
    Difference,
  )
  let bored = @boolean.boolean(plate, over, Difference)
  inspect(told(bored), content="0 0 10 r 5 true")
  // on a post, whose round wall comes first, it nearly always is, but not certainly
  let one = @boolean.boolean(post.brep, over, Difference)
  inspect(told(one), content="0 0 10 r 5 false")
  // where the tool's own edges stay at both points there is nothing to choose
  let two = @boolean.boolean(
    post.brep,
    block(at(1.0, 2.0, 10.0), at(8.0, 6.0, 3.0)).brep,
    Union,
  )
  inspect(told(two), content="")
}

///|
/// A tool that lies on a post's top at height `h`: a rim whose point isn't certain.
fn laid_on(h : Double) -> Unit raise {
  let post = bar(at(0.0, 0.0, 0.0), still.z, 5.0, h)
  let over = block(at(-50.0, -60.0, h), at(100.0, 59.0, 60.0))
  @boolean.boolean(post.brep, over.brep, Difference) |> ignore
}

///|
test "uncertain rims go to the one who asks and to nobody else" {
  let heights = (rims : Array[@boolean.CrossedRim]) => rims.map(c => c.center.z)
  // nothing of what was done before anybody asked, however much
  for _ in 0..<3 {
    laid_on(7.0)
  }
  let (_, rims) = @boolean.uncertain_rims(() => laid_on(10.0))
  debug_inspect(heights(rims), content="[10]")
  // nothing of one that failed half way, neither to the next nor to the one around it
  let (_, rims) = @boolean.uncertain_rims(() => {
    laid_on(11.0)
    let failing : () -> Unit raise = () => {
      laid_on(12.0)
      fail("half way")
    }
    let failed = try @boolean.uncertain_rims(failing) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(failed)
    // one body worked out while another is keeps its own
    let (_, other) = @boolean.uncertain_rims(() => laid_on(13.0))
    debug_inspect(heights(other), content="[13]")
    laid_on(14.0)
  })
  debug_inspect(heights(rims), content="[11, 14]")
  // and the same once more is the same, each told once
  let (_, rims) = @boolean.uncertain_rims(() => {
    laid_on(10.0)
    laid_on(10.0)
  })
  debug_inspect(heights(rims), content="[10]")
}

///|
test "a slanted hole's rim in one piece again, wherever a flush tool crossed it" {
  // the edge made of two gets an angle of its own, but mustn't run on past the ellipse's start;
  // how many edges more there are, one for a point that stayed, is as the app has it
  let more = StringBuilder()
  for lean in [at(0.3, 0.0, 1.0), at(-0.2, 0.25, 1.0), at(0.0, -0.4, 1.0)] {
    let long = lean.scale(1.0 / length(lean))
    let foot = at(0.0, 0.0, 5.0) - lean.scale(15.0)
    let plate = as_body(
      run(
        block(at(-20.0, -20.0, 0.0), at(40.0, 40.0, 5.0)),
        bar(foot, long, 5.0, 40.0),
        Difference,
      ),
    )
    let (want, _) = @boolean.measure(plate.brep)
    for x in [-4.0, -1.5, 0.5, 3.0] {
      for
        corner in [
          at(x, -50.0, 5.0),
          at(x - 100.0, -50.0, 5.0),
          at(-50.0, x, 5.0),
          at(-50.0, x - 100.0, 5.0),
        ] {
        let r = run(plate, block(corner, at(100.0, 100.0, 9.0)), Difference)
        let (v, _) = @boolean.measure(r)
        assert_near(v, want, 1.0e-9)
        more.write_string("\{r.edges.length() - plate.brep.edges.length()}")
      }
    }
    more.write_string(" ")
  }
  inspect(
    more.to_string(),
    content="1111111111001111 1111001100110000 1100110000000000 ",
  )
}

///|
/// The edges written as cubics, as a sweep and a loft have their straight edges.
fn as_cubics(b : @brep.Brep) -> @brep.Brep {
  let edges = b.edges.map(e => {
    guard e.curve is Line(start~, end~) else { return e }
    let (t0, t1) = e.interval
    let points = Array::makei(4, i => {
      start + (end - start).scale(i.to_double() / 3.0)
    })
    let knots = [t0, t0, t0, t0, t1, t1, t1, t1]
    { ..e, curve: Spline(knots~, points~), nurbs: None, }
  })
  { ..b, edges, }
}

///|
test "straight edges of two bodies in one line become one, cubics too" {
  // the original asks how a curve runs, not how it is written (`is_line`)
  let a = block(at(0.0, 0.0, 0.0), at(6.0, 4.0, 9.0))
  let b = block(at(6.0, 2.0, 0.0), at(3.0, 2.0, 9.0))
  for one in [a, as_body(as_cubics(a.brep))] {
    for two in [b, as_body(as_cubics(b.brep))] {
      for pair in [(one, two), (two, one)] {
        let r = run(pair.0, pair.1, Union)
        assert_near(@boolean.measure(r).0, 270.0, 1.0e-12)
        inspect(counts(r), content="8 18 12 1 1")
      }
    }
  }
}
