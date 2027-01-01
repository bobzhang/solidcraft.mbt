// The sheet metal of the app's saved designs, against the numbers the released app (0.70.0)
// reports for them, and plates and bends worked out by hand.

///|
const RIGHT : Double = 1.5707963267948966

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn p3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn rect(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> @values.Region2 {
  {
    outer: @values.Loop2::polygon([v(x0, y0), v(x1, y0), v(x1, y1), v(x0, y1)]),
    holes: [],
  }
}

///|
let lines : Array[String] = ["l1", "l2", "l3", "l4"]

///|
fn rule(
  t : Double,
  r : Double,
  k~ : Double = 0.44,
  gap? : Double,
) -> @sheetmetal.Rule {
  let rule = @sheetmetal.Rule::of_thickness(t)
  { ..rule, bend_radius: r, k_factor: k, gap: gap.unwrap_or(rule.gap), }
}

///|
fn edge(x : Double, y : Double, z : Double) -> @sheetmetal.FlangeEdge {
  @sheetmetal.FlangeEdge::at(p3(x, y, z))
}

///|
fn check(
  m : @sheetmetal.Made,
  volume : Double,
  area : Double,
  seen : Array[Int32],
  raw : Array[Int32],
  slack~ : Double = 1.0e-9,
) -> Unit raise {
  let b = m.body
  b.validate_built()
  assert_eq(m.faces.length(), b.faces.length())
  assert_eq(m.names.length(), b.faces.length())
  let q = @tess.measure(b)
  let c = @counts.merged(b)
  let s = [c.faces, c.edges, c.vertices]
  let r = [b.faces.length(), b.edges.length(), b.vertices.length()]
  let close = (x : Double, y : Double) => (x - y).abs() <= slack * y.abs()
  if !(close(q.volume, volume) &&
    close(q.area, area) &&
    s == seen &&
    (raw.is_empty() || r == raw)) {
    let list = (x : Array[Int32]) => x.map(n => n.to_string()).join(" ")
    fail("volume \{q.volume} area \{q.area} seen \{list(s)} raw \{list(r)}")
  }
}

///|
fn first(a : String, b : String) -> Bool {
  for i in 0..<a.length() {
    match (a.get(i), b.get(i)) {
      (Some(x), Some(y)) if x != y => return x < y
      (_, None) => return false
      _ => ()
    }
  }
  true
}

///|
/// The names of the faces that meet nearest a point, as the app names an edge.
fn edge_at(m : @sheetmetal.Made, p : @values.Vec3) -> String raise {
  let b = m.body
  let mut best = 1.0e300
  let mut name = "none"
  for e in b.edges {
    guard e.curve is Line(start~, end~) else { continue }
    let dot = (a : @values.Vec3, b : @values.Vec3) => {
      a.x * b.x + a.y * b.y + a.z * b.z
    }
    let d = end - start
    let t = dot(p - start, d) / dot(d, d)
    let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
    let q = p - (start + p3(d.x * t, d.y * t, d.z * t))
    if dot(q, q) < best {
      best = dot(q, q)
      let sides = e.uses.map(u => m.names[u.face].unwrap_or("?"))
      let (a, b) = (sides[0], sides[1])
      name = if first(a, b) { "\{a}|\{b}" } else { "\{b}|\{a}" }
    }
  }
  if best > 1.0e-12 {
    fail("no edge there")
  }
  name
}

///|
fn refusal(f : () -> @sheetmetal.Made raise @sheetmetal.SheetError) -> String {
  try f() catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
fn plate(
  r : @sheetmetal.Rule,
  region : @values.Region2,
  flip~ : Bool = false,
) -> @sheetmetal.Made raise @sheetmetal.SheetError {
  @sheetmetal.base(r, @values.plane_xy, region, flip~, feature="F2", keys=[
    lines,
  ])
}

///|
test "a narrow plate, and the flange it has no room for" {
  let r = rule(2.0, 3.0, k=0.5)
  let m = plate(r, rect(0.0, 0.0, 100.0, 4.0))
  check(m, 800.0, 1216.0, [6, 12, 8], [6, 12, 8])
  assert_eq(
    refusal(() => {
      m.sheet.flange([edge(50.0, 4.0, 2.0)], height=20.0, feature="F3")
    }),
    "the sheet must reach at least 5.000 mm in from the edge for this bend to start on it: it reaches 4.000 mm",
  )
}

///|
test "one flange, by hand" {
  // T 2.5, R 2.5 on an 80 x 50 plate, 15 high inside: flat 45, bend, wall 10
  let m = plate(rule(2.5, 2.5), rect(0.0, 0.0, 80.0, 50.0))
  let f = m.sheet.flange([edge(40.0, 0.0, 2.5)], height=15.0, feature="F3")
  let pi = 3.141592653589793
  let profile = 45.0 * 2.5 + pi / 4.0 * (25.0 - 6.25) + 10.0 * 2.5
  let around = 2.0 * 45.0 + 2.0 * 10.0 + 2.0 * 2.5 + pi / 2.0 * 7.5
  check(f, profile * 80.0, 2.0 * profile + around * 80.0, [10, 24, 16], [
    14, 28, 16,
  ])
}

///|
test "sheet-outward-return-0.62.0" {
  let r = rule(2.0, 2.0, gap=3.0)
  let m = plate(r, rect(0.0, 0.0, 100.0, 80.0))
  let f = m.sheet.flange(
    [
      edge(50.0, 0.0, 2.0),
      edge(100.0, 40.0, 2.0),
      edge(50.0, 80.0, 2.0),
      edge(0.0, 40.0, 2.0),
    ],
    height=25.0,
    feature="F3",
  )
  assert_eq(edge_at(m, p3(50.0, 0.0, 2.0)), "F2:side:l1|F2:top")
  assert_eq(edge_at(m, p3(100.0, 40.0, 2.0)), "F2:side:l2|F2:top")
  assert_eq(
    edge_at(f, p3(50.0, 0.0, 25.0)),
    "F3:bottom:F2:side:l1|F3:far:F2:side:l1",
  )
  let g = f.sheet.flange([edge(50.0, 0.0, 25.0)], height=10.0, feature="F4")
  check(g, 31306.3857104, 32400.63349, [50, 112, 64], [54, 116, 64])
}

///|
test "sheet-slot-under-bend-0.66.0" {
  let m = plate(rule(2.0, 2.0), {
    ..rect(0.0, 0.0, 100.0, 60.0),
    holes: [rect(50.0, 1.0, 56.0, 10.0).outer],
  })
  let f = m.sheet.flange([edge(30.0, 0.0, 0.0)], height=26.0, feature="F3")
  check(f, 16447.3117561, 17233.8833254, [14, 42, 28], [20, 48, 28])
}

///|
test "sheet-mitred-flange-overhang-0.69.0" {
  let m = plate(
    {
      ..rule(2.5, 2.5, gap=0.2),
      corner_relief: Round,
      corner_relief_size: 8.0,
    },
    rect(0.0, 0.0, 200.0, 100.0),
    flip=true,
  )
  let f = m.sheet.flange(
    [edge(100.0, 0.0, 0.0)],
    height=42.43,
    angle=RIGHT / 2.0,
    flip=true,
    feature="F3",
  )
  let g = f.sheet.flange(
    [edge(0.0, 50.0, 0.0)],
    height=30.0,
    flip=true,
    feature="F4",
  )
  assert_eq(edge_at(m, p3(100.0, 0.0, 0.0)), "F2:bottom|F2:side:l1")
  assert_eq(edge_at(f, p3(0.0, 50.0, 0.0)), "F2:bottom|F2:side:l4")
  assert_eq(
    edge_at(g, p3(0.0, 50.0, -30.0)),
    "F4:bottom:F2:side:l4|F4:far:F2:side:l4",
  )
  let h = g.sheet.flange(
    [edge(0.0, 50.0, -30.0)],
    height=14.5,
    position=Outside,
    feature="F5",
  )
  check(h, 82490.9646156, 68043.5676806, [28, 66, 40], [35, 75, 42])
  assert_true(h.names.all(n => n is Some(_)))
  let relief = "F4:relief(F2:side:l4|F3:bend.end0:F2:side:l1)"
  assert_eq(h.names.filter(n => n == Some(relief)).length(), 6)
}

///|
test "sheet-cut-beside-bend-end-0.70.0, before its cut" {
  let m = plate(rule(2.0, 1.0), rect(-250.0, -39.0, 250.0, 39.0), flip=true)
  let f = m.sheet.flange(
    [edge(0.0, -39.0, -2.0)],
    height=12.0,
    position=MaterialOutside,
    setback=(50.0, 50.0),
    feature="F3",
  )
  // by hand: the plate, 400 mm of bend and wall for the 1 mm it starts inside, two reliefs 2 x 2
  let pi = 3.141592653589793
  let volume = 500.0 * 78.0 * 2.0 +
    400.0 * (2.0 * pi + 9.0 * 2.0 - 1.0 * 2.0) -
    2.0 * 8.0
  check(f, volume, 89269.84049348545, [18, 48, 32], [22, 52, 32])
}

///|
fn profile(points : Array[@values.Vec2]) -> Array[@values.Seg2] {
  Array::makei(points.length() - 1, i => Line(a=points[i], b=points[i + 1]))
}

///|
test "sheet-hem-at-bend-0.63.0" {
  let m = @sheetmetal.contour(
    rule(1.5, 1.5),
    @values.plane_xy,
    profile([v(-400.0, 0.0), v(-400.0, -350.0), v(400.0, -350.0), v(400.0, 0.0)]),
    distance=400.0,
    radius=30.0,
    feature="F2",
    keys=["l1", "l2", "l3"],
  )
  assert_eq(edge_at(m, p3(-400.0, -160.0, 400.0)), "F2:end1:l1|F2:top:l1")
  assert_eq(edge_at(m, p3(0.0, -350.0, 400.0)), "F2:end1:l2|F2:top:l2")
  // the design's own picks lie a thickness off the edges
  let h = m.sheet.hem(
    [p3(-398.5, -159.25, 400.0), p3(0.0, -348.5, 400.0)],
    length=15.0,
    flip=true,
    feature="F3",
  )
  assert_eq(h.notes, [
    "the hem on the edge at (-398.500, -159.250, 400.000) stops where the bend beside it starts: a hem can't follow a bend (30.000 mm short of the edge's end)",
    "the hem on the edge at (0.000, -348.500, 400.000) stops where the bend beside it starts: a hem can't follow a bend (30.000 mm short of the edge's end)",
  ])
  check(h, 911190.759361, 1220646.02582, [28, 66, 40], [38, 76, 40])
}

///|
test "modern-sheet-metal.solidcraft" {
  let m = @sheetmetal.contour(
    rule(2.5, 2.5),
    { origin: p3(0.0, 0.0, 0.0), x: p3(1.0, 0.0, 0.0), y: p3(0.0, 0.0, -1.0), },
    profile([v(0.0, 0.0), v(40.0, 0.0), v(40.0, -30.0), v(70.0, -30.0)]),
    distance=50.0,
    feature="F2",
    keys=["l1", "l2", "l3"],
  )
  check(m, 12097.6215564, 10412.0021074, [14, 36, 24], [22, 44, 24])
}

///|
/// The body of `m` with the prism cut from it, as the app's own Cut leaves it, and the sheet with
/// that cut.
fn cut(
  m : @sheetmetal.Made,
  tool : @sheetmetal.Prism,
  feature : String,
) -> @sheetmetal.Made raise {
  let mut now = m.body
  for r in tool.regions {
    let t = @extrude.extrude_region(tool.plane, r, tool.from, tool.to).brep
    guard @boolean.boolean(now, t, Difference).body is Some(left) else {
      fail("nothing left")
    }
    now = left
  }
  m.sheet.cut([tool], now, feature~)
}

///|
test "sheet-flange-cut-across-bend-near-end-0.67.1" {
  let m = plate(rule(2.0, 2.0), rect(0.0, 0.0, 200.0, 100.0))
  let f = m.sheet.flange([edge(100.0, 100.0, 2.0)], height=30.0, feature="F3")
  let u = f.sheet.unfold(feature="F4")
  let c = cut(
    u,
    {
      plane: @values.plane_xy,
      regions: [rect(150.0, 80.0, 201.0, 160.0)],
      from: -1.0,
      to: 3.0,
      walls: [["F5:-y", "F5:+x", "F5:+y", "F5:-x"]],
    },
    "F5",
  )
  let r = c.sheet.refold(feature="F6")
  let l = r.sheet.flange([edge(199.0, 80.0, 2.0)], height=15.0, feature="F7")
  check(l, 47110.8600184, 48492.5591302, [20, 54, 36], [28, 62, 36])
}

///|
/// A box with its corner at the origin, and its faces' names as the app has them.
fn box(x : Double, y : Double, z : Double) -> (@brep.Brep, Array[String]) raise {
  let b = @extrude.extrude_region(
      @values.plane_xy,
      rect(0.0, 0.0, x, y),
      0.0,
      z,
    ).brep
  (b, side_names(b, "F1"))
}

///|
/// Names after the way each face faces: `F1:+z`.
fn side_names(b : @brep.Brep, feature : String) -> Array[String] {
  let names = b.faces.map(_ => "")
  for s in b.shells {
    guard s is Faces(faces~, ..) else { continue }
    for f in faces {
      guard b.faces[f.face].surface is Plane(u_axis=u, v_axis=w, ..) else {
        continue
      }
      let k = if f.forward { 1.0 } else { -1.0 }
      let n = p3(
        k * (u.y * w.z - u.z * w.y),
        k * (u.z * w.x - u.x * w.z),
        k * (u.x * w.y - u.y * w.x),
      )
      let way = if n.x.abs() > 0.5 {
        if n.x > 0.0 {
          "+x"
        } else {
          "-x"
        }
      } else if n.y.abs() > 0.5 {
        if n.y > 0.0 {
          "+y"
        } else {
          "-y"
        }
      } else if n.z > 0.0 {
        "+z"
      } else {
        "-z"
      }
      names[f.face] = feature + ":" + way
    }
  }
  names
}

///|
fn disc(x : Double, y : Double, r : Double) -> @values.Region2 {
  let half = 3.141592653589793
  {
    outer: {
      segs: [
        Arc(center=v(x, y), radius=r, start=0.0, sweep=half),
        Arc(center=v(x, y), radius=r, start=half, sweep=half),
      ],
    },
    holes: [],
  }
}

///|
test "sheet-converted-keys-0.66.0" {
  let (b, names) = box(100.0, 60.0, 2.0)
  let m = @sheetmetal.from_faces(
    rule(2.0, 2.0),
    b,
    names,
    Picked([p3(50.0, 30.0, 2.0)]),
    feature="F2",
  )
  check(m, 12000.0, 12640.0, [6, 12, 8], [6, 12, 8])
  assert_eq(edge_at(m, p3(50.0, 0.0, 2.0)), "F1:+z|F2:side(F1:+z|F1:-y)")
  let f = m.sheet.flange([edge(50.0, 0.0, 2.0)], height=20.0, feature="F3")
  let c = cut(
    f,
    {
      plane: { ..@values.plane_xy, origin: p3(0.0, 0.0, 2.0), },
      regions: [disc(70.0, 40.0, 3.0)],
      from: -10.0,
      to: 0.0,
      walls: [["F5:side:c1", "F5:side:c1"]],
    },
    "F5",
  )
  check(c, 15285.9291283, 16030.477796, [11, 26, 18], [16, 34, 20])
  assert_true(c.names.all(n => n is Some(_)))
}

///|
test "sheet-recognize-drilled-bar-before-35292" {
  let (b, names) = box(160.0, 20.0, 20.0)
  let mut now = b
  for x in [20.0, 140.0] {
    let hole = @extrude.extrude_region(
        @values.plane_xy,
        disc(x, 10.0, 3.3),
        0.0,
        20.0,
      ).brep
    guard @boolean.boolean(now, hole, Difference).body is Some(left) else {
      fail("nothing left")
    }
    now = left
  }
  ignore(names)
  let names = side_names(now, "F1").map(n => {
    if n == "" {
      "F3:side:c"
    } else {
      n
    }
  })
  let m = @sheetmetal.from_faces(
    rule(20.0, 31.25, k=0.504),
    now,
    names,
    whole_side,
    feature="F4",
  )
  check(m, 62631.5222401, 14292.5326846, [8, 16, 12], [10, 24, 16])
}

///|
test "sheet-recognize-turned-plate-0.62.0" {
  // stood on its edge: the box as turned a quarter back round x, its top toward +y
  let b = @extrude.extrude_region(
      {
        origin: p3(0.0, 0.0, 0.0),
        x: p3(1.0, 0.0, 0.0),
        y: p3(0.0, 0.0, -1.0),
      },
      rect(0.0, 0.0, 100.0, 60.0),
      0.0,
      2.0,
    ).brep
  let m = @sheetmetal.from_faces(
    rule(2.5, 2.5),
    b,
    side_names(b, "F1"),
    whole_side,
    feature="F3",
  )
  check(m, 15000.0, 12800.0, [6, 12, 8], [6, 12, 8])
  assert_eq(m.notes, [
    "the body is 2.000 mm thick: the sheet is the rule's 2.500 mm",
  ])
  // the face toward +y is the sheet's surface
  assert_eq(edge_at(m, p3(50.0, 2.0, 0.0)), "F1:+y|F3:side(F1:+y|F1:+z)")
}

///|
test "sheet-slot-equal-halves-0.62.0" {
  let (b, names) = box(20.0, 10.0, 1.0)
  let m = @sheetmetal.from_faces(
    rule(1.0, 1.0),
    b,
    names,
    whole_side,
    feature="F2",
  )
  let c = cut(
    m,
    {
      plane: { ..@values.plane_xy, origin: p3(0.0, 0.0, 1.0), },
      regions: [rect(9.9, -1.0, 10.1, 11.0)],
      from: -1.0,
      to: 0.0,
      walls: [["F4:side:l1", "F4:side:l2", "F4:side:l3", "F4:side:l4"]],
    },
    "F4",
  )
  check(c, 198.0, 475.6, [12, 24, 16], [12, 24, 16])
  assert_eq(
    refusal(() => {
      c.sheet.flange([edge(20.0, 5.0, 1.0)], height=5.0, feature="F5")
    }),
    "no free edge of the sheet lies at (20.000, 5.000, 1.000): pick one on the sheet",
  )
}

///|
test "sheet-perforation-scaled-0.62.0" {
  let m = @sheetmetal.base(
    rule(0.8, 0.8),
    @values.plane_xy,
    rect(0.0, 0.0, 20.0, 10.0),
    feature="F2",
  )
  let sheet = m.sheet.perforate(
    diameter=2.0,
    pitch=10.0,
    margin=1.0,
    square=true,
  )
  let p = sheet.perforated()
  assert_eq(p.count, 2)
  let q = @tess.measure(m.body)
  // then scaled by 2, the holes with it
  let volume = (q.volume - p.volume) * 8.0
  let area = (q.area + p.area) * 4.0
  assert_true((volume - 1239.78761403).abs() < 1.0e-7)
  assert_true((area - 1781.94690351).abs() < 1.0e-7)
  // holes 2 and 12 along, 2 up
  let c = p.centre
  assert_true((c.x - 7.0).abs() < 1.0e-12 && (c.y - 2.0).abs() < 1.0e-12)
  assert_true((c.z - 0.4).abs() < 1.0e-12)
}

///|
/// The count of a staggered field over a plate, row by row.
fn staggered(
  w : Double,
  h : Double,
  d : Double,
  p : Double,
  m : Double,
) -> Int32 {
  let dy = p * 3.0.sqrt() / 2.0
  let lo = m + d / 2.0
  let mut n = 0
  let mut row = 0
  while lo + row.to_double() * dy <= h - lo + 1.0e-9 {
    let mut x = lo + (if row % 2 == 1 { p / 2.0 } else { 0.0 })
    while x <= w - lo + 1.0e-9 {
      n += 1
      x += p
    }
    row += 1
  }
  n
}

///|
test "a perforation keeps clear of bends the sheet has" {
  let m = @sheetmetal.base(
    rule(1.0, 1.0),
    @values.plane_xy,
    rect(0.0, 0.0, 40.0, 30.0),
    feature="F1",
  )
  let full = m.sheet.perforate(diameter=1.0, pitch=1.5, margin=1.0)
  assert_eq(full.perforated().count, staggered(40.0, 30.0, 1.0, 1.5, 1.0))
  let lip = (s : @sheetmetal.Sheet) => {
    s.flange([edge(40.0, 15.0, 1.0)], height=10.0, feature="F3").sheet
  }
  // the bend's zone parts the flat into two plates, each with whole holes of the one grid
  let bent = lip(m.sheet).perforate(diameter=1.0, pitch=3.0, margin=1.0)
  let holes = bent.perforated()
  assert_true(holes.count > 0)
  let flat = bent.unfold(feature="F4").sheet.perforated()
  assert_eq(flat.count, holes.count)
  assert_true((flat.volume - holes.volume).abs() < 1.0e-9)
  let wrong = try m.sheet.perforate(diameter=2.0, pitch=2.0, margin=1.0) catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  assert_eq(
    wrong, "perforation needs diameter > 0, pitch > diameter and margin >= 0 (diameter 2, pitch 2, margin 1)",
  )
}

///|
/// A circle of 3.5 and one of 0.5 centred on its rim's top, joined.
fn keyhole(x : Double, y : Double) -> @values.Region2 {
  let (cx, cy) = (x, y + 3.5)
  // where they meet: 0.5 from the rim's top, on the rim
  let rise = 0.25 / 7.0
  let half = (0.25 - rise * rise).sqrt()
  let turn = (px : Double, py : Double, qx : Double, qy : Double) => {
    @det.atan2(py - qy, px - qx)
  }
  let left = v(x - half, cy - rise)
  let right = v(x + half, cy - rise)
  let full = 2.0 * 3.141592653589793
  let a = turn(left.x, left.y, x, y)
  let b = turn(right.x, right.y, x, y)
  let c = turn(right.x, right.y, cx, cy)
  let d = turn(left.x, left.y, cx, cy)
  {
    outer: {
      segs: [
        Arc(center=v(x, y), radius=3.5, start=a, sweep=b - a + full),
        Arc(center=v(cx, cy), radius=0.5, start=c, sweep=d - c + full),
      ],
    },
    holes: [],
  }
}

///|
test "face_sketch_after_two_sizes_change" {
  let k = @sheetmetal.k_of_deduction(deduction=3.325, radius=0.1, thickness=2.0)
  let r = {
    ..rule(2.0, 0.1, k~),
    bend_relief: Rectangular,
    relief_width: 1.0,
    relief_depth: 1.0,
  }
  let (x0, x1) = (-524.3354297693334, 152.997903564)
  let (y0, y1) = (-1491.736897275, 156.263102725)
  let m = @sheetmetal.base(
    r,
    @values.plane_xy,
    rect(x0, y0, x1, y1),
    flip=true,
    feature="F2",
    keys=[["l3", "l4", "l1", "l2"]],
  )
  let f = m.sheet.flange(
    [edge(x1, -768.736897, -2.0), edge(x0, -768.736897, -2.0)],
    height=23.0,
    feature="F3",
  )
  let plane : @values.Plane = {
    origin: p3(x0 + 2.0, 0.0, -2.1 + 523.110429769),
    x: p3(0.0, 0.0, 1.0),
    y: p3(0.0, -1.0, 0.0),
  }
  let u = -530.010429769
  let c = cut(
    f,
    {
      plane,
      regions: [
        disc(u, -90.263102725, 3.5),
        keyhole(u, -61.263102725),
        disc(u, 1355.736897275, 3.5),
        keyhole(u, 1384.736897275),
      ],
      from: -2.0,
      to: 0.0,
      walls: [["c1", "c1"], ["a1", "a4"], ["c2", "c2"], ["a2", "a3"]].map(w => {
        w.map(n => "F5:side:" + n)
      }),
    },
    "F5",
  )
  let c = cut(
    c,
    {
      plane,
      regions: [disc(u, 653.236897275, 3.5), disc(u, 682.236897275, 3.5)],
      from: -2.0,
      to: 0.0,
      walls: [["F7:side:c1", "F7:side:c1"], ["F7:side:c2", "F7:side:c2"]],
    },
    "F7",
  )
  check(c, 2367346.99243, 2377079.00829, [22, 56, 40], [])
}

///|
test "stud-length-beside-parameter-0.62.0" {
  // the stud itself is no part of the body: only its hole is
  let (b, names) = box(100.0, 60.0, 2.0)
  let r = rule(2.0, 2.0, gap=0.5)
  let m = @sheetmetal.from_faces(
    r,
    b,
    names,
    Picked([p3(50.0, 30.0, 2.0)]),
    feature="F2",
  )
  let c = cut(
    m,
    {
      plane: @values.plane_xy,
      regions: [disc(30.0, 30.0, 2.0)],
      from: 0.0,
      to: 2.0,
      walls: [["F3:bore", "F3:bore"]],
    },
    "F3",
  )
  check(c, 11974.8672588, 12640.0, [7, 14, 10], [8, 18, 12])
  assert_eq(c.names.filter(n => n == Some("F3:bore")).length(), 2)
}

///|
test "the flat of one flange is its legs and the bend's allowance" {
  let pi = 3.141592653589793
  // T 2, R 3, K 0.5: legs 60 - 5 and 20 - 5, neutral radius 4
  let r = rule(2.0, 3.0, k=0.5)
  let m = plate(r, rect(0.0, 0.0, 80.0, 60.0))
  let f = m.sheet.flange([edge(40.0, 0.0, 2.0)], height=20.0, feature="F3")
  let long = 55.0 + 15.0 + pi / 2.0 * 4.0
  let u = f.sheet.unfold(feature="F4")
  let area = 2.0 * (long * 80.0 + (long + 80.0) * 2.0)
  check(u, long * 80.0 * 2.0, area, [6, 12, 8], [])
  assert_true(u.sheet.is_unfolded())
  // back as it was
  let b = u.sheet.refold(feature="F5")
  let (was, now) = (@tess.measure(f.body), @tess.measure(b.body))
  assert_true((was.volume - now.volume).abs() < 1.0e-9 * was.volume)
  // the allowance and the deduction say the same bend
  let allowance = @sheetmetal.bend_allowance(
    angle=RIGHT,
    radius=3.0,
    thickness=2.0,
    k_factor=0.5,
  )
  assert_true((allowance - pi * 2.0).abs() < 1.0e-12)
  let k = @sheetmetal.k_of_deduction(
    deduction=80.0 - long,
    radius=3.0,
    thickness=2.0,
  )
  assert_true((k - 0.5).abs() < 1.0e-12)
}

///|
test "a flange at 45 degrees from the edge, by hand" {
  let pi = 3.141592653589793
  // T 2, R 3, the bend starts at the edge: leg 20 - 5 tan 22.5
  let r = rule(2.0, 3.0, k=0.5)
  let m = plate(r, rect(0.0, 0.0, 80.0, 60.0))
  let f = m.sheet.flange(
    [edge(40.0, 0.0, 2.0)],
    height=20.0,
    angle=pi / 4.0,
    position=Outside,
    feature="F3",
  )
  let leg = 20.0 - 5.0 * @det.tan(pi / 8.0)
  let profile = 60.0 * 2.0 + pi / 8.0 * 16.0 + leg * 2.0
  let around = 2.0 * 60.0 + 2.0 * leg + 2.0 * 2.0 + pi / 4.0 * 8.0
  check(f, profile * 80.0, 2.0 * profile + around * 80.0, [10, 24, 16], [
    14, 28, 16,
  ])
}

///|
test "a contour is laid flat from its largest panel" {
  let m = @sheetmetal.contour(
    rule(1.5, 1.5),
    @values.plane_xy,
    profile([v(-40.0, 0.0), v(-40.0, -35.0), v(40.0, -35.0), v(40.0, 0.0)]),
    distance=40.0,
    radius=3.0,
    feature="F2",
    keys=["l1", "l2", "l3"],
  )
  let u = m.sheet.unfold(feature="F3")
  for x in u.body.vertices {
    assert_true((x.point.y + 35.0).abs() <= 1.5 + 1.0e-9)
  }
  // held at another panel, it lies in that one's plane
  let w = m.sheet.unfold(fixed=p3(-40.0, -10.0, 20.0), feature="F3")
  for x in w.body.vertices {
    assert_true((x.point.x + 40.0).abs() <= 1.5 + 1.0e-9)
  }
  assert_eq(
    refusal(() => m.sheet.unfold(fixed=p3(0.0, 50.0, 0.0), feature="F3")),
    "the fixed point lies on no flat panel of the sheet",
  )
}

///|
test "cuts the sheet can't hold are not covered" {
  let m = plate(rule(2.0, 3.0), rect(0.0, 0.0, 80.0, 60.0))
  let f = m.sheet.flange([edge(40.0, 0.0, 2.0)], height=20.0, feature="F3")
  let tool = (region : @values.Region2, from : Double, to : Double) => {
    (
      { plane: @values.plane_xy, regions: [region], from, to, walls: [], } :
      @sheetmetal.Prism)
  }
  let why = (t : @sheetmetal.Prism) => {
    try cut(f, t, "F4") catch {
      e => e.to_string()
    } noraise {
      _ => "made"
    }
  }
  // half through; and through the bend
  assert_true(why(tool(disc(40.0, 30.0, 4.0), 1.0, 5.0)).contains("a pocket"))
  assert_true(
    why(tool(rect(30.0, -5.0, 40.0, 10.0), -1.0, 40.0)).contains(
      "it reaches a bend",
    ),
  )
  assert_eq(why(tool(disc(40.0, 30.0, 4.0), -1.0, 5.0)), "made")
}

///|
test "numbers that are none are refused" {
  let r = rule(2.0, 3.0)
  let m = plate(r, rect(0.0, 0.0, 80.0, 60.0))
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  for h in [nan, inf, -inf, -5.0, 0.0] {
    assert_true(
      refusal(() => {
        m.sheet.flange([edge(40.0, 0.0, 2.0)], height=h, feature="F3")
      }) !=
      "made",
    )
    assert_true(
      refusal(() => m.sheet.hem([p3(40.0, 0.0, 2.0)], length=h, feature="F3")) !=
      "made",
    )
    assert_true(
      refusal(() => plate({ ..r, thickness: h, }, rect(0.0, 0.0, 9.0, 9.0))) !=
      "made",
    )
    assert_true(
      refusal(() => plate({ ..r, gap: h, }, rect(0.0, 0.0, 9.0, 9.0))) != "made",
    )
    assert_true(
      refusal(() => {
        m.sheet.flange([edge(40.0, h, 200.0)], height=20.0, feature="F3")
      }) !=
      "made",
    )
  }
  for a in [-1.0, 0.0, 3.2, nan, inf] {
    let why = refusal(() => {
      m.sheet.flange([edge(40.0, 0.0, 2.0)], height=20.0, angle=a, feature="F3")
    })
    assert_true(
      why == "the flange angle must be between 0 and 180°" ||
      (!a.is_finite() && why != "made"),
    )
  }
  assert_eq(
    refusal(() => plate({ ..r, gap: 0.0, }, rect(0.0, 0.0, 9.0, 9.0))),
    "the gap must be at least 0.01 mm: flanges closed at a corner with no gap would touch",
  )
  assert_eq(
    refusal(() => plate({ ..r, bend_radius: 0.0, }, rect(0.0, 0.0, 9.0, 9.0))),
    @sheetmetal.KNIFE_EDGE,
  )
  assert_true(refusal(() => plate(r, rect(0.0, 0.0, nan, 9.0))) != "made")
  assert_true(refusal(() => plate(r, rect(0.0, 0.0, 9.0, 0.0))) != "made")
  assert_true(
    refusal(() => plate(r, { outer: { segs: [], }, holes: [], })) != "made",
  )
}

///|
test "a sheet that runs into itself is built and says so" {
  let r = rule(1.0, 1.0)
  // 20 high walls either side of a plate 40 wide, each with a lip in: 30 deep they cross
  let m = plate(r, rect(0.0, 0.0, 40.0, 60.0))
  let walls = m.sheet.flange(
    [edge(40.0, 30.0, 1.0), edge(0.0, 30.0, 1.0)],
    height=20.0,
    feature="F3",
  )
  let lips = (depth : Double) => {
    walls.sheet.flange(
      [
        { ..edge(39.0, 30.0, 20.0), height: Some(depth), },
        { ..edge(1.0, 30.0, 20.0), height: Some(depth), },
      ],
      height=5.0,
      feature="F4",
    )
  }
  let clear = lips(19.0)
  assert_true(clear.notes.is_empty() && !clear.sheet.is_crossed())
  let crossed = lips(30.0)
  assert_true(crossed.sheet.is_crossed())
  assert_eq(crossed.notes, [
    "the sheet runs into itself when folded: its volume counts what overlaps twice",
  ])
  // laid flat it is whole again
  let flat = crossed.sheet.unfold(feature="F5")
  assert_true(flat.notes.is_empty() && !flat.sheet.is_crossed())
}

///|
/// A 200 x 100 plate, T 2, R 1, K 0.5, with a hole in it: the app's own test's
/// (`plate_with_a_cut` of crates/engine/src/cmd/sheet_tests.rs).
fn holed(
  hole : Array[@values.Vec2],
) -> @sheetmetal.Made raise @sheetmetal.SheetError {
  plate(rule(2.0, 1.0, k=0.5), {
    outer: rect(0.0, 0.0, 200.0, 100.0).outer,
    holes: [@values.Loop2::polygon(hole)],
  })
}

///|
/// The volume of a body that must be one valid shell.
fn volume_of(m : @sheetmetal.Made) -> Double raise {
  m.body.validate_built()
  assert_eq(m.body.shells.length(), 1)
  @tess.measure(m.body).volume
}

///|
let hole : Array[@values.Vec2] = [
  v(80.0, 30.0),
  v(120.0, 30.0),
  v(120.0, 90.0),
  v(80.0, 90.0),
]

///|
/// `tongues_build_on_every_edge_of_a_hole_in_every_position`: with K 0.5 the folded volume is
/// the flat's, and at 90 degrees inside it is the app's own hand number.
test "a flange on every edge of a hole in every position" {
  let pi = 3.141592653589793
  let m = holed(hole)
  for
    e in [
      (100.0, 30.0, 40.0),
      (120.0, 60.0, 60.0),
      (100.0, 90.0, 40.0),
      (80.0, 60.0, 60.0),
    ] {
    for
      position in [
        @sheetmetal.Position::Inside,
        Outside,
        Middle,
        MaterialOutside,
        Tangent,
      ] {
      for
        way in [
          (pi / 2.0, 2.0),
          (pi / 4.0, 2.0),
          (pi * 0.75, 2.0),
          (pi / 2.0, 0.0),
        ] {
        let f = m.sheet.flange(
          [edge(e.0, e.1, way.1)],
          height=20.0,
          angle=way.0,
          position~,
          feature="F3",
        )
        let volume = volume_of(f)
        let flat = volume_of(f.sheet.unfold(feature="F4"))
        assert_true((volume - flat).abs() < 1.0e-9 * flat)
        if position == Inside && way.0 == pi / 2.0 {
          let wide = e.2 - 4.0
          let area = 20000.0 -
            2400.0 -
            2.0 * 8.0 -
            3.0 * wide +
            wide * (pi + 17.0)
          assert_true((volume - 2.0 * area).abs() < 1.0e-9 * volume)
        }
      }
    }
  }
}

///|
test "flanges that don't lie clear in their hole are not covered" {
  let pi = 3.141592653589793
  let m = holed(hole)
  let up = (at : Array[@sheetmetal.FlangeEdge], h : Double) => {
    m.sheet.flange(at, height=h, feature="F3")
  }
  let bottom = edge(100.0, 30.0, 2.0)
  // 60 high its tip is short of the far edge, at 66 - pi on it, at 70 and 150 past it
  assert_eq(refusal(() => up([bottom], 60.0)), "made")
  let touching = refusal(() => up([bottom], 66.0 - pi))
  assert_true(touching.contains("touches the sheet beside it when laid flat"))
  for h in [70.0, 150.0] {
    assert_eq(
      refusal(() => up([bottom], h)),
      "not supported yet: flanges that overlap in the flat pattern",
    )
  }
  // on opposite edges, both 20 high; 35 high they meet
  let two = [bottom, edge(100.0, 90.0, 2.0)]
  let area = 20000.0 -
    2400.0 -
    2.0 * (2.0 * 8.0 + 3.0 * 36.0) +
    2.0 * 36.0 * (pi + 17.0)
  let volume = volume_of(up(two, 20.0))
  assert_true((volume - 2.0 * area).abs() < 1.0e-9 * volume)
  assert_true(refusal(() => up(two, 35.0)).contains("overlap in the flat"))
  // at a corner, one feature after the other
  let one = up([bottom], 20.0).sheet
  assert_true(
    refusal(() => one.flange([edge(80.0, 60.0, 2.0)], height=20.0, feature="F4")).contains(
      "overlap in the flat",
    ),
  )
  // with no relief its sides would stay joined to the plate
  let r = { ..rule(2.0, 1.0, k=0.5), relief_width: 0.0, }
  let bare = @sheetmetal.base(
    r,
    @values.plane_xy,
    {
      outer: rect(0.0, 0.0, 200.0, 100.0).outer,
      holes: [@values.Loop2::polygon(hole)],
    },
    feature="F2",
  )
  assert_eq(
    refusal(() => bare.sheet.flange([bottom], height=20.0, feature="F3")),
    "not supported yet: a flange in a hole that touches the sheet beside it when laid flat",
  )
}

///|
/// `notch_edge_flange_keeps_the_picked_edge_after_a_solid_cut`: the plate 100 x 50, 2.5 thick,
/// less a notch 32 x 20, each inner edge bent up 10 high.
test "a flange on each inside edge of a notch" {
  let pi = 3.141592653589793
  let r = rule(2.5, 2.5, k=0.4, gap=0.5)
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      v(0.0, 0.0),
      v(34.5, 0.0),
      v(34.5, 20.0),
      v(66.5, 20.0),
      v(66.5, 0.0),
      v(100.0, 0.0),
      v(100.0, 50.0),
      v(0.0, 50.0),
    ]),
    holes: [],
  }
  let m = plate(r, region)
  assert_true((volume_of(m) - 10900.0).abs() < 1.0e-8)
  for
    c in [
      (p3(34.5, 10.0, 2.5), 20.0, p3(33.25, 10.0, 10.0)),
      (p3(50.5, 20.0, 2.5), 32.0, p3(50.5, 21.25, 10.0)),
      (p3(66.5, 10.0, 2.5), 20.0, p3(67.75, 10.0, 10.0)),
    ] {
    let (at, long, tip) = c
    let f = m.sheet.flange(
      [{ at, height: None, angle: None, }],
      height=10.0,
      feature="F3",
    )
    // 5 of the plate gives way to a bend and 5 of leg. Where the plate goes on beside the flange
    // a relief 2.5 wide parts them, from 1.25 behind the bend to 2.5 past the tip of its flat
    let bent = pi / 4.0 * (25.0 - 6.25) * long
    let zone = pi / 2.0 * (2.5 + 0.4 * 2.5)
    let notch = 2.5 * (1.25 + zone + 5.0 + 2.5) * 2.5
    let notches = if long == 32.0 { 2.0 * notch } else { notch }
    let volume = volume_of(f)
    assert_true((volume - (10900.0 + bent - notches)).abs() < 1.0e-9 * volume)
    // its far face is `long` by the thickness, centred over the edge
    let on = f.body.vertices.filter(x => (x.point.z - 10.0).abs() < 1.0e-9)
    assert_eq(on.length(), 4)
    let mid = on.fold(init=p3(0.0, 0.0, 0.0), (s, x) => s + x.point)
    assert_true((mid.x / 4.0 - tip.x).abs() < 1.0e-8)
    assert_true((mid.y / 4.0 - tip.y).abs() < 1.0e-8)
  }
}

///|
test "a bend relief with a round end takes less than a square one" {
  let pi = 3.141592653589793
  // a 32 wide step in the plate's edge, bent up: a relief at each side
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      v(0.0, 0.0),
      v(30.0, 0.0),
      v(30.0, 10.0),
      v(70.0, 10.0),
      v(70.0, 0.0),
      v(100.0, 0.0),
      v(100.0, 50.0),
      v(0.0, 50.0),
    ]),
    holes: [],
  }
  let volume = (relief : @sheetmetal.BendRelief) => {
    let r = { ..rule(2.0, 1.0, k=0.5), bend_relief: relief, relief_depth: 2.0, }
    let f = plate(r, region).sheet.flange(
      [edge(50.0, 10.0, 2.0)],
      height=15.0,
      feature="F3",
    )
    volume_of(f)
  }
  // each corner of the slot 2 wide, outside its half round of radius 1, 2 thick
  let more = volume(Obround) - volume(Rectangular)
  assert_true((more - 2.0 * (2.0 - pi / 2.0) * 2.0).abs() < 1.0e-8)
}

///|
/// The numbers of `a_flange_on_a_holes_edge_is_a_tongue_laid_out_in_the_hole`.
test "the flat pattern of a flange in a hole" {
  let pi = 3.141592653589793
  let f = holed(hole).sheet.flange(
    [edge(100.0, 30.0, 2.0)],
    height=40.0,
    feature="F3",
  )
  let flat = f.sheet.flat_pattern()
  assert_eq(flat.regions.length(), 1)
  assert_eq(flat.bends.length(), 1)
  let b = flat.bends[0]
  let (x0, x1) = if b.start.x < b.end.x {
    (b.start.x, b.end.x)
  } else {
    (b.end.x, b.start.x)
  }
  assert_true((x0 - 82.0).abs() < 1.0e-9 && (x1 - 118.0).abs() < 1.0e-9)
  assert_true((b.start.y - (27.0 + pi / 2.0)).abs() < 1.0e-9)
  assert_true((b.end.y - b.start.y).abs() < 1.0e-9)
  assert_true(b.up)
  let area = 20000.0 - 2400.0 - 2.0 * 8.0 - 3.0 * 36.0 + 36.0 * (pi + 37.0)
  // by the corners of its loops, all straight
  let mut twice = 0.0
  for l in [flat.regions[0].outer, ..flat.regions[0].holes] {
    for s in l.segs {
      guard s is Line(a~, b~) else { fail("a round edge") }
      twice += a.x * b.y - a.y * b.x
    }
  }
  assert_true((twice / 2.0 - area).abs() < 1.0e-6)
  let tip = 64.0 + pi
  let want = [
    v(80.0, 26.0),
    v(82.0, 26.0),
    v(82.0, tip),
    v(118.0, tip),
    v(118.0, 26.0),
    v(120.0, 26.0),
    v(120.0, 90.0),
    v(80.0, 90.0),
  ]
  assert_eq(flat.regions[0].holes.length(), 1)
  let got = flat.regions[0].holes[0].segs.map(s => {
    guard s is Line(a~, ..) else { fail("a round corner") }
    a
  })
  assert_eq(got.length(), want.length())
  for w in want {
    assert_true(
      got.any(c => (c.x - w.x).abs() < 1.0e-6 && (c.y - w.y).abs() < 1.0e-6),
    )
  }
}

///|
test "a sheet moved with its body goes on where the body went" {
  let m = plate(rule(2.0, 1.0, k=0.5), rect(0.0, 0.0, 80.0, 50.0))
  let still = m.sheet.flange([edge(40.0, 0.0, 2.0)], height=20.0, feature="F4")
  // a quarter turn about z, then 10 up: x to y, y to -x
  let sheet = m.sheet.moved({
    x: p3(0.0, 1.0, 0.0),
    y: p3(-1.0, 0.0, 0.0),
    z: p3(0.0, 0.0, 1.0),
    shift: p3(0.0, 0.0, 10.0),
  })
  let turned = sheet.flange([edge(0.0, 40.0, 12.0)], height=20.0, feature="F4")
  let volume = volume_of(still)
  assert_true((volume_of(turned) - volume).abs() < 1.0e-9 * volume)
  assert_eq(turned.names, still.names)
  assert_eq(
    edge_at(turned, p3(0.0, 40.0, 30.0)),
    "F4:bottom:F2:side:l1|F4:far:F2:side:l1",
  )
}

///|
test "a cut beside a bend end keeps the strip it leaves" {
  // `a_cut_beside_a_bend_end_keeps_the_strip_it_leaves` of crates/engine/src/cmd/sheet_tests.rs:
  // the cut takes 50 × 18 × 2 less the 2 × 1 × 2 of it the relief had taken, and leaves a strip.
  let m = @sheetmetal.base(
    rule(2.0, 1.0),
    @values.plane_xy,
    rect(-250.0, -39.0, 250.0, 39.0),
    flip=true,
    feature="F2",
  )
  let f = m.sheet.flange(
    [edge(0.0, -39.0, -2.0)],
    height=12.0,
    position=MaterialOutside,
    setback=(50.0, 50.0),
    feature="F3",
  )
  let c = cut(
    f,
    {
      plane: @values.plane_xy,
      regions: [rect(200.0, -38.0, 260.0, -20.0)],
      from: -5.0,
      to: 0.0,
      walls: [["F5:side:l1", "F5:side:l2", "F5:side:l3", "F5:side:l4"]],
    },
    "F5",
  )
  let before = @tess.measure(f.body).volume
  let after = @tess.measure(c.body).volume
  assert_true((before - after - 2.0 * (50.0 * 18.0 - 2.0)).abs() < 1.0e-6)
  assert_true((after - 85101.2741226).abs() < 1.0e-6)
  assert_eq(@boolean.lumps(c.body).length(), 2)
}

///|
test "a cut read off the body it left, and off its tool" {
  let m = plate(rule(2.0, 2.0), rect(0.0, 0.0, 100.0, 60.0))
  let f = m.sheet.flange([edge(50.0, 0.0, 2.0)], height=20.0, feature="F3")
  let slot : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v(40.0, 30.0), b=v(60.0, 30.0)),
        Arc(
          center=v(60.0, 35.0),
          radius=5.0,
          start=-3.141592653589793 / 2.0,
          sweep=3.141592653589793,
        ),
        Line(a=v(60.0, 40.0), b=v(40.0, 40.0)),
        Arc(
          center=v(40.0, 35.0),
          radius=5.0,
          start=3.141592653589793 / 2.0,
          sweep=3.141592653589793,
        ),
      ],
    },
    holes: [],
  }
  let notch = rect(90.0, 20.0, 110.0, 50.0)
  let tools = [slot, notch].map(r => {
    @extrude.extrude_region(@values.plane_xy, r, -1.0, 5.0).brep
  })
  let mut now = f.body
  for t in tools {
    guard @boolean.boolean(now, t, Difference).body is Some(left) else {
      fail("nothing left")
    }
    now = left
  }
  let pi = 3.141592653589793
  let gone = 2.0 * (20.0 * 10.0 + pi * 25.0 + 10.0 * 30.0)
  let names = now.faces.mapi((i, _) => "N\{i}")
  let read = f.sheet.read_back(now, names, feature="F5")
  let volume = @tess.measure(f.body).volume
  assert_true(
    (@tess.measure(read.body).volume - (volume - gone)).abs() < 1.0e-8,
  )
  // four walls of the slot and three of the notch keep the names they had
  assert_eq(
    read.names.filter(n => n is Some(n) && n.has_prefix("N")).length(),
    7,
  )
  let prisms = []
  for t in tools {
    prisms.append(@sheetmetal.prisms_of(t, t.faces.mapi((i, _) => "T\{i}")))
  }
  // the slot's two flat sides are a pair too, but its round ends don't stand square to them
  assert_eq(prisms.length(), 4)
  let cut = f.sheet.cut(prisms, now, feature="F5")
  assert_true((@tess.measure(cut.body).volume - (volume - gone)).abs() < 1.0e-8)
  assert_eq(
    cut.names.filter(n => n is Some(n) && n.has_prefix("T")).length(),
    7,
  )
  // a pocket is told from a cut
  let pocket = @extrude.extrude_region(@values.plane_xy, slot, 1.0, 5.0).brep
  guard @boolean.boolean(f.body, pocket, Difference).body is Some(now) else {
    fail("nothing left")
  }
  let why = try f.sheet.read_back(now, names, feature="F5") catch {
    NotCovered(w) => w
    e => raise e
  } noraise {
    _ => "read"
  }
  assert_eq(why, "a cut that isn't square through the sheet")
  assert_eq(f.sheet.pick(p3(50.0, 60.0, 2.0)), Free)
  assert_eq(f.sheet.pick(p3(50.0, 30.0, 2.0)), Nothing)
}

///|
test "a perforation measured where a later bend runs through its holes" {
  // the app's own numbers for a plate of 200 x 100 x 2 with a flange, perforated and flanged again
  let r = { ..rule(2.0, 2.0), gap: 2.0, }
  let m = plate(r, rect(0.0, 0.0, 200.0, 100.0))
  let f = m.sheet.flange([edge(100.0, 100.0, 2.0)], height=30.0, feature="F3")
  let p = f.sheet.perforate(diameter=4.0, pitch=8.0)
  let g = p.flange([edge(100.0, 0.0, 2.0)], height=20.0, feature="F7")
  let holes = g.sheet.perforated()
  let q = @tess.measure(g.body)
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-10 * b
  assert_true(near(q.volume - holes.volume, 47097.947353))
  assert_true(near(q.area + holes.area, 58735.510816))
}

///|
/// SolidCraft 0.70.0's own volumes and areas; that of the slot worked out by hand too.
test "a flange between rounded corners, and a cut across its bend read off the body" {
  let round : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v(8.0, 0.0), b=v(192.0, 0.0)),
        Arc(
          center=v(192.0, 8.0),
          radius=8.0,
          start=-3.141592653589793 / 2.0,
          sweep=3.141592653589793 / 2.0,
        ),
        Line(a=v(200.0, 8.0), b=v(200.0, 100.0)),
        Line(a=v(200.0, 100.0), b=v(0.0, 100.0)),
        Line(a=v(0.0, 100.0), b=v(0.0, 8.0)),
        Arc(
          center=v(8.0, 8.0),
          radius=8.0,
          start=3.141592653589793,
          sweep=3.141592653589793 / 2.0,
        ),
      ],
    },
    holes: [],
  }
  // the plate stays rounded down to where the bend starts, 4 mm in: the flange is as wide as
  // the plate is there
  let m = plate(rule(2.0, 2.0), round)
  let f = m.sheet.flange([edge(100.0, 0.0, 2.0)], height=20.0, feature="F4")
  let half = 8.0 * 3.0.sqrt() / 2.0
  let wide = 184.0 + 2.0 * half
  let pi = 3.141592653589793
  // what the two rounds take of the plate behind that
  let gone = 2.0 * (4.0 * 8.0 - (64.0 * pi / 12.0 + half * 4.0 / 2.0))
  let want = 2.0 * (96.0 * 200.0 - gone) +
    wide * (pi / 4.0 * (16.0 - 4.0) + 16.0 * 2.0)
  assert_true((volume_of(f) - want).abs() < 1.0e-9 * want)
  // a cut 30 wide over the plate from 30 in, the bend and all of the flange
  let tool = @extrude.extrude_region(
      @values.plane_xy,
      rect(40.0, -5.0, 70.0, 30.0),
      -1.0,
      50.0,
    ).brep
  guard @boolean.boolean(f.body, tool, Difference).body is Some(now) else {
    fail("nothing left")
  }
  let read = f.sheet.read_back(
    now,
    now.faces.mapi((i, _) => "N\{i}"),
    feature="F5",
  )
  let took = 30.0 * (2.0 * 26.0 + pi / 4.0 * (16.0 - 4.0) + 16.0 * 2.0)
  assert_true((volume_of(read) - (want - took)).abs() < 1.0e-9 * want)
  assert_true(
    (@tess.measure(read.body).area - @tess.measure(now).area).abs() < 1.0e-6,
  )
  let flat = read.sheet.unfold(feature="F6")
  let again = flat.sheet.refold(feature="F7")
  assert_true((volume_of(again) - volume_of(read)).abs() < 1.0e-9 * want)
}

///|
test "a pocket's panel" {
  let m = plate(rule(2.0, 2.0), rect(0.0, 0.0, 100.0, 60.0))
  let f = m.sheet.flange([edge(50.0, 0.0, 2.0)], height=20.0, feature="F3")
  let said = (r : @values.Region2, lo : Double, hi : Double) => {
    let tool = @extrude.extrude_region(@values.plane_xy, r, lo, hi).brep
    guard @boolean.boolean(f.body, tool, Intersection).body is Some(chip) else {
      fail("nothing taken")
    }
    f.sheet.pocket_in(chip).to_string() catch {
      e => e.to_string()
    }
  }
  assert_eq(said(disc(50.0, 30.0, 5.0), 1.0, 5.0), "0")
  // over the plate's edge
  assert_eq(said(rect(90.0, 20.0, 110.0, 40.0), 1.0, 5.0), "0")
  // on the bend, and on the flange from its end
  assert_true(said(rect(40.0, -5.0, 60.0, 30.0), 1.0, 3.0) != "0")
  assert_true(said(rect(40.0, -5.0, 60.0, 5.0), 15.0, 30.0) == "1")
}

///|
/// Recognize with no face picked and none skipped.
let whole_side : @sheetmetal.Faces = OneSide(face=None, skip=[])
