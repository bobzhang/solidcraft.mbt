// Ported from `crates/engine/src/cmd/forms_prototype/freeze_tests.rs`.

///|
/// A flat 3 by 3 point grid, 10 mm square: its middle point and the two beside it along x.
fn square() -> (Form, Int32, Int32, Int32) raise FormError {
  let form = started("face", (2, 2, 1), dimensions=(10, 10, 1))
  (form, form.above(0, 0), form.above(-5, 0), form.above(5, 0))
}

///|
fn lifted(form : Form, ids : Array[Int32], by : Double) -> Array[@values.Vec3] {
  ids.map(i => form.definition.cage.points[i] + at(0, 0, by))
}

///|
fn Form::hold(self : Form, ids : Array[Int32]) -> Unit raise FormError {
  self.freeze(Some(Picked::new(vertices=ids)), true)
}

///|
fn Form::release(self : Form, ids : Array[Int32]) -> Unit raise FormError {
  self.freeze(Some(Picked::new(vertices=ids)), false)
}

///|
test "frozen points stay in a drag, and dragging only them is refused" {
  let (form, middle, left, right) = square()
  assert_eq(form.points().length(), 9)
  form.hold([middle])
  assert_eq(form.definition.frozen, [middle])
  let before = form.points()
  let ids = [left, middle, right]
  form.set_points(ids, lifted(form, ids, 2))
  assert_eq(form.points()[middle], before[middle])
  assert_eq(form.points()[left], before[left] + at(0, 0, 2))
  assert_eq(form.points()[right], before[right] + at(0, 0, 2))
  let target = form.surface_points()[left] + at(0, 0, 1)
  form.set_surface_points([left, middle], [target, at(0, 0, 9)])
  assert_eq(form.points()[middle], before[middle])
  near(form.surface_points()[left], target, 1.0e-8)
  check_unchanged(form, "the selected points are frozen", () => {
    form.set_points([middle], [at(0, 0, 5)])
  })
  check_unchanged(form, "the selected points are frozen", () => {
    form.set_surface_points([middle], [at(0, 0, 5)])
  })
}

///|
test "moving every point takes the frozen ones along" {
  let (form, middle, _, _) = square()
  form.hold([middle])
  let before = form.points()
  let all = all_points(form)
  form.set_points(all, before.map(p => p + at(1, 2, 3)))
  near(form.points()[middle], before[middle] + at(1, 2, 3), 1.0e-9)
  assert_eq(form.definition.frozen, [middle])
  form.set_points(all, before.map(p => p.scale(2)))
  near(form.points()[middle], before[middle].scale(2), 1.0e-9)
  assert_eq(form.definition.frozen, [middle])
}

///|
test "flattening and straightening leave the frozen points" {
  let (form, middle, left, right) = square()
  form.set_points([middle], lifted(form, [middle], 3))
  form.hold([left])
  let before = form.points()
  form.project(all_points(form), Plane)
  assert_eq(form.points()[left], before[left])
  assert_true(form.points()[middle].dist(before[middle]) > 0.5)
  assert_true(form.points()[right].dist(before[right]) > 0.1)
  for surface in [false, true] {
    let (form, middle, left, right) = square()
    form.set_points([middle], lifted(form, [middle], 3))
    form.hold([left])
    form.project(
      [left, middle, right],
      Line,
      surface~,
      direction=at(1, 0, 0),
      origin=at(0, 0, 1),
    )
    assert_eq(form.points()[left], at(-5, 0, 0))
    let moved = if surface { form.surface_points() } else { form.points() }
    near(moved[middle], at(0, 0, 1), 1.0e-8)
    near(moved[right], at(5, 0, 1), 1.0e-8)
  }
}

///|
test "freezing is a step of its own" {
  let (form, middle, _, _) = square()
  form.hold([middle])
  form.hold([middle])
  assert_eq(form.undos(), 1)
  form.step_history(false)
  assert_eq(form.definition.frozen, [])
  form.step_history(true)
  assert_eq(form.definition.frozen, [middle])
}

///|
test "mirror partners freeze together" {
  let (form, middle, left, right) = square()
  form.set_symmetry(Some(0))
  form.hold([right])
  let both = [left, right]
  both.sort()
  assert_eq(form.definition.frozen, both)
  let before = form.points()
  form.set_points([middle], lifted(form, [middle], 2))
  assert_eq(form.points()[left], before[left])
  assert_eq(form.points()[right], before[right])
  form.release([left])
  assert_eq(form.definition.frozen, [])
}

///|
/// A tube with eight points round each ring, repeating round its Z axis when `circular`: a point of
/// its outer ring at +X, and that ring.
fn round_tube(circular : Bool) -> (Form, Int32, Array[Int32]) raise FormError {
  let form = started("tube", (2, 2, 1), dimensions=(40, 40, 30), radii=(20, 12))
  if circular {
    form.make_circular(at(0, 0, 0), at(0, 0, 1), 8, Average) |> ignore
  }
  let cage = form.definition.cage
  let kept = first_where(cage, p => p.x > 15 && p.y.abs() < 1.0e-9)
  let height = cage.points[kept].z
  let ring = points_where(cage, p => {
    (@det.hypot(p.x, p.y) - 20.0).abs() < 1.0e-9 &&
    (p.z - height).abs() < 1.0e-9
  })
  (form, kept, ring)
}

///|
test "turned copies freeze together" {
  let (form, kept, ring) = round_tube(true)
  assert_eq(ring.length(), 8)
  form.hold([kept])
  assert_eq(form.definition.frozen, ring)
  let before = form.points()
  let across = ring.filter(i => before[i].x < -15)[0]
  let inner_ring = points_where(form.definition.cage, p => {
    (p.z - before[across].z).abs() < 1.0e-9 &&
    (@det.hypot(p.x, p.y) - 12.0).abs() < 1.0e-9
  })
  assert_eq(inner_ring.length(), 8)
  let inner = inner_ring.filter(i => {
      before[i].x < -5 && before[i].y.abs() < 1.0e-9
    })[0]
  let ids = [across, inner]
  form.set_points(ids, lifted(form, ids, 2))
  for i in ring {
    assert_eq(form.points()[i], before[i])
  }
  for i in inner_ring {
    near(form.points()[i], before[i] + at(0, 0, 2), 1.0e-9)
  }
  form.release([across])
  assert_eq(form.definition.frozen, [])
}

///|
test "repeating a Form freezes the copies of its frozen points" {
  let (form, kept, ring) = round_tube(false)
  form.hold([kept])
  let undo = form.undos()
  let axis = at(0, 0, 1)
  form.make_circular(at(0, 0, 0), axis, 8, Average) |> ignore
  assert_eq(form.definition.frozen, ring)
  assert_eq(form.undos(), undo + 1)
  form.step_history(false)
  assert_eq(form.definition.frozen, [kept])
  let across = ring.filter(i => form.points()[i].x < -15)[0]
  form.set_points([across], lifted(form, [across], 2))
  form.hold([across])
  check_unchanged(
    form,
    "this edit would move frozen points \{across}; unfreeze them first",
    () => form.make_circular(at(0, 0, 0), axis, 8, Sector(kept)) |> ignore,
  )
}

///|
fn opened(definition : Definition, frozen : Array[Int32]) -> String {
  try Form::new({ ..definition, frozen, }) catch {
    FormError(why) => why
  } noraise {
    _ => ""
  }
}

///|
test "a file with only some of the turned copies frozen is refused" {
  let (form, kept, ring) = round_tube(true)
  let source = form.definition
  assert_eq(opened(source, ring), "")
  let missing = ring.filter(i => i != kept)[0]
  assert_eq(
    opened(source, [kept]),
    "Form point \{missing} is a turned copy of a frozen point but is not frozen",
  )
  // A number of sectors that nothing has must not make the walk round the ring endless.
  guard source.symmetry is Some(symmetry) && symmetry.circular is Some(circular) else {
    fail("no axis")
  }
  let partners = symmetry.partners.copy()
  partners[kept] = kept
  let forged = {
    ..symmetry,
    partners,
    circular: Some({ ..circular, sectors: 2147483647, }),
  }
  assert_eq(
    opened({ ..source, symmetry: Some(forged), }, [kept]),
    "subdivision: invalid saved symmetry",
  )
}

///|
test "mirroring doesn't move a frozen point" {
  let (form, _, left, right) = square()
  form.set_points([right], lifted(form, [right], 2))
  form.hold([left])
  let undo = form.undos()
  let across = at(1, 0, 0)
  for keep in [Positive, Average] {
    check_unchanged(
      form,
      "this edit would move frozen points \{left}; unfreeze them first",
      () => form.make_symmetric(at(0, 0, 0), across, keep) |> ignore,
    )
  }
  form.make_symmetric(at(0, 0, 0), across, Negative) |> ignore
  assert_eq(form.points()[left], at(-5, 0, 0))
  assert_eq(form.points()[right], at(5, 0, 0))
  let both = [left, right]
  both.sort()
  assert_eq(form.definition.frozen, both)
  assert_eq(form.undos(), undo + 1)
  let (form, middle, _, _) = square()
  form.set_points([middle], [at(0.5, 0, 0)])
  form.hold([middle])
  check_unchanged(
    form,
    "this edit would move frozen points \{middle}; unfreeze them first",
    () => form.make_symmetric(at(0, 0, 0), across, Positive) |> ignore,
  )
}

///|
test "a second skin and a new ring leave the frozen points" {
  let (form, middle, left, _) = square()
  form.set_symmetry(Some(0))
  form.hold([left, middle])
  let before = form.points()
  let held = form.definition.frozen
  for row in [(2.0, false), (-2.0, true)] {
    let (distance, sharp) = row
    let thick = form.copy()
    thick.use_tool(Thicken(distance, sharp), Picked::new())
    let points = thick.points()
    assert_eq(points.length(), 18)
    assert_eq(thick.definition.frozen, held)
    for i, p in before {
      assert_eq(points[i], p)
      near(points[9 + i], p + at(0, 0, distance), 1.0e-12)
    }
  }
  let (form, middle, left, _) = square()
  form.set_points([middle], lifted(form, [middle], 4))
  form.hold([left, middle])
  let before = form.points()
  let held = form.definition.frozen
  form.insert_loop((left, middle), 0.5) |> ignore
  let points = form.points()
  assert_eq(points.length(), 12)
  for i, p in before {
    assert_eq(points[i], p)
  }
  assert_true(points[9:].contains(at(-2.5, 0, 2)))
  assert_eq(form.definition.frozen, held)
}

///|
test "welding refuses a frozen point and renumbers the others" {
  let (form, _, _, _) = square()
  let points = form.points()
  assert_eq(points[0], at(-5, -5, 0))
  assert_eq(points[1], at(0, -5, 0))
  assert_eq(points[8], at(5, 5, 0))
  let pair = Picked::new(vertices=[0, 1])
  for row in [(0, "move"), (1, "remove")] {
    let (id, verb) = row
    let held = form.copy()
    held.hold([id])
    check_unchanged(
      held,
      "this edit would \{verb} frozen points \{id}; unfreeze them first",
      () => held.use_tool(Weld, pair),
    )
  }
  form.hold([8])
  form.use_tool(Weld, pair)
  assert_eq(form.points()[0], at(-2.5, -5, 0))
  assert_eq(form.definition.frozen, [7])
  assert_eq(form.points()[7], points[8])
}

///|
test "tools that renumber the points take the frozen ones along" {
  let (form, _, _, _) = square()
  let faces = form.definition.cage.faces
  let corner = faces[0].filter(v => {
      faces.filter(f => f.contains(v)).length() == 1
    })[0]
  let mut far = 8
  while faces[0].contains(far) {
    far -= 1
  }
  assert_true(corner < far)
  form.hold([far])
  let before = form.points()[far]
  form.use_tool(DeleteFaces, Picked::new(faces=[0]))
  assert_eq(form.points().length(), 8)
  assert_eq(form.definition.frozen, [far - 1])
  assert_eq(form.points()[far - 1], before)
  form.step_history(false)
  form.hold([corner])
  check_unchanged(
    form,
    "this edit would remove frozen points \{corner}; unfreeze them first",
    () => form.use_tool(DeleteFaces, Picked::new(faces=[0])),
  )
}

///|
test "extruding and placing keep the frozen points, scaling them is refused" {
  let (form, middle, left, _) = square()
  let corner = form.definition.cage.faces[0].filter(v => {
      v != middle && v != left
    })[0]
  form.hold([corner, middle])
  let state = form.state()
  let said = refusal(() => {
    form.set_parameters(
      { ..form.definition.parameters, dimensions: (20, 10, 1), },
      0.05,
      _ => deny("not sculpted"),
    )
  })
  check(said.has_prefix("this edit would move frozen points "), said)
  check(form.state() == state, "refused parameters")
  let before = form.points()
  form.use_tool(ExtrudeFaces(at(0, 0, 3)), Picked::new(faces=[0]))
  assert_eq(form.points()[corner], before[corner])
  assert_eq(form.points()[middle], before[middle])
  assert_eq(form.definition.frozen.length(), 2)
  form.step_history(false)
  form.transform(@geom.Matrix::translation_of(at(0, 0, 7)))
  assert_eq(form.definition.frozen.length(), 2)
  for i, p in form.points() {
    near(p, before[i] + at(0, 0, 7), 1.0e-9)
  }
}

///|
test "what is frozen and what a file says is checked" {
  let (form, middle, left, right) = square()
  let source = form.definition
  check_unchanged(form, "select points, edges or faces", () => {
    form.freeze(Some(Picked::new()), true)
  })
  check_unchanged(form, "point 99 is not an editable point of this Form", () => {
    form.hold([99])
  })
  check_unchanged(form, "face 99 is not a face of this Form", () => {
    form.freeze(Some(Picked::new(faces=[99])), true)
  })
  check_unchanged(form, "point 99 is not an editable point of this Form", () => {
    form.freeze(Some(Picked::new(edges=[(middle, 99)])), true)
  })
  let face = source.cage.faces[0].copy()
  face.sort()
  form.freeze(Some(Picked::new(faces=[0])), true)
  assert_eq(form.definition.frozen, face)
  form.freeze(None, true)
  assert_eq(form.definition.frozen, all_points(form))
  form.set_symmetry(Some(0))
  let mirrored = form.definition
  assert_eq(opened(source, [middle]), "")
  assert_eq(
    opened(source, [9]),
    "frozen Form point 9 is not a point of the Form",
  )
  assert_eq(opened(mirrored, [middle]), "")
  assert_eq(
    opened(mirrored, [left]),
    "Form point \{right} is the mirror partner of a frozen point but is not frozen",
  )
}

///|
fn frozen_at(definition : Definition) -> Array[@values.Vec3] {
  placed_in_order(definition.cage.points, definition.frozen)
}

///|
fn placed_in_order(
  points : Array[@values.Vec3],
  ids : Array[Int32],
) -> Array[@values.Vec3] {
  let out = ids.map(i => points[i])
  out.sort_by((a, b) => (a.x, a.y, a.z).compare((b.x, b.y, b.z)))
  out
}

///|
test "taking a Form apart keeps each frozen point in the part it lands in" {
  let form = started("box", (2, 2, 2), dimensions=(10, 10, 10))
  let { points, faces, .. } = form.definition.cage
  // A side of the box without face 0, whose middle point has the lowest number.
  let mut side = []
  let mut centre = points.length()
  for axis in 0..<3 {
    for sense in [-1.0, 1.0] {
      let height = (v : Int32) => {
        sense *
        (match axis {
          0 => points[v].x
          1 => points[v].y
          _ => points[v].z
        })
      }
      let mut top = height(0)
      for v in 0..<points.length() {
        if height(v) > top {
          top = height(v)
        }
      }
      let on = faces.filter(f => f.all(v => (height(v) - top).abs() < 1.0e-9))
      let middle = on[0].filter(v => on.all(f => f.contains(v)))[0]
      if !on.contains(faces[0]) && middle < centre {
        side = on
        centre = middle
      }
    }
  }
  let edges = []
  let mut on = 0
  for f in side {
    for e in ring_edges(f) {
      if e.0 != centre && e.1 != centre {
        edges.push(e)
      }
      if e.0 > on {
        on = e.0
      }
    }
  }
  assert_eq(side.length(), 4)
  assert_eq(edges.length(), 8)
  let mut off = points.length() - 1
  while side.any(f => f.contains(off)) {
    off -= 1
  }
  assert_true(on > centre && off > centre && on > 8)
  form.hold([on, off])
  let joined = form.copy()
  assert_true(joined.unweld_parts(edges, separate=false) is None)
  assert_eq(
    frozen_at(joined.definition),
    placed_in_order(points, [on, on, off]),
  )
  guard form.unweld_parts(edges) is Some(id) else { fail("no part") }
  let part = form.parts()[0].definition
  assert_eq(frozen_at(form.definition), placed_in_order(points, [on, off]))
  assert_eq(frozen_at(part), placed_in_order(points, [on]))
  let last = if on > off { on } else { off }
  assert_eq(form.definition.frozen.last(), Some(last - 1))
  let first = opening(form.definition.cage)
  check_unchanged(
    form,
    "the other Form has frozen points; unfreeze them there first",
    () => form.weld_part(id, first, opening(part.cage)),
  )
}
