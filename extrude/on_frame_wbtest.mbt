///|
fn rect(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Loop2 {
  let p : Array[Vec2] = [
    { x: x0, y: y0, },
    { x: x1, y: y0, },
    { x: x1, y: y1, },
    { x: x0, y: y1, },
  ]
  { segs: Array::makei(4, i => Line(a=p[i], b=p[(i + 1) % 4])), }
}

///|
fn drilled(sweep : Double) -> Region2 {
  let center : Vec2 = { x: 15.0, y: 12.0, }
  {
    outer: rect(0.0, 0.0, 40.0, 30.0),
    holes: [{ segs: [Arc(center~, radius=5.0, start=0.0, sweep~)], }],
  }
}

///|
test "in place on XY a prism is the body a drawn one is" {
  let r = drilled(-2.0 * PI)
  for levels in [(0.0, 10.0), (-3.0, 10.0), (-10.0, 3.0)] {
    let a = extrude_on_frame(@values.plane_xy, r, levels.0, levels.1)
    a.brep.validate()
    assert_true(a == extrude_region(@values.plane_xy, r, levels.0, levels.1))
  }
}

///|
test "the nearer cap is placed by its own level" {
  let r = drilled(-2.0 * PI)
  let level = (body : Extruded, origin : FaceOrigin) => {
    let at = body.origins.search(origin)
    if at is Some(i) && body.brep.faces[i].surface is Plane(origin~, ..) {
      origin.z
    } else {
      0.0
    }
  }
  let near = extrude_on_frame(@values.plane_xy, r, -1000.0, -0.1)
  near.brep.validate()
  assert_true((level(near, EndCap) + 0.1).abs() < 1.0e-16)
  assert_eq(level(near, StartCap), -1000.0)
  let far = extrude_region(@values.plane_xy, r, -1000.0, -0.1)
  assert_true((level(far, EndCap) + 0.1).abs() > 1.0e-14)
}

///|
test "each piece of a spline has its own wall in place" {
  let v = (x, y) => ({ x, y, } : Vec2)
  let outer : Loop2 = {
    segs: [
      Line(a=v(0.0, 0.0), b=v(40.0, 0.0)),
      Cubic(
        p0=v(40.0, 0.0),
        p1=v(30.0, 12.0),
        p2=v(26.0, 1.5),
        p3=v(21.0, 2.25),
      ),
      Cubic(p0=v(21.0, 2.25), p1=v(16.0, 3.0), p2=v(10.0, 15.0), p3=v(0.0, 0.0)),
    ],
  }
  let xz : Plane = { origin: @values.vec3_zero, x: axis_x, y: axis_z, }
  let body = extrude_on_frame(xz, { outer, holes: [], }, 0.0, 10.0)
  body.brep.validate()
  assert_eq(body.brep.faces.length(), 5)
}

///|
fn on_frame_refusal(r : Region2, lo : Double, hi : Double) -> String {
  try extrude_on_frame(@values.plane_xy, r, lo, hi) catch {
    Invalid(s) | Failed(s) => s
  } noraise {
    _ => "none"
  }
}

///|
test "refusals in place" {
  let r = drilled(-2.0 * PI)
  let levels = "levels not finite and increasing"
  assert_eq(on_frame_refusal(r, 1.0, 1.0), levels)
  assert_eq(on_frame_refusal(r, 0.0, @double.infinity), levels)
  assert_true(
    on_frame_refusal(drilled(-6.29), 0.0, 1.0).contains("past a whole"),
  )
  assert_true(on_frame_refusal(drilled(1.0e-9), 0.0, 1.0).contains("too short"))
  assert_true(
    on_frame_refusal(drilled(6.2831), 0.0, 1.0).contains("ending short"),
  )
}
