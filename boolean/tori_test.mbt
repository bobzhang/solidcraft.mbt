// Not a port: rings against everything else. The cases carry SolidCraft's own numbers for the
// same designs, as its web app measured them; the random ones are checked by what must hold.

///|
fn ring(c : @values.Vec3, big : Double, r : Double) -> Body raise {
  {
    brep: @primitives.make_torus(c, big, r).brep,
    depth: p => {
      let (x, y, z) = (p.x - c.x, p.y - c.y, p.z - c.z)
      let rho = (x * x + y * y).sqrt() - big
      r - (rho * rho + z * z).sqrt()
    },
    text: "ring(\{c.x},\{c.y},\{c.z}|\{big}|\{r})",
  }
}

///|
/// A round bar from a point, along any direction.
fn bar(
  c : @values.Vec3,
  a : @values.Vec3,
  r : Double,
  h : Double,
) -> Body raise {
  let l = length(a)
  rod(c, @values.vec3(a.x / l, a.y / l, a.z / l), r, h)
}

///|
/// The result's faces, edges and vertices, and its volume and area against the app's.
fn app(
  a : Body,
  b : Body,
  op : @boolean.Op,
  volume : Double,
  area : Double,
) -> String raise {
  let r = run(a, b, op)
  let (v, s) = @boolean.measure(r)
  assert_near(v, volume, 1.0e-8 * volume)
  assert_near(s, area, 1.0e-7 * area)
  "\{r.faces.length()} \{r.edges.length()} \{r.vertices.length()}"
}

///|
test "a ring and planes, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let side = at(40.0, 40.0, 40.0)
  inspect(
    app(
      t,
      block(at(2.0, -20.0, -1.0), at(30.0, 40.0, 30.0)),
      Difference,
      1228.13803259,
      1066.29735998,
    ),
    content="4 12 8",
  )
  // (the area is the exact one, 554.404321745 of the ring and 56.854763953 of the cut, by
  // integration; the app says 611.259018659, a ten-millionth less)
  inspect(
    app(
      t,
      block(at(-20.0, 1.0, -20.0), side),
      Intersection,
      831.614059765,
      611.259085698,
    ),
    content="3 3 2",
  )
  // along the seam
  inspect(
    app(
      t,
      block(at(-20.0, 0.0, -20.0), side),
      Difference,
      888.264396098,
      648.72493183,
    ),
    content="3 3 2",
  )
  inspect(
    app(
      t,
      block(at(0.0, 0.0, -20.0), side),
      Difference,
      1332.39659415,
      944.813063863,
    ),
    content="3 3 2",
  )
  inspect(
    app(
      t,
      block(at(8.0, -20.0, -20.0), side),
      Difference,
      1435.16652883,
      1066.64190235,
    ),
    content="2 6 4",
  )
}

///|
test "a ring and cylinders, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  inspect(
    app(
      t,
      rod(at(0.0, 0.0, -10.0), still.z, 11.0, 20.0),
      Difference,
      613.157336384,
      961.66365656,
    ),
    content="3 8 5",
  )
  inspect(
    app(
      t,
      rod(at(0.0, 0.0, -6.0), still.z, 9.0, 12.0),
      Union,
      4406.56252046,
      1694.55540267,
    ),
    content="6 11 7",
  )
  inspect(
    app(
      t,
      rod(at(10.0, 0.0, -10.0), still.z, 2.0, 20.0),
      Difference,
      1705.58493495,
      1223.69209398,
    ),
    content="2 11 7",
  )
  inspect(
    app(
      t,
      rod(at(-20.0, 0.0, 1.0), still.x, 1.5, 40.0),
      Union,
      1982.44503282,
      1445.67442081,
    ),
    content="6 21 14",
  )
  inspect(
    app(
      t,
      bar(at(9.0, -9.0, -10.0), at(0.2, 0.3, 1.0), 2.0, 30.0),
      Difference,
      1741.74037525,
      1188.6390833,
    ),
    content="2 5 3",
  )
}

///|
test "a ring and a cone, balls and rings, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  inspect(
    app(
      t,
      taper(at(0.0, 0.0, -5.0), 13.0, 6.0, 10.0),
      Difference,
      1132.27891059,
      1096.52491413,
    ),
    content="3 6 3",
  )
  inspect(
    app(
      t,
      ball(at(0.0, 0.0, 0.0), 10.5),
      Difference,
      864.70415573,
      1093.14926546,
    ),
    content="3 6 3",
  )
  inspect(
    app(
      t,
      ball(at(10.0, 1.0, 2.0), 4.0),
      Difference,
      1635.63430192,
      1199.35309505,
    ),
    content="2 8 6",
  )
  inspect(
    app(t, ball(at(10.0, 1.0, 2.0), 4.0), Union, 1903.71687503, 1242.80552058),
    content="2 8 6",
  )
  inspect(
    app(
      t,
      ring(at(0.0, 0.0, 2.0), 11.0, 3.0),
      Difference,
      775.36159079,
      1135.30308679,
    ),
    content="2 4 2",
  )
  inspect(
    app(
      t,
      ring(at(14.0, 0.0, 1.0), 9.0, 2.5),
      Union,
      2685.15921969,
      1819.92488842,
    ),
    content="5 19 12",
  )
}

///|
test "half a ring put back" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let cutter = block(at(0.0, -20.0, -20.0), at(40.0, 40.0, 40.0))
  let r = run(as_body(run(t, cutter, Difference)), t, Union)
  let (v, s) = @boolean.measure(r)
  assert_near(v, 1776.5287922, 1.0e-7)
  assert_near(s, 1184.35252813, 1.0e-7)
  // A known difference: the app's record has 1 3 2. Here the seam round the ring is left in
  // three pieces, not two; the shape is the same, and so are the counts without seams (1 2 1).
  inspect(counts(r), content="1 4 3 1 1")
}

///|
test "random rings in general position" {
  let any = (rng : Rng) => {
    let body = if rng.next() < 0.6 {
      ring(at(0.0, 0.0, 0.0), rng.between(3.0, 7.0), rng.between(0.5, 2.8))
    } else {
      rng.free(true)
    }
    body.moved(rng.motion(3.0))
  }
  inspect(pairs(11, 60, any), content="60 right, 0 wrong, 0 refused")
}

///|
test "random rings on the axes" {
  let any = (rng : Rng) => {
    if rng.next() < 0.6 {
      ring(rng.spot(-3, 3), rng.whole(4, 7), rng.whole(1, 3))
    } else {
      rng.grid(true)
    }
  }
  inspect(pairs(12, 60, any), content="60 right, 0 wrong, 0 refused")
}

///|
test "pipes that part from a shared rim, as the app has them" {
  // a straight pipe up the z axis that goes on in a quarter bend towards -x
  let pipe = (big : Double) => {
    let bend = @boolean.boolean(
        ring(at(0.0, 0.0, 0.0), big, 10.0).moved({
          x: at(1.0, 0.0, 0.0),
          y: at(0.0, 0.0, 1.0),
          z: at(0.0, -1.0, 0.0),
          at: at(-big, 0.0, 25.0),
        }).brep,
        block(at(-big, -20.0, 25.0), at(big + 20.0, 40.0, big + 20.0)).brep,
        Intersection,
      ).body
    guard bend is Some(bend) else { fail("no bend") }
    as_body(
      run(as_body(bend), rod(at(0.0, 0.0, 0.0), still.z, 10.0, 25.0), Union),
    )
  }
  let about = (s : Double, c : Double) => {
    let m : Motion = {
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(0.0, 0.0, 0.0),
    }
    m
  }
  let one = pipe(30.0)
  let tall = rod(at(0.0, 0.0, 0.0), still.z, 10.0, 70.0)
  for
    x in [
      // the mirror image, a wider bend the other way, one in another plane, to the same side,
      // and a pipe that goes straight on
      (
        one.moved(about(0.0, -1.0)),
        [32314.4729005, 9656.08466486, 13002.3035707],
      ),
      (
        pipe(45.0).moved(about(0.0, -1.0)),
        [39302.7850022, 9242.19346579, 13416.1947698],
      ),
      (
        pipe(45.0).moved(about(-0.8, -0.6)),
        [39028.7516045, 8968.16006803, 13690.2281676],
      ),
      (pipe(50.0), [36269.6447015, 3741.6520648, 18916.7361708]),
      (tall, [29785.2522979, 7794.10372275, 14864.2845129]),
    ] {
    for tilt in [still, { state: 11, }.motion(8.0)] {
      let (a, b) = (one.moved(tilt), x.0.moved(tilt))
      for k, op in ([Union, Difference, Intersection] : Array[@boolean.Op]) {
        let body = run(a, b, op)
        assert_near(@boolean.measure(body).0 / x.1[k], 1.0, 1.0e-9)
        assert_true(agree(body))
      }
    }
  }
}

///|
/// The joined ring's wall is one face made of pieces of both, and its new net starts elsewhere
/// than either's: the face's domain has to follow the net.
test "a ring joined to its own half is a ring again" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let half = as_body(
    run(t, block(at(0.0, -20.0, -20.0), at(40.0, 40.0, 40.0)), Difference),
  )
  let again = as_body(run(half, t, Union))
  assert_true(agree(again.brep))
  let whole = @boolean.measure(t.brep)
  assert_near(@boolean.measure(again.brep).0 / whole.0, 1.0, 1.0e-9)
  let dome = as_body(
    run(
      ball(at(6.37, -0.652, -1.765), 15.0),
      block(at(-50.0, -50.0, -50.0), at(100.0, 49.0, 100.0)),
      Difference,
    ),
  )
  for
    tool in [
      dome,
      ball(at(-8.0, 6.0, 1.0), 4.0),
      block(at(-20.0, 1.0, -1.0), at(40.0, 30.0, 30.0)),
    ] {
    for op in [@boolean.Op::Union, Difference, Intersection] {
      let (v, a) = @boolean.measure(run(t, tool, op))
      let joined = run(again, tool, op)
      let (w, b) = @boolean.measure(joined)
      assert_true(agree(joined))
      assert_near(w / v, 1.0, 1.0e-8)
      assert_near(b / a, 1.0, 1.0e-7)
    }
  }
}

///|
/// The ring's lowest circle reaches the block's lower edge in one point, to the fourth order.
/// The volumes are integrals over the ring's radius, 2 acos(R/rho) rho 2 h(rho); the app has
/// the same ones, with an edge more from y=19.9724 to y=20.2460, where the touch is at y=20.
test "a ring that reaches an edge of a block with its lowest circle" {
  let b = block(at(0.0, 0.0, 0.0), at(40.0, 36.0, 12.0))
  let t = ring(at(10.0, 20.0, 2.5), 10.0, 2.5)
  for
    want in [
      (@boolean.Op::Union, 17370.9181047079),
      (Difference, 16137.2175545717),
    ] {
    let r = run(b, t, want.0)
    assert_near(@boolean.measure(r).0, want.1, 1.0e-9 * want.1)
    let near = r.vertices
      .map(v => v.point)
      .filter(v => {
        v.x.abs() < 1.0e-6 && v.z.abs() < 1.0e-6 && (v.y - 20.0).abs() < 1.0
      })
    assert_eq(near.length(), 1)
    assert_near(near[0].y, 20.0, 1.0e-4)
  }
}

///|
test "a rod that touches a flat face where the ring's circle in it ends" {
  // at (23, 21, 4) the circle lies as good as on the rod for a tenth of a millimetre: one corner
  let part = run(
    ring(at(25.0, 21.0, 4.0), 3.0, 1.0),
    block(at(15.0, 21.0, 0.0), at(20.0, 3.0, 12.0)),
    Intersection,
  )
  let left = run(
    { brep: part, depth: _ => 0.0, text: "", },
    rod(at(23.0, 25.0, 0.0), still.z, 4.0, 14.0),
    Difference,
  )
  let mut found = false
  for l in @boolean.lumps(left) {
    // (the app's volume, as near as `measure` knows a traced edge, and its counts)
    let v = @boolean.measure(l.brep).0
    if (v - 0.500950046225).abs() < 5.0e-8 {
      let c = @counts.merged(l.brep)
      assert_eq((c.faces, c.edges, c.vertices), (3, 2, 1))
      found = true
    }
  }
  assert_true(found)
}

///|
test "a ring laid on another, where their circles touch" {
  // the lower one's top circle and the upper one's bottom circle touch in one point, from
  // outside: along them the gap grows by a fourth power only
  let low = ring(at(10.0, 10.0, 9.0), 3.0, 2.0)
  let high = ring(at(16.0, 10.0, 12.0), 3.0, 1.0)
  let both = run(low, high, Union)
  // (the app's volumes)
  assert_near(@boolean.measure(both).0, 236.870505626 + 59.2176264065, 1.0e-8)
  assert_eq(@boolean.lumps(both).length(), 2)
  assert_true(@boolean.touching(both))
  assert_near(
    @boolean.measure(run(low, high, Difference)).0,
    236.870505626,
    1.0e-8,
  )
}
