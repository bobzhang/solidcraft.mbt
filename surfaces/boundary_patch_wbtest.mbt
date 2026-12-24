// The original's tests of its boundary patches: crates/kernel-solidcore/src/boundary_tests.rs.

///|
fn angle_deg(a : @values.Vec3, b : @values.Vec3) -> Double raise {
  let c = unit_of(a).dot(unit_of(b))
  @det.acos(fmin(fmax(c, -1.0), 1.0)) * 180.0 / PI
}

///|
/// A curve's unit tangent, its curvature vector and that vector's change along the arc.
fn shape_from(
  d1 : @values.Vec3,
  d2 : @values.Vec3,
  d3 : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let sigma = d1.len()
  let t = d1.scale(1.0 / sigma)
  let tp = d2.scale(1.0 / sigma) -
    d1.scale(d1.dot(d2) / (sigma * sigma * sigma))
  let nn = d2 - t.scale(d2.dot(t))
  let np = d3 - t.scale(d3.dot(t)) - tp.scale(d2.dot(t)) - t.scale(d2.dot(tp))
  let kappa = np.scale(sigma * sigma) - nn.scale(2.0 * d1.dot(d2))
  (t, nn.scale(1.0 / (sigma * sigma)), kappa.scale(1.0 / @det.powi(sigma, 5)))
}

///|
/// Read off five samples a step apart, into the patch.
fn across_side(
  body : @brep.Brep,
  uv : (Double, Double),
  into : (Double, Double),
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3) raise {
  let h = 1.0e-3
  let s = body.faces[0].surface
  let q = Array::makei(5, k => {
    let d = k.to_double() * h
    surface_at(s, uv.0 + d * into.0, uv.1 + d * into.1).0
  })
  let sum = (w : Array[Double], over : Double) => {
    let mut d = v3(0.0, 0.0, 0.0)
    for k, p in q {
      d = d + p.scale(w[k])
    }
    d.scale(1.0 / over)
  }
  let d1 = sum([-25.0, 48.0, -36.0, 16.0, -3.0], 12.0 * h)
  let d2 = sum([35.0, -104.0, 114.0, -56.0, 11.0], 12.0 * h * h)
  let d3 = sum([-5.0, 18.0, -24.0, 14.0, -3.0], 2.0 * h * h * h)
  let (t, bend, change) = shape_from(d1, d2, d3)
  (q[0], t, bend, change)
}

///|
fn even(n : Int32) -> Array[Double] {
  Array::makei(n, i => i.to_double() / (n - 1).to_double())
}

///|
fn check_patch_side(
  body : @brep.Brep,
  b : PatchBoundary,
  second : Bool,
  r : Double,
) -> Unit raise {
  let s = even(b.stations.length())
  for i, f in b.stations {
    let (uv, into) = if second {
      ((s[i], 1.0), (0.0, -1.0))
    } else {
      ((s[i], 0.0), (0.0, 1.0))
    }
    let (p, t, bend, change) = across_side(body, uv, into)
    assert_true(p.dist(f.p) < 1.0e-9)
    if b.order == 0 {
      continue
    }
    assert_true(angle_deg(t, f.leave) < 0.01)
    if b.order == 1 {
      continue
    }
    if f.bend.len() > 1.0e-9 {
      assert_true(bend.dist(f.bend) / f.bend.len() < 1.0e-3)
      if b.order == 3 {
        let normal = f.bend.scale(1.0 / f.bend.len())
        assert_true(change.dot(normal).abs() < 1.0e-4 / (r * r))
      }
    } else {
      assert_true(bend.len() < 1.0e-3 / r)
    }
  }
}

///|
/// Two walls of a cylinder of radius `r`, 20 mm apart, each leaving towards the other.
fn two_walls(n : Int32, r : Double, order : Int32) -> Array[PatchBoundary] {
  let side = (start : Double, way : Double) => {
    (
      {
        stations: even(n).map(t => {
          p: v3(0.0, 20.0 * t + start, 0.0),
          leave: v3(0.0, way, 0.0),
          bend: v3(0.0, 0.0, 1.0 / r),
          bend_change: v3(0.0, -way / (r * r), 0.0),
        }),
        order,
      } : PatchBoundary)
  }
  [side(0.0, 1.0), side(20.0, -1.0)]
}

///|
test "a two sided patch is a bridge that holds both ends" {
  let walls = two_walls(9, 10.0, 2)
  let made = boundary_patch(walls, 0.0, 9)
  check_patch_side(made.body, walls[0], false, 10.0)
  check_patch_side(made.body, walls[1], true, 10.0)
}

///|
test "a two sided patch meets its walls up to the curvature" {
  for order in 0..<3 {
    let walls = two_walls(11, 10.0, order)
    let made = boundary_patch(walls, 0.0, 11)
    check_patch_side(made.body, walls[0], false, 10.0)
    if order > 0 {
      check_patch_side(made.body, walls[1], true, 10.0)
    }
  }
}

///|
test "a crown shapes the middle without touching the boundary rows" {
  let walls = two_walls(9, 10.0, 2)
  let mut before = @double.not_a_number
  for crown in [-0.5, 0.0, 1.0, 2.0] {
    let made = boundary_patch(walls, crown, 9)
    let grid = grid_of(made.body, 8)
    for p in grid {
      assert_true(p.is_finite() && p.y >= -2.0 && p.y <= 42.0)
    }
    let middle = grid[4 * 9 + 4]
    assert_true(middle.y >= 18.0 && middle.y <= 22.0)
    check_patch_side(made.body, walls[0], false, 10.0)
    check_patch_side(made.body, walls[1], true, 10.0)
    assert_true(!((middle.z - before).abs() <= 1.0e-9))
    before = middle.z
  }
}

///|
/// Four chained sides round a 20 x 20 square, each leaving into it.
fn square_loop(n : Int32) -> Array[PatchBoundary] {
  let corners = [(0.0, 0.0), (20.0, 0.0), (20.0, 20.0), (0.0, 20.0)]
  let leaves = [(0.0, 1.0), (-1.0, 0.0), (0.0, -1.0), (1.0, 0.0)]
  let zero = v3(0.0, 0.0, 0.0)
  Array::makei(4, k => {
    let (a, b) = (corners[k], corners[(k + 1) % 4])
    {
      stations: even(n).map(t => {
        p: v3(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, 0.0),
        leave: v3(leaves[k].0, leaves[k].1, 0.0),
        bend: zero,
        bend_change: zero,
      }),
      order: 2,
    }
  })
}

///|
fn patch_refused(
  sides : Array[PatchBoundary],
  crown : Double,
  samples : Int32,
) -> String {
  let _ = boundary_patch(sides, crown, samples) catch {
    e => return e.to_string()
  }
  "built"
}

///|
test "the patch refuses what it cannot hold" {
  let n = 9
  let two = two_walls(n, 10.0, 2)
  let zero = v3(0.0, 0.0, 0.0)
  assert_true(patch_refused([], 0.0, n).contains("joins 2 to 4 boundaries, 0"))
  assert_true(patch_refused([two[0]], 0.0, n).contains("1 given"))
  assert_true(patch_refused([..two, ..two, two[0]], 0.0, n).contains("5 given"))
  let square = square_loop(n)
  let half = 0.5.sqrt()
  let diagonal : PatchBoundary = {
    stations: even(n).map(t => {
      p: v3(20.0 * (1.0 - t), 20.0 * (1.0 - t), 0.0),
      leave: v3(-half, -half, 0.0),
      bend: zero,
      bend_change: zero,
    }),
    order: 2,
  }
  for sides in [square, [square[0], square[1], diagonal]] {
    let why = patch_refused(sides, 0.0, n)
    assert_true(why.contains("not supported yet") && why.contains("#763"))
  }
  let moved = square[1].stations.copy()
  moved[0] = { ..moved[0], p: v3(30.0, 0.0, 0.0), }
  assert_true(
    patch_refused(
      [square[0], { stations: moved, order: 2, }, square[2]],
      0.0,
      n,
    ).contains("run on into one another"),
  )
  let short : PatchBoundary = {
    ..two[0],
    stations: two[0].stations[:n - 1].to_owned(),
  }
  assert_true(
    patch_refused([short, two[1]], 0.0, n).contains("carries 8 stations"),
  )
  assert_true(patch_refused(two, 0.0, n - 1).contains("carries 9 stations"))
  assert_true(patch_refused(two, 0.0, 1).contains("2 to 512 stations"))
  for crown in [-1.5, 3.5, @double.not_a_number, @double.infinity] {
    assert_true(patch_refused(two, crown, n).contains("crown must be between"))
  }
  let nan = v3(@double.not_a_number, 0.0, 0.0)
  let s = two[0].stations[3]
  for
    bad in [
      { ..s, p: nan, },
      { ..s, leave: nan, },
      { ..s, bend: v3(@double.infinity, 0.0, 0.0), },
      { ..s, bend_change: nan, },
    ] {
    let stations = two[0].stations.copy()
    stations[3] = bad
    assert_true(
      patch_refused([{ stations, order: 2, }, two[1]], 0.0, n).contains(
        "a station that is not finite",
      ),
    )
  }
  let still = leave => {
    (
      {
        stations: Array::make(n, {
          p: v3(1.0, 1.0, 1.0),
          leave,
          bend: zero,
          bend_change: zero,
        }),
        order: 1,
      } : PatchBoundary)
  }
  assert_true(
    patch_refused([still(zero), two[1]], 0.0, n).contains("no leave direction"),
  )
  let point = still(v3(1.0, 0.0, 0.0))
  assert_true(patch_refused([point, point], 0.0, n).contains("has no length"))
}

///|
/// New: two and three stations are run through straight and by a parabola.
test "a patch of few stations passes through them" {
  for n in [2, 3, 4] {
    let walls = two_walls(n, 10.0, 1)
    let made = boundary_patch(walls, 0.0, n)
    check_patch_side(made.body, walls[0], false, 10.0)
  }
}
