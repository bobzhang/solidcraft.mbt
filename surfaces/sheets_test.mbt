// Patches, extruded sheets and thickened patches against numbers worked out by hand and those
// the released app (0.70.0) reports for the designs named (tests/fixtures/*.sc).

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn p3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn region(
  outer : @values.Loop2,
  holes : Array[@values.Loop2],
) -> @values.Region2 {
  { outer, holes, }
}

///|
fn rect(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> @values.Region2 {
  region(@values.Loop2::polygon([v(x0, y0), v(x1, y0), v(x1, y1), v(x0, y1)]), [])
}

///|
fn near(got : Double, want : Double) -> Bool {
  (got - want).abs() <= 1.0e-9 * (1.0 + want.abs())
}

///|
/// The app's tuple: volume (none for a sheet), area, the counts the user sees and the record's.
fn tuple(
  m : @surfaces.Made,
) -> (Double?, Double, Array[Int32], Array[Int32]) raise {
  let b = m.body
  b.validate_built()
  assert_eq(m.faces.length(), b.faces.length())
  let q = @tess.measure(b)
  let c = @counts.merged(b)
  (
    if b.regions.length() > 1 {
      Some(q.volume)
    } else {
      None
    },
    q.area,
    [c.faces, c.edges, c.vertices],
    [b.faces.length(), b.edges.length(), b.vertices.length()],
  )
}

///|
fn check(
  m : @surfaces.Made,
  volume : Double?,
  area : Double,
  seen : Array[Int32],
  raw : Array[Int32],
  slack~ : Double = 1.0e-9,
) -> Unit raise {
  let (v, a, s, r) = tuple(m)
  let close = (x : Double, y : Double) => (x - y).abs() <= slack * y.abs()
  let volume_ok = match (v, volume) {
    (Some(x), Some(y)) => close(x, y)
    (None, None) => true
    _ => false
  }
  if !(volume_ok && close(a, area) && s == seen && r == raw) {
    let v = match v {
      Some(x) => x.to_string()
      None => "none"
    }
    let list = (x : Array[Int32]) => x.map(n => n.to_string()).join(" ")
    fail("volume \{v} area \{a} seen \{list(s)} raw \{list(r)}")
  }
}

///|
fn refusal(f : () -> @surfaces.Made raise @surfaces.SurfacesError) -> String {
  try f() catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
fn half_disc(r : Double) -> @values.Region2 {
  region(
    {
      segs: [
        Arc(center=v(0.0, 0.0), radius=r, start=0.0, sweep=@values.TAU / 2.0),
        Line(a=v(-r, 0.0), b=v(r, 0.0)),
      ],
    },
    [],
  )
}

///|
test "a square patch is one face facing along the plane" {
  let m = @surfaces.patch(@values.plane_xy, rect(0.0, 0.0, 10.0, 20.0))
  check(m, None, 200.0, [1, 1, 1], [1, 4, 4])
  assert_eq(m.faces, [{ origins: [], change: Generated, }])
}

///|
test "patch-joint-0.69.0: a half disc, thickened by 2" {
  let p = @surfaces.patch(@values.plane_xy, half_disc(10.0))
  check(p, None, 157.07963267948966, [1, 1, 1], [1, 2, 2])
  let t = @surfaces.thicken(p.body, 2.0, false)
  check(t, Some(314.1592653589793), 416.99111843077515, [4, 6, 4], [4, 6, 4])
  assert_eq(t.faces, [
    { origins: [Edge(operand=0, edge=0)], change: Generated, },
    { origins: [Edge(operand=0, edge=1)], change: Generated, },
    { origins: [Offset(operand=0, face=0)], change: Generated, },
    { origins: [Face(operand=0, face=0)], change: Modified, },
  ])
}

///|
test "patch-two-loops-0.69.0: a plate with a round hole" {
  let hole = @values.Loop2::{
    segs: [
      Arc(center=v(20.0, 20.0), radius=5.0, start=0.0, sweep=3.141592653589793),
      Arc(
        center=v(20.0, 20.0),
        radius=5.0,
        start=3.141592653589793,
        sweep=3.141592653589793,
      ),
    ],
  }
  let plate = region(rect(0.0, 0.0, 40.0, 40.0).outer, [hole])
  let p = @surfaces.patch(@values.plane_xy, plate)
  check(p, None, 1521.46018366, [1, 2, 2], [1, 6, 6], slack=1.0e-9)
  let t = @surfaces.thicken(p.body, 2.0, false)
  // 2 A + 2 (4 * 40 + 10 pi)
  let area = 2.0 * (1600.0 - 25.0 * 3.141592653589793) +
    2.0 * (160.0 + 10.0 * 3.141592653589793)
  let (v, a, _, raw) = tuple(t)
  assert_true(near(v.unwrap(), 2.0 * (1600.0 - 25.0 * 3.141592653589793)))
  assert_true(near(a, area))
  assert_eq(raw, [8, 18, 12])
}

///|
test "thicken-new-moved-part-0.63.0, either way and symmetric" {
  let p = @surfaces.patch(@values.plane_xy, rect(0.0, 0.0, 10.0, 10.0))
  for t in [2.0, -2.0] {
    for symmetric in [false, true] {
      let m = @surfaces.thicken(p.body, t, symmetric)
      check(m, Some(200.0), 280.0, [6, 12, 8], [6, 12, 8])
      let q = @tess.measure(m.body)
      let want = if symmetric { -1.0 } else { fmin(t, 0.0) }
      assert_true(near(q.min.z, want) && near(q.max.z, want + 2.0))
    }
  }
}

///|
fn fmin(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
test "sheets of lines, arcs and whole circles" {
  let up = @values.plane_xy
  // two walls of 10 and 5 by 4
  let l = @surfaces.extrude_sheet(
    up,
    [
      [
        Line(a=v(0.0, 0.0), b=v(10.0, 0.0)),
        Line(a=v(10.0, 0.0), b=v(10.0, 5.0)),
      ],
    ],
    0.0,
    4.0,
  )
  check(l, None, 60.0, [2, 3, 2], [2, 7, 6])
  assert_eq(l.faces.map(f => f.origins), [
    [Profile(segment=0)],
    [Profile(segment=1)],
  ])
  // the same downwards is the same sheet, moved
  let d = @surfaces.extrude_sheet(
    up,
    [[Line(a=v(0.0, 0.0), b=v(10.0, 0.0))]],
    0.0,
    -4.0,
  )
  check(d, None, 40.0, [1, 1, 1], [1, 4, 4])
  assert_true(near(@tess.measure(d.body).min.z, -4.0))
  // two lines straight on from one another stay two walls
  let s = @surfaces.extrude_sheet(
    up,
    [[Line(a=v(0.0, 0.0), b=v(3.0, 0.0)), Line(a=v(3.0, 0.0), b=v(10.0, 0.0))]],
    0.0,
    4.0,
  )
  let (_, a, _, raw) = tuple(s)
  assert_true(near(a, 40.0))
  assert_eq(raw, [2, 7, 6])
  // surface-extend-grown-0.62.0 before it grows: half a cylinder
  let h = @surfaces.extrude_sheet(
    up,
    [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=3.141592653589793)]],
    0.0,
    20.0,
  )
  check(h, None, 628.3185307179587, [1, 1, 1], [1, 4, 4])
  // large-patch-trimmed-0.64.0's tool: a whole circle, one wall with a seam, either way round
  for sweep in [@values.TAU, -@values.TAU] {
    let c = @surfaces.extrude_sheet(
      up,
      [[Arc(center=v(1.0e4, 1.0e4), radius=1.0e4, start=0.0, sweep~)]],
      0.0,
      4.0e4,
    )
    let (_, a, _, raw) = tuple(c)
    assert_true(near(a, 2513274122.8718348))
    assert_eq(raw, [1, 3, 2])
  }
  // a profile's boundary: four walls round, no caps
  let q = @surfaces.extrude_sheet(
    up,
    [rect(0.0, 0.0, 10.0, 5.0).outer.segs],
    1.0,
    3.0,
  )
  let (vol, a, _, raw) = tuple(q)
  assert_true(vol is None && near(a, 60.0))
  assert_eq(raw, [4, 12, 8])
}

///|
test "a spline's spans make one wall when they are one curve" {
  let a : @values.Seg2 = Cubic(
    p0=v(0.0, 0.0),
    p1=v(1.0, 2.0),
    p2=v(3.0, 2.0),
    p3=v(4.0, 0.0),
  )
  let b : @values.Seg2 = Cubic(
    p0=v(4.0, 0.0),
    p1=v(5.0, -2.0),
    p2=v(7.0, -2.0),
    p3=v(8.0, 0.0),
  )
  let apart = @surfaces.extrude_sheet(@values.plane_xy, [[a, b]], 0.0, 5.0)
  let one = @surfaces.extrude_sheet(@values.plane_xy, [[a, b]], 0.0, 5.0, one_curve=(
    _,
    _,
  ) => true)
  let (_, area, _, raw) = tuple(apart)
  let (_, area1, _, raw1) = tuple(one)
  assert_eq(raw, [2, 7, 6])
  assert_eq(raw1, [1, 4, 4])
  assert_true(near(area, area1))
  assert_eq(one.faces, [
    { origins: [Profile(segment=0), Profile(segment=1)], change: Generated, },
  ])
}

///|
test "what is refused, in the original's words" {
  let xy = @values.plane_xy
  let line : Array[Array[@values.Seg2]] = [[Line(a=v(0.0, 0.0), b=v(1.0, 0.0))]]
  assert_eq(
    refusal(() => @surfaces.extrude_sheet(xy, line, 1.0, 1.0)),
    "extrude distance is zero",
  )
  assert_eq(
    refusal(() => @surfaces.extrude_sheet(xy, [], 0.0, 1.0)),
    "pick the curves or profiles to extrude",
  )
  assert_eq(
    refusal(() => {
      @surfaces.extrude_sheet(
        xy,
        [
          [
            Line(a=v(0.0, 0.0), b=v(1.0, 0.0)),
            Line(a=v(1.1, 0.0), b=v(2.0, 0.0)),
          ],
        ],
        0.0,
        1.0,
      )
    }),
    "a curve chain has a gap: its curves must run end to end",
  )
  assert_eq(
    refusal(() => {
      @surfaces.patch({ ..xy, x: p3(2.0, 0.0, 0.0), }, rect(0.0, 0.0, 1.0, 1.0))
    }),
    "patch frame is not finite and orthonormal",
  )
  let p = @surfaces.patch(xy, rect(0.0, 0.0, 1.0, 1.0)).body
  assert_eq(
    refusal(() => @surfaces.thicken(p, 0.0, false)),
    "thickness must be non-zero",
  )
  assert_eq(
    refusal(() => @surfaces.thicken(p, 1.0e7, false)),
    "thicken: the thickness must be at most 1000000 mm either way",
  )
}
