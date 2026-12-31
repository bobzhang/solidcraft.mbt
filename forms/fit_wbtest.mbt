// Ported from the tests of `crates/feature-forms/src/fitting.rs` and of
// `solidcore/crates/solidcore-kernel/src/geom/spline_interpolation.rs`.

///|
fn sampled(
  patch : @nurbs.NurbsSurface,
  u : Double,
  v : Double,
) -> @values.Vec3 raise {
  patch.eval(u, v)
}

///|
test "given corner tangents are taken and the rest stays the plain fit" {
  let stations : Array[Double] = [0, 0.125, 0.25, 0.5, 0.75, 0.875, 1]
  let samples = []
  for u in stations {
    for v in stations {
      samples.push(at(u + 0.1 * v * v, v, u * u * u * u - v * u))
    }
  }
  let plain = fit_grid(samples, stations, free_corners())
  let slopes = (patch : @nurbs.NurbsSurface, u : Double, v : Double) => {
    guard patch.derivs((u, v)) is Some((_, du, dv)) else { fail("no slopes") }
    [du, dv]
  }
  // Each corner, the direction to the next one, and the signs of both ways.
  let corners = [
    (0.0, 0.0, 0, (1.0, 1.0)),
    (1.0, 0.0, 1, (1.0, -1.0)),
    (1.0, 1.0, 0, (-1.0, -1.0)),
    (0.0, 1.0, 1, (-1.0, 1.0)),
  ]
  for c, row in corners {
    let (u, v, next, signs) = row
    for way in 0..<2 {
      let sign = if way == 0 { signs.0 } else { signs.1 }
      let t = at(0.7, -0.2, 0.4)
      let tangents = free_corners()
      tangents[c] = if way == 0 { (Some(t), None) } else { (None, Some(t)) }
      let fit = fit_grid(samples, stations, tangents)
      for i, a in stations {
        for j, b in stations {
          near(sampled(fit, a, b), samples[i * 7 + j], 1.0e-13)
        }
      }
      let along = if way == 0 { next } else { 1 - next }
      let got = slopes(fit, u, v)
      near(got[along].scale(sign), t, 1.0e-12)
      near(got[1 - along], slopes(plain, u, v)[1 - along], 1.0e-12)
    }
  }
  let side = Array::makei(7, i => samples[7 * i])
  near(start_tangent(stations, side), slopes(plain, 0, 0)[0], 1.0e-13)
}

///|
test "a refused fit names a tolerance that passes" {
  for
    row in [
      ("sphere", 50.0, 0.01, "CAD fit validation budget"),
      ("box", 2000.0, 0.05, "supported refinement budget"),
    ] {
    let (kind, size, asked, reason) = row
    let cage = Parameters::new(kind, dimensions=(size, size, size)).build()
    let why = refusal(() => cage.fit_patches(asked) |> ignore)
    check(why.contains(reason), why)
    let words = "Try a CAD fit tolerance of at least "
    guard why.find(words) is Some(from) else { fail(why) }
    let retry = @string.parse_double(
      why[from + words.length():].to_owned().replace(old=" mm", new=""),
    )
    check(retry > asked && retry <= 1.0, why)
    assert_true(cage.fit_patches(retry).sampled_deviation <= retry)
  }
}

///|
test "tiles keep the part of the face that each covers" {
  let fit = primitive("box", 10, 1).fit_tiles(1, levels=(5, 5))
  assert_eq(fit.patches.length(), 24)
  assert_eq(fit.charts.length(), 24)
  for root in 0..<6 {
    let tiles = fit.charts.filter(c => c.face == root).map(c => (c.u, c.v))
    assert_eq(tiles, [
      ((0, 0.5), (0, 0.5)),
      ((0, 0.5), (0.5, 1)),
      ((0.5, 1), (0, 0.5)),
      ((0.5, 1), (0.5, 1)),
    ])
  }
}

///|
test "exact patches match a dense subdivision even beside an open boundary" {
  let plane = Parameters::new("face", dimensions=(2, 2, 2), segments=(4, 4, 4)).build()
  let plane = {
    ..plane,
    points: plane.points.mapi((i, p) => {
      at(
        p.x,
        p.y,
        0.2 * p.x * p.y + 0.1 * p.x * p.x + (i % 3).to_double() * 0.07,
      )
    }),
  }
  let torus = Parameters::new("torus", radii=(3, 0.8)).build()
  for cage in [plane, torus] {
    let grids = cage.patch_grids(5)
    let mut count = 0
    for root, patch in cage.exact_patches() {
      if patch is Some(patch) {
        assert_true(patch.count() == (4, 4))
        for i in 0..<33 {
          for j in 0..<33 {
            near(
              sampled(patch, i.to_double() / 32, j.to_double() / 32),
              grids[root][i * 33 + j],
              1.0e-10,
            )
          }
        }
        count += 1
      }
    }
    assert_true(count > 0)
  }
}

///|
test "places that are fixed give patches linear in the points" {
  let cage = primitive("box", 2, 1)
  let fit = cage.fit_root_patches(0.02, minimum_level=3)
  guard fit.root_basis is Some(basis) else { fail("no basis") }
  assert_true(basis.level >= 3)
  let controls = (patches : Array[@nurbs.NurbsSurface]) => {
    let out = []
    for p in patches {
      for h in p.homogeneous() {
        out.push(h.xyz())
      }
    }
    out
  }
  let old = controls(fit.patches)
  assert_eq(controls(basis.fit_checked(cage, 0.02).patches), old)
  let change = (p : @values.Vec3) => {
    at(1.4 * p.x + 3, 0.8 * p.y - 2, 1.1 * p.z + 4)
  }
  let moved = { ..cage, points: cage.points.map(change), }
  for i, p in controls(basis.fit(moved)) {
    near(p, change(old[i]), 1.0e-10)
  }
  let influence = {
    ..cage,
    points: cage.points.mapi((i, _) => at(if i == 0 { 1 } else { 0 }, 0, 0)),
  }
  let response = controls(basis.fit(influence))
  let pull = at(0.3, 0.2, -0.1)
  let pulled = {
    ..cage,
    points: cage.points.mapi((i, p) => if i == 0 { p + pull } else { p }),
  }
  for i, p in controls(basis.fit(pulled)) {
    near(p, old[i] + pull.scale(response[i].x), 1.0e-10)
  }
  for
    bad in [
      { level: 2147483647, indices: [], },
      { level: 3, indices: [0, 1, 4, 9], },
      { level: 3, indices: [0, 2, 2, 8], },
    ] {
    assert_true(refusal(() => bad.fit(cage) |> ignore) != "")
  }
  assert_true(
    refusal(() => {
      cage.fit_root_patches(0.02, minimum_level=2147483647) |> ignore
    }) !=
    "",
  )
}

///|
test "a fit has one patch for every face and holds between its samples" {
  let box = primitive("box", 40, 2)
  for
    cage in [
      box,
      box.extrude_faces([0], at(0, 0, 8)).cage,
      box.extrude_faces([0], at(8, 0, 0)).cage,
    ] {
    let fit = cage.fit_root_patches(0.01)
    assert_eq(fit.patches.length(), cage.faces.length())
    assert_true(fit.sampled_deviation <= 0.01)
    for p in fit.patches {
      assert_true(p.count().0 <= 33 && p.count().1 <= 33)
    }
  }
}

///|
/// The parameters at `t` along side `side` of a patch.
fn along_side(side : Int32, t : Double) -> (Double, Double) {
  match side {
    0 => (t, 0)
    1 => (1, t)
    2 => (1 - t, 1)
    _ => (0, 1 - t)
  }
}

///|
/// How far the patches of a closed cage of quads leave each other along its edges.
fn widest_seam(cage : Cage, fit : Fit) -> Double raise {
  let mut worst = 0.0
  for f, face in cage.faces {
    for i in 0..<4 {
      let (a, b) = (face[i], face[(i + 1) % 4])
      for g, other in cage.faces {
        for j in 0..<4 {
          if g != f && other[j] == b && other[(j + 1) % 4] == a {
            for k in 0..<=20 {
              let t = k.to_double() / 20
              let (u, v) = along_side(i, t)
              let (s, w) = along_side(j, 1 - t)
              let gap = sampled(fit.patches[f], u, v).dist(
                sampled(fit.patches[g], s, w),
              )
              if gap > worst {
                worst = gap
              }
            }
          }
        }
      }
    }
  }
  worst
}

///|
test "a fit of only the faces near a pole matches the whole cage" {
  let cage = Parameters::new(
    "sphere",
    dimensions=(10, 10, 10),
    segments=(4, 4, 2),
  ).build()
  guard cage.fit_neighborhood(0.01) is Some(fit) else { fail("no fit") }
  assert_true(fit.root_basis is None)
  assert_true(fit.sampled_deviation <= 0.01)
  assert_eq(fit.patches.length(), cage.faces.length())
  assert_eq(fit.patch_roots, Array::makei(cage.faces.length(), i => i))
  let grids = cage.patch_grids(4)
  for root, patch in fit.patches {
    let (d, _, _) = farthest_sample(patch, grids[root], 16)
    assert_true(d <= fit.sampled_deviation + 1.0e-10)
  }
  assert_true(widest_seam(cage, fit) < 1.0e-10)
}

///|
test "the limit of a cube and the seams of its patches" {
  let cage = primitive("box", 2, 1)
  for p in cage.limit_vertices() {
    for x in [p.x, p.y, p.z] {
      assert_true((x.abs() - 0.5).abs() < 1.0e-12)
    }
  }
  let fit = cage.fit_patches(0.02)
  assert_eq(fit.patches.length(), 6)
  assert_true(fit.sampled_deviation <= 0.02)
  assert_true(widest_seam(cage, fit) < 1.0e-10)
}

///|
fn normal_at(
  patch : @nurbs.NurbsSurface,
  u : Double,
  v : Double,
) -> @values.Vec3 raise {
  guard patch.derivs((u, v)) is Some((_, du, dv)) &&
    du.cross(dv).normalized() is Some(n) else {
    fail("no normal")
  }
  n
}

///|
/// The widest angle between the patches at any of `stars`, as a distance of their normals.
fn widest_kink(cage : Cage, fit : Fit, stars : Array[Int32]) -> Double raise {
  let mut worst = 0.0
  for v in stars {
    let normals = []
    for f, face in cage.faces {
      if face.search(v) is Some(corner) {
        let (a, b) = along_side(corner, 0)
        normals.push(normal_at(fit.patches[f], a, b))
      }
    }
    assert_true(normals.length() != 4)
    for a in normals {
      for b in normals {
        if a.dist(b) > worst {
          worst = a.dist(b)
        }
      }
    }
  }
  worst
}

///|
test "a fit for an offset has one tangent plane at each smooth star point" {
  let cube = primitive("box", 40, 1)
  let edge = (cube.faces[0][0], cube.faces[0][1])
  for
    row in [
      ("cube", cube),
      ("straight seams", primitive("box", 40, 3)),
      // A crease that softens is smooth at its ends.
      ("semi-sharp", cube.with_creases([edge], [], 1)),
      (
        "five edges",
        primitive("box", 40, 2).extrude_faces([0], at(0, 0, 8)).cage,
      ),
    ] {
    let (name, cage) = row
    let stars = []
    for v in 0..<cage.points.length() {
      if cage.faces.filter(f => f.contains(v)).length() != 4 {
        stars.push(v)
      }
    }
    check(stars.length() >= 8, name)
    for fit in [SharedTangentPlane, Independent] {
      let made = cage.fit_patches(0.02, stars=fit)
      check(made.sampled_deviation <= 0.02, name)
      assert_eq(made.patches.length(), cage.faces.length())
      let kink = widest_kink(cage, made, stars)
      if fit == SharedTangentPlane {
        check(kink < 1.0e-9, "\{name}: \{kink}")
      } else {
        check(kink > 1.0e-3, "\{name}: \{kink}")
      }
    }
  }
  // Along a seam of the cube the patches meet within 0.2° too.
  let fit = cube.fit_patches(0.02, stars=SharedTangentPlane)
  for f in 1..<6 {
    for j in 0..<4 {
      if cube.faces[f][(j + 1) % 4] == edge.0 && cube.faces[f][j] == edge.1 {
        for k in 1..<128 {
          let t = k.to_double() / 128
          let (u, v) = along_side(j, 1 - t)
          let kink = normal_at(fit.patches[0], t, 0).dist(
            normal_at(fit.patches[f], u, v),
          )
          check(kink < 0.2 * PI / 180, "\{kink} at \{t}")
        }
      }
    }
  }
}

///|
test "a fit with shared planes where the grid gets too large, and where it can't" {
  let cube = primitive("box", 40, 1)
  let edge = (cube.faces[0][0], cube.faces[0][1])
  let large = Parameters::new("box", segments=(5, 5, 5)).build()
  let fit = large.fit_patches(0.02, stars=SharedTangentPlane)
  assert_true(fit.subdivision_level < 5 && fit.sampled_deviation <= 0.02)
  let why = refusal(() => {
    cube.fit_patches(0.001, stars=SharedTangentPlane) |> ignore
  })
  check(why.contains("root surface sampled deviation"), why)
  // No smooth star point where a crease for good ends or at a point sharp for good, and none where
  // only two edges meet somewhere.
  assert_eq(cube.with_creases([edge], [], 10).star_rings().length(), 6)
  assert_eq(cube.with_creases([], [edge.0], 10).star_rings().length(), 7)
  assert_true(cube.star_fit_counts() == Some((6, 12)))
  assert_true(cube.dissolve_edge(edge.0, edge.1).cage.star_fit_counts() is None)
}
