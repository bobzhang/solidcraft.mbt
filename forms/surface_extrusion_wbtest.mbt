// Ported from the tests of extrusions by the surface in `crates/engine/src/cmd/forms_prototype.rs` and
// `forms_prototype/freeze_tests.rs`.

///|
/// Turn and move a Form somewhere.
fn Form::lay_askew(self : Form) -> Unit raise {
  self.transform(
    @geom.Matrix::rotation(at(0, 0, 0), at(1, 2, 3), 0.6).then(
      @geom.Matrix::translation(at(11, -7, 9)),
    ),
  )
}

///|
test "a surface extrusion puts the cap's surface where it was plus the move, as one step" {
  for
    how in [
      (false, false, false),
      (true, false, false),
      (false, true, false),
      (false, true, true),
    ] {
    let (whole, refined, placed) = how
    let form = started(
      "face",
      if whole {
        (1, 1, 1)
      } else {
        (2, 2, 1)
      },
      dimensions=(12, 12, 1),
    )
    let mut face = 0
    if refined {
      form.refine([0], (2, 2))
      guard form.definition.hierarchy is Some(h) else { fail("not refined") }
      face = h.base.faces.length()
      let id = form.faces()[face][0]
      form.set_surface_points([id], [form.surface_points()[id] + at(0, 0, 0.03)])
    }
    if placed {
      form.lay_askew()
    }
    let before = form.definition()
    let undos = form.undos()
    let anchors = form.faces()[face].map(id => form.surface_points()[id])
    let delta = before.placement.vector(at(0.2, -0.1, 1))
    check_unchanged(form, "start a surface extrusion gesture first", () => {
      form.drag_extrusion(
        [face],
        [],
        at(0, 0, 1),
        checkpoint=false,
        surface=true,
      )
    })
    for step in [(true, 2.0), (false, 4.0)] {
      let by = delta.scale(step.1)
      form.drag_extrusion([face], [], by, checkpoint=step.0, surface=true)
      for i, id in form.faces()[face] {
        near(form.surface_points()[id], anchors[i] + by, 1.0e-7)
      }
      assert_eq(
        form.definition.cage.faces.length(),
        before.cage.faces.length() + 4,
      )
      assert_eq(form.undos(), undos + 1)
      check(form.definition.placement == before.placement, "placed elsewhere")
    }
    let after = form.definition()
    check_unchanged(form, "surface extrusion gesture is stale", () => {
      form.drag_extrusion(
        [99999],
        [],
        at(0, 0, 5),
        checkpoint=false,
        surface=true,
      )
    })
    check_unchanged(
      form,
      "continue the extrusion with its original surface mode",
      () => form.drag_extrusion([face], [], at(0, 0, 5), checkpoint=false),
    )
    let nothing = try
      form.drag_extrusion(
        [face],
        [],
        at(0, 0, 0),
        checkpoint=false,
        surface=true,
      )
    catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(nothing && form.definition() == after)
    form.step_history(false)
    check(form.definition() == before, "undone")
    form.step_history(true)
    check(form.definition() == after, "done again")
    check(
      Definition::of_json(@json.parse(after.to_json().stringify())) == after,
      "read back",
    )
  }
  // Without `surface` the points move.
  let form = started("face", (2, 2, 1))
  let cage = form.definition().cage
  form.drag_extrusion([0], [], at(0, 0, 2))
  check(
    form.definition().cage == cage.extrude_faces([0], at(0, 0, 2)).cage,
    "the points",
  )
  check_unchanged(
    form,
    "continue the extrusion with its original control mode",
    () => {
      form.drag_extrusion([0], [], at(0, 0, 3), checkpoint=false, surface=true)
    },
  )
}

///|
test "a surface extrusion of a coarse box keeps the profile of its cap" {
  let form = started("box", (1, 1, 1), dimensions=(20, 20, 20), levels=2)
  let before = form.definition()
  let fine = before.cage.refined(1)
  let stations = fine.limit_vertices()
  // Dividing adds the middles of the edges and then those of the faces.
  let middle = 8 + 12
  let cap = Set([])
  for f in fine.faces[:4] {
    for id in f {
      cap.insert(id)
    }
  }
  assert_eq(cap.length(), 9)
  near(stations[middle], at(0, 0, 680.0 / 81.0), 1.0e-12)
  // From a drag in SolidCraft.
  let target = at(0.9044602749883381, 2.1739930145698736, 1.2695327395815355)
  let mut faces = None
  for step in [(true, target + at(0, 0, 0.4)), (false, target)] {
    form.drag_extrusion([0], [], step.1, checkpoint=step.0, surface=true)
    guard form.definition.hierarchy is Some(h) else { fail("not refined") }
    assert_true(h.base == before.cage && h.depth == 1)
    assert_true(h.details.all(l => l.is_empty()))
    let { cage, .. } = form.definition
    assert_eq((form.faces().length(), cage.faces.length()), (14, 32))
    assert_true(!form.is_control(middle))
    assert_eq(form.undos(), 1)
    let owners = h.layout().owners
    for cell in 0..<24 {
      assert_eq(owners[cell], cell / 4)
    }
    for face in 1..<6 {
      let corners = before.cage.faces[face]
      assert_eq(form.faces()[face].filter(id => corners.contains(id)), corners)
    }
    let now = Set([])
    for f in cage.faces[:4] {
      for id in f {
        now.insert(id)
      }
    }
    for id, p in fine.points {
      assert_true(now.contains(id) || cage.points[id] == p)
    }
    for cell in 0..<4 {
      for k, new in cage.faces[cell] {
        near(
          form.surface_points()[new],
          stations[fine.faces[cell][k]] + step.1,
          1.0e-7,
        )
      }
    }
    match faces {
      None => faces = Some(cage.faces)
      Some(faces) => assert_eq(cage.faces, faces)
    }
  }
  assert_true(form.definition().is_closed())
  let after = form.definition()
  form.step_history(false)
  check(form.definition() == before, "undone")
  form.step_history(true)
  check(form.definition() == after, "done again")
}

///|
test "a surface extrusion of an edge moves the rim from where its surface was" {
  for refined in [false, true] {
    let form = started("face", (2, 2, 1), dimensions=(12, 12, 1))
    if refined {
      form.refine([0], (2, 2))
    }
    let before = form.definition()
    let anchors = form.surface_points()
    let ring = before.cage.boundary_loops()[0]
    let rim = Set([])
    for i, a in ring {
      rim.insert(key(a, ring[(i + 1) % ring.length()]))
    }
    let edge = if refined {
      let paths = form.hierarchy().layout().paths
      let long = paths[found(
          paths.search_by(p => {
            p.1.length() > 2 &&
            Array::makei(p.1.length() - 1, i => key(p.1[i], p.1[i + 1])).all(k => {
              rim.contains(k)
            })
          }),
        )].1
      (long[0], long[long.length() - 1])
    } else {
      (ring[0], ring[1])
    }
    let undos = form.undos()
    for step in [(true, 1.0), (false, 3.0)] {
      form.drag_extrusion(
        [],
        [edge],
        at(0, 0, step.1),
        checkpoint=step.0,
        surface=true,
      )
      for wall in form.definition.cage.faces[before.cage.faces.length():] {
        for pair in [(wall[0], wall[3]), (wall[1], wall[2])] {
          near(
            form.surface_points()[pair.1],
            anchors[pair.0] + at(0, 0, step.1),
            1.0e-7,
          )
        }
      }
      assert_true(!form.extruded_edges().is_empty())
      assert_eq(form.undos(), undos + 1)
    }
    form.step_history(false)
    check(form.definition() == before, "undone")
  }
}

///|
test "a surface extrusion with symmetry moves the images and keeps the seam in its plane" {
  for
    how in [
      (false, false, false),
      (false, true, true),
      (true, false, true),
      (true, true, false),
    ] {
    let (joined, by_edge, placed) = how
    let form = started("face", (4, 3, 1), dimensions=(16, 12, 1))
    form.set_symmetry(Some(0))
    if placed {
      form.lay_askew()
    }
    let before = form.definition()
    let points = before.cage.points
    let undos = form.undos()
    let anchors = form.surface_points()
    let faces = form.faces()
    let low = if joined { 0.0 } else { 4.0 }
    let fits = (ids : Array[Int32]) => {
      ids.all(id => points[id].x >= low) &&
      (!joined || ids.any(id => points[id].x == 0.0))
    }
    let face = found(faces.search_by(fits))
    let ring = before.cage.boundary_loops()[0]
    let i = found(
      Array::makei(ring.length(), i => [ring[i], ring[(i + 1) % ring.length()]]).search_by(
        fits,
      ),
    )
    let edge = (ring[i], ring[(i + 1) % ring.length()])
    let selected = form.with_images([face])
    for step in [(true, 1.0), (false, 3.0)] {
      form.drag_extrusion(
        if by_edge {
          []
        } else {
          [face]
        },
        if by_edge {
          [edge]
        } else {
          []
        },
        before.placement.vector(at(0.5, 0, step.1)),
        checkpoint=step.0,
        surface=true,
      )
      let there = form.surface_points()
      let pairs = []
      if by_edge {
        for wall in form.definition.cage.faces[before.cage.faces.length():] {
          pairs.push((wall[0], wall[3]))
          pairs.push((wall[1], wall[2]))
        }
      } else {
        for id in selected {
          for k, old in faces[id] {
            pairs.push((old, form.faces()[id][k]))
          }
        }
      }
      for pair in pairs {
        let x = if joined {
          0.0
        } else if points[pair.0].x > 0.0 {
          0.5
        } else {
          -0.5
        }
        near(
          there[pair.1],
          anchors[pair.0] + before.placement.vector(at(x, 0, step.1)),
          1.0e-7,
        )
      }
      guard form.definition.symmetry is Some(s) else { fail("symmetry") }
      s.validate_reflection(form.definition.cage)
      assert_eq(form.undos(), undos + 1)
    }
    form.step_history(false)
    check(form.definition() == before, "undone")
  }
}

///|
test "a surface extrusion takes the frozen points along that it numbers anew" {
  let grid = () => started("face", (2, 2, 1), dimensions=(10, 10, 1))
  let form = grid()
  // Extruding the whole sheet drops its middle point.
  let middle = found(
    form.points().search_by(p => p.x.abs() < 1.0e-9 && p.y.abs() < 1.0e-9),
  )
  let last = 8
  assert_true(middle < last)
  form.hold([last])
  let there = form.points()[last]
  let held = grid()
  held.hold([middle, last])
  check_unchanged(
    held,
    "this edit would remove frozen points \{middle}; unfreeze them first",
    () => held.drag_extrusion([0, 1, 2, 3], [], at(0, 0, 2), surface=true),
  )
  for step in [(true, 2.0), (false, 3.0)] {
    form.drag_extrusion(
      [0, 1, 2, 3],
      [],
      at(0, 0, step.1),
      checkpoint=step.0,
      surface=true,
    )
    assert_eq(form.definition.frozen, [last - 1])
    near(form.points()[last - 1], there, 1.0e-9)
  }
}

///|
test "a surface extrusion of a coarse box keeps the frozen points of the coarse cage" {
  let form = started("box", (1, 1, 1), levels=2)
  let cage = form.definition.cage
  let mut top = 0
  let height = (f : Array[Int32]) => {
    f.fold(init=0.0, (sum, id) => sum + cage.points[id].z)
  }
  for i, f in cage.faces {
    if height(f) > height(cage.faces[top]) {
      top = i
    }
  }
  let corner = cage.faces[top][0]
  let mut bottom = 0
  while cage.faces[top].contains(bottom) {
    bottom += 1
  }
  form.hold([corner, bottom])
  let surface = form.surface_points()
  form.drag_extrusion([top], [], at(0, 0, 5), surface=true)
  guard form.definition.hierarchy is Some(h) else { fail("not refined") }
  assert_eq(h.depth, 1)
  assert_eq(form.definition.frozen, closure([corner, bottom], None))
  let coarse = h.evaluate_at(0)
  for id in [corner, bottom] {
    near(coarse.points[id], cage.points[id], 1.0e-9)
  }
  near(form.surface_points()[bottom], surface[bottom], 1.0e-9)
  // The new walls meet at the top corner, so the surface there changes while the point stays.
  let changed = form.surface_points()[corner].dist(surface[corner])
  assert_true(changed >= 1.2 && changed < 1.25)
}

///|
test "another Form is put beside as it was kept" {
  let form = started("face", (2, 2, 1))
  let other = started("box", (1, 1, 1)).definition()
  let undos = form.undos()
  let revision = form.revision()
  assert_eq(form.add_part("Lid", other), 1)
  assert_eq(form.add_part("Base", other), 2)
  assert_true(form.revision() > revision && form.undos() == undos)
  let parts = form.parts()
  assert_eq(parts.map(p => (p.id, p.name)), [(1, "Lid"), (2, "Base")])
  check(parts[0].definition == other, "the other")
  let why = "A Form requires a bounded part count and name"
  check_unchanged(form, why, () => form.add_part("", other) |> ignore)
  let bad = { ..other, frozen: [99], }
  check_unchanged(form, "frozen Form point 99 is not a point of the Form", () => {
    form.add_part("Bad", bad) |> ignore
  })
  while form.parts().length() < MAX_PARTS {
    form.add_part("More", other) |> ignore
  }
  check_unchanged(form, why, () => form.add_part("One", other) |> ignore)
}
