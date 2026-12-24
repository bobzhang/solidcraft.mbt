///|
test "recentring encloses a displacement smaller than one ulp" {
  let far = 9.0e11
  let small = 2.5e-5
  let a = @geom.Matrix::translation_of(@values.vec3(far, 0.0, 0.0))
  let b = @geom.Matrix::translation_of(@values.vec3(-small, 0.0, 0.0))
  let ((a_local, b_local), error) = a.recenter_pair(b)
  assert_eq(a_local, @geom.matrix_identity)
  assert_eq(b_local[3], @geom.row4(-far, 0.0, 0.0, 1.0))
  assert_true(error >= small && error < 2.0e-4)
}

///|
/// The preimage undoes the similarity at every scale and turn, far points included.
test "a similarity preimage gives each point back" {
  let p2 = @values.vec2
  let shift = p2(185.0, -143.5)
  for turn in [(0.5, 0.0), (2.0, 1.0), (1.0e-3, -2.5), (1.0e3, pi)] {
    let (scale, angle) = turn
    let (sin, cos) = @det.sin_cos(angle)
    let c = cos * scale
    let s = sin * scale
    for q in [p2(0.0, 0.0), p2(-40.0, 10.0), p2(1.0e6, -3.0)] {
      let p = p2(c * q.x - s * q.y + shift.x, s * q.x + c * q.y + shift.y)
      let back = @geom.similarity_preimage(c, s, shift, p)
      let error = @det.hypot(back.x - q.x, back.y - q.y)
      assert_true(error <= 1.0e-9 * @det.hypot(q.x, q.y).max(1.0))
    }
  }
}

///|
/// A similarity with no scale has no preimage: the result is not finite, never a panic.
test "a similarity with no scale gives no finite point" {
  let o = @values.vec2_zero
  let p = @values.vec2(1.0, 2.0)
  assert_false(@geom.similarity_preimage(0.0, 0.0, o, p).is_finite())
  assert_false(@geom.similarity_preimage(nan, 1.0, o, p).x.is_finite())
}

///|
fn quarter_turn_about_z() -> @geom.Matrix {
  {
    x: @geom.row4(0.0, 1.0, 0.0, 0.0),
    y: @geom.row4(-1.0, 0.0, 0.0, 0.0),
    z: @geom.row4(0.0, 0.0, 1.0, 0.0),
    t: @geom.row4(5.0, 0.0, 0.0, 1.0),
  }
}

///|
test "the ends are the two poses" {
  let from = @geom.matrix_identity
  let to = quarter_turn_about_z()
  let centre = @values.vec3(1.0, 2.0, 3.0)
  assert_eq(from.eased_pose(to, centre, 1.0), to)
  let start = from.eased_pose(to, centre, 0.0)
  for r in 0..<4 {
    for c in 0..<4 {
      assert_true((start[r][c] - from[r][c]).abs() < 1.0e-12)
    }
  }
}

///|
test "the middle is half the turn with the centre on its line" {
  let from = @geom.matrix_identity
  let to = quarter_turn_about_z()
  let centre = @values.vec3(1.0, 2.0, 3.0)
  let e = 1.0 - 0.5 * 0.5 * 0.5
  let m = from.eased_pose(to, centre, 0.5)
  let angle = e * (pi / 2.0)
  assert_true(
    (m[0][0] - @det.cos(angle)).abs() < 1.0e-12 &&
    (m[0][1] - @det.sin(angle)).abs() < 1.0e-12,
  )
  let a = from.apply_point(centre)
  let b = to.apply_point(centre)
  let at = m.apply_point(centre)
  let want = a + (b - a).scale(e)
  assert_true(
    (at.x - want.x).abs() < 1.0e-12 &&
    (at.y - want.y).abs() < 1.0e-12 &&
    (at.z - want.z).abs() < 1.0e-12,
  )
}

///|
/// A turn about the line through (5, 0, 0) along Z leaves that line where it was; the
/// same turn about the origin moves it, and so does a shift along X.
test "only a turn about the line keeps it" {
  let v = @values.vec3
  let one = @geom.matrix_identity
  let on = v(5.0, 0.0, 0.0)
  let dir = v(0.0, 0.0, 2.0)
  let about_line = @geom.Matrix::rotation(on, dir, 1.0)
  let about_origin = @geom.Matrix::rotation(@values.vec3_zero, dir, 1.0)
  assert_true(one.turned_about_axis(about_line, on, dir, 50.0, 1.0e-9))
  assert_false(one.turned_about_axis(about_origin, on, dir, 50.0, 1.0e-6))
  let shifted = @geom.Matrix::translation(v(0.01, 0.0, 0.0))
  assert_false(one.turned_about_axis(shifted, on, dir, 50.0, 1.0e-3))
  assert_false(one.turned_about_axis(one, on, @values.vec3_zero, 50.0, 1.0e-3))
}

///|
/// Both placements may move the body: only how the second differs from the first counts.
test "a common placement cancels" {
  let v = @values.vec3
  let on = v(0.0, 3.0, 0.0)
  let dir = v(1.0, 0.0, 0.0)
  let place = @geom.Matrix::rotation(v(1.0, 2.0, 3.0), v(0.0, 1.0, 1.0), 0.7)
  let turn = @geom.Matrix::rotation(on, dir, 2.5)
  let turned = turn.concat(place)
  assert_true(place.turned_about_axis(turned, on, dir, 20.0, 1.0e-9))
}

///|
/// What `f` refuses with.
fn[T] refused(f : () -> T raise) -> Error? {
  try {
    f() |> ignore
    None
  } catch {
    e => Some(e)
  }
}

///|
/// Not in the original here (solidcore's tests pin these to the kernel): the maps no
/// other test reaches, the refusals, and json.
test "maps" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let (x, y, z) = (@values.vec3_x, @values.vec3_y, @values.vec3_z)
  let bad = v(nan, 0.0, 0.0)
  let quarter = @geom.Matrix::rotation(x, z, pi / 2.0)
  assert_true(quarter.apply_point(o).dist(v(1.0, -1.0, 0.0)) < 1.0e-15)
  assert_true((quarter.linear_determinant() - 1.0).abs() < 1.0e-15)
  let there = @geom.Matrix::translation_between(x, y)
  assert_eq(there.apply_point(x), y)
  assert_eq(there.then(@geom.matrix_identity), there)
  assert_true(
    refused(() => @geom.Matrix::translation(bad)) is Some(@geom.Refused),
  )
  assert_true(
    refused(() => there.then(@geom.Matrix::translation_of(bad)))
    is Some(@geom.Refused),
  )
  let leaning = { ..there, x: @geom.row4(1.0, 0.0, 0.0, 0.5), }
  assert_true(
    refused(() => leaning.recenter_pair(there)) is Some(@geom.Refused),
  )
  assert_true(
    refused(() => @geom.Matrix::rotation(o, o, 1.0))
    is Some(@geom.TurnRefused::NoAxis),
  )
  assert_true(
    refused(() => @geom.Matrix::rotation(o, z, inf))
    is Some(@geom.TurnRefused::NotFinite),
  )
  assert_eq(@geom.Refused.to_string(), "invalid argument")
  json_inspect(there, content=[
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
    [-1, 1, 0, 1],
  ])
  let back : @geom.Matrix = @json.from_json(ToJson::to_json(there))
  assert_eq(back, there)
}

///|
/// Not in the original: the frames and quads no other test reaches, by hand.
test "frames, quads and poses" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let (x, y, z) = (@values.vec3_x, @values.vec3_y, @values.vec3_z)
  assert_eq(
    @geom.line_covering_box(o, z, v(-3.0, -4.0, 1.0), v(3.0, 4.0, 1.0)),
    Some((v(0.0, 0.0, -9.0), z, v(0.0, 0.0, 11.0))),
  )
  assert_eq(@geom.line_covering_box(o, z, x, x), None)
  assert_true(@geom.directions_parallel(x, v(-5.0, 1.0e-5, 0.0), 1.0e-4))
  assert_false(@geom.directions_parallel(x, v(1.0, 1.0, 0.0), 1.0e-4))
  assert_false(@geom.directions_parallel(x, o, @geom.parallel_angle))
  assert_eq(@geom.frame_axes(z, v(0.0, 2.0, 5.0)), Some((x, y)))
  assert_eq(@geom.frame_axes(z, z.scale(3.0)), None)
  let br = v(4.0, 0.0, 0.0)
  assert_eq(
    @geom.rect_of_aspect(o, br, None, z, 0.5),
    Some((o, br, v(4.0, 2.0, 0.0), v(0.0, 2.0, 0.0))),
  )
  assert_eq(@geom.rect_of_aspect(o, br, Some(x), z, 0.5), None)
  assert_eq(@geom.fit_aspect(o, br, v(0.0, 2.0, 0.0), 0.5), Some((4.0, false)))
  assert_eq(@geom.fit_aspect(o, br, v(0.0, 3.0, 0.0), 0.5), Some((4.0, true)))
  let quad = @geom.offset_quad((o, x, x + y, y), 0.25).unwrap()
  assert_eq(quad.normal, z)
  assert_eq(quad.above.2, v(1.0, 1.0, 0.25))
  assert_eq(quad.below.0, v(0.0, 0.0, -0.25))
  assert_eq(@geom.parallelogram_point(z, x, y, 0.5, 2.0), v(0.5, 2.0, 1.0))
  // The XY plane, onto a line level with it at height 3, then onto one along X + Z.
  assert_eq(
    @geom.plane_onto_line(o, x, y, v(9.0, 9.0, 3.0), x),
    Some((z.scale(3.0), x, y)),
  )
  let half = 0.5.sqrt()
  let (_, tilted, still) = @geom.plane_onto_line(o, x, y, o, v(half, 0.0, half)).unwrap()
  assert_true(
    tilted.dist(v(half, 0.0, half)) < 1.0e-15 && still.dist(y) < 1.0e-15,
  )
  assert_eq(@geom.plane_onto_line(o, x, y, o, z), None)
  assert_eq(
    @geom.canonical_axis_direction(v(1.0, -2.0, 0.0)),
    v(-1.0, 2.0, 0.0),
  )
  assert_eq(
    @geom.canonical_axis_direction(v(1.0, -1.0, 0.0)),
    v(1.0, -1.0, 0.0),
  )
  assert_eq(@geom.unit_axis_direction(v(0.0, 0.0, -4.0), 1.0e-9), Some(z))
  assert_eq(@geom.unit_axis_direction(o, 1.0e-9), None)
  assert_eq(
    @geom.axis_squared_axes(v(1.0, 1.0e-12, 0.0), v(0.0, 1.0, -1.0e-12), 1.0e-9),
    Some((x, y)),
  )
  assert_eq(@geom.axis_squared_axes(x, x, 1.0e-9), None)
  assert_true(@geom.aabb_straddles_plane(o, x + y + z, z, z, 0.0))
  assert_false(@geom.aabb_straddles_plane(o, x + y + z, z.scale(2.0), z, 0.5))
  // 1 by 2 by 4: longest first is Z, Y, X, a reflection until X is reversed.
  let row = @geom.row4
  assert_eq(
    @geom.canonical_pose_matrix(o, v(1.0, 2.0, 4.0), false),
    (
      row(0.0, 0.0, 1.0, -2.0),
      row(0.0, 1.0, 0.0, -1.0),
      row(-1.0, 0.0, 0.0, 0.5),
    ),
  )
  assert_eq(
    @geom.canonical_pose_matrix(o, v(2.0, 2.0, 2.0), true),
    (
      row(1.0, 0.0, 0.0, -1.0),
      row(0.0, -1.0, 0.0, 1.0),
      row(0.0, 0.0, -1.0, 1.0),
    ),
  )
}
