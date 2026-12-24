///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  { x, y, }
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
}

///|
fn points(list : Array[(Double, Double)]) -> Array[@values.Vec2] {
  list.map(p => v2(p.0, p.1))
}

///|
/// `n` points round a circle, counter-clockwise or clockwise.
fn circle_points(
  c : (Double, Double),
  r : Double,
  n : Int32,
  ccw : Bool,
) -> Array[@values.Vec2] {
  Array::makei(n, k => {
    let a = TAU * k.to_double() / n.to_double() * (if ccw { 1.0 } else { -1.0 })
    v2(c.0 + r * @det.cos(a), c.1 + r * @det.sin(a))
  })
}

///|
/// The area of a polygon of `n` points on a circle of radius 1.
fn round_area(n : Int32) -> Double {
  0.5 * n.to_double() * @det.sin(TAU / n.to_double())
}

///|
/// The area of a polygon, positive when it runs counter-clockwise.
fn polygon_area(b : Array[@values.Vec2]) -> Double {
  signed_area(Array::makei(b.length(), i => i), b)
}

///|
/// The area the triangles cover, by their windings.
fn covered(uv : Array[@values.Vec2], tris : Array[Triangle]) -> Double {
  tris.fold(init=0.0, (sum, t) => sum + 0.5 * twice_area(uv, t))
}

///|
/// Every boundary segment is the side of exactly one triangle, every inner side of two, and
/// the triangles, counter-clockwise, cover the region's area.
fn check_cover(
  boundary : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  area : Double,
  out : Layout,
  forwards~ : Bool = true,
) -> Unit raise {
  let all = boundary + out.0
  let sides : Map[(Int32, Int32), Unit] = Map([])
  for t in out.1 {
    assert_true(twice_area(all, t) > 0.0)
    for s in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      assert_false(sides.contains(s))
      sides[s] = ()
    }
  }
  for s in loop_sides(loops) {
    let s = if forwards { s } else { (s.1, s.0) }
    assert_true(sides.contains(s))
    assert_false(sides.contains((s.1, s.0)))
    sides.remove(s)
  }
  for s, _ in sides {
    assert_true(sides.contains((s.1, s.0)))
  }
  assert_true((covered(all, out.1) - area).abs() < 1.0e-9 * area.fmax(1.0))
}

///|
/// The body a test's packed record holds.
fn record(packed : String) -> @brep.Brep raise {
  let bytes = @zip.inflate(@base64.decode(packed)[:], 100000000)
  @brep.Brep::parse(@utf8.decode(bytes))
}

///|
/// The spec of a chord in millimetres, with a facet angle or without.
fn chord_of(chord : Double, angle? : Double) -> Spec {
  Tolerance({ chord, angle, })
}

///|
/// The plane z = 0 on its own coordinates.
fn flat_plane() -> EvalSurface {
  Plane(v3(0.0, 0.0, 0.0), v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0))
}

///|
/// A line's turn about z: from `a` at u = 0 to `b` at u = 1.
fn turned_line(a : @values.Vec3, b : @values.Vec3) -> EvalSurface {
  Revolved(
    a~,
    b~,
    top=0.0,
    bottom=-1.0,
    origin=v3(0.0, 0.0, 0.0),
    axis=v3(0.0, 0.0, 1.0),
  )
}

///|
/// The cylinder of radius 3 the original's tests divide: `height` along u, its turn along v.
fn round_wall(height : Double) -> EvalSurface {
  turned_line(v3(3.0, 0.0, 0.0), v3(3.0, 0.0, height))
}

///|
/// A tensor spline from its net in the evaluator's order (u first).
fn net(
  knots : (Array[Double], Array[Double]),
  nu : Int32,
  ctrl : Array[(Double, Double, Double, Double)],
) -> EvalSurface {
  let nv = ctrl.length() / nu
  let rows = Array::makei(nu, i => {
    Array::makei(nv, j => {
      let (x, y, z, w) = ctrl[j * nu + i]
      @geom.HPoint::{ x, y, z, w, }
    })
  })
  Nurbs(NurbsForm::of(knots.0, knots.1, rows).unwrap())
}

///|
fn at(s : EvalSurface, uv : @values.Vec2) -> @values.Vec3 {
  s.point(uv).unwrap()
}

///|
/// The rules of a chord alone.
fn chord_alone(tol : Double) -> Rules {
  { tol, max_len: inf, turn: None, }
}

///|
/// A face of one loop of `uv` on `s`, planned.
fn plan_loop(
  s : EvalSurface,
  uv : Array[@values.Vec2],
  rules : Rules,
  may_split~ : Bool = true,
) -> Planned raise TessError {
  let boundary : Boundary = {
    loops: [{ uv, pts: uv.map(q => s.point(q).unwrap_or(@values.vec3_zero)), }],
    segments: [],
    reach: 0.0,
  }
  plan_face(
    "face 7 (spline)",
    s,
    boundary,
    rules,
    face_size(s, rules),
    may_split,
  )
}

///|
/// The farthest any triangle of a plan is from its surface, along the surface's normal, at its
/// middle and at the middles of its sides inside the face (the original's `sag::worst`).
fn worst_sag(s : EvalSurface, plan : FacePlan) -> Double {
  let sides = sides_of(plan.triangles)
  let mut worst = 0.0
  for t in plan.triangles {
    let (a, b, c) = t
    worst = worst.fmax(
      off_surface(
        s,
        (plan.uv[a] + plan.uv[b] + plan.uv[c]).scale(1.0 / 3.0),
        (plan.pos[a] + plan.pos[b] + plan.pos[c]).scale(1.0 / 3.0),
      ),
    )
    for side in [(a, b), (b, c), (c, a)] {
      if is_inner(sides, side_key(side.0, side.1)) {
        worst = worst.fmax(
          off_surface(
            s,
            (plan.uv[side.0] + plan.uv[side.1]).scale(0.5),
            (plan.pos[side.0] + plan.pos[side.1]).scale(0.5),
          ),
        )
      }
    }
  }
  worst
}
