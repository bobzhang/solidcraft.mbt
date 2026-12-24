// The guide lines of splines in groups and patterns, and closed splines in
// groups: the port's own tests of what `group.rs`, `pattern.rs` and `carried.rs`
// do with them.

///|
/// The curves that belong to the spline `id`.
fn guides_of(sk : @sketch.Sketch, id : String) -> Array[String] {
  sk.curves.filter(c => c.spline_guide_owner() == Some(id)).map(c => c.id)
}

///|
test "a pattern copies a spline with its handles" {
  let sk = @sketch.Sketch::new()
  let (_, s) = wave_spline(sk, false)
  let id = sk.curves[s].id
  sk.add_spline_handles(s)
  let shape = sk.polyline(s)
  let n = sk.curves.length()
  make_pattern(sk, s, rows_of(v(0.0, 1.0), 3, 40.0)) |> ignore
  assert_eq(sk.curves.length(), 3 * n)
  sk.validate_spline_handles()
  solved(sk) |> ignore
  let mut k = 0
  for i, c in sk.curves {
    if c.kind is Spline(..) && c.id != id {
      k += 1
      assert_eq(guides_of(sk, c.id).length(), 5)
      let up = v(0.0, 40.0 * k.to_double())
      near(curves_apart(shape.map(p => p + up), sk.polyline(i)), 0.0, 1.0e-6)
    }
  }
  assert_eq(k, 2)
  // A patterned spline takes no points, and no handles of its own.
  refused_whole(sk, () => sk.insert_spline_point(s, v(18.0, 9.0)) |> ignore)
  sk.remove_curves([s])
  sk.validate_spline_handles()
  assert_true(sk.patterns.is_empty())
}

///|
/// A closed spline in a group keeps its shape as the group's axis turns, and
/// brings its guide lines, however the group is made.
test "a group holds a closed spline with its handles" {
  for drawn_inside in [false, true] {
    let sk = @sketch.Sketch::new()
    let (_, s) = wave_spline(sk, true)
    let id = sk.curves[s].id
    let made = if drawn_inside {
      let l = sk.add_line(v(0.0, 40.0), v(50.0, 40.0))
      let made = sk.make_group([sk.curves[l].id], Fixed)
      sk.open_group(made.group) |> ignore
      sk.add_spline_handles(s)
      let closed = sk.close_group(made.group)
      // The spline was there before the group opened, so stays outside it.
      assert_true(closed.left_out.is_empty())
      assert_true(sk.closed_group_with(id) is None)
      sk.ungroup(made.group) |> ignore
      sk.make_group([id, sk.curves[l].id], Fixed)
    } else {
      sk.add_spline_handles(s)
      sk.make_group([id], Fixed)
    }
    guard! sk.group_of(id) is Some(group)
    for guide in guides_of(sk, id) {
      assert_true(group.curves.contains(guide), msg=guide)
    }
    sk.validate_groups()
    solved(sk) |> ignore
    guard! sk.curve_index(id) is Some(s) &&
      sk.curve_index(made.axis) is Some(axis)
    let (o, x) = ends(sk, axis)
    let shape = sk.polyline(s)
    let (from, along) = (at(sk, o), at(sk, x) - at(sk, o))
    // Turn the axis by a right angle and move it.
    sk.points[o].pos = from + v(5.0, -3.0)
    sk.points[x].pos = from + v(5.0, -3.0) + perp(along)
    let hold : @sketch.Hold = { points: [o, x], radii: [], }
    assert_true(sk.solve_with(hold~).ok())
    let turned = shape.map(p => from + v(5.0, -3.0) + perp(p - from))
    near(curves_apart(turned, sk.polyline(s)), 0.0, 1.0e-6)
    sk.validate_spline_handles()
    sk.validate_periodic_splines()
  }
}
