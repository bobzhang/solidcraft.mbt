// New in this port, not ported: edges that run over one another, measured on a plate whose
// opening is drawn over its rim.

///|
/// The body with the openings of its face `i` moved in the face's parameters. The rest of the
/// body stays, so it is no longer sound: only the face is looked at.
fn opening_moved(
  b : @brep.Brep,
  i : Int32,
  shift : (@values.Vec2) -> @values.Vec2,
) -> @brep.Brep raise {
  let faces = b.faces.copy()
  guard b.faces.get(i) is Some(f) else { fail("a face") }
  let loops = f.loops.map(l => {
    match l {
      @brep.Loop::Edges(edges~) if edges.length() < 3 =>
        @brep.Loop::Edges(
          edges=edges.map(u => {
            let pcurve = match u.pcurve {
              Spline(knots~, points~) =>
                @brep.Curve2::Spline(knots~, points=points.map(shift))
              RationalSpline(knots~, homogeneous~) =>
                RationalSpline(
                  knots~,
                  homogeneous=homogeneous.map(h => {
                    let p = shift({ x: h.x / h.z, y: h.y / h.z, })
                    at3(p.x * h.z, p.y * h.z, h.z)
                  }),
                )
            }
            { ..u, pcurve, }
          }),
        )
      l => l
    }
  })
  faces[i] = { ..f, loops, }
  { ..b, faces, }
}

///|
test "an opening over the rim, by how far" {
  // the bore's middle is 8 from the side x = 0, its radius 5
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
    rod((8.0, 15.0, -1.0), (0.0, 0.0, 1.0), 5.0, 12.0),
  )
  assert_true(@faces.crossed_edges(b) is None)
  let top = pick(b, 30.0, 15.0, 10.0)
  guard b.faces.get(top) is Some(f) &&
    f.parameters() is Plane(u_axis~, v_axis~, ..) else {
    fail("a flat top")
  }
  let shifted = (d : Double) => {
    let way = at3(-d, 0.0, 0.0)
    let du = way.dot(u_axis) / u_axis.dot(u_axis)
    let dv = way.dot(v_axis) / v_axis.dot(v_axis)
    opening_moved(b, top, p => { x: p.x + du, y: p.y + dv, })
  }
  for wide in [0.5, 0.01, 2.0] {
    guard @faces.crossed_edges(shifted(3.0 + wide)) is Some(x) else {
      fail("not seen")
    }
    // each piece is measured at nine places
    if (x - wide).abs() > 0.1 * wide {
      fail("\{x} for \{wide}")
    }
  }
  // under a thousandth, and short of the rim
  assert_true(@faces.crossed_edges(shifted(3.0001)) is None)
  assert_true(@faces.crossed_edges(shifted(2.9)) is None)
}
