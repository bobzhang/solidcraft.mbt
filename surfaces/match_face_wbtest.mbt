// The original's tests of a match against a cylinder's wall
// (crates/kernel-solidcore/src/matchsurf_tests.rs), its stock cylinder a sheet of the same wall.

///|
/// The sheet's edges are upright; it runs round the axis from the angle `from` to `to`.
fn round_sheet(
  r : Double,
  from : Double,
  to : Double,
) -> @brep.Brep raise SurfacesError {
  let side = (a : Double, way : Double) => {
    let (x, y) = (@det.cos(a), @det.sin(a))
    Array::makei(9, i => {
      (
        {
          p: v3(r * x, r * y, 30.0 * i.to_double() / 8.0),
          leave: v3(-y * way, x * way, 0.0),
          bend: v3(-x / r, -y / r, 0.0),
          change: v3(y * way / (r * r), -x * way / (r * r), 0.0),
        } : BlendFrame)
    })
  }
  let (u, v, net) = blend_net(
    [side(from, 1.0), side(to, -1.0)],
    (3, 3),
    (0.0, 0.0),
  )
  net_sheet(u, v, net).body
}

///|
fn flat_beside(r : Double, a : Double) -> @brep.Brep raise SurfacesError {
  let (x, y) = (@det.cos(a), @det.sin(a))
  let side = (d : Double, way : Double) => {
    Array::makei(5, i => {
      (
        {
          p: v3(r * x - y * d, r * y + x * d, 30.0 * i.to_double() / 4.0),
          leave: v3(-y * way, x * way, 0.0),
          bend: nought,
          change: nought,
        } : BlendFrame)
    })
  }
  let (u, v, net) = blend_net(
    [side(0.0, 1.0), side(8.0, -1.0)],
    (2, 2),
    (0.0, 0.0),
  )
  net_sheet(u, v, net).body
}

///|
let start : Double = 0.3

///|
fn on_wall(r : Double, a : Double, z : Double) -> @values.Vec3 {
  v3(r * @det.cos(a), r * @det.sin(a), z)
}

///|
/// What the match's face does at its seam, at the share `t` up it.
fn at_seam(made : Made, t : Double) -> BlendFrame raise {
  let face = made.body.faces[0]
  let surface = face.surface
  let (p, su, _) = surface_at(surface, 0.0, t)
  frame_on(surface, v2(0.0, t), p, su, true)
}

///|
test "a match holds the wall's tangent, curvature and its change" {
  let wall = round_sheet(10.0, start - 0.6, start)
  let sheet = round_sheet(11.0, start, start + 0.6)
  let picks = [on_wall(10.0, start, 6.0), on_wall(10.0, start, 24.0)]
  let pick = [on_wall(11.0, start, 15.0)]
  for order in 1..<4 {
    let made = match_surface(sheet, pick, wall, picks, order)
    assert_eq(made.faces, [
      { origins: [Face(operand=0, face=0)], change: Modified, },
    ])
    for t in [0.0, 0.3, 0.5, 1.0] {
      let f = at_seam(made, t)
      let x = v3(@det.cos(start), @det.sin(start), 0.0)
      let y = v3(-x.y, x.x, 0.0)
      assert_true(f.p.dist(on_wall(10.0, start, 30.0 * t)) < 1.0e-6)
      assert_true((f.leave - y).len() < 1.0e-6)
      let off = (f.bend - x.scale(-0.1)).len()
      assert_true((off < 1.0e-6) == (order >= 2))
      let off = (f.change - y.scale(-0.01)).len()
      assert_true((off < 1.0e-6) == (order >= 3))
      // the far side stays
      let (q, _, _) = surface_at(made.body.faces[0].surface, 1.0, t)
      assert_true(q.dist(on_wall(11.0, start + 0.6, 30.0 * t)) < 1.0e-9)
    }
  }
}

///|
test "a match refuses what it cannot hold" {
  let wall = round_sheet(10.0, start - 0.6, start)
  let sheet = round_sheet(11.0, start, start + 0.6)
  let picks = [on_wall(10.0, start, 6.0)]
  let pick = [on_wall(11.0, start, 15.0)]
  let refused = (
    faces : Array[@values.Vec3],
    edges : Array[@values.Vec3],
    why : String,
  ) => {
    try {
      match_surface(sheet, faces, wall, edges, 1) |> ignore
      fail("built without \{why}")
    } catch {
      Refused(said) => assert_true(said.contains(why))
      e => raise e
    }
  }
  refused([], picks, "pick 1 to 64 points")
  refused([v3(0.0, 0.0, 100.0)], picks, "no face of the body passes through")
  refused([v3(@double.not_a_number, 0.0, 0.0)], picks, "pick 1 to 64 points")
  refused(Array::make(65, nought), picks, "pick 1 to 64 points")
  refused(pick, [], "pick 1 to 10000 points")
  refused(pick, [v3(100.0, 0.0, 15.0)], "no edge near a picked point")
}

///|
test "a target that jumps in curvature supplies only g1" {
  let joined = stitch(
    [round_sheet(10.0, start, start + 0.5), flat_beside(10.0, start)],
    1.0e-6,
  )
  assert_eq(joined.body.faces.length(), 2)
  let sheet = round_sheet(11.0, start, start + 0.6)
  let picks = [on_wall(10.0, start, 6.0), on_wall(10.0, start, 24.0)]
  let pick = [on_wall(11.0, start, 15.0)]
  match_surface(sheet, pick, joined.body, picks, 1) |> ignore
  for order in 2..<4 {
    let said = try match_surface(sheet, pick, joined.body, picks, order) catch {
      Refused(why) => why
      e => raise e
    } noraise {
      _ => "built"
    }
    assert_true(said.contains("they hold only g1 there"))
  }
}

///|
test "the nearest point of a spline surface" {
  let u = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let row = (y : Double, z : Double) => [v3(0.0, y, z), v3(20.0, y, z)]
  let finder = Finder::of(
    Spline(u_knots=u, v_knots=[0.0, 0.0, 20.0, 20.0], points=[
      row(5.0, 0.0),
      row(8.0, 2.0),
      row(12.0, -1.0),
      row(16.0, 1.0),
    ]),
  )
  // beyond an edge it stops there; the way to an inner point is square to the surface
  assert_true(
    finder.nearest(v3(3.0, 0.0, 0.0)) is Some((uv, d)) &&
    uv.x == 0.0 &&
    (uv.y - 3.0).abs() < 1.0e-12 &&
    (d - 5.0).abs() < 1.0e-12,
  )
  guard finder.nearest(v3(7.0, 9.0, 3.0)) is Some((uv, _)) else { fail("none") }
  let (q, su, sv) = surface_at(finder.surface, uv.x, uv.y)
  let r = v3(7.0, 9.0, 3.0) - q
  assert_true(r.dot(su).abs() < 1.0e-7 && r.dot(sv).abs() < 1.0e-7)
}
