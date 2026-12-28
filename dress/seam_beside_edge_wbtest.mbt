// New in this port, not ported: a wall's seam that would come to lie on an edge.

///|
/// Whether the seam of a face has a point in common with another edge, away from its ends.
fn seam_on_an_edge(body : @brep.Brep) -> Bool raise {
  let d = Draft::reading(body)
  for f in d.faces {
    guard f.own_seam() is Some(q) else { continue }
    let (a, b) = d.edges[q.edge].ends
    for k in [0.05, 0.3, 0.5, 0.7, 0.95] {
      let p = d.vertices[a].point.scale(1.0 - k) + d.vertices[b].point.scale(k)
      for i, e in d.edges {
        if i != q.edge && e.nearest(p) < 1.0e-6 {
          return true
        }
      }
    }
  }
  false
}

///|
/// An upright cylinder whose seam is at the largest y.
fn seam_at_y(x : Double, r : Double, h : Double) -> @brep.Brep raise {
  let made = @primitives.make_cylinder(
    v3(0.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    r,
    h,
  )
  guard made.brep.faces.iter().find_first(f => f.surface is Cylinder(..))
    is Some({ surface: Cylinder(frame~, ..), .. }) else {
    fail("no wall")
  }
  let turn = @primitives.motion(
    v3(x, 0.0, 0.0),
    v3(0.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    PI / 2.0 - @det.atan2(frame.x_axis.y, frame.x_axis.x),
  )
  @primitives.transform(made, turn).brep
}

///|
/// A plate with round ends of the radius `r` about x = -x and x, `low` high, and a post of the height
/// `h` on the second, whose seam is where the plate's side runs smoothly into the round.
fn plate_with_post(
  x : Double,
  r : Double,
  low : Double,
  h : Double,
) -> @brep.Brep raise {
  let mut body = @primitives.make_box(
      v3(-x, -r, 0.0),
      v3(2.0 * x, 2.0 * r, low),
    ).brep
  for part in [seam_at_y(-x, r, low), seam_at_y(x, r, low), seam_at_y(x, r, h)] {
    body = with_pin(body, part, Union)
  }
  body
}

///|
test "the seam of a wall goes back above the edge it stood on" {
  // f489659, with the app's volume and area
  let body = plate_with_post(21.4, 12.0, 6.0, 12.6)
  assert_true(!seam_on_an_edge(body))
  let one = chamfer(body, at_points([(0.0, -12.0, 6.0)]), 0.84)
  assert_true(!seam_on_an_edge(one.body))
  let two = chamfer(one.body, at_points([(9.4, 0.0, 6.0)]), 1.9)
  measures("f489659", two.body, 11899.800487661525, 4374.236907366823, 2.0e-9)
  assert_true(!seam_on_an_edge(two.body))
}

///|
test "a round beside a wall whose seam goes on from its end" {
  // f489662, with the app's volume and area
  let body = plate_with_post(26.2, 7.8, 6.0, 13.8)
  assert_true(!seam_on_an_edge(body))
  let made = fillet(body, at_points([(0.0, 7.8, 6.0)]), 1.5, keep_edges=true)
  measures("f489662", made.body, 7516.994502677345, 3288.5356550692904, 2.0e-9)
  assert_true(!seam_on_an_edge(made.body))
  // f489652, the same with another plate
  let body = plate_with_post(27.1, 9.5, 4.4, 8.5)
  let made = fillet(body, at_points([(0.0, 9.5, 4.4)]), 0.73, keep_edges=true)
  measures("f489652", made.body, 6934.915880910149, 3594.0028317653955, 5.0e-9)
  assert_true(!seam_on_an_edge(made.body))
}
