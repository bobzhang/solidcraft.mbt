// Ported from the tests of `crates/feature-forms/src/smooth.rs`.

///|
/// A flat sheet of 4 by 4 faces of 10 mm about the origin.
fn smooth_sheet() -> Cage raise FormError {
  grid_of((40, 40, 1), (4, 4, 1))
}

///|
fn Cage::above(self : Cage, x : Double, y : Double) -> Int32 {
  first_where(self, p => (p.x - x).abs() < 1.0e-9 && (p.y - y).abs() < 1.0e-9)
}

///|
/// The face with the points above two corners, `(x, y)` and `(x + side, y + side)`.
fn face_above(
  cage : Cage,
  faces : Array[Array[Int32]],
  x : Double,
  y : Double,
  side : Double,
) -> Int32 raise {
  let a = cage.above(x, y)
  let b = cage.above(x + side, y + side)
  found(faces.search_by(f => f.contains(a) && f.contains(b)))
}

///|
/// The face from (-10, -10) to (0, 0) split into four: its five new points are of level 1.
fn split_sheet(base : Cage) -> Hierarchy raise {
  let leaf = face_above(base, base.faces, -10, -10, 10)
  let out = Hierarchy::new(base).subdivide([leaf], (2, 2))
  assert_eq((out.depth, out.controls.length()), (1, 30))
  out
}

///|
/// One full step for the points of a Form as it shows.
fn stepped(
  form : Hierarchy,
  moving : Array[Int32],
) -> Array[(Int32, @values.Vec3)] raise FormError {
  let cage = form.evaluate()
  form.smooth(cage, cage.points, full(moving), Smooth, 1, 1)
}

///|
fn only(moved : Array[(Int32, @values.Vec3)], id : Int32) -> @values.Vec3 raise {
  assert_eq(moved.length(), 1)
  assert_eq(moved[0].0, id)
  moved[0].1
}

///|
/// Creases along X through the middle.
fn row_of(cage : Cage) -> Array[(Int32, Int32)] {
  [-20.0, -10.0, 0.0, 10.0].map(x => (cage.above(x, 0), cage.above(x + 10.0, 0)))
}

///|
test "only the rim points beside rounded corners of a flat refined Form step" {
  let form = split_sheet(smooth_sheet())
  let cage = form.evaluate()
  // A corner is shown where the surface rounds it, 1.25 mm inside along each side.
  let corner = cage.above(-18.75, -18.75)
  let beside = []
  let others = []
  for c in form.controls {
    let p = cage.points[c.0]
    let (x, y) = (p.x.abs(), p.y.abs())
    if (x == 10.0 && y == 20.0) || (x == 20.0 && y == 10.0) {
      beside.push(c.0)
    } else {
      others.push(c.0)
    }
  }
  assert_true(form.control(corner) == Some(0))
  assert_eq(beside.length(), 8)
  for mode in [Smooth, EvenOut] {
    assert_true(
      form.smooth(cage, cage.points, full(others), mode, 1, 3).is_empty(),
    )
    // It lies between the shown corner and (0, -20), nearer the corner, and slides half the
    // difference along the straight rim.
    let moved = form.smooth(cage, cage.points, full(beside), mode, 1, 1)
    let id = cage.above(-10, -20)
    let at_rim = found(moved.search_by(m => m.0 == id))
    near(
      moved[at_rim].1,
      at(-10.0 + (10.0 - 78.125.sqrt()) / 2.0, -20, 0),
      1.0e-9,
    )
    assert_eq(moved.length(), 8)
  }
}

///|
test "a point of a coarser level steps towards the points of its level" {
  let form = split_sheet(smooth_sheet())
  let middle = form.base.above(0, 0)
  let form = form.add_deltas([middle], [at(0, 0, 3.2)])
  let cage = form.evaluate()
  // One split shows a lifted point at 9/16 of its lift and its four neighbours at 3/32.
  near(cage.points[middle], at(0, 0, 1.8), 1.0e-9)
  near(cage.points[form.base.above(10, 0)], at(10, 0, 0.3), 1.0e-9)
  near(only(stepped(form, [middle]), middle), at(0, 0, 0.3), 1.0e-9)
}

///|
test "a crease of the base guides the points on it" {
  let flat = smooth_sheet()
  let middle = flat.above(0, 0)
  // How much of its move a point on the crease shows and how much its neighbours there, by the
  // crease's sharpness.
  for row in [(10.0, 0.75, 0.125), (1.0, 0.75, 0.125), (0.5, 0.65625, 0.109375)] {
    let (sharpness, shown, beside) = row
    let form = split_sheet(flat.with_creases(row_of(flat), [], sharpness)).add_deltas(
      [middle],
      [at(8, 0, 4)],
    )
    let cage = form.evaluate()
    near(cage.points[middle], at(8.0 * shown, 0, 4.0 * shown), 1.0e-9)
    near(
      cage.points[flat.above(10, 0)],
      at(10.0 + 8.0 * beside, 0, 4.0 * beside),
      1.0e-9,
    )
    let aside = 8.0 * (shown - beside)
    let up = aside / 2.0
    let far = ((10.0 + aside) * (10.0 + aside) + up * up).sqrt()
    let close_by = ((10.0 - aside) * (10.0 - aside) + up * up).sqrt()
    let kept = (far + close_by) / (2.0 * far)
    near(
      only(stepped(form, [middle]), middle),
      at(
        8.0 * beside - 10.0 + (10.0 + aside) * kept,
        0,
        4.0 * beside + up * kept,
      ),
      1.0e-9,
    )
  }
}

///|
test "a point stays where its level shows another crease or rim than the Form" {
  let form = split_sheet(smooth_sheet())
  let middle = form.base.above(0, 0)
  let form = form.add_deltas([middle], [at(0, 0, 3.2)])
  let cage = form.evaluate()
  let crease = [(cage.above(-5, 0), middle), (middle, cage.above(5, 0))]
  let creased = form.with_evaluator(cage.with_creases(crease, [], 10))
  assert_true(stepped(creased, [middle]).is_empty())
  let sharp = form.with_evaluator(cage.with_creases([], [middle], 10))
  assert_true(stepped(sharp, [middle]).is_empty())
  // A wall drawn up from the rim: at its foot the point is on no rim of the Form.
  let foot = [
    (cage.above(-10, -20), cage.above(0, -20)),
    (cage.above(0, -20), cage.above(10, -20)),
  ]
  let (walled, _) = form.extrude_edges(foot, at(0, 0, 5))
  for pair in [(form, true), (walled, false)] {
    let slid = pair.0.add_deltas([foot[0].1], [at(2, 0, 0)])
    assert_eq(!stepped(slid, [foot[0].1]).is_empty(), pair.1)
  }
  // A point of sharpness 1 on the base has faded on the Form and still holds.
  let faint = split_sheet(smooth_sheet().with_creases([], [middle], 1)).add_deltas(
    [middle],
    [at(0, 0, 3.2)],
  )
  let shown = faint.evaluate()
  assert_true(shown.vertex_creases.is_empty() && shown.points[middle].z > 1.0)
  assert_true(stepped(faint, [middle]).is_empty())
}

///|
test "a point stays where the Form's rim or crease runs along other edges" {
  let slides = (form : Hierarchy, id : Int32, by : Double) => {
    !stepped(form.add_deltas([id], [at(by, 0, 0)]), [id]).is_empty()
  }
  let base = smooth_sheet()
  let leaf = face_above(base, base.faces, 0, -20, 10)
  let whole = Hierarchy::new(base).subdivide([leaf], (2, 2))
  let cage = whole.evaluate()
  let faces = whole.layout().faces
  let small = face_above(cage, faces, 0, -20, 5)
  let far = face_above(cage, faces, 5, -15, 5)
  let end = cage.above(0, -20)
  assert_true(whole.control(end) == Some(0))
  assert_true(slides(whole, end, -2))
  assert_false(slides(whole.delete_faces([small]), end, -2))
  let deeper = whole.subdivide([far], (2, 2))
  assert_true(deeper.depth == 2 && slides(deeper, end, -2))
  // A crease along X, turned at the middle on the Form to run along Y.
  let middle = base.above(0, 0)
  let around = []
  for corner in [(-10.0, -10.0), (0.0, -10.0), (-10.0, 0.0), (0.0, 0.0)] {
    around.push(face_above(base, base.faces, corner.0, corner.1, 10))
  }
  let along = Hierarchy::new(base.with_creases(row_of(base), [], 10)).subdivide(
    around,
    (2, 2),
  )
  let cage = along.evaluate()
  let halves = (x : Double, y : Double) => {
    [(cage.above(-x, -y), middle), (middle, cage.above(x, y))]
  }
  let across = along.with_evaluator(
    cage.with_creases(halves(5, 0), [], 0).with_creases(halves(0, 5), [], 10),
  )
  for cage in [across.evaluate_at(0), across.evaluate()] {
    assert_eq(
      cage.edge_creases.filter(c => c.a == middle || c.b == middle).length(),
      2,
    )
  }
  assert_true(slides(along, middle, 4))
  assert_false(slides(across, middle, 4))
}

///|
test "deleted faces of a refined Form leave a rim" {
  let form = split_sheet(smooth_sheet())
  let cage = form.evaluate()
  let faces = form.layout().faces
  let form = form.delete_faces([
    face_above(cage, faces, -10, -5, 5),
    face_above(cage, faces, -5, -5, 5),
  ])
  let inner = cage.above(-5, -5)
  let end = cage.above(0, -5)
  let middle = cage.above(0, 0)
  let corner = cage.above(-10, -10)
  let kept = (1.0 + 0.5.sqrt()) / 2.0
  near(
    only(stepped(form.add_deltas([inner], [at(1, 0, 2)]), [inner]), inner),
    at(-10.0 + 6.0 * kept, -5, 2.0 * kept),
    1.0e-9,
  )
  assert_true(stepped(form.add_deltas([end], [at(-1, 0, 0)]), [end]).is_empty())
  assert_true(
    stepped(form.add_deltas([middle], [at(1.6, 0, 0)]), [middle]).is_empty(),
  )
  let lifted = form.add_deltas([corner], [at(0, 0, 3.2)])
  let shown = lifted.evaluate()
  let mut average = at(0, 0, 0)
  for around in [(-20.0, -10.0), (0.0, -10.0), (-10.0, -20.0), (-10.0, 0.0)] {
    average = average + shown.points[cage.above(around.0, around.1)].scale(0.25)
  }
  assert_true(shown.points[corner].z > average.z + 1.0)
  near(only(stepped(lifted, [corner]), corner), average, 1.0e-9)
}
