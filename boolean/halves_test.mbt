///|
/// A cone cut in two through its axis and joined again: its seam runs on over both halves, so the
/// side is one face with that seam, as before.
test "the halves of a cone make the cone again" {
  let cone = @primitives.make_cone(
      at(-20.0, 0.0, 0.0),
      at(1.0, 0.0, 0.0),
      10.0,
      6.0,
      40.0,
    ).brep
  for
    half in [
      (at(-30.0, -20.0, 0.0), at(80.0, 40.0, 20.0)),
      (at(-30.0, 0.0, -20.0), at(80.0, 20.0, 40.0)),
    ] {
    let away = block(half.0, half.1)
    let one = run(as_body(cone), away, Difference)
    let other = run(as_body(cone), away, Intersection)
    let whole = run(as_body(one), as_body(other), Union)
    whole.validate()
    assert_eq(@counts.merged(whole), @counts.merged(cone))
    let exact = @values.TAU * 20.0 / 3.0 * 196.0
    assert_near(@tess.measure(whole).volume, exact, 1.0e-6 * exact)
  }
}

///|
/// The half of a ball over or under its equator, with a net of that half only.
fn own_net(b : @brep.Brep, upper : Bool) -> @brep.Brep {
  let faces = b.faces.map(f => {
    match f.nurbs {
      Some(
        RationalSpline(u_knots~, v_knots=[a, _, _, m, _, z, _, _], homogeneous~),
      ) if f.surface is Sphere(_, ..) => {
        let (from, v_knots, over) = if upper {
          (2, [m, m, m, z, z, z], (m, z))
        } else {
          (0, [a, a, a, m, m, m], (a, m))
        }
        let homogeneous = homogeneous.map(row => row[from:from + 3].to_owned())
        {
          ..f,
          nurbs: Some(RationalSpline(u_knots~, v_knots~, homogeneous~)),
          domain: (f.domain.0, over),
        }
      }
      _ => f
    }
  })
  { ..b, faces, }
}

///|
/// The joined face lies on neither half's net, so it has to come with a wider one.
test "halves of a ball that each have a net of their own part make the ball again" {
  let ball = ball(at(1.0, 2.0, 3.0), 5.0).brep
  let over = block(at(-9.0, -9.0, 3.0), at(20.0, 20.0, 20.0))
  let top = own_net(run(as_body(ball), over, Intersection), true)
  let low = own_net(run(as_body(ball), over, Difference), false)
  let ball_volume = @values.TAU * 2.0 / 3.0 * 125.0
  for pair in [(top, low), (low, top)] {
    let whole = run(as_body(pair.0), as_body(pair.1), Union)
    whole.validate()
    assert_near(@boolean.measure(whole).0, ball_volume, 1.0e-9 * ball_volume)
    // and with a pin through both, whose edges cross where the nets met
    let pin = rod(at(-9.0, 2.5, 3.0), at(1.0, 0.0, 0.0), 1.0, 20.0)
    let a = run(as_body(pair.0), pin, Difference)
    let b = run(as_body(pair.1), pin, Difference)
    let bored = run(as_body(a), as_body(b), Union)
    bored.validate()
    let once = run(as_body(ball), pin, Difference)
    let (v, w) = (@boolean.measure(bored), @boolean.measure(once))
    assert_near(v.0 / w.0, 1.0, 1.0e-9)
    assert_near(v.1 / w.1, 1.0, 1.0e-8)
    assert_eq(@counts.merged(bored), @counts.merged(once))
  }
}

///|
/// A block with a face between two edges that are one: it encloses nothing, as a draft that
/// ends on its own plane leaves them, and the shape is the block.
test "a flat face that encloses nothing is no face" {
  let b = block(at(0.0, 0.0, 0.0), at(10.0, 8.0, 6.0)).brep
  let n = b.edges.length()
  // an edge of the last face, so that its copy comes last
  let flat = b.faces.length()
  let at_e = b.edges.search_by(e => e.uses[1].face == flat - 1).unwrap()
  let e = b.edges[at_e]
  let second = e.uses[1]
  let (p, q) = (b.vertices[e.vertices.0].point, b.vertices[e.vertices.1].point)
  let x = q - p
  // (the edge runs along an axis, and this square to it)
  let y = @values.vec3(x.y + x.z, x.z + x.x, x.x + x.y)
  let along : @brep.Curve2 = Spline(
    knots=[e.interval.0, e.interval.0, e.interval.1, e.interval.1],
    points=[{ x: 0.0, y: 0.0, }, { x: 1.0, y: 0.0, }],
  )
  let faces = b.faces.mapi((i, f) => {
    ..f,
    loops: f.loops.mapi((j, l) => {
      match l {
        Edges(edges~) =>
          Edges(
            edges=edges.mapi((k, u) => {
              if (i, j, k) == (second.face, second.loop_, second.position) {
                { ..u, edge: n, }
              } else {
                u
              }
            }),
          )
        l => l
      }
    }),
  })
  faces.push({
    surface: Plane(origin=p, u_axis=x, v_axis=y),
    nurbs: None,
    domain: ((-1.0, 2.0), (-1.0, 1.0)),
    loops: [
      Edges(edges=[
        { edge: at_e, forward: e.uses[0].upper, pcurve: along, },
        { edge: n, forward: second.upper, pcurve: along, },
      ]),
    ],
  })
  let edges = b.edges.copy()
  edges[at_e] = {
    ..e,
    uses: [
      e.uses[0],
      { face: flat, loop_: 0, position: 0, upper: second.upper, },
    ],
  }
  edges.push({
    ..e,
    uses: [
      second,
      { face: flat, loop_: 0, position: 1, upper: e.uses[0].upper, },
    ],
  })
  let shells = b.shells.map(s => {
    match s {
      Faces(faces~, wires~) =>
        @brep.Shell::Faces(
          faces=faces + [{ face: flat, forward: true, }],
          wires~,
        )
      s => s
    }
  })
  let odd = { ..b, faces, edges, shells, }
  let hole = rod(at(3.0, 3.0, -1.0), still.z, 2.0, 9.0)
  let got = run(as_body(odd), hole, Difference)
  assert_near(@boolean.measure(got).0, 480.0 - @values.TAU * 2.0 * 6.0, 1.0e-9)
  assert_eq(
    @counts.merged(got),
    @counts.merged(run(as_body(b), hole, Difference)),
  )
}
