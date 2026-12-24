///|
fn bits(x : Double) -> Int64 {
  x.reinterpret_as_int64()
}

///|
fn vec_bits(p : @values.Vec3) -> (Int64, Int64, Int64) {
  (bits(p.x), bits(p.y), bits(p.z))
}

///|
/// A polynomial net on clamped knots goes into the record as it is given: every knot and
/// every coordinate the same bits.
test "a clamped polynomial net is the record bit for bit" {
  let points = Array::makei(4, i => {
    Array::makei(3, j => {
      @values.vec3(
        0.1 * i.to_double(),
        0.3 * j.to_double(),
        0.7 / (1.0 + (i + j).to_double()),
      )
    })
  })
  let u = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let v = [0.0, 0.0, 0.3, 1.0, 1.0]
  guard! @nurbs.tensor_net((3, 1), (u, v), points)
    is Spline(u_knots~, v_knots~, points=got)
  assert_eq(u_knots.map(bits), u.map(bits))
  assert_eq(v_knots.map(bits), v.map(bits))
  assert_eq(got.map(r => r.map(vec_bits)), points.map(r => r.map(vec_bits)))
}

///|
/// A rational net's record is `(x·w, y·w, z·w, w)`, each product one IEEE multiplication.
test "a rational net is its weighted products" {
  let v3 = @values.vec3
  let points = [
    [v3(10.0, 0.0, 0.0), v3(10.0, 0.0, 20.0)],
    [v3(10.0, 10.0, 0.0), v3(10.0, 10.0, 20.0)],
    [v3(0.0, 10.0, 0.0), v3(0.0, 10.0, 20.0)],
  ]
  let h = 0.7071067811865476
  let weights = [[1.0, 1.0], [h, h], [1.0, 1.0]]
  let u = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let v = [0.0, 0.0, 1.0, 1.0]
  guard! @nurbs.tensor_net((2, 1), (u, v), points, weights~)
    is RationalSpline(homogeneous~, ..)
  assert_eq((homogeneous.length(), homogeneous[0].length()), (3, 2))
  for i, row in homogeneous {
    for j, c in row {
      let p = points[i][j]
      let w = weights[i][j]
      assert_eq(
        (bits(c.0), bits(c.1), bits(c.2), bits(c.3)),
        (bits(p.x * w), bits(p.y * w), bits(p.z * w), bits(w)),
      )
    }
  }
}

///|
/// A quadratic on uniform (unclamped) knots is clamped exactly to its domain: inserting each
/// domain end once halves the first and last control legs (each insertion's ratio is 1/2 or
/// 0, so every product is exact), and the interior points stay. Rational: the halving is of
/// the homogeneous points.
test "a uniform quadratic is clamped to its domain exactly" {
  let points = [(0.0, 0.0), (10.0, 4.0), (20.0, 4.0), (30.0, 0.0)].map(q => {
    [@values.vec3(q.0, 0.0, q.1), @values.vec3(q.0, 10.0, q.1)]
  })
  let weights = [1.0, 2.0, 4.0, 1.0].map(w => [w, w])
  let u = Array::makei(7, i => i.to_double())
  let v = [0.0, 0.0, 1.0, 1.0]
  guard! @nurbs.tensor_net((2, 1), (u, v), points, weights~)
    is RationalSpline(u_knots~, v_knots~, homogeneous~)
  assert_eq(u_knots, [2.0, 2.0, 2.0, 3.0, 4.0, 4.0, 4.0])
  assert_eq(v_knots, v)
  let h = (i : Int32, j : Int32) => {
    let q = points[i][j]
    let w = weights[i][j]
    (q.x * w, q.y * w, q.z * w, w)
  }
  let mid = (
    a : (Double, Double, Double, Double),
    b : (Double, Double, Double, Double),
  ) => {
    (0.5 * (a.0 + b.0), 0.5 * (a.1 + b.1), 0.5 * (a.2 + b.2), 0.5 * (a.3 + b.3))
  }
  for j in 0..<2 {
    let want = [mid(h(0, j), h(1, j)), h(1, j), h(2, j), mid(h(2, j), h(3, j))]
    assert_eq(homogeneous.map(r => r[j]), want)
  }
}

///|
/// Every refusal says what STEP import said for it, word for word.
test "the refusals keep step import s words" {
  let v3 = @values.vec3
  let grid = [
    [v3(0.0, 0.0, 0.0), v3(1.0, 0.0, 0.0)],
    [v3(0.0, 1.0, 0.0), v3(1.0, 1.0, 0.0)],
  ]
  let k = [0.0, 0.0, 1.0, 1.0]
  let say = (
    degree,
    u : Array[Double],
    grid : Array[Array[@values.Vec3]],
    weights : ArrayView[Array[Double]]?,
  ) => {
    try {
      @nurbs.tensor_net(degree, (u, k), grid, weights?) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  assert_eq(
    say((0, 1), [0.0, 1.0], grid, None),
    "not supported yet: a B-spline of degree 0",
  )
  assert_eq(
    say((17, 1), k, grid, None),
    "not supported yet: a B-spline of degree 17",
  )
  assert_eq(
    say((1, 1), [0.0, 0.0, 1.0], [grid[0]], None),
    "not supported yet: a B-spline with 1 control points",
  )
  assert_eq(
    say((1, 1), [0.0, 1.0], grid, None),
    "B-spline with 2 knots for 2 points of degree 1",
  )
  assert_eq(
    say((1, 1), [0.0, 1.0, 0.5, 1.0], grid, None),
    "a B-spline whose knots are not finite and increasing",
  )
  assert_eq(
    say((1, 1), [0.0, 0.0, 0.0, 0.0], grid, None),
    "a B-spline whose parameter domain is empty",
  )
  assert_eq(
    say((1, 1), k, [grid[0], [grid[1][0], v3(1.0, 1.0, 0.0 / 0.0)]], None),
    "a B-spline control point that is not a finite number",
  )
  assert_eq(
    say((1, 1), k, grid, Some([[1.0, 1.0], [1.0, -1.0]])),
    "a B-spline weight that is not a positive number",
  )
  assert_eq(
    say((1, 1), k, [grid[0], [grid[1][0]]], None),
    "ragged B-spline surface",
  )
  assert_eq(
    say((1, 1), k, grid, Some([[1.0, 1.0]])),
    "B-spline surface weights and points differ in number",
  )
  assert_eq(
    say(
      (1, 1),
      k,
      [[v3(@double.max_value, 0.0, 0.0), grid[0][1]], grid[1]],
      Some([[2.0, 1.0], [1.0, 1.0]]),
    ),
    "a B-spline whose weighted control points are not finite numbers",
  )
  let curve = try {
    @nurbs.curve_net(1, k, grid[0], weights=[1.0]) |> ignore
    ""
  } catch {
    e => e.to_string()
  }
  assert_eq(curve, "B-spline weights and points differ in number")
  let cut = @nurbs.ClampFault::TooManyPoints(131_073)
  assert_eq(
    @nurbs.NetFault::Clamp(surface=true, why=cut).to_string(),
    "an unclamped B-spline surface: not supported yet: a B-spline with 131073 control points",
  )
}

///|
/// An interior knot that splits the surface is refused; clamped ends and an interior knot of
/// full multiplicity `degree` (a crease) pass. (Knots too close to keep apart are the
/// kernel's rule, `knots_fixup_would_move`, tested there and in solidcore-ops' net_sheet
/// tests.)
test "an interior knot splitting the surface is refused" {
  @nurbs.split_knots([0.0, 0.0, 0.0, 0.5, 0.5, 1.0, 1.0, 1.0], 2)
  let fault = try {
    @nurbs.split_knots([0.0, 0.0, 0.5, 0.5, 1.0, 1.0], 1)
    None
  } catch {
    e => Some(e)
  }
  guard! fault is Some(fault)
  assert_true(fault == Split(value=0.5, multiplicity=2))
  assert_true(fault.to_string().contains("0.5"))
}

///|
/// solidcraft#32924's exactness claim, the case its proof leaves open. A rational
/// coefficient `h = fl(x·w)` read back divides by the weight (`y = fl(h/w)`, the kernel's
/// Euclidean net) and a net given again multiplies (`fl(y·w)`): that is `h` again whenever
/// `|h|` is not a power of two (the nearest float to `h/w` lands within half a step of `h`,
/// and the steps on both sides of `h` are one size). On a power of two the step below is
/// half the step above, so a product rounded down onto it can come back one step lower: here
/// 128 comes back as the float just below it. That value is no power of two, so a second
/// round trip changes nothing.
test "a rational coefficient on a power of two can come back one step lower once" {
  let x = 13.620532604247336
  let w = 9.397576711507254
  let k = [0.0, 0.0, 1.0, 1.0]
  let weights = [[w, 1.0], [1.0, 1.0]]
  fn first(x : Double) -> Double raise {
    let v3 = @values.vec3
    let net = [
      [v3(x, 0.0, 0.0), v3(0.0, 1.0, 0.0)],
      [v3(1.0, 0.0, 0.0), v3(1.0, 1.0, 0.0)],
    ]
    guard! @nurbs.tensor_net((1, 1), (k, k), net, weights~)
      is RationalSpline(homogeneous~, ..)
    homogeneous[0][0].0
  }

  let h = first(x)
  // the product rounds onto a power of two
  assert_eq(h, 128.0)
  let h2 = first(h / w)
  // one step below 128
  assert_eq(bits(h2), bits(128.0) - 1L)
  // a fixed point after one round trip
  assert_eq(bits(first(h2 / w)), bits(h2))
  // off a power of two the first round trip is exact
  let h3 = first(13.0)
  assert_eq(bits(first(h3 / w)), bits(h3))
}

///|
/// Knots whose span overflows a float (here ±1e308) would make an insertion factor 0 and
/// clamp to a wrong surface with finite points: the clamp refuses them instead (CodeRabbit
/// on solidcraft#32946), and a span that fits (±1e100) still clamps.
test "knots spanning past a float are refused not clamped wrong" {
  let rows = [0.0, 2.0, 4.0].map(x => {
    [@values.vec3(x, 0.0, 0.0), @values.vec3(x, 1.0, 0.0)]
  })
  let v = [0.0, 0.0, 1.0, 1.0]
  let wide = [-1.0e308, -1.0e308, 0.0, 1.0e308, 1.0e308, 1.0e308]
  let refused = try {
    @nurbs.tensor_net((2, 1), (wide, v), rows) |> ignore
    false
  } catch {
    Clamp(surface=true, ..) => true
    _ => false
  }
  assert_true(refused)
  let fits = [-1.0e100, -1.0e100, 0.0, 1.0e100, 1.0e100, 1.0e100]
  guard! @nurbs.tensor_net((2, 1), (fits, v), rows) is Spline(points~, ..)
  // the start is the midpoint of the first two points: the insertion factor is ½
  assert_eq(points[0][0], @values.vec3(1.0, 0.0, 0.0))
}

///|
/// Not the original's (`net_tests.rs` has none of `record_spline`): a net `tensor_net` made is a
/// record a face is made on, and each thing it checks refuses.
test "a net made is a record spline" {
  let k = [0.0, 0.0, 1.0, 1.0]
  let grid = [0.0, 1.0].map(x => {
    [@values.vec3(x, 0.0, 0.0), @values.vec3(x, 5.0, 0.0)]
  })
  let made = @nurbs.tensor_net((1, 1), (k, k), grid)
  let weighted = @nurbs.tensor_net((1, 1), (k, k), grid, weights=[
    [1.0, 2.0],
    [1.0, 2.0],
  ])
  assert_eq(@nurbs.record_spline(made, 5.0), Some((1, 1)))
  assert_eq(@nurbs.record_spline(weighted, 5.0), Some((1, 1)))
  let fault = (s : @nurbs.Surface, bound : Double) => {
    try {
      @nurbs.record_spline(s, bound) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  let far = "a B-spline control point with a coordinate farther than 4.5 from the origin"
  assert_eq(fault(made, 4.5), far)
  assert_eq(fault(weighted, 4.5), far)
  let on = (u_knots, points) => {
    fault(Spline(u_knots~, v_knots=k, points~), 10.0)
  }
  assert_eq(
    on([-1.0, 0.0, 1.0, 1.0], grid),
    "a B-spline whose knots are not clamped at the ends of its domain",
  )
  assert_eq(on([], grid), "B-spline with 0 knots for 2 points of degree 0")
  assert_eq(on(k, []), "not supported yet: a B-spline with 0 control points")
  assert_eq(on(k, [grid[0], []]), "ragged B-spline surface")
}
