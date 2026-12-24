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
