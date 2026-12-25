// Bodies measured where joints put them, against the same bodies meshed there.

///|
test "a moved body is as near as one meshed at its place" {
  let mut seed = 20260101UL
  let next = (lo : Double, hi : Double) => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    lo + (hi - lo) * ((seed >> 33).to_double() / 2147483648.0)
  }
  let p = (x, y, z) => @values.vec3(x, y, z)
  let made = [
    @primitives.make_box(p(0, 0, 0), p(14, 12, 6)),
    @primitives.make_cylinder(p(4, 4, 0), p(0, 0, 1), 4, 9),
    @primitives.make_sphere(p(5, 5, 5), 5),
    @primitives.make_cone(p(0, 0, 0), p(0, 0, 1), 5, 2, 8),
    @primitives.make_torus(p(0, 0, 0), 8, 2.5),
  ]
  let solids = made.map(s => @between.Solid::of(s.brep))
  let mut most = 0.0
  let mut both = 0
  let mut asked = 0
  for k in 0..<25 {
    let a = k % made.length()
    let b = k / made.length() % made.length()
    // Every third only slides; the others turn about any axis.
    let turn = if k % 3 == 0 { 0.0 } else { next(0, 6.283) }
    let axis = p(next(-1, 1), next(-1, 1), next(-1, 1))
    let n = axis.scale(1.0 / axis.dot(axis).sqrt())
    let (c, s) = (@det.cos(turn), @det.sin(turn))
    let column = (e : @values.Vec3) => {
      e.scale(c) + n.cross(e).scale(s) + n.scale(n.dot(e) * (1.0 - c))
    }
    let far = p(next(-1, 1), next(-1, 1), next(-1, 1))
    let to = far.scale(next(25, 45) / far.dot(far).sqrt())
    let row = (v : @values.Vec3, w : Double) => [v.x, v.y, v.z, w]
    let by : Placement = {
      columns: [
        row(column(p(1, 0, 0)), 0),
        row(column(p(0, 1, 0)), 0),
        row(column(p(0, 0, 1)), 0),
        row(to, 1),
      ],
    }
    let brep = moved_brep(made[b].brep, by)
    let anew = @between.Solid::of(brep)
    let moved = solids[b].moved(brep, q => by.point(q))
    let (x, y) = (
      solids[a].nearest(anew, @double.infinity),
      solids[a].nearest(moved, @double.infinity),
    )
    guard x is Some((x, _, _, sure)) && y is Some((y, _, _, also)) else {
      fail("nothing for \{k}")
    }
    asked += 1
    if sure && also {
      both += 1
    }
    assert_true(sure == also, msg="exact at \{k}: \{sure} \{also}")
    most = fmax(most, (x - y).abs())
  }
  assert_true(most <= 1.0e-12, msg="off by \{most}")
  assert_true(asked == 25 && both == 25)
}
