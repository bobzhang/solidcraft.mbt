// Ported from the tests of `crates/feature-forms/src/symmetry.rs`, of the mirrored cuts in
// `edit.rs`, of `lib.rs` and of `solidcore/crates/solidcore-forms/src/form_cage/projection.rs`.

///|
fn reflection_refusal(symmetry : Symmetry, cage : Cage) -> String {
  refusal(() => symmetry.validate_reflection(cage))
}

///|
fn about(
  point : @values.Vec3,
  direction : @values.Vec3,
  sectors : Int32,
) -> @geom.SymmetryMap {
  Circular(@geom.CircularAxis::new(point, direction, sectors).unwrap())
}

///|
test "partners are stable and points on the plane stay on it" {
  let cage = made("box", (2, 2, 2))
  let s = Symmetry::new(cage, 0)
  let i = first_where(cage, p => p.x > 1.0)
  let targets = Map([(i, cage.points[i] + at(2, 3, 4))])
  s.constrain(cage, targets)
  assert_eq(targets.get(s.partners[i]), Some(s.reflect(targets[i])))
  let i = first_where(cage, p => p.x == 0.0)
  let targets = Map([(i, at(9, 2, 3))])
  s.constrain(cage, targets)
  assert_eq(targets[i].x, 0.0)
}

///|
test "the image of a face runs the other way round" {
  let points = []
  for x in [-1.0, 1.0] {
    points.append([at(x, -1, -1), at(x, 1, -1), at(x, 1, 1), at(x, -1, 1)])
  }
  let with_second = second => Cage::new(points, [[0, 1, 2, 3], second])
  let right = with_second([6, 5, 4, 7])
  let symmetry = Symmetry::new(right, 0)
  symmetry.validate_reflection(right)
  for wrong in [[4, 5, 6, 7], [4, 7, 5, 6]] {
    assert_true(reflection_refusal(symmetry, with_second(wrong)) != "")
  }
  let sheet = Cage::new(points[:4].to_owned(), [[0, 1, 2, 3]])
  Symmetry::new(sheet, 0, origin=-1).validate_reflection(sheet)
}

///|
test "planes are recorded in their simplest form" {
  let cage = made("box", (2, 2, 2))
  let mirror = (normal, offset) => {
    Symmetry::of(Mirror(plane(normal, offset)), [0])
  }
  let check = (s : Symmetry, axis, origin : Double, normal, own) => {
    assert_eq((s.axis, s.origin), (axis, origin))
    assert_true(s.normal == normal && s.own_plane() == own)
  }
  // Either sense of a coordinate axis is that axis, and a rounded zero is zero.
  check(mirror(at(0, -1, 0), 3.0e-15), 1, 0, None, Some(1))
  check(mirror(at(-1, 0, 0), -5), 0, 5, None, None)
  let normal = at(0.6, 0, -0.8)
  let tilted = mirror(normal, 2)
  check(tilted, 2, 2, Some(normal), None)
  assert_true(Symmetry::of(tilted.map(), [0]) == tilted)
  // No unit vector, no such axis.
  for
    broken in [{ ..tilted, normal: Some(at(2, 0, 0)), }, { ..tilted, axis: 3, }] {
    assert_false(broken.has_map())
    assert_true(
      refusal(() => {
        let _ = broken.reflect(at(1, 0, 0))
      }) !=
      "",
    )
    assert_true(
      refusal(() => {
        let _ = broken.rederive(cage)
      }) !=
      "",
    )
  }
}

///|
test "axes are recorded in their simplest form" {
  let turn = (point, direction) => Symmetry::of(about(point, direction, 3), [0])
  // A direction that is a coordinate axis but for its rounding is that axis, in its sense.
  let circular : Circular = {
    point: at(4, 0, 0),
    direction: at(0, 0, -1),
    sectors: 3,
  }
  let turned = turn(circular.point, at(0, 1.0e-13, -1))
  assert_true(turned.circular == Some(circular) && turned.normal is None)
  assert_eq((turned.axis, turned.origin), (2, 0.0))
  assert_true(turned.own_plane() is None && turned.own_axis() is None)
  // A rounded zero is zero, for an axis of the Form and for any other one.
  let tilted = at(0.6, 0, -0.8)
  // Its own axis only in the axis's own sense: the other way round the copies follow the other way.
  for
    tried in [
      (at(0, 1, 0), at(1, 0, 0), Some(1)),
      (at(0, -1, 0), at(1, 0, 0), None),
      (tilted, at(0, 1, 0), None),
    ] {
    let (direction, beside, own) = tried
    let through = turn(beside.scale(3.0e-15), direction)
    assert_true(
      through.circular == Some({ point: at(0, 0, 0), direction, sectors: 3, }),
    )
    assert_eq(through.own_axis(), own)
  }
  let mirror = Symmetry::of(Mirror(plane(tilted, 2)), [0])
  assert_eq(mirror.own_axis(), None)
  for saved in [turned, turn(at(4, 0, 3), tilted)] {
    assert_true(Symmetry::of(saved.map(), [0]) == saved)
  }
  // Two kinds at once, no unit vector, too many sectors, no such axis.
  for
    broken in [
      { ..turned, normal: Some(at(1, 0, 0)), },
      { ..turned, circular: Some({ ..circular, direction: at(0, 0, 2), }), },
      { ..turned, circular: Some({ ..circular, sectors: 65, }), },
      { ..turned, axis: 3, },
    ] {
    assert_false(broken.has_map())
  }
}

///|
/// A cube of 20 mm, mirrored about YZ and repeating twice about Z: both leave z as it is, so a
/// corner raised by 1.5e-6 mm misses its partner by that much. The partners a command finds there
/// are found again, and pass; raised by 2.5e-6 mm they do not. Every point as its own partner leads
/// back as it should and is no symmetry of the cube: its corners lie 10 mm from the plane and
/// 14 mm from the axis. A record from outside is held to that only if it is circular.
test "a record is the cage's symmetry only where its partners lie" {
  let cage = made("box", (1, 1, 1), size=20)
  assert_eq(cage.points.length(), 8)
  let turn = about(at(0, 0, 0), at(0, 0, 1), 2)
  for
    symmetry in [Symmetry::new(cage, 0), Symmetry::of(turn, []).rederive(cage)] {
    symmetry.validate_reflection(cage)
    let raised = (by : Double) => {
      let out = cage.copy()
      out.points[0] = out.points[0] + at(0, 0, by)
      out
    }
    let near = raised(1.5e-6)
    let far = raised(2.5e-6)
    assert_true(symmetry.rederive(near) == symmetry)
    symmetry.validate_reflection(near)
    assert_true(
      refusal(() => {
        let _ = symmetry.rederive(far)
      }) !=
      "",
    )
    assert_true(reflection_refusal(symmetry, far) != "")
    let own = { ..symmetry, partners: Array::makei(8, i => i), }
    own.validate(cage)
    inspect(
      reflection_refusal(own, cage).contains("positions must"),
      content="true",
    )
    // A record from outside: only the circular one is held to it.
    symmetry.validate_record(cage)
    let circular = symmetry.circular is Some(_)
    assert_eq(refusal(() => own.validate_record(cage)) != "", circular)
    assert_eq(refusal(() => symmetry.validate_record(far)) != "", circular)
  }
}

///|
/// A quarter turn about Z carries (x, y) onto (-y, x).
test "copies around an axis follow the moved points" {
  let cage = made("box", (2, 2, 2))
  let s = Symmetry::of(about(at(0, 0, 0), at(0, 0, 1), 4), []).rederive(cage)
  s.validate_reflection(cage)
  let top = (x : Double, y : Double) => {
    first_where(cage, p => p == at(x, y, 20))
  }
  let corners = [top(20, 20), top(-20, 20), top(-20, -20), top(20, -20)]
  let middle = top(0, 0)
  assert_eq(s.orbit(corners[0]), corners)
  assert_eq(s.image(corners[3]), corners[0])
  let check = (
    targets : Array[(Int32, @values.Vec3)],
    expected : Array[(Int32, @values.Vec3)],
  ) => {
    let out = Map::from_array(targets)
    s.constrain(cage, out)
    assert_eq(out.length(), expected.length())
    for pair in expected {
      assert_true(out[pair.0].dist(pair.1) < 1.0e-12)
    }
  }
  let around = (x : Double, y : Double, z : Double) => {
    [
      (corners[0], at(x, y, z)),
      (corners[1], at(-y, x, z)),
      (corners[2], at(-x, -y, z)),
      (corners[3], at(y, -x, z)),
    ]
  }
  check([(corners[0], at(21, 25, 23))], around(21, 25, 23))
  // Two copies moved out to 30 and 40 mm meet at 35 mm.
  check(
    [(corners[0], at(30, 30, 20)), (corners[1], at(-40, 40, 20))],
    around(35, 35, 20),
  )
  // A point on the axis moves along it only.
  check([(middle, at(3, -4, 30))], [(middle, at(0, 0, 30))])
  let face = cage.faces
    .search_by(f => f.contains(corners[0]) && f.contains(middle))
    .unwrap()
  assert_eq(s.mirror_face_selection(cage.faces, [face]).length(), 4)
  // Partners that lead back too early, or never.
  for wrong in [(corners[1], corners[0]), (corners[0], middle)] {
    let broken = { ..s, partners: s.partners.copy(), }
    broken.partners[wrong.0] = wrong.1
    assert_true(refusal(() => broken.validate(cage)) != "")
  }
  let creased = cage.with_creases([], [corners[0]], 2)
  assert_true(
    reflection_refusal(s, creased).contains(
      "vertex creases must repeat around the axis",
    ),
  )
}

///|
fn flat(points : Array[(Double, Double)], faces : Array[Array[Int32]]) -> Cage {
  Cage::new(points.map(p => at(p.0, p.1, 0)), faces)
}

///|
/// The new points of a mirrored ring by position, and the seams between them by theirs.
fn check_cut(
  cage : Cage,
  symmetry : Symmetry,
  seed : (Int32, Int32),
  fraction : Double,
  points : Array[(Double, Double)],
  seams : Array[(Int32, Int32)],
) -> Unit raise Error {
  let (out, cut) = cage.insert_mirrored_edge_ring(seed, fraction, symmetry)
  symmetry.rederive(out).validate_reflection(out)
  let old = cage.points.length()
  assert_true(out.points[:old].to_owned() == cage.points)
  let place = (id : Int32) => {
    let round = (v : Double) => (v * 1.0e9).round() / 1.0e9 + 0.0
    (round(out.points[id].x), round(out.points[id].y))
  }
  let found = Array::makei(out.points.length() - old, i => place(old + i))
  found.sort()
  assert_eq(found, points)
  let between = cut.map(s => {
    let a = place(s.0)
    let b = place(s.1)
    if a < b {
      (a, b)
    } else {
      (b, a)
    }
  })
  between.sort()
  assert_eq(between, seams.map(s => (points[s.0], points[s.1])))
}

///|
test "a mirrored ring cuts its image too wherever the mirror plane lies" {
  // Two faces that meet on the plane: the ring is in one, its image in the other.
  let pair = flat([(-4, 0), (0, 0), (4, 0), (-4, 2), (0, 2), (4, 2)], [
    [0, 1, 4, 3],
    [1, 2, 5, 4],
  ])
  let symmetry = Symmetry::new(pair, 0)
  // The two cuts round the sharpness 0.7 x 0.3 of the creased corners differently.
  for pair in [pair, pair.with_creases([], [0, 2], 0.7)] {
    // The fraction starts at the lower point in either order.
    for seed in [(1, 2), (2, 1)] {
      let points = [(-1.2, 0.0), (-1.2, 2.0), (1.2, 0.0), (1.2, 2.0)]
      check_cut(pair, symmetry, seed, 0.3, points, [(0, 1), (2, 3)])
    }
  }
  // One face across the plane: the ring runs against its image, so each crossed edge has two cuts.
  let across = flat([(-4, 0), (4, 0), (4, 2), (-4, 2)], [[0, 1, 2, 3]])
  let symmetry = Symmetry::new(across, 0)
  for fraction in [0.25, 0.75] {
    let points = [(-2.0, 0.0), (-2.0, 2.0), (2.0, 0.0), (2.0, 2.0)]
    check_cut(across, symmetry, (0, 1), fraction, points, [(0, 1), (2, 3)])
  }
  // The middle lies on the plane.
  check_cut(across, symmetry, (0, 1), 0.5, [(0, 0), (0, 2)], [(0, 1)])
  // A ring and its image need the room every cut needs, a millionth of the edge it cuts. At
  // 0.5000002 of these 8 mm the image would lie 3.2e-6 mm from the ring, 0.8 millionths of the part
  // it cuts: both are refused.
  assert_true(
    refusal(() => {
      let _ = across.insert_mirrored_edge_ring((0, 1), 0.5000002, symmetry)
    }) !=
    "",
  )
  let points = [(-8.0e-6, 0.0), (-8.0e-6, 2.0), (8.0e-6, 0.0), (8.0e-6, 2.0)]
  check_cut(across, symmetry, (0, 1), 0.500001, points, [(0, 1), (2, 3)])
  // A ring along the plane's normal direction is its own image at every fraction.
  check_cut(across, symmetry, (1, 2), 0.25, [(-4, 0.5), (4, 0.5)], [(0, 1)])
  // A plane through two opposite corners: the image crosses the ring and splits its seam.
  let square = flat([(0, 0), (4, 0), (4, 4), (0, 4)], [[0, 1, 2, 3]])
  let diagonal = plane(unit(at(1, -1, 0)).unwrap(), 0)
  let symmetry = Symmetry::of(Mirror(diagonal), [0, 3, 2, 1])
  check_cut(
    square,
    symmetry,
    (0, 1),
    0.25,
    [(0, 1), (1, 0), (1, 1), (1, 4), (4, 1)],
    [(0, 2), (1, 2), (2, 3), (2, 4)],
  )
}

///|
fn projection_refused(
  points : Array[@values.Vec3],
  tool : Projection,
  direction? : @values.Vec3,
  origin? : @values.Vec3,
) -> Bool {
  refusal(() => {
    let _ = project(points, tool, direction?, origin?)
  }) !=
  ""
}

///|
test "the line and the plane that fit points best" {
  let center = at(7, -2, 5)
  let u = unit(at(1, 2, 0)).unwrap()
  let normal = unit(at(2, -1, 3)).unwrap()
  let v = normal.cross(u)
  let points = []
  for x in [-2.0, 2.0] {
    for y in [-1.0, 1.0] {
      for z in [-0.1, 0.1] {
        points.push(center + u.scale(x) + v.scale(y) + normal.scale(z))
      }
    }
  }
  let line = project(points, Line)
  let on_plane = project(points, Plane)
  for i, p in points {
    let d = p - center
    assert_true(line[i].dist(center + u.scale(d.dot(u))) < 1.0e-10)
    assert_true(on_plane[i].dist(p - normal.scale(d.dot(normal))) < 1.0e-10)
  }
  let level = project(points, Plane, direction=at(0, 0, 1))
  assert_true(level.all(p => (p.z - center.z).abs() < 1.0e-12))
  let along = project(points, Line, direction=at(1, 0, 0), origin=at(0, 0, 0))
  assert_true(along.all(p => p.y == 0.0 && p.z == 0.0))
  let cube = made("box", (1, 1, 1), size=2).points
  assert_true(projection_refused(cube, Line))
  assert_true(projection_refused(cube, Plane))
  let zero = at(0, 0, 0)
  assert_true(projection_refused(points, Plane, direction=zero))
  assert_true(projection_refused([zero, zero, zero], Plane))
  assert_true(projection_refused([zero, at(1, 0, 0), at(2, 0, 0)], Plane))
  let nowhere = at(@double.not_a_number, 0, 0)
  assert_true(projection_refused(points, Line, origin=nowhere))
}

///|
test "tilted lines and planes fit, square ones don't" {
  let axis = unit(at(1, 0, 1)).unwrap()
  let across = unit(at(1, 0, -1)).unwrap()
  let center = at(7, -3, 2)
  let along = [center - axis.scale(4), center + axis.scale(4)]
  let beside = [center + across, center - across]
  let check = (points : Array[@values.Vec3], tool, feet : Array[@values.Vec3]) => {
    for i, p in project(points, tool) {
      assert_true(p.dist(feet[i]) < 1.0e-12)
    }
  }
  check([..along, ..beside], Line, [..along, center, center])
  let flat = [..along, center + at(0, 3, 0), center - at(0, 3, 0)]
  check([..flat, ..beside], Plane, [..flat, center, center])
  assert_true(projection_refused(along, Plane))
  let square = [center - axis, center + axis, ..beside]
  assert_true(projection_refused(square, Line))
}
