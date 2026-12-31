// The contact of free-form faces, against distances known beforehand.

///|
/// A clamped quadratic net over [-1, 1]²: z = `lift` + (x² + y²) / 2, exactly.
fn bowl(lift : Double, down~ : Bool = false) -> @brep.Surface {
  let sign = if down { -1.0 } else { 1.0 }
  // of t² on [-1, 1] the control values are 1, -1, 1
  let square = [1.0, -1.0, 1.0]
  let at = [-1.0, 0.0, 1.0]
  Spline(
    u_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    points=Array::makei(3, i => {
      Array::makei(3, j => {
        @values.vec3(at[i], at[j], lift + sign * (square[i] + square[j]) / 2.0)
      })
    }),
  )
}

///|
/// A face with a mesh of its surface's middle square, too fine a slack for the tests to hang on it.
fn meshed(
  surface : @brep.Surface,
  height : (Double, Double) -> Double,
) -> (@brep.Face, NearFace) {
  let n = 40
  let at = (i : Int32, j : Int32) => {
    let x = -1.0 + 2.0 * i.to_double() / n.to_double()
    let y = -1.0 + 2.0 * j.to_double() / n.to_double()
    @values.vec3(x, y, height(x, y))
  }
  let corners = []
  for i in 0..<n {
    for j in 0..<n {
      corners.push((at(i, j), at(i + 1, j), at(i + 1, j + 1)))
      corners.push((at(i, j), at(i + 1, j + 1), at(i, j + 1)))
    }
  }
  let mesh = Tree::of(corners, Ref(0))
  (
    { surface, nurbs: None, domain: ((0.0, 1.0), (0.0, 1.0)), loops: [], },
    {
      surface: analytic_of(surface),
      mesh,
      box: mesh.branches[0].box,
      edges: [],
      rim: [],
    },
  )
}

///|
test "a free-form face over a plane: on both sides of the limit" {
  let ground : @brep.Surface = Plane(
    origin=@values.vec3(0.0, 0.0, 0.0),
    u_axis=@values.vec3(1.0, 0.0, 0.0),
    v_axis=@values.vec3(0.0, 1.0, 0.0),
  )
  let reach = 1.0e-3
  for gap in [0.0, 0.5e-3, 0.98e-3, 1.02e-3, 2.0e-3, 0.1] {
    let over = meshed(bowl(gap), (x, y) => gap + (x * x + y * y) / 2.0)
    let under = meshed(ground, (_, _) => 0.0)
    assert_eq(free_faces_reach(over, under, 2.0e-3, reach), Some(gap < reach))
    assert_eq(free_faces_reach(under, over, 2.0e-3, reach), Some(gap < reach))
  }
}

///|
test "two free-form faces back to back" {
  let reach = 1.0e-3
  for gap in [0.0, 0.5e-3, 1.1e-3, 3.0e-3, 0.1] {
    let up = meshed(bowl(gap), (x, y) => gap + (x * x + y * y) / 2.0)
    let down = meshed(bowl(0.0, down=true), (x, y) => -(x * x + y * y) / 2.0)
    // never "no" where they touch, never "yes" where they don't
    let told = free_faces_reach(up, down, 2.0e-3, reach)
    assert_true(told is None || told == Some(gap < reach))
    if gap > 1.0e-3 {
      assert_eq(told, Some(false))
    }
  }
}

///|
test "a Bézier patch is a part of its surface and lies in its hull" {
  let face = meshed(bowl(0.25), (x, y) => 0.25 + (x * x + y * y) / 2.0).0
  guard free_patches(face) is Some(([whole], 0.0)) else { fail("one patch") }
  let all = [whole]
  for _ in 0..<5 {
    let next = []
    for patch in all {
      guard patch.halves() is Some((a, b)) else { fail("not halved") }
      next.push(a)
      next.push(b)
    }
    all.clear()
    all.append(next)
  }
  assert_eq(all.length(), 32)
  for patch in all {
    let p = patch.point()
    assert_true((p.z - 0.25 - (p.x * p.x + p.y * p.y) / 2.0).abs() < 1.0e-15)
    assert_true((p - patch.middle).len() <= patch.radius)
  }
}

///|
/// A coil joined beside a block it doesn't touch, by thousandths of a millimetre too: SolidCraft 0.70.0's volumes,
/// counts and words. One that touches exactly isn't told, since the coil's net may be further off than is asked.
test "a coil beside a block" {
  for
    case in [
      (
        "f150400",
        (
          #|{"format":"solidcraft/99","name":"join-xz-cut-positive","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[-6,-6,-2],"length":"12","width":"12","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"join"}]}
        ),
        7092.39659415,
        (9, 15),
      ),
      (
        "t002-edge0.002",
        (
          #|{"format":"solidcraft/99","name":"edge0.002","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[-6,-6,-2],"length":"12","width":"12","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"19.974562748477144","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"join"}]}
        ),
        7090.70196878,
        (9, 15),
      ),
      (
        "t006-edge0.0095",
        (
          #|{"format":"solidcraft/99","name":"edge0.0095","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[-6,-6,-2],"length":"12","width":"12","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"19.98956274847714","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"join"}]}
        ),
        7091.70126623,
        (9, 15),
      ),
      (
        "t011-face0.002",
        (
          #|{"format":"solidcraft/99","name":"face0.002","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[11.502,-10,-5],"length":"6","width":"20","height":"30","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"join"}]}
        ),
        4932.39659415,
        (9, 15),
      ),
    ] {
    let model = Model::open(@utf8.encode(case.1))
    guard model.features().last() is Some(step) else { fail(case.0) }
    assert_true(step.notes.any(n => n.contains("doesn't touch")))
    guard body_named(model, "P").shape.brep is Some(brep) else { fail(case.0) }
    assert_true((@tess.measure(brep).volume / case.2 - 1.0).abs() < 1.0e-6)
    assert_eq((brep.faces.length(), brep.edges.length()), case.3)
  }
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"edge0","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[-6,-6,-2],"length":"12","width":"12","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"19.970562748477143","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"join"}]}
      ),
    ),
  )
  assert_true(model.features().last() is Some({ outcome: NotCovered(_), .. }))
}
