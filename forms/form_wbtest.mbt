// Ported from the tests of `crates/engine/src/cmd/forms_prototype.rs`.

///|
fn started(
  kind : String,
  segments : (Int32, Int32, Int32),
  dimensions~ : (Double, Double, Double) = (40, 40, 40),
  radii~ : (Double, Double) = (20, 7),
  levels~ : Int32 = 1,
) -> Form raise FormError {
  Form::new(
    Definition::of(Parameters::new(kind, dimensions~, segments~, radii~)),
    levels~,
  )
}

///|
fn Form::undos(self : Form) -> Int32 {
  self.history().0
}

///|
/// All that a refusal must leave as it is.
fn Form::state(self : Form) -> (Definition, (Int32, Int32), Int32, Int32) {
  (self.definition, self.history(), self.revision, self.parts.length())
}

///|
fn check(same : Bool, what : String) -> Unit raise {
  if !same {
    fail(what)
  }
}

///|
fn check_unchanged(
  form : Form,
  why : String,
  edit : () -> Unit raise FormError,
) -> Unit raise {
  let before = form.state()
  let said = try edit() catch {
    FormError(w) => w
  } noraise {
    _ => "it did it"
  }
  assert_eq(said, why)
  check(form.state() == before, "changed by: \{why}")
}

///|
fn Form::edges_at_x(
  self : Form,
  x : Double,
) -> Array[(Int32, Int32)] raise FormError {
  edges_where(self.definition.cage, p => p.x == x)
}

///|
fn all_points(form : Form) -> Array[Int32] {
  Array::makei(form.definition.cage.points.length(), i => i)
}

///|
test "extruding an edge twice reports the rim it moved" {
  for sides in [4, 5] {
    let points = Array::makei(sides, i => {
      let angle = TAU * i.to_double() / sides.to_double()
      at(4.0 * @det.cos(angle), 4.0 * @det.sin(angle), 0)
    })
    let form = Form::new(
      {
        ..Definition::of(Parameters::new("face", segments=(1, 1, 1))),
        cage: Cage::new(points, [Array::makei(sides, i => i)]),
      },
      levels=1,
    )
    let mut edge = (0, 1)
    for step in 1..<3 {
      let before = form.definition.cage.faces.length()
      form.drag_extrusion([], [edge], at(0, 0, 1))
      let cage = form.definition.cage
      assert_eq(cage.faces.length(), before + 1)
      guard form.extruded_edges() is [rim] else { fail("not one edge") }
      for v in [rim.0, rim.1] {
        assert_true(v != edge.0 && v != edge.1)
        assert_true((cage.points[v].z - step.to_double()).abs() < 1.0e-9)
      }
      assert_eq(form.undos(), step)
      edge = rim
    }
  }
}

///|
test "an extrusion that is dragged is one step and starts from the same cage" {
  let form = started("box", (1, 1, 1))
  let before = form.definition
  form.drag_extrusion([0], [], at(0, 0, 1))
  let first = form.definition.cage
  form.drag_extrusion([0], [], at(0, 0, 5), checkpoint=false)
  assert_eq(form.definition.cage.faces, first.faces)
  assert_true(form.definition.cage.points != first.points)
  assert_eq(form.undos(), 1)
  check_unchanged(form, "extrusion gesture is stale", () => {
    form.drag_extrusion([1], [], at(0, 0, 5), checkpoint=false)
  })
  form.step_history(false)
  check(form.definition == before, "undo")
  check_unchanged(form, "extrusion gesture is stale", () => {
    form.drag_extrusion([0], [], at(0, 0, 5), checkpoint=false)
  })
}

///|
fn ring_edges(face : Array[Int32]) -> Array[(Int32, Int32)] {
  Array::makei(face.length(), i => (face[i], face[(i + 1) % face.length()]))
}

///|
fn opening(cage : Cage) -> (Int32, Int32) raise FormError {
  let ring = cage.boundary_loops()[0]
  (ring[0], ring[1])
}

///|
test "taking a Form apart and sewing it together can both be undone" {
  let form = started("box", (1, 1, 1), dimensions=(10, 10, 10))
  let original = form.definition
  let edges = ring_edges(original.cage.faces[0])
  form.begin_tool()
  form.preview_tool(f => f.unweld_parts(edges) |> ignore)
  assert_eq(form.parts().length(), 1)
  form.cancel_tool()
  check(form.definition == original && form.parts().is_empty(), "cancel")
  guard form.unweld_parts(edges) is Some(part) else { fail("no part") }
  let first = opening(form.definition.cage)
  let second = opening(form.parts()[0].definition.cage)
  assert_eq(form.undos(), 1)
  form.step_history(false)
  check(form.definition == original && form.parts().is_empty(), "undo")
  form.step_history(true)
  form.weld_part(part, first, second)
  check(form.definition.cage == original.cage, "sewn together")
  assert_true(form.parts().is_empty())
  assert_eq(form.undos(), 2)
  form.step_history(false)
  assert_eq(form.parts().length(), 1)
  form.step_history(true)
  check(form.definition.cage == original.cage, "sewn together again")
}

///|
fn quarter_turned(p : @values.Vec3) -> @values.Vec3 {
  at(-p.y + 30, p.x - 10, p.z + 7)
}

///|
test "moving all points moves the frame, moving some moves the cage" {
  let form = started("box", (1, 1, 1))
  let original = form.definition
  let targets = original.cage.points.map(quarter_turned)
  form.set_points(all_points(form), targets)
  assert_true(form.definition.cage == original.cage)
  assert_true(!form.definition.placement.is_identity())
  assert_eq(form.undos(), 1)
  for i, p in form.points() {
    assert_true(p.dist(targets[i]) < 1.0e-10)
  }
  let placed = form.definition
  let target = form.surface_points()[0] + at(0.2, -0.1, 0.3)
  form.set_surface_points([0], [target])
  assert_true(form.surface_points()[0].dist(target) < 1.0e-9)
  assert_true(form.definition.placement == placed.placement)
  assert_true(form.definition.cage != original.cage)
  form.step_history(false)
  check(form.definition == placed, "undo to the placed Form")
  form.step_history(false)
  check(form.definition == original, "undo to the first Form")
  form.step_history(true)
  check(form.definition == placed, "redo")
  check_unchanged(
    form,
    "Form placement requires a proper orthonormal frame and bounded origin",
    () => {
      form.transform(
        @geom.Matrix::of_axes(
          at(2, 0, 0),
          at(0, 1, 0),
          at(0, 0, 1),
          at(0, 0, 0),
        ),
      )
    },
  )
}

///|
test "scaling the whole of a flat or a solid Form keeps its mirror" {
  for kind in ["face", "box"] {
    let form = started(kind, (1, 1, 1))
    form.set_symmetry(Some(0))
    guard form.definition.symmetry is Some(before) else { fail("no mirror") }
    let targets = form.points().map(p => p.scale(1.6) + at(10, -8, 2))
    form.set_points(all_points(form), targets)
    guard form.definition.symmetry is Some(after) else { fail("no mirror") }
    assert_eq(after.partners, before.partners)
    let points = form.definition.cage.points
    for i, j in after.partners {
      assert_true(after.reflect(points[i]).dist(points[j]) < 1.0e-8)
    }
    for i, p in form.points() {
      assert_true(p.dist(targets[i]) < 1.0e-8)
    }
  }
}

///|
test "a preview starts from the Form before it and cancel brings back what can be redone" {
  let form = started("face", (2, 2, 2), levels=2)
  form.set_points([0], [form.points()[0] + at(0, 0, 1)])
  form.step_history(false)
  let original = form.definition
  assert_true(form.history() == (0, 1))
  form.begin_tool()
  for distance in [1.0, 3.0] {
    form.preview_tool(f => f.use_tool(Thicken(distance, true), Picked::new()))
    let points = form.definition.cage.points
    assert_eq(points.length(), original.cage.points.length() * 2)
    assert_eq(form.undos(), 1)
    let mut top = -1.0
    for p in points {
      if p.z > top {
        top = p.z
      }
    }
    assert_eq(top, distance)
  }
  let good = form.state()
  assert_true(
    refusal(() => {
      form.preview_tool(f => f.use_tool(Thicken(0, false), Picked::new()))
    }) !=
    "",
  )
  check(form.state() == good, "a refused preview")
  check_unchanged(form, "apply or cancel the active Form tool first", () => {
    form.step_history(false)
  })
  form.cancel_tool()
  check(form.definition == original, "cancel")
  assert_true(form.history() == (0, 1))
  form.begin_tool()
  form.preview_tool(f => f.use_tool(Thicken(2, false), Picked::new()))
  form.apply_tool()
  assert_true(!form.has_preview())
  form.step_history(false)
  check(form.definition == original, "undo of an applied preview")
}

///|
test "a mirror is refused where the creases have none" {
  let form = started("box", (1, 1, 1), levels=0)
  let edge = edges_where(form.definition.cage, p => p.x > 0)[0]
  form.use_tool(Crease(2), Picked::new(edges=[edge]))
  let before = form.state()
  assert_true(
    refusal(() => form.set_symmetry(Some(0))).contains(
      "creases must be mirrored",
    ),
  )
  check(form.state() == before, "a refused mirror")
}

///|
test "deleting edges takes the mirrored loop too, as one step" {
  let form = started("box", (4, 1, 1), dimensions=(40, 20, 20), levels=0)
  form.set_symmetry(Some(0))
  let source = form.definition
  assert_eq(source.cage.points.length(), 20)
  let undo = form.undos()
  let mixed = form.copy()
  let left = form.edges_at_x(-10)
  assert_eq(left.length(), 4)
  form.use_tool(DeleteEdges, Picked::new(edges=left))
  assert_eq(
    form.definition.cage.points,
    source.cage.points.filter(p => p.x.abs() != 10),
  )
  assert_eq(form.definition.cage.faces.length(), 10)
  let mirrored = () => {
    guard form.definition.symmetry is Some(s) else { fail("no mirror") }
    s.validate_reflection(form.definition.cage)
  }
  mirrored()
  assert_eq(form.undos(), undo + 1)
  let once = form.definition
  mixed.use_tool(
    DeleteEdges,
    Picked::new(edges=left, vertices=points_where(source.cage, p => p.x == -10)),
  )
  check(mixed.definition == once, "edges and points of one loop")
  form.use_tool(DeleteEdges, Picked::new(edges=form.edges_at_x(0)))
  let ends = source.cage.points.filter(p => p.x.abs() == 20)
  assert_eq(form.definition.cage.points, ends)
  assert_eq(form.definition.cage.faces.length(), 6)
  mirrored()
  assert_eq(form.undos(), undo + 2)
  form.step_history(false)
  check(form.definition == once, "undo once")
  form.step_history(false)
  check(form.definition == source, "undo twice")
  form.step_history(true)
  check(form.definition == once, "redo")
  // Two loops that are neighbours and images of each other: the edges between them stay.
  let form = started("box", (4, 1, 1), dimensions=(40, 20, 20), levels=0)
  form.set_symmetry(Some(0))
  form.use_tool(DeleteEdges, Picked::new(edges=form.edges_at_x(0)))
  let left = points_where(form.definition.cage, p => p.x == -10)
  assert_eq(left.length(), 4)
  form.use_tool(DeleteEdges, Picked::new(vertices=left))
  assert_eq(form.definition.cage.points, ends)
  assert_eq(form.definition.cage.faces.length(), 6)
}

///|
test "deleting edges with faces picked is refused" {
  let form = started("box", (4, 1, 1), dimensions=(40, 20, 20), levels=0)
  let seam = form.edges_at_x(0)
  check_unchanged(
    form,
    "Delete Edges takes edges and points; delete faces with Delete Faces",
    () => form.use_tool(DeleteEdges, Picked::new(edges=seam, faces=[0])),
  )
}

///|
fn near(a : @values.Vec3, b : @values.Vec3, by : Double) -> Unit raise {
  check(a.dist(b) < by, "\{a} is not \{b}")
}

///|
test "a mirror about a tilted plane holds through edits, a scale and undo" {
  let form = started("box", (2, 2, 2), dimensions=(60, 30, 30))
  let original = form.definition.cage
  let corner = first_where(original, p => p.x > 1 && p.y > 1 && p.z > 1)
  form.set_points([corner], [original.points[corner] + at(9, 4, -2)])
  let asymmetric = form.definition
  let angle = 15.0 * PI / 180.0
  let n = at(@det.cos(angle), 0, @det.sin(angle))
  let report = form.make_symmetric(at(2, 0, 0), n, Negative, tolerance=0.001)
  guard form.symmetry_plane() is Some((origin, normal)) else {
    fail("no plane")
  }
  near(normal, n, 1.0e-12)
  near(origin, n.scale(2.0 * @det.cos(angle)), 1.0e-12)
  assert_eq(report.groups, 9)
  assert_eq(report.fixed, 8)
  guard form.definition.symmetry is Some(symmetry) else { fail("no mirror") }
  assert_true(symmetry.own_plane() is None)
  let at_point = (v : Int32) => form.definition.cage.points[v]
  symmetry.validate_reflection(form.definition.cage)
  let partner = symmetry.partners[corner]
  assert_eq(at_point(partner), original.points[partner])
  near(at_point(corner), symmetry.reflect(original.points[partner]), 1.0e-12)
  let target = at_point(partner) + at(-3, 2, 1)
  form.set_points([partner], [target])
  near(at_point(partner), target, 1.0e-12)
  near(at_point(corner), symmetry.reflect(target), 1.0e-12)
  let surface = form.surface_points()[partner] + at(0, 0, 1.5)
  form.set_surface_points([partner], [surface])
  near(form.surface_points()[partner], surface, 1.0e-8)
  near(form.surface_points()[corner], symmetry.reflect(surface), 1.0e-8)
  form.set_points(all_points(form), form.points().map(p => p.scale(1.5)))
  guard form.definition.symmetry is Some(scaled) else { fail("no mirror") }
  guard scaled.normal is Some(turned) else { fail("no normal") }
  near(turned, n, 1.0e-12)
  assert_true((scaled.origin - 3.0 * @det.cos(angle)).abs() < 1.0e-9)
  scaled.validate_reflection(form.definition.cage)
  for _ in 0..<3 {
    form.step_history(false)
  }
  check(form.definition.symmetry == Some(symmetry), "undo of the edits")
  form.step_history(false)
  check(form.definition == asymmetric, "undo of the mirror")
  form.step_history(true)
  check(form.definition.symmetry == Some(symmetry), "redo of the mirror")
}

///|
fn nearest_to(points : Array[@values.Vec3], q : @values.Vec3) -> Int32 {
  let mut best = 0
  for i, p in points {
    if p.dist(q) < points[best].dist(q) {
      best = i
    }
  }
  best
}

///|
test "a sector repeated round an axis holds through edits, a scale and undo" {
  let form = started("tube", (2, 2, 1), dimensions=(40, 40, 30), radii=(20, 12))
  let points = form.definition.cage.points
  let pulled = points_where(form.definition.cage, p => {
    (@det.atan2(p.y, p.x) * 180.0 / PI - 90.0).abs() < 1.0e-6
  })
  assert_eq(pulled.length(), 6)
  form.set_points(pulled, pulled.map(i => points[i] + at(3, 7, 2)))
  let asymmetric = form.definition
  let kept = points.search_by(p => p.x > 15 && p.y.abs() < 1.0e-9).unwrap_or(-1)
  let report = form.make_circular(
    at(0, 0, 0),
    at(0, 0, 1),
    8,
    Sector(kept),
    tolerance=0.001,
  )
  assert_true(form.symmetry_plane() is None)
  assert_true(form.symmetry_axis() == Some((at(0, 0, 0), at(0, 0, 1), 8)))
  assert_eq(report.groups, 6)
  assert_eq(report.fixed, 0)
  assert_eq(report.moved, 6)
  assert_eq(report.mismatched, 12)
  for i, p in form.points() {
    near(p, points[i], 1.0e-9)
  }
  guard form.definition.symmetry is Some(symmetry) else { fail("no axis") }
  assert_eq(symmetry.partners, points.map(p => nearest_to(points, spun(45)(p))))
  let target = points[kept] + at(2, 1, -3)
  form.set_points([kept], [target])
  for k in 0..<8 {
    let turn = spun(45.0 * k.to_double())
    let copy = nearest_to(points, turn(points[kept]))
    near(form.points()[copy], turn(target), 1.0e-9)
  }
  let surface = form.surface_points()[kept] + at(0, 0, 1.5)
  form.set_surface_points([kept], [surface])
  near(form.surface_points()[kept], surface, 1.0e-8)
  let opposite = nearest_to(points, spun(180)(points[kept]))
  near(form.surface_points()[opposite], spun(180)(surface), 1.0e-8)
  symmetry.validate_reflection(form.definition.cage)
  let all = all_points(form)
  form.set_points(all, form.points().map(p => p.scale(1.5)))
  guard form.definition.symmetry is Some(scaled) else { fail("no axis") }
  check(scaled.circular == symmetry.circular, "the axis after a scale")
  scaled.validate_reflection(form.definition.cage)
  let wide = form.points().map(p => at(p.x * 2, p.y, p.z))
  check_unchanged(
    form,
    "this scale would skew the circular symmetry; disable symmetry before applying it",
    () => form.set_points(all, wide),
  )
  for _ in 0..<3 {
    form.step_history(false)
  }
  check(form.definition.symmetry == Some(symmetry), "undo of the edits")
  form.step_history(false)
  check(form.definition == asymmetric, "undo of the axis")
  form.step_history(true)
  check(form.definition.symmetry == Some(symmetry), "redo of the axis")
}

///|
test "a pole slides along the axis and numbers that don't fit are refused" {
  let form = started("sphere", (1, 1, 1))
  let before = form.state()
  let z = at(0, 0, 1)
  for sectors in [3, 8] {
    let said = refusal(() => {
      form.make_circular(at(0, 0, 0), z, sectors, Average) |> ignore
    })
    check(
      said.contains("does not repeat \{sectors} times") &&
      said.contains("it repeats 2 or 4 times"),
      said,
    )
  }
  assert_true(
    refusal(() => form.make_circular(at(0, 0, 0), z, 1, Average) |> ignore) !=
    "",
  )
  check(form.state() == before, "refused axes")
  form.make_circular(at(0, 0, 0), at(0, 0, 2), 4, Average) |> ignore
  let north = first_where(form.definition.cage, p => p.z > 19)
  guard form.definition.symmetry is Some(symmetry) else { fail("no axis") }
  assert_eq(symmetry.partners[north], north)
  form.set_points([north], [form.points()[north] + at(6, -4, 9)])
  assert_eq(form.definition.cage.points[north], at(0, 0, 29))
  symmetry.validate_reflection(form.definition.cage)
  form.set_symmetry(None)
  assert_true(form.definition.symmetry is None)
  form.begin_tool()
  form.preview_tool(f => f.make_circular(at(0, 0, 0), z, 4, Average) |> ignore)
  assert_true(form.symmetry_axis() is Some((_, _, 4)))
  form.apply_tool()
  assert_true(form.symmetry_axis() is Some(_))
}

///|
test "a mirror off the middle keeps its partners through the tools" {
  let form = started("box", (2, 2, 2), dimensions=(60, 30, 30))
  form.make_symmetric(at(5, 0, 0), at(1, 0, 0), Positive) |> ignore
  assert_true(form.symmetry_plane() == Some((at(5, 0, 0), at(1, 0, 0))))
  guard form.definition.symmetry is Some(symmetry) else { fail("no mirror") }
  assert_eq(symmetry.axis, 0)
  assert_eq(symmetry.origin, 5)
  assert_true(symmetry.normal is None && symmetry.own_plane() is None)
  for p in form.definition.cage.points {
    assert_true([-20.0, 5.0, 30.0].contains(p.x))
  }
  let edge = edges_where(form.definition.cage, p => p.x > 10)[0]
  form.use_tool(Crease(2), Picked::new(edges=[edge]))
  check(form.definition.symmetry == Some(symmetry), "the mirror after a crease")
  assert_eq(form.definition.cage.edge_creases.length(), 2)
  let points = form.definition.cage.points
  let along_y = form.definition.cage
    .edges()
    .filter(e => {
      let p = points[e.0]
      let q = points[e.1]
      p.x == q.x && p.z == q.z && p.x > 10
    })[0]
  form.insert_loop(along_y, 0.25) |> ignore
  assert_true(form.definition.cage.points.length() > points.length())
  guard form.definition.symmetry is Some(after) else { fail("no mirror") }
  assert_true(after.axis == 0 && after.origin == 5 && after.normal is None)
  after.validate_reflection(form.definition.cage)
  // A Form at y = 10 mirrored about y = 0: at y = -10 in its own frame.
  let form = started("box", (2, 2, 2), dimensions=(60, 30, 30))
  form.transform(@geom.Matrix::translation_of(at(0, 10, 0)))
  form.make_symmetric(at(0, 0, 0), at(0, 1, 0), Positive) |> ignore
  guard form.definition.symmetry is Some(symmetry) else { fail("no mirror") }
  assert_true(
    symmetry.axis == 1 && symmetry.origin == -10 && symmetry.normal is None,
  )
  let edge = edges_where(form.definition.cage, p => p.y > 1)[0]
  form.use_tool(Crease(2), Picked::new(edges=[edge]))
  check(form.definition.symmetry == Some(symmetry), "the mirror after a crease")
}

///|
test "an edge ring off the middle cuts its mirror image in the same step" {
  for
    row in [
      (1, 0.3, true),
      (1, 0.7, true),
      (1, 0.5, true),
      (2, 0.3, true),
      (2, 0.5, true),
      (1, 0.3, false),
    ] {
    let (spans, fraction, symmetric) = row
    let form = started("box", (spans, 1, 1), dimensions=(60, 30, 30), levels=0)
    if symmetric {
      form.set_symmetry(Some(0))
    }
    let before = form.definition
    let old = before.cage.points
    let undo = form.undos()
    let seed = before.cage
      .edges()
      .filter(e => {
        let p = old[e.0]
        let q = old[e.1]
        p.x != q.x &&
        p.y > 1 &&
        p.z > 1 &&
        q.y > 1 &&
        q.z > 1 &&
        (p.x > 1 || q.x > 1)
      })[0]
    let seams = form.insert_loop(seed, fraction)
    let low = old[seed.0].x
    let station = low + fraction * (old[seed.1].x - low)
    let expected = if !symmetric || (fraction == 0.5 && spans == 1) {
      [station]
    } else {
      [-station.abs(), station.abs()]
    }
    let points = form.definition.cage.points
    let cuts = []
    for i in old.length()..<points.length() {
      if points[i].y > 1 && points[i].z > 1 {
        cuts.push(points[i].x)
      }
    }
    cuts.sort()
    assert_eq(cuts.length(), expected.length())
    for i, x in cuts {
      assert_true((x - expected[i]).abs() < 1.0e-9)
    }
    assert_eq(points.length(), old.length() + 4 * cuts.length())
    assert_eq(seams.length(), 4 * cuts.length())
    for i, p in old {
      assert_eq(points[i], p)
    }
    assert_eq(form.definition.symmetry is Some(_), symmetric)
    assert_eq(form.undos(), undo + 1)
    form.step_history(false)
    check(form.definition == before, "undo of a ring")
    for fraction in [0.0, 1.0, -0.2, @double.not_a_number] {
      assert_true(
        refusal(() => form.insert_loop(seed, fraction) |> ignore) != "",
      )
    }
    check(form.definition == before, "refused rings")
  }
}

///|
test "flattening moves the surface onto the plane as one step" {
  let form = started("box", (2, 2, 2))
  let ids = form.definition.cage.faces[0]
  let mut middle = 0.0
  for i in ids {
    middle += form.surface_points()[i].z
  }
  middle = middle / ids.length().to_double()
  let before = form.points()
  form.project(ids, Plane, surface=true, direction=at(0, 0, 1))
  for i in ids {
    assert_true((form.surface_points()[i].z - middle).abs() < 1.0e-8)
  }
  assert_eq(form.undos(), 1)
  form.step_history(false)
  assert_eq(form.points(), before)
  let state = form.state()
  for
    bad in [
      () => form.project([0, 0], Line),
      () => form.project([0, 1, 999999], Plane),
      () => form.project(ids, Plane, direction=at(0, 0, 0)),
    ] {
    assert_true(refusal(bad) != "")
    check(form.state() == state, "a refused projection")
  }
  form.project([0, 1], Line, direction=at(1, 0, 0), origin=at(0, 2, 3))
  for i in [0, 1] {
    assert_eq(form.points()[i].y, 2)
    assert_eq(form.points()[i].z, 3)
  }
}

///|
const NOTHING_MOVES : String = "nothing moves: the points are already in place or are held; the corners of a rim, sharp points, crease ends and the rim of a Form Surface always stay"

///|
/// A flat sheet of 4 by 4 faces of 10 mm about the origin.
fn sheet() -> Form raise FormError {
  started("plane", (4, 4, 1), dimensions=(40, 40, 1))
}

///|
fn Form::above(self : Form, x : Double, y : Double) -> Int32 {
  nearest_to(self.points().map(p => at(p.x, p.y, 0)), at(x, y, 0))
}

///|
fn check_at(form : Form, id : Int32, to : @values.Vec3) -> Unit raise {
  near(form.points()[id], to, 1.0e-9)
}

///|
test "smoothing steps points towards their neighbours in one step" {
  let form = sheet()
  let centre = form.above(0, 0)
  let beside = form.above(10, 0)
  let rim = form.above(20, 0)
  let corner = form.above(20, 20)
  form.set_points([centre], [at(0, 0, 6)])
  let lifted = form.definition
  form.smooth([(centre, 1)], Smooth)
  check_at(form, centre, at(0, 0, 3))
  assert_eq(form.undos(), 2)
  form.step_history(false)
  check(form.definition == lifted, "undo")
  form.smooth([], Smooth, strength=1)
  check_at(form, centre, at(0, 0, 0))
  check_at(form, beside, at(10, 0, 1.5))
  check_at(form, rim, at(20, 0, 0))
  check_at(form, corner, at(20, 20, 0))
  form.step_history(false)
  form.set_points([centre], [at(4, 0, 6)])
  form.smooth([(centre, 1)], EvenOut, strength=1)
  check_at(form, centre, at(0, 0, 6))
  let weights = "give one weight from 0 to 1 per point"
  let steps = "subdivision: form cage: invalid input: iterations must be 1 to 100"
  let strength = "subdivision: form cage: invalid input: strength must be above 0 and at most 1"
  let twice = id => {
    "point \{id} is not a point of this Form, or is listed twice"
  }
  check_unchanged(form, NOTHING_MOVES, () => {
    form.smooth([(centre, 1)], EvenOut, strength=1)
  })
  check_unchanged(form, NOTHING_MOVES, () => form.smooth([(corner, 1)], Smooth))
  check_unchanged(form, NOTHING_MOVES, () => {
    form.smooth([(rim, 1)], Smooth, strength=1, iterations=3)
  })
  check_unchanged(form, NOTHING_MOVES, () => form.smooth([(centre, 0)], Smooth))
  check_unchanged(form, weights, () => form.smooth([(centre, 2)], Smooth))
  check_unchanged(form, twice(999999), () => form.smooth([(999999, 1)], Smooth))
  check_unchanged(form, twice(rim), () => {
    form.smooth([(rim, 1), (rim, 1)], Smooth)
  })
  for iterations in [0, 101] {
    check_unchanged(form, steps, () => {
      form.smooth([(centre, 1)], Smooth, iterations~)
    })
  }
  for bad in [0.0, 1.5] {
    check_unchanged(form, strength, () => {
      form.smooth([(centre, 1)], Smooth, strength=bad)
    })
  }
}

///|
test "smoothing points on the surface, and as a preview" {
  let form = sheet()
  let centre = form.above(0, 0)
  form.set_points([centre], [at(0, 0, 6)])
  let lifted = form.definition
  let height = (id : Int32) => form.surface_points()[id].z
  let around = [(10.0, 0.0), (-10.0, 0.0), (0.0, 10.0), (0.0, -10.0)].map(p => {
    height(form.above(p.0, p.1))
  })
  let average = (around[0] + around[1] + around[2] + around[3]) / 4.0
  assert_true(around.all(z => z > 0.1) && height(centre) > average + 1.0)
  let preview = (f : Form) => {
    f.smooth([(centre, 1)], Smooth, surface=true, strength=1)
  }
  form.begin_tool()
  form.preview_tool(preview)
  assert_true((height(centre) - average).abs() < 1.0e-9)
  form.cancel_tool()
  check(form.definition == lifted, "cancel")
  assert_eq(form.undos(), 1)
  form.begin_tool()
  form.preview_tool(preview)
  form.preview_tool(preview)
  form.apply_tool()
  assert_true((height(centre) - average).abs() < 1.0e-9)
  assert_eq(form.undos(), 2)
  form.step_history(false)
  check(form.definition == lifted, "undo")
}

///|
test "smoothing moves the other side alike, by the larger weight" {
  let form = sheet()
  form.set_symmetry(Some(0))
  let left = form.above(-10, 0)
  let centre = form.above(0, 0)
  let right = form.above(10, 0)
  form.set_points([left], [at(-10, 0, 6)])
  check_at(form, right, at(10, 0, 6))
  form.smooth([(left, 1), (centre, 1)], Smooth, strength=1, iterations=2)
  check_at(form, left, at(-10, 0, 0.75))
  check_at(form, centre, at(0, 0, 0))
  check_at(form, right, at(10, 0, 0.75))
  form.step_history(false)
  form.smooth([(left, 0.5)], Smooth, strength=1)
  check_at(form, left, at(-10, 0, 3))
  check_at(form, right, at(10, 0, 3))
  form.step_history(false)
  for weights in [(0.5, 1.0), (1.0, 0.5)] {
    form.smooth([(left, weights.0), (right, weights.1)], Smooth, strength=1)
    check_at(form, left, at(-10, 0, 0))
    check_at(form, right, at(10, 0, 0))
    form.step_history(false)
  }
  for weights in [(-1.0, 1.0), (0.5, 2.0)] {
    check_unchanged(form, "give one weight from 0 to 1 per point", () => {
      form.smooth([(left, weights.0), (right, weights.1)], Smooth, strength=1)
    })
  }
}

///|
test "smoothing a finer sheet with nothing given" {
  let form = started("plane", (8, 8, 1), dimensions=(80, 80, 1), levels=3)
  assert_eq(form.levels(), 3)
  check_unchanged(form, NOTHING_MOVES, () => form.smooth([], Smooth))
  let centre = form.above(0, 0)
  form.set_points([centre], [at(0, 0, 6)])
  form.smooth([], Smooth)
  check_at(form, centre, at(0, 0, 3))
  check_at(form, form.above(10, 0), at(10, 0, 0.75))
  assert_eq(form.undos(), 2)
}

///|
test "a refused smoothing of the surface says how many points would move" {
  let form = started("plane", (16, 16, 1), dimensions=(160, 160, 1))
  let flat = form.points()
  assert_eq(flat.length(), 289)
  form.set_points(
    all_points(form),
    flat.map(p => at(p.x, p.y, (p.x * p.x + p.y * p.y) / 100.0)),
  )
  check_unchanged(
    form,
    "surface edits require 1..256 matching vertices and positions; 281 points would move",
    () => form.smooth([], Smooth, surface=true),
  )
  form.smooth([], Smooth)
}

///|
test "another primitive keeps the sculpted one in the history" {
  let form = started("box", (2, 2, 2))
  form.set_points([0], [at(-20, -20, 30)])
  let sculpt = form.definition.cage
  form.replace(started("torus", (2, 2, 2)))
  assert_eq(form.definition.parameters.kind, "torus")
  form.step_history(false)
  check(form.definition.cage == sculpt, "undo")
}

///|
test "pulling a face of a mirrored cube solves for the corners it doesn't feel" {
  let form = started("box", (1, 1, 1), dimensions=(10, 10, 10), levels=3)
  form.set_symmetry(Some(0))
  let cage = form.definition.cage
  let ids = cage.faces.filter(f => f.all(i => cage.points[i].x > 0))[0]
  let targets = ids.map(i => form.surface_points()[i] + at(1, 0, 0))
  form.set_surface_points(ids, targets)
  for k, i in ids {
    near(form.surface_points()[i], targets[k], 1.0e-8)
  }
  guard form.definition.symmetry is Some(symmetry) else { fail("no mirror") }
  let points = form.definition.cage.points
  for i, j in symmetry.partners {
    near(points[i], symmetry.reflect(points[j]), 1.0e-8)
  }
}

///|
test "a drag is one step and a refused one changes nothing" {
  let form = started("box", (2, 2, 2))
  let before = form.points()
  form.set_points([0], [before[0] + at(5, 0, 0)])
  form.set_points([0], [before[0] + at(10, 0, 0)], checkpoint=false)
  let after = form.points()
  assert_eq(form.undos(), 1)
  let state = form.state()
  assert_true(refusal(() => form.set_points([99999], [at(1, 2, 3)])) != "")
  check(form.state() == state, "a refused drag")
  form.step_history(false)
  assert_eq(form.points(), before)
  form.step_history(true)
  assert_eq(form.points(), after)
}
