// Not a port: the engine's inner parts, each against what it stands for.

///|
fn upright(x : Double, y : Double, z : Double, d : @values.Vec3) -> Axis {
  let z_ = unit_or_z(d)
  let x_ = unit_or_z(z_.any_perp())
  Axis::new({ origin: @values.vec3(x, y, z), x_axis: x_, y_axis: z_.cross(x_), })
}

///|
fn wide() -> Box {
  let b = Box::new()
  b.add(@values.vec3(-20.0, -20.0, -20.0))
  b.add(@values.vec3(20.0, 20.0, 20.0))
  b
}

///|
test "sections lie on both surfaces, the fitted ones within their bound" {
  let up = @values.vec3(0.0, 0.0, 1.0)
  let flat : (@values.Vec3, Double) -> Srf = (n, d) => {
    let n = unit_or_z(n)
    let x = unit_or_z(n.any_perp())
    Plane(o=n.scale(d), x~, y=n.cross(x), n~)
  }
  let cone : (Axis, Double, Double) -> Srf = (a, r0, k) => {
    Cone(a, r0~, k~, c=1.0 / (1.0 + k * k).sqrt())
  }
  let main = upright(0.0, 0.0, 0.0, up)
  let across = upright(1.0, 0.5, 0.0, @values.vec3(1.0, 0.0, 0.0))
  let slant = upright(1.0, 2.0, 3.0, @values.vec3(1.0, 2.0, 2.0))
  // the surfaces, how many curves, and whether they are exact
  let cases : Array[(Srf, Srf, Int32, Bool)] = [
    (flat(up, 1.0), flat(@values.vec3(1.0, 1.0, 0.0), 2.0), 1, true),
    (flat(up, 1.0), Cylinder(main, r=3.0), 1, true),
    (flat(@values.vec3(1.0, 0.0, 0.0), 1.0), Cylinder(main, r=3.0), 2, true),
    (flat(@values.vec3(1.0, 0.0, 1.0), 1.0), Cylinder(main, r=3.0), 1, true),
    (flat(@values.vec3(1.0, 2.0, 1.0), 1.0), Sphere(main, r=3.0), 1, true),
    (flat(@values.vec3(1.0, 0.0, 4.0), 1.0), cone(main, 3.0, -0.5), 1, true),
    (flat(@values.vec3(1.0, 0.0, 0.0), 1.0), cone(main, 3.0, -0.5), 1, false),
    (Cylinder(main, r=3.0), Cylinder(across, r=2.0), 2, false),
    (Cylinder(main, r=3.0), Cylinder(slant, r=2.0), 2, false),
    (Cylinder(main, r=3.0), Sphere(slant, r=2.0), 1, false),
    (Cylinder(main, r=3.0), Sphere(main, r=5.0), 2, true),
    (cone(main, 3.0, -0.5), Sphere(across, r=4.0), 2, false),
    (Sphere(main, r=3.0), Sphere(slant, r=2.0), 1, true),
  ]
  for i, c in cases {
    let (a, b, n, exact) = c
    let found = sections(a, b, wide(), [], 2.0e-5)
    assert_true(found.length() == n, msg="case \{i}: \{found.length()} curves")
    for s in found {
      assert_true(
        (s.crv is Spline(_)) != exact,
        msg="case \{i}: the wrong kind of curve",
      )
      for k in 0..<1001 {
        let p = s.crv.at(s.t0 + (s.t1 - s.t0) * k.to_double() / 1000.0)
        let off = dmax(a.dist(p).abs(), b.dist(p).abs())
        assert_true(
          off <= (if exact { 1.0e-13 } else { FIT * 2.0e-5 }),
          msg="case \{i}: \{off} off",
        )
      }
    }
  }
}

///|
test "a conic's angle and its record's parameter are one" {
  let c : ConicCrv = {
    o: @values.vec3(1.0, 2.0, 3.0),
    x: @values.vec3(1.0, 0.0, 0.0),
    y: @values.vec3(0.0, 1.0, 0.0),
    a: 5.0,
    b: 2.0,
  }
  let (knots, ctrl) = conic_net(c, 4)
  let pts = ctrl.map(h => ((h.x - h.w) / 5.0, (h.y - 2.0 * h.w) / 2.0, h.w))
  guard arc_spans(knots, pts) is Some(spans) &&
    SplineCrv::new(knots, ctrl, true) is Some(net) else {
    fail("not read as an ellipse")
  }
  for i in 0..<101 {
    let t = i.to_double() / 100.0
    let th = spans_angle(spans, t)
    assert_true(net.at(t).0.dist(Crv::Conic(c).at(th)) < 1.0e-14)
    assert_true((spans_param(spans, th).0 - t).abs() < 1.0e-14)
  }
  // an end that isn't where the middle points lead isn't an ellipse
  let bent = pts.copy()
  let last = bent.length() - 1
  bent[last] = (-bent[last].0, bent[last].1, bent[last].2)
  assert_true(arc_spans(knots, bent) is None)
}

///|
/// A round wall about z that widens from radius 4 to 5, as a net of four arcs by two bands, its seam
/// at +x.
fn round_wall() -> Net raise {
  let k = 0.5.sqrt()
  let radii = [4.0, 4.8, 5.0, 5.2, 5.0]
  let ring = [
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
  ]
  let rows = ring.mapi((i, q) => {
    let w = if i % 2 == 0 { 1.0 } else { k }
    Array::makei(5, j => {
      let r = radii[j]
      (
        { x: q.0 * r * w, y: q.1 * r * w, z: j.to_double() * w, w, } :
        @geom.HPoint)
    })
  })
  let uk = [0.3, 0.3, 0.3, 1.3, 1.3, 2.3, 2.3, 3.3, 3.3, 4.3, 4.3, 4.3]
  let vk = [0.7, 0.7, 0.7, 1.7, 1.7, 2.7, 2.7, 2.7]
  guard Net::new(uk, vk, rows) is Some(w) else { fail("no net") }
  w
}

///|
test "a net's point a rounding outside its parameters is the one on its border" {
  let w = round_wall()
  for u in [0.3, 1.0, 2.0, 3.9, 4.3] {
    for v in [0.7, 1.2, 2.2, 2.7] {
      let p = w.jet(u, v).p
      for d in [-1.0e-15, 1.0e-15] {
        assert_true(w.jet(u + d, v).p.dist(p) < 1.0e-12, msg="\{u} \{v} \{d}")
        assert_true(w.jet(u, v + d).p.dist(p) < 1.0e-12, msg="\{u} \{v} \{d}")
      }
    }
  }
}

///|
test "a curve that ends beside the seam of a net stays on its side of it" {
  let w = round_wall()
  let work = Work::new(2.0e-5, 1)
  work.read(Shape::Rod(0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 4.0, 2.0).make(), 0)
  guard work.faces.iter().find_first(f => f.srf is Cylinder(_, ..)) is Some(f) else {
    fail("no wall")
  }
  let rec = { ..f.rec, domain: ((0.3, 4.3), (0.7, 2.7)), }
  let f = { ..f, rec, srf: Srf::Net(w), map: Direct(w), }
  // the ring between the bands, once round from a little beside the seam
  let ring = Conic({
    o: @values.vec3(0.0, 0.0, 2.0),
    x: @values.vec3(1.0, 0.0, 0.0),
    y: @values.vec3(0.0, 1.0, 0.0),
    a: 5.0,
    b: 5.0,
  })
  for off in [0.0, -1.0e-10, 1.0e-10, -8.0e-7, 8.0e-7, -4.0e-6, 4.0e-6] {
    let c = f.fitted(ring, off, TAU + off, { x: PI, y: 0.5, })
    for i in 0..<41 {
      let t = off + TAU * i.to_double() / 40.0
      let q = curve2_at(c, t)
      let want = 0.3 + 4.0 * (t / TAU)
      // (a quarter turn's parameter isn't its angle: they part by 0.02 at most)
      assert_true((q.x - want).abs() < 0.03, msg="\{off} \{t}: \{q.x} \{want}")
      // an end held to the seam is as far from the curve's as that lies beside it
      assert_true(
        w.jet(q.x, q.y).p.dist(ring.at(t)) < 5.0 * off.abs() + 1.0e-6,
        msg="\{off} \{t}",
      )
    }
  }
}

///|
test "a curve along the seam of a net stays on the side it is asked for" {
  let w = round_wall()
  let work = Work::new(2.0e-5, 1)
  work.read(Shape::Rod(0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 4.0, 2.0).make(), 0)
  guard work.faces.iter().find_first(f => f.srf is Cylinder(_, ..)) is Some(f) else {
    fail("no wall")
  }
  let rec = { ..f.rec, domain: ((0.3, 4.3), (0.7, 2.7)), }
  let f = { ..f, rec, srf: Srf::Net(w), map: Direct(w), }
  guard SplineCrv::new(w.vk, w.rows[0], false) is Some(c) else {
    fail("no seam")
  }
  for side in [(0.0, 0.3), (TAU, 4.3)] {
    for off in [0.0, -1.0e-12, 1.0e-12, -1.0e-7, 1.0e-7] {
      let c = f.fitted(Spline(c), 0.7, 2.7, { x: side.0 + off, y: 0.5, })
      for t in [0.7, 1.0, 1.7, 2.0, 2.7] {
        let q = curve2_at(c, t)
        assert_true(
          (q.x - side.1).abs() < 1.0e-9,
          msg="\{side.1} \{off}: \{q.x}",
        )
      }
    }
  }
}

///|
test "a net that leaves a plane along its tangent touches it on its rim only" {
  // rows by columns of heights over the plane
  let rim = [[0.0, 0.0, 1.6], [0.0, 0.0, 1.5], [0.0, 0.0, 1.4], [0.0, 0.0, 1.5]]
  assert_true(stands_on(rim, 2.0e-5))
  assert_true(stands_on(rim.map(r => r.rev()), 2.0e-5))
  assert_true(
    stands_on([[0.0, 0.0], [0.0, 0.0], [1.0, 1.2], [2.0, 2.1]], 2.0e-5),
  )
  // flat, below somewhere, on it in the middle, or on it along two sides
  assert_true(!stands_on([[0.0, 0.0], [0.0, 0.0]], 2.0e-5))
  assert_true(
    !stands_on([[0.0, 0.0, 1.0], [0.0, 0.0, -1.0], [0.0, 0.0, 1.0]], 2.0e-5),
  )
  assert_true(!stands_on([[1.0, 0.0, 0.0, 1.0], [1.0, 0.0, 0.0, 1.0]], 2.0e-5))
  assert_true(
    !stands_on([[0.0, 0.0, 0.0], [0.0, 1.0, 1.0], [0.0, 1.0, 1.0]], 2.0e-5),
  )
}

///|
test "where two bends of a pipe cross, on both of them" {
  let axis = (o : @values.Vec3, z : @values.Vec3) => {
    let x = unit_or_z(z.any_perp())
    ({ o, x, y: z.cross(x), z, } : Axis)
  }
  let up = @values.vec3(0.0, 0.0, 1.0)
  let a = Torus(axis(@values.vec3(0.0, 0.0, 0.0), up), big=30.0, r=10.0)
  let joint = @values.vec3(30.0, 0.0, 0.0)
  for
    b in [
      Torus(axis(@values.vec3(75.0, 0.0, 0.0), up), big=45.0, r=10.0),
      Torus(axis(@values.vec3(15.0, 0.0, 0.0), up), big=15.0, r=10.0),
      Torus(
        axis(@values.vec3(30.0, 0.0, 25.0), @values.vec3(1.0, 0.0, 0.0)),
        big=25.0,
        r=10.0,
      ),
      Cylinder(axis(joint, @values.vec3(0.0, 1.0, 0.0)), r=10.0),
    ] {
    guard elbows(a, b, 2.0e-5) is Some([s, touch]) else { fail("no crossing") }
    assert_true(touch.tangent && !s.tangent)
    for k in 0..<=1000 {
      let p = s.crv.at(s.t0 + (s.t1 - s.t0) * k.to_double() / 1000.0)
      assert_true(a.dist(p).abs() < 1.0e-6 && b.dist(p).abs() < 1.0e-6)
      let q = touch.crv.at(TAU * k.to_double() / 1000.0)
      assert_true(a.dist(q).abs() < 1.0e-12 && b.dist(q).abs() < 1.0e-12)
    }
  }
  // apart, of another radius, or touching again on the far side
  let far = Torus(axis(@values.vec3(75.1, 0.0, 0.0), up), big=45.0, r=10.0)
  let thin = Torus(axis(@values.vec3(75.0, 0.0, 0.0), up), big=45.0, r=9.0)
  let again = Torus(axis(@values.vec3(10.0, 0.0, 0.0), up), big=20.0, r=10.0)
  assert_true(elbows(a, again, 2.0e-5) is None)
  assert_true(elbows(a, far, 2.0e-5) is None && elbows(a, thin, 2.0e-5) is None)
}

///|
/// A skew patch of one cubic span each way, open on all sides.
fn skew_patch() -> Net raise {
  let k = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let rows = Array::makei(4, i => {
    Array::makei(4, j => {
      let (x, y) = (i.to_double(), j.to_double())
      (
        {
          x: x + 0.6 * y,
          y,
          z: 0.3 * x * y - 0.1 * x * x + 0.05 * y * y,
          w: 1.0,
        } : @geom.HPoint)
    })
  })
  guard Net::new(k, k, rows) is Some(w) else { fail("no net") }
  w
}

///|
test "the distance from a net grows along its gradient past an open side too" {
  let s = Net(skew_patch())
  for q in [(1.7, -0.5), (3.5, 1.0), (1.0, 3.4), (1.5, 1.5), (-0.3, 1.2)] {
    let p = @values.vec3(q.0 + 0.6 * q.1, q.1, 0.3 * q.0 * q.1)
    let h = 1.0e-5
    let slope = (e : @values.Vec3) => {
      (s.dist(along(p, h, e)) - s.dist(along(p, -h, e))) / (2.0 * h)
    }
    let g = unit_or_z(
      @values.vec3(
        slope(@values.vec3(1.0, 0.0, 0.0)),
        slope(@values.vec3(0.0, 1.0, 0.0)),
        slope(@values.vec3(0.0, 0.0, 1.0)),
      ),
    )
    // (the plain normal of the side's nearest point is off by 0.02 to 0.1)
    assert_true((g - s.grad(p)).len() < 3.0e-3)
  }
}

///|
test "a point far past an open side of a net isn't charted into it" {
  let w = skew_patch()
  let s = Net(w)
  let middle : @values.Vec2 = { x: 0.5 * w.turn.x, y: 0.5 * w.turn.y, }
  for k in 1..<60 {
    let y = 3.0 + 0.2 * k.to_double()
    let c = s.chart(@values.vec3(1.5 + 0.6 * y, y, 0.45 * y), middle)
    assert_true(c.y > w.rho.y * w.turn.y)
  }
}

///|
test "a polynomial that is flat along one side of the square" {
  let of = (c : Array[Double]) => ({ du: 2, dv: 2, c, } : Bern)
  let flat = of([0.0, 0.0, 1.0, 0.0, 0.0, 2.0, 0.0, 0.0, 1.5])
  assert_true(flat.rim(1.0e-9) == Some((true, false, 1)))
  assert_true(
    of([-1.0, 0.0, 0.0, -2.0, 0.0, 0.0, -1.0, 0.0, 0.0]).rim(1.0e-9) ==
    Some((true, true, -1)),
  )
  assert_true(
    of([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0]).rim(1.0e-9) ==
    Some((false, false, 1)),
  )
  // it only starts at 0 there, is 0 elsewhere too, or has both signs
  assert_true(
    of([0.0, 1.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0, 1.0]).rim(1.0e-9) is None,
  )
  assert_true(
    of([0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0]).rim(1.0e-9) is None,
  )
  assert_true(
    of([0.0, 0.0, 1.0, 0.0, 0.0, -1.0, 0.0, 0.0, 1.0]).rim(1.0e-9) is None,
  )
}

///|
test "a polynomial that is 0 along one side to the second order, and more so at its end" {
  let on = (row : Array[Double], far : Array[Double]) => {
    ({ du: 3, dv: 2, c: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, ..row, ..far], } : Bern).rim_to_an_end(
      1.0e-6,
    )
  }
  assert_true(on([1.0, 0.5, 1.0], [1.0, 1.0, 1.0]) == Some((false, false, 1)))
  // (as where a round's corner leaves a cylinder it runs on from)
  assert_true(on([0.0, 0.5, 1.0], [1.0, 1.0, 1.0]) == Some((false, false, 1)))
  assert_true(
    on([-1.0, -0.5, 0.0], [-1.0, -1.0, -1.0]) == Some((false, false, -1)),
  )
  // of both signs, 0 along a second side, or all but 0 there
  assert_true(on([0.0, -0.1, 1.0], [1.0, 1.0, 1.0]) is None)
  assert_true(on([0.0, 0.5, 1.0], [0.0, 1.0, 1.0]) is None)
  assert_true(on([1.0e-5, 0.5, 1.0], [1.0e-4, 1.0, 1.0]) is None)
  assert_true(on([0.0, 0.5, 1.0], [0.0, 0.0, 0.0]) is None)
}

///|
/// A thread's edge begins with a stretch as short as rounding, whose points are one to the last
/// bits: which way they lie apart is no direction to leave its end in (22 degrees off, once).
test "a stretch as short as rounding is left out of an edge" {
  let spot = (x : Double, y : Double) => hom(@values.vec3(x, y, 0.0))
  let (e, u) = (2.0e-16, 1.1e-16)
  let start = [spot(1.0, 0.0), spot(1.0 + u, 0.0), spot(1.0 + 2.0 * u, 0.0)]
  let rest = [spot(1.0, 1.0), spot(0.0, 1.0)]
  let there = [0.0, 0.0, 0.0, e, e, 1.0, 1.0, 1.0]
  let back = [
    0.0,
    0.0,
    0.0,
    1.0,
    1.0,
    1.0 + 2.0 * e,
    1.0 + 2.0 * e,
    1.0 + 2.0 * e,
  ]
  let ways = [
    (there, [..start, ..rest], 0.0, 1.0),
    (back, [..rest.rev(), ..start.rev()], 1.0 + 2.0 * e, -1.0),
  ]
  for way in ways {
    let (knots, ctrl, end, sign) = way
    guard SplineCrv::read(knots, ctrl, false) is Some(c) else {
      fail("no curve")
    }
    assert_eq(c.ctrl.length(), 3)
    let (p, d, _) = c.at(end)
    assert_true(p.dist(@values.vec3(1.0, 0.0, 0.0)) < 1.0e-15)
    // it leaves (or comes in) straight along y
    assert_true(d.x.abs() < 1.0e-12 && (d.y * sign - 2.0).abs() < 1.0e-12)
    assert_eq(c.domain(), (knots[0], knots[knots.length() - 1]))
  }
  // one that bends, however quickly, stays
  let quick = [spot(1.0, 0.0), spot(1.0, 0.1), spot(1.1, 0.1), ..rest]
  guard SplineCrv::read(there, quick, false) is Some(c) else {
    fail("no curve")
  }
  assert_eq(c.ctrl.length(), 5)
}

///|
test "a point beside an S-shaped edge is told by the curve, not by its chord" {
  // y = 3 t (1 - t) (1 - 2 t) at x = 3 t: its middle is on the chord
  let spot = (x : Double, y : Double) => {
    let h : @geom.HPoint = { x, y, z: 0.0, w: 1.0, }
    h
  }
  guard SplineCrv::new(
      [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
      [spot(0.0, 0.0), spot(1.0, 1.0), spot(2.0, -1.0), spot(3.0, 0.0)],
      false,
    )
    is Some(bent) else {
    fail("no curve")
  }
  let plane = Srf::Plane(
    o=@values.vec3(0.0, 0.0, 0.0),
    x=@values.vec3(1.0, 0.0, 0.0),
    y=@values.vec3(0.0, 1.0, 0.0),
    n=@values.vec3(0.0, 0.0, 1.0),
  )
  let straight = (ax : Double, ay : Double, bx : Double, by : Double) => {
    let a = @values.vec3(ax, ay, 0.0)
    let b = @values.vec3(bx, by, 0.0)
    seg(
      plane,
      Line(a, b - a),
      0.0,
      1.0,
      { x: ax, y: ay, },
      { x: bx, y: by, },
      0,
    )
  }
  let path = [
    seg(
      plane,
      Spline(bent),
      0.0,
      1.0,
      { x: 0.0, y: 0.0, },
      { x: 3.0, y: 0.0, },
      0,
    ),
    straight(3.0, 0.0, 3.0, -2.0),
    straight(3.0, -2.0, 0.0, -2.0),
    straight(0.0, -2.0, 0.0, 0.0),
  ]
  for i in 1..<40 {
    let t = i.to_double() / 40.0
    let y = 3.0 * t * (1.0 - t) * (1.0 - 2.0 * t)
    for off in [1.0e-6, 1.0e-3, 0.1] {
      assert_true(inside_path(plane, [path], { x: 3.0 * t, y: y - off, }))
      assert_false(inside_path(plane, [path], { x: 3.0 * t, y: y + off, }))
    }
  }
}
