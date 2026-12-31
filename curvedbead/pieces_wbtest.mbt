// The unit tests of `crates/weld-curved/src/surf.rs`, `fit.rs`, `shell.rs` and `section.rs`.

///|
let x_way : Vec3 = vec3(1.0, 0.0, 0.0)

///|
let y_way : Vec3 = vec3(0.0, 1.0, 0.0)

///|
let z_way : Vec3 = vec3(0.0, 0.0, 1.0)

///|
fn round_surf(
  radius : Double,
  origin~ : Vec3 = vec3_zero,
  out~ : Double = 1.0,
) -> Surf {
  Cylinder(origin~, axis=z_way, radius~, out~)
}

///|
fn near(a : Vec3, b : Vec3, by : Double) -> Bool {
  (a - b).len() < by
}

///|
fn turned(radius : Double, angle : Double, z : Double) -> Vec3 {
  let (s, c) = @det.sin_cos(angle)
  vec3(radius * c, radius * s, z)
}

///|
test "a plane cut is the line square to the section" {
  let surf = Surf::Plane(point=vec3_zero, normal=z_way)
  let p = vec3(1.0, 2.0, 0.0)
  let cut = surf.cut(p, p, x_way, y_way).unwrap()
  let s = cut.chord(p, 4.0, @double.infinity).unwrap()
  assert_true(near(cut.at(s), vec3(1.0, 6.0, 0.0), 1.0e-12))
  assert_true(cut.chord(p, 4.0, 3.0) is None)
}

///|
test "a cylinder cut stays on the cylinder and in the plane" {
  let surf = round_surf(19.0, origin=vec3(3.0, -2.0, 1.0))
  let start = vec3(22.0, -2.0, 5.0)
  let t = vec3(0.0, 0.5, 0.75.sqrt())
  let cut = surf.cut(start, start, t, y_way).unwrap()
  assert_true(near(cut.at(0.0), start, 1.0e-9))
  for k in 0..<=20 {
    let s = 0.05 * k.to_double()
    let p = cut.at(s)
    assert_true(surf.off(p).abs() < 1.0e-9 && (p - start).dot(t).abs() < 1.0e-9)
    let rate = (cut.at(s + 1.0e-6) - cut.at(s - 1.0e-6)).scale(0.5e6)
    assert_true(near(rate, cut.rate(s), 1.0e-6))
  }
  assert_true(cut.rate(0.0).dot(y_way) > 0.0)
  let s = cut.chord(start, 4.24, @double.infinity).unwrap()
  assert_true(((cut.at(s) - start).len() - 4.24).abs() < 1.0e-9)
  assert_true((cut.travel_to(cut.at(s)).unwrap() - s).abs() < 1.0e-9)
  // the other way round, the travel still counts up from the start
  let back = surf.cut(start, start, t, -y_way).unwrap()
  assert_true(
    back.at(0.1).y < start.y && back.travel_to(back.at(0.1)).unwrap() > 0.0,
  )
}

///|
test "a section along the axis cuts a ruling" {
  let surf = round_surf(6.0)
  let start = vec3(6.0, 0.0, 2.0)
  let cut = surf.cut(start, start, y_way, -z_way).unwrap()
  assert_true(cut is Straight(..))
  assert_true(near(cut.at(3.0), vec3(6.0, 0.0, -1.0), 1.0e-12))
  assert_true(surf.normal(start) == Some(x_way))
  let bore = round_surf(6.0, out=-1.0)
  assert_true(near(bore.normal(start).unwrap(), -x_way, 1.0e-15))
  let in_ = vec3(5.0, 0.0, 0.0)
  assert_true(bore.off(in_) > 0.0 && surf.off(in_) < 0.0)
  assert_true(
    near(surf.onto(vec3(9.0, 0.0, 4.0)), vec3(6.0, 0.0, 4.0), 1.0e-12),
  )
}

///|
test "a chain round a cylinder stays on it" {
  let surf = round_surf(19.0)
  let h = PI / 48.0
  let points = Array::makei(25, i => turned(19.0, h * i.to_double(), 0.0))
  let rates = points.map(p => vec3(-p.y, p.x, 0.0))
  let edge = chain(points, rates, h).unwrap()
  guard edge is Chain(ctrl) else { fail("no chain") }
  assert_eq(ctrl.length(), 73)
  let off = off_surface(edge, surf)
  assert_true(off > 1.0e-8 && off < 1.0e-6)
  assert_true(edge.ends() == (points[0], points[24]))
}

///|
test "a fair chain holds a circle in a sixth of the pieces" {
  let surf = round_surf(19.0)
  let points = Array::makei(5, i => turned(19.0, PI / 8.0 * i.to_double(), 0.0))
  let rates = Array::makei(5, i => {
    turned(1.0, PI / 8.0 * i.to_double() + PI / 2.0, 0.0).scale(
      0.3 + i.to_double(),
    )
  })
  let edge = fair(points, rates, true).unwrap()
  let off = off_surface(edge, surf)
  assert_true(off > 1.0e-8 && off < 2.0e-6)
  assert_true(edge.ends() == (points[0], points[4]))
  // evenly spaced round a circle, one arm to a point is each piece's own arm
  guard edge is Chain(one) && fair(points, rates, false) is Some(Chain(own)) else {
    fail("no chain")
  }
  assert_eq(one.length(), own.length())
  for i, p in one {
    assert_true(near(p, own[i], 1.0e-12))
  }
  rates[0] = vec3_zero
  let loose = off_surface(fair(points, rates, true).unwrap(), surf)
  assert_true(loose > off && loose < 0.5)
  // two sections at one point make a piece of no length, not a fault
  guard fair([points[0], points[0], points[1]], rates[:3].to_owned(), true)
    is Some(Chain(ctrl)) else {
    fail("no chain")
  }
  assert_true(
    ctrl.length() == 7 && ctrl[1] == points[0] && ctrl[3] == points[0],
  )
  // unevenly spaced, a smooth chain leaves each point as fast as it reaches it; each piece's own
  // arms do not
  let at : Array[Double] = [0.0, 0.1, 0.4, 0.5]
  let uneven = at.map(a => turned(19.0, a, 0.0))
  let turning = at.map(a => turned(1.0, a + PI / 2.0, 0.0))
  let jump = (smooth : Bool) => {
    guard fair(uneven, turning, smooth) is Some(Chain(ctrl)) else {
      return @double.infinity
    }
    ((ctrl[3] - ctrl[2]).len() - (ctrl[4] - ctrl[3]).len()).abs()
  }
  assert_true(jump(true) < 1.0e-12 && jump(false) > 0.5)
}

///|
test "a leg edge takes the form of its section" {
  let surf = round_surf(19.0)
  let from = vec3(19.0, 0.0, 3.0)
  let lean = vec3(0.0, 0.6, 0.8)
  let to = surf.cut(from, from, lean, y_way).unwrap().at(0.3)
  let edge = leg_edge(surf, from, lean, from, to, 1.0e-7).unwrap()
  guard edge is Chain(ctrl) else { fail("no chain") }
  assert_true(off_surface(edge, surf) <= 1.0e-7)
  assert_true(ctrl.all(p => (p - from).dot(lean).abs() < 1.0e-9))
  assert_true(edge.ends() == (from, to))
  let level = turned(19.0, 0.2, 3.0)
  assert_true(
    leg_edge(surf, from, z_way, from, level, 1.0e-7) is Some(Arc(_, _, _)),
  )
  let up = vec3(19.0, 0.0, 7.0)
  assert_true(leg_edge(surf, from, y_way, from, up, 1.0e-7) is Some(Line(_, _)))
}

///|
test "a loop is turned to run counter-clockwise about the way out" {
  let p = (x : Double, y : Double) => vec3(x, y, 0.0)
  let square : Array[EdgeSpec] = [
    Line(p(0.0, 0.0), p(1.0, 0.0)),
    Line(p(1.0, 0.0), p(1.0, 1.0)),
    Line(p(1.0, 1.0), p(0.0, 1.0)),
    Line(p(0.0, 1.0), p(0.0, 0.0)),
  ]
  let ends = (edges : Array[EdgeSpec]) => edges.map(e => e.ends())
  assert_true(ends(orient(square, z_way).unwrap()) == ends(square))
  let turned = ends(orient(square, -z_way).unwrap())
  assert_true(turned[0] == (p(0.0, 0.0), p(0.0, 1.0)))
  assert_true(turned[3] == (p(1.0, 0.0), p(0.0, 0.0)))
  assert_true(
    orient(
      [Line(p(0.0, 0.0), p(1.0, 0.0)), Line(p(1.0, 0.0), p(0.0, 0.0))],
      z_way,
    )
    is None,
  )
}

///|
test "a face on a cylinder looks into its part" {
  let at = (angle : Double, z : Double) => turned(19.0, angle, z)
  let edges : Array[EdgeSpec] = [
    Arc(at(0.2, 0.0), at(0.6, 0.0), at(0.4, 0.0)),
    Line(at(0.6, 0.0), at(0.6, 4.0)),
    Arc(at(0.6, 4.0), at(0.2, 4.0), at(0.4, 4.0)),
    Line(at(0.2, 4.0), at(0.2, 0.0)),
  ]
  let face = stock_face(
    round_surf(19.0),
    edges,
    at(0.4, 2.0) + at(0.4, 0.0).scale(0.01),
  ).unwrap()
  assert_true(near(face.probe, at(0.4, 2.0), 1.0e-9))
  assert_true(near(face.outward, -at(0.4, 0.0).scale(1.0 / 19.0), 1.0e-9))
  // given counter-clockwise seen from outside the post, the loop is turned round
  assert_true(face.edges[0].ends() == (at(0.2, 0.0), at(0.2, 4.0)))
  assert_true(face.edges[1].ends() == (at(0.2, 4.0), at(0.6, 4.0)))
  guard face.surface is Round(start~, sweep~, ..) else { fail("no cylinder") }
  assert_true(near(start.scale(19.0), at(0.2 - MARGIN, 0.0), 1.0e-9))
  assert_true((sweep - (0.4 + 2.0 * MARGIN)).abs() < 1.0e-9)
}

///|
test "a concave face dips towards the root by its depth" {
  let (w, s) = (vec3(4.0, 0.0, 0.0), vec3(0.0, 4.0, 0.0))
  let m = vec3(1.0, 1.0, 0.0).scale(1.0 / 2.0.sqrt())
  let middle = vec3(2.0, 2.0, 0.0)
  let flat = profile(w, s, m, 0.0, 4)
  assert_true(flat.length() == 5 && flat[0] == w && flat[4] == s)
  assert_true(near(flat[2], middle, 1.0e-12))
  for sag in ([-0.5, 0.5] : Array[Double]) {
    let p = profile(w, s, m, sag, 8)
    assert_true(p.length() == 9 && p[0] == w && p[8] == s)
    // the middle stands the sag off the chord, and every point is on one circle
    assert_true(((p[4] - middle).dot(m) - sag).abs() < 1.0e-12)
    let rho = (8.0 + sag * sag) / (2.0 * sag.abs())
    let sign = if sag < 0.0 { -1.0 } else { 1.0 }
    let centre = middle + m.scale(sag - sign * rho)
    assert_true(p.all(q => ((q - centre).len() - rho).abs() < 1.0e-9))
  }
}

///|
test "a face stands prouder evenly along the root" {
  let need = Array::makei(40, i => {
    if i < 12 {
      0.0
    } else {
      (0.1 * (i - 12).to_double()).min(0.6)
    }
  })
  let made = evened(need)
  assert_true(made[0] == 0.0 && made[39] == 0.6)
  let at = (x : Double) => {
    let i = x.to_int()
    need[i] + (need[(i + 1).min(39)] - need[i]) * (x - i.to_double())
  }
  let steps = []
  for k in 0..<390 {
    let x = k.to_double() * 0.1
    // a hair under beside the pinned end: such a section is raised to what it needs
    assert_true(through(made, x) >= at(x) - 2.0e-3)
    steps.push(through(made, x + 0.1) - through(made, x))
  }
  // a kink turns the rate by 0.01 a step at once
  for i in 1..<steps.length() {
    assert_true((steps[i] - steps[i - 1]).abs() < 0.001)
  }
}

///|
test "a face turns the same in any number of strips" {
  let (w, s) = (vec3(-3.0, 0.0, 0.0), vec3(3.0, 0.0, 0.0))
  let whole = 4.0 * @det.atan(0.4 / 3.0)
  for strips in [2, 6, 16] {
    let got = turn_of(profile(w, s, y_way, 0.4, strips))
    assert_true((got - whole).abs() < 1.0e-9)
  }
  assert_eq(turn_of(profile(w, s, y_way, 0.4, 1)), 0.0)
  assert_true(turn_of(profile(w, s, y_way, 0.0, 16)) < 1.0e-7)
  assert_eq(strips_for(whole), 7)
}

///|
test "the way out keeps a proud face in the section's plane" {
  let m = way_out(vec3(0.3, 1.8, 8.8e-6), z_way, x_way).unwrap()
  assert_true(near(m, y_way, 1.0e-15))
  let face = profile(vec3(-5.5, 0.0, 0.0), vec3(5.5, 0.0, 0.0), m, 1.2, 12)
  assert_true(face.all(p => p.z.abs() < 1.0e-15))
  // normals that add up along the line between the toes give no way out
  assert_true(way_out(x_way, z_way, x_way) is None)
}

///|
test "a bead narrows to flush and to its shaped ends" {
  let deg = (d : Double) => d * PI / 180.0
  assert_eq(open_share(deg(90.0)), 1.0)
  assert_true((open_share(deg(135.0)) - 1.0).abs() < 1.0e-12)
  assert_true(open_share(deg(136.0)) > 0.999)
  assert_true(open_share(deg(179.0)) < 0.04 && open_share(deg(180.0)) < 1.0e-12)
  for end in ([Taper, Round] : Array[End]) {
    assert_true((end_share(end, 0.0, 0.07) - 0.07).abs() < 1.0e-12)
    assert_true((end_share(end, 1.0, 0.07) - 1.0).abs() < 1.0e-12)
  }
  assert_true((end_share(Taper, 0.5, 0.0) - 0.5.sqrt()).abs() < 1.0e-12)
  assert_true((end_share(Round, 0.5, 0.0) - 0.75.sqrt()).abs() < 1.0e-12)
  assert_eq(end_share(Square, 0.0, 0.07), 1.0)
}

///|
test "the root is moved onto both faces" {
  let plane = Surf::Plane(point=vec3_zero, normal=z_way)
  let r = meet(round_surf(19.0), plane, vec3(19.000_01, 0.0, -0.000_02), y_way).unwrap()
  assert_true(near(r, vec3(19.0, 0.0, 0.0), 1.0e-12))
}
