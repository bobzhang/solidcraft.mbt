// Boundary surfaces through networks of curves: from the original's
// crates/engine/src/cmd/surface_boundary_tests.rs, the designs its commands would make. What it
// measures with `inspect.continuity` (the normals and the curvature across an edge) is measured
// in `surfaces`.

///|
fn network(
  id : Int32,
  u : Array[String],
  v : Array[String],
  more~ : String = "",
  join~ : Bool = false,
) -> String {
  let (operation, names) = if join {
    ("join", "")
  } else {
    ("new_body", "\"Net\"")
  }
  "{\"id\":\{id},\"name\":\"Net\{id}\",\"type\":\"surface_network\",\"u\":[\{u.join(",")}],\"v\":[\{v.join(",")}],\"operation\":\"\{operation}\",\"body_names\":[\{names}]\{more}}"
}

///|
fn some_edges(name : String, points : String, more~ : String = "") -> String {
  "{\"body\":\"\{name}\",\"edges\":[\{points}]\{more}}"
}

///|
/// A sketch of lines `l1` … and arcs `a1` … (centre, start, end, anticlockwise) on a plane.
fn drawn_on(
  id : Int32,
  origin : String,
  x : String,
  y : String,
  lines : Array[(Double, Double, Double, Double)],
  arcs~ : Array[(Double, Double, Double, Double, Double, Double)] = [],
) -> String {
  let points = []
  let curves = []
  let point = (a : Double, b : Double) => {
    points.push("{\"id\":\"p\{points.length()}\",\"pos\":[\{a},\{b}]}")
    points.length() - 1
  }
  for i, l in lines {
    let a = point(l.0, l.1)
    let b = point(l.2, l.3)
    curves.push(
      "{\"a\":\{a},\"b\":\{b},\"id\":\"l\{i + 1}\",\"type\":\"line\"}",
    )
  }
  for i, l in arcs {
    let c = point(l.0, l.1)
    let a = point(l.2, l.3)
    let b = point(l.4, l.5)
    curves.push(
      "{\"c\":\{c},\"a\":\{a},\"b\":\{b},\"id\":\"a\{i + 1}\",\"type\":\"arc\"}",
    )
  }
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[\{origin}],\"x_dir\":[\{x}],\"y_dir\":[\{y}]}},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
fn sheet_wall(
  id : Int32,
  sketch : Int32,
  curve : String,
  height : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Wall\{id}\",\"type\":\"surface_extrude\",\"sketch\":\{sketch},\"curves\":[\"\{curve}\"],\"extent\":{\"distance\":\"\{height}\",\"direction\":\"positive\",\"convention\":\"total_distance\"},\"whole_curves\":true,\"body_names\":[\"Sheet\"]}"
}

///|
fn net_area(model : @build.Model) -> Double raise {
  guard body(model, "Net").shape.brep is Some(brep) else { fail("no record") }
  assert_eq(brep.faces.length(), 1)
  @tess.measure(brep).area
}

///|
fn about(a : Double, b : Double, part : Double) -> Unit raise {
  assert_true((a - b).abs() <= part * b.abs(), msg="\{a} is not \{b}")
}

///|
/// The highest point of `Net`.
fn net_top(model : @build.Model) -> Double raise {
  guard body(model, "Net").shape.brep is Some(brep) else { fail("no record") }
  let mesh = @tess.tessellate(brep, Export(Fine))
  mesh.positions
  .iter()
  .fold(init=-1.0e9, (top, p) => if p.z > top { p.z } else { top })
}

///|
test "a network of 3D lines is a hyperbolic paraboloid" {
  let lines = space_lines(1, [
    "[[0,0,0],[10,0,0]]", "[[0,10,0],[10,10,10]]", "[[0,0,0],[0,10,0]]", "[[10,0,0],[10,10,10]]",
  ])
  let one = (id : String) => some_curves(1, [id])
  let model = @build.Model::open(
    design([lines, network(2, [one("w1"), one("w2")], [one("w3"), one("w4")])]),
  )
  made(model, 1)
  // Simpson's rule for the integral of sqrt(1 + (x/10)^2 + (y/10)^2) over the square
  let n = 200
  let h = 10.0 / n.to_double()
  let w = (k : Int32) => {
    if k == 0 || k == n {
      1.0
    } else if k % 2 == 1 {
      4.0
    } else {
      2.0
    }
  }
  let mut want = 0.0
  for i in 0..<=n {
    for j in 0..<=n {
      let (x, y) = (i.to_double() * h / 10.0, j.to_double() * h / 10.0)
      want += w(i) * w(j) * (1.0 + x * x + y * y).sqrt()
    }
  }
  about(net_area(model), want * h * h / 9.0, 1.0e-6)
  assert_eq(counts(body(model, "Net")), (1, 4, 4))
}

///|
test "four lines of planar sketches are a Coons patch" {
  // tests/kernel-cases/surfaces/cov-boundary-network-of-four-lines-hyperbolic-paraboloid
  let model = @build.Model::open(
    design([
      drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0, 0, 20, 0)]),
      drawn_on(2, "0,20,0", "1,0,0", "0,0,1", [(0, 10, 20, 0)]),
      drawn_on(3, "0,0,0", "0,1,0", "0,0,1", [(0, 0, 20, 10)]),
      drawn_on(4, "20,0,0", "0,1,0", "0,0,1", [(0, 0, 20, 0)]),
      network(5, [some_curves(1, ["l1"]), some_curves(2, ["l1"])], [
        some_curves(3, ["l1"]),
        some_curves(4, ["l1"]),
      ]),
    ]),
  )
  made(model, 4)
  about(net_area(model), 431.6148065766132, 1.0e-6)
}

///|
test "a network takes curves from several sketches" {
  let model = @build.Model::open(
    design([
      drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0, 0, 10, 0)]),
      drawn_on(2, "0,0,5", "1,0,0", "0,1,0", [(0, 10, 10, 10)]),
      network(3, [some_curves(1, ["l1"]), some_curves(2, ["l1"])], []),
    ]),
  )
  made(model, 2)
  about(net_area(model), 10.0 * 125.0.sqrt(), 1.0e-6)
}

///|
test "a boundary through a picked edge follows it through a parameter change" {
  let model = @build.Model::open(
    design(
      [
        drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0, 0, 10, 0)]),
        sheet_wall(2, 1, "l1", "H"),
        space_lines(3, ["[[0,3,12],[10,3,12]]"]),
        network(
          4,
          [some_edges("Sheet", "[5,0,5]"), some_curves(3, ["w1"])],
          [],
          more=",\"edge_names\":[\"F2:side:l1~3\"]",
        ),
      ],
      params="{\"name\":\"H\",\"expr\":\"5 mm\",\"unit\":\"mm\"}",
    ),
  )
  made(model, 3)
  let want = (h : Double) => 10.0 * (9.0 + (12.0 - h) * (12.0 - h)).sqrt()
  about(net_area(model), want(5.0), 1.0e-6)
  for h in [8.0, 2.0, 5.0] {
    model.set_parameter("H", "\{h} mm") |> ignore
    made(model, 3)
    about(net_area(model), want(h), 1.0e-6)
  }
}

///|
/// The quarter cylinder of radius 10 about x whose top edge is open at y = 10, z = 0, and a line
/// above it at (y, z).
fn cylinder_and_line(y : Double, z : Double) -> Array[String] {
  [
    drawn_on(1, "0,0,0", "0,1,0", "0,0,1", [], arcs=[(0, 0, 0, -10, 10, 0)]),
    sheet_wall(2, 1, "a1", "10"),
    space_lines(3, ["[[0,\{y},\{z}],[10,\{y},\{z}]]"]),
  ]
}

///|
test "a network joins the body of its edge" {
  for g in ["g0", "g1", "g2"] {
    let edge = some_edges("Sheet", "[5,10,0]", more=",\"continuity\":\"\{g}\"")
    let model = @build.Model::open(
      design(
        [
          ..cylinder_and_line(3.0, 12.0),
          network(4, [edge, some_curves(3, ["w1"])], [], join=true),
        ],
      ),
    )
    made(model, 3)
    assert_eq(model.own_bodies().length(), 1)
    assert_eq(counts(body(model, "Sheet")), (2, 7, 6))
  }
}

///|
test "a tangent strength is an expression" {
  let a = 193.0.sqrt()
  let want = (strength : Double) => {
    let t = strength * a
    if t > 24.0 {
      t * t / (4.0 * (t - 12.0))
    } else {
      12.0
    }
  }
  let model_of = (y : Double, strength : String) => {
    let edge = some_edges(
      "Sheet",
      "[5,10,0]",
      more=",\"continuity\":\"g1\"\{strength}",
    )
    @build.Model::open(
      design(
        [
          ..cylinder_and_line(y, 12.0),
          network(4, [edge, some_curves(3, ["w1"])], []),
        ],
        params="{\"name\":\"k\",\"expr\":\"2\",\"unit\":\"\"}",
      ),
    )
  }
  for
    c in [
      ("", 1.0),
      (",\"strength\":\"0.5\"", 0.5),
      (",\"strength\":\"k\"", 2.0),
      (",\"strength\":\"k + 0.2\"", 2.2),
      (",\"strength\":\"3\"", 3.0),
    ] {
    let model = model_of(3.0, c.0)
    made(model, 3)
    assert_true((net_top(model) - want(c.1)).abs() < 0.01)
  }
  for c in [("3", "3"), ("k + 0.5", "2.5")] {
    assert_eq(
      reason(model_of(10.0, ",\"strength\":\"\{c.0}\""), 3),
      "invalid input: U1: a tangent strength of \{c.1} would fold the surface; try a lower strength, about 1.9",
    )
  }
  assert_true(
    reason(model_of(3.0, ",\"strength\":\"2 mm\""), 3).has_prefix(
      "U1: tangent strength: ",
    ),
  )
}

///|
test "networks that can't be built say why" {
  let flat = drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [
    (0, 0, 10, 0),
    (0, 5, 10, 5),
    (0, 20, 10, 20),
    (10, 0, 4, 6),
  ])
  let block = box(2, "40,40,0", "10 10 10", "new_body")
  let one = (id : String) => some_curves(1, [id])
  let say = (u : Array[String], v : Array[String]) => {
    reason(@build.Model::open(design([flat, block, network(3, u, v)])), 2)
  }
  let (a, b) = (one("l1"), one("l2"))
  let missing = "{\"point\":[1,1,0],\"sketch\":1,\"curves\":[\"l1\"]}"
  for
    c in [
      (["{}", a], [], "U1 must be sketch curves, a body's edges or a point"),
      ([a, missing], [], "U2 must be sketch curves, a body's edges or a point"),
      (
        ["{\"curves\":[\"l1\"]}", a],
        [],
        "U1 needs the sketch its curves are in",
      ),
      (["{\"sketch\":1}", a], [], "U1 needs 1 to 1000 curves of its sketch"),
      ([one("nope"), a], [], "unknown curve `nope`"),
      ([some_edges("Nope", "[0,0,0]"), a], [], "unknown body `Nope`"),
      (["{\"body\":\"Box2\"}", a], [], "U1 needs points on the edges of Box2"),
      (
        [some_curves(1, ["l1", "l3"]), b],
        [],
        "U1: its curves must meet end to end in one chain",
      ),
      (
        [a],
        [],
        "invalid input: a boundary surface needs two curves in one direction, or crossing curves",
      ),
      (Array::make(65, a), [], "at most 64 curves each way"),
    ] {
    assert_eq(say(c.0, c.1), c.2)
  }
  assert_true(say([a, b], [one("l3"), one("l4")]).contains("don't meet"))
  // the two lines meet at (10, 0, 0) turning by 135 degrees
  assert_true(
    say([some_curves(1, ["l1", "l4"]), one("l3")], []).contains(
      "can't be fitted closely enough; its curves meet at (10, 0, 0) turning by 135.0°",
    ),
  )
  let join = design([flat, network(2, [a, b], [], join=true)])
  assert_eq(
    reason(@build.Model::open(join), 1),
    "join needs a curve on a body's edges: the surface is sewn into that body",
  )
}

///|
test "two curves meeting at a corner bound a face" {
  let quarter = 3.141592653589793 / 2.0
  for r in [15.0, 7.3] {
    for t0 in [0.1, 0.37, 1.0, 5.5] {
      let at = (t : Double) => (r * @det.cos(t), r * @det.sin(t))
      let (p, q) = (at(t0), at(t0 + quarter))
      let corner = "[\{p.0},\{p.1},0]"
      let far = "[\{2.0 * r * @det.cos(t0 - 0.4)},\{2.0 * r * @det.sin(t0 - 0.4)},\{3.3 * r}]"
      for side in ["[\{corner},\{far}]", "[\{far},\{corner}]"] {
        let model = @build.Model::open(
          design([
            drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
              (0, 0, p.0, p.1, q.0, q.1),
            ]),
            space_lines(2, [side]),
            network(3, [some_curves(1, ["a1"]), some_curves(2, ["w1"])], []),
          ]),
        )
        made(model, 2)
        assert_eq(counts(body(model, "Net")).0, 1)
      }
    }
  }
}

///|
test "a circle of four arcs is its flat disc" {
  let disc = drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
    (0, 0, 50, 0, 0, 50),
    (0, 0, 0, 50, -50, 0),
    (0, 0, -50, 0, 0, -50),
    (0, 0, 0, -50, 50, 0),
  ])
  let one = (id : String) => some_curves(1, [id])
  let model = @build.Model::open(
    design([disc, network(2, [one("a1"), one("a3")], [one("a2"), one("a4")])]),
  )
  made(model, 1)
  about(net_area(model), 2500.0 * 3.141592653589793, 1.0e-6)
}

///|
test "a boundary surface and a loft on one arc are sewn along it" {
  let half = (id : Int32, x : Int32) => {
    drawn_on(id, "\{x},0,0", "0,1,0", "0,0,1", [], arcs=[
      (0, 5.5, 0, 19.3, 0, -8.3),
    ])
  }
  let (c, s) = (1.5254923566139873, 0.9839315653407356)
  let back = drawn_on(3, "-9,0,0", "0,1,0", "0,0,1", [], arcs=[
    (c, s, 0, 10.856833919298804, 0, -8.888970788629825),
  ])
  let rails = drawn_on(4, "0,0,0", "1,0,0", "0,0,1", [
    (6, -8.3, -9, -8.888970788629825),
    (-9, 10.856833919298804, 6, 19.3),
  ])
  let model = @build.Model::open(
    design([
      half(1, 6),
      half(2, 60),
      back,
      rails,
      sheet_loft(5, [some_curves(1, ["a1"]), some_curves(2, ["a1"])], ""),
      network(6, [some_curves(4, ["l1"]), some_curves(4, ["l2"])], [
        some_curves(1, ["a1"]),
        some_curves(3, ["a1"]),
      ]),
      "{\"id\":7,\"name\":\"Sewn\",\"type\":\"stitch\",\"bodies\":[\"Net\",\"Skin\"],\"tolerance\":\"0.001\",\"allow_open\":true}",
    ]),
  )
  for i in 4..<7 {
    made(model, i)
  }
  assert_eq(model.own_bodies().length(), 1)
  let sewn = counts(body(model, "Net"))
  assert_eq((sewn.0, sewn.1), (2, 7))
}

///|
test "a network of drawn 3D splines states its distance from them" {
  let pi = 3.141592653589793
  let xs = [0.0, 20.0, 40.0, 60.0, 80.0, 100.0]
  let ys = [0.0, 20.0, 40.0]
  let at = (x : Double, y : Double) => {
    "[\{x},\{y},\{12.0 * @det.sin(pi * x / 100.0)}]"
  }
  let wires = [
    ..ys.map(y => "[\{xs.map(x => at(x, y)).join(",")}]"),
    ..xs.map(x => "[\{ys.map(y => at(x, y)).join(",")}]"),
  ]
  let one = (k : Int32) => some_curves(1, ["w\{k}"])
  let model = @build.Model::open(
    design([
      space_lines(1, wires),
      network(2, [one(1), one(2), one(3)], Array::makei(6, k => one(k + 4))),
    ]),
  )
  made(model, 1)
  let n = 2000
  let mut arch = 0.0
  for k in 0..<n {
    let c = 0.12 * pi * @det.cos(pi * (k.to_double() + 0.5) / n.to_double())
    arch += (1.0 + c * c).sqrt() * 100.0 / n.to_double()
  }
  about(net_area(model), 40.0 * arch, 5.0e-3)
  guard body(model, "Net").shape.brep is Some(brep) else { fail("no record") }
  assert_eq(brep.edges.length(), 4)
  let step = 20.0 / 24.0
  let sag = step * step * 12.0 * (pi / 100.0) * (pi / 100.0) / 8.0
  assert_true(brep.edges.all(e => e.tolerance < sag))
}

///|
test "rings given out of order run between the outer two" {
  let ring = (id : Int32, z : Int32) => {
    drawn_on(id, "0,0,\{z}", "1,0,0", "0,1,0", [], arcs=[(0, 0, 10, 0, -10, 0)])
  }
  let far = (order : Array[Int32]) => {
    let model = @build.Model::open(
      design([
        ring(1, 0),
        ring(2, 20),
        ring(3, 10),
        space_lines(4, ["[[10,0,0],[10,0,20]]", "[[-10,0,0],[-10,0,20]]"]),
        network(5, order.map(k => some_curves(k, ["a1"])), [
          some_curves(4, ["w1"]),
          some_curves(4, ["w2"]),
        ]),
      ]),
    )
    made(model, 4)
    about(net_area(model), 200.0 * 3.141592653589793, 1.0e-5)
    guard body(model, "Net").shape.brep is Some(brep) else { fail("no record") }
    let mut widest = 0.0
    for e in brep.edges {
      let (a, b) = e.vertices
      if (brep.vertices[a].point.z - 20.0).abs() < 1.0e-3 &&
        (brep.vertices[b].point.z - 20.0).abs() < 1.0e-3 &&
        e.tolerance > widest {
        widest = e.tolerance
      }
    }
    widest
  }
  let in_order = far([1, 3, 2])
  assert_true(in_order > 800.0.sqrt() * 1.0e-6)
  assert_true(far([1, 2, 3]) >= in_order)
}

///|
/// A sketch of one spline `s1` across YZ at `x`.
fn one_spline(
  id : Int32,
  x : Int32,
  points : Array[(Double, Double)],
  more : String,
) -> String {
  let saved = points.mapi((i, p) => "{\"id\":\"p\{i}\",\"pos\":[\{p.0},\{p.1}]}")
  let through = Array::makei(points.length(), i => i.to_string()).join(",")
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[\{x},0,0],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"points\":[\{saved.join(",")}],\"curves\":[{\"id\":\"s1\",\"type\":\"spline\",\"pts\":[\{through}]\{more}}],\"constraints\":[]}}"
}

///|
test "a bow that turns tightly into the keel lofts" {
  let bow = [(73.47, 1200.0), (55.96, -59.92), (49.44, -160.0), (0.0, -160.0)]
  let aft = [
    (0.0, -598.27),
    (677.78, -566.21),
    (1217.13, -396.47),
    (1650.0, 1200.0),
  ]
  let model = @build.Model::open(
    design([
      one_spline(1, 0, bow, ",\"control\":true,\"degree\":5"),
      one_spline(2, 5000, aft, ",\"degree\":3"),
      network(3, [some_curves(1, ["s1"]), some_curves(2, ["s1"])], []),
    ]),
  )
  made(model, 2)
  assert_eq(counts(body(model, "Net")), (1, 4, 4))
}

///|
/// `a_failed_spline_fit_keeps_its_cause`: two sections and two guides, the short one with fit
/// points where it meets the sections. A joint of a curve a rounding error inside its last
/// crossing stands for the end of the breaks, and the spaces of the two directions then differ.
/// The original gets there by following the links of those two points, which is not done here:
/// they are written where the links put them, the second 1e-13 further in.
test "a fit that fails says what it was and why" {
  let features = [
    "{\"id\":1,\"name\":\"Sketch1\",\"plane\":{\"base\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"flipped\"},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[207.22062355897035,91.79191711127821]},{\"id\":\"p2\",\"pos\":[415.2206235589703,91.79191711127822]},{\"id\":\"l1.end\",\"pos\":[415.2206235589703,99.79191711127822]},{\"id\":\"p8\",\"pos\":[410.4743181128717,94.19542085121768]},{\"id\":\"p9\",\"pos\":[409.49846242638324,85.74975980930114]},{\"id\":\"p10\",\"pos\":[413.6651687247728,81.93282019885578]},{\"id\":\"p11\",\"pos\":[415.0877794482614,79.21980123883027]},{\"id\":\"p12\",\"pos\":[414.56274493906056,77.1231842065882]},{\"id\":\"p13\",\"pos\":[413.04639277674056,76.33843286609705]},{\"id\":\"p7\",\"pos\":[407.53905274147263,75.79191711126265]},{\"id\":\"p30\",\"pos\":[349.33071485061396,91.79191711126265]},{\"id\":\"p31\",\"pos\":[349.33071485061396,75.79191711126265]},{\"id\":\"p48\",\"pos\":[407.53905274147263,91.79191711126265]},{\"id\":\"p54\",\"pos\":[349.33071485061396,85.4000904848714]},{\"id\":\"p55\",\"pos\":[349.33071485061396,83.06201042220043]}],\"curves\":[{\"a\":0,\"b\":1,\"id\":\"l2\",\"type\":\"line\"},{\"degree\":3,\"id\":\"s1\",\"pts\":[2,3,4,5,6,7,8,9],\"type\":\"spline\"},{\"a\":10,\"b\":11,\"id\":\"l16\",\"type\":\"line\"}],\"constraints\":[]},\"type\":\"sketch\"}",
    "{\"id\":27,\"name\":\"Plane2\",\"plane\":{\"line\":{\"curve\":\"l16\",\"sketch\":1,\"type\":\"sketch_curve\"},\"point\":{\"point\":\"p54\",\"sketch\":1,\"type\":\"sketch_point\"},\"type\":\"square_to_line\"},\"type\":\"construction_plane\"}",
    "{\"id\":28,\"name\":\"Sketch3\",\"plane\":{\"feature\":27,\"type\":\"construction\"},\"sketch\":{\"points\":[{\"id\":\"p5\",\"pos\":[-3.7007481317909205e-21,16.000000002705814]},{\"id\":\"p6\",\"pos\":[21.590677614410097,13.41314096413523]},{\"id\":\"p7\",\"pos\":[46.628088035678935,3.467403606771998]},{\"id\":\"p8\",\"pos\":[55.39820458984072,1.2378973314444564]},{\"id\":\"p9\",\"pos\":[59.672022725087714,0.552440218489233]},{\"id\":\"p10\",\"pos\":[60.2237754412385,0.330645790896657]},{\"id\":\"p1\",\"pos\":[60.40603473052778,0.0]}],\"curves\":[{\"degree\":3,\"id\":\"s1\",\"pts\":[0,1,2,3,4,5,6],\"type\":\"spline\"}],\"constraints\":[]},\"type\":\"sketch\"}",
    "{\"id\":29,\"name\":\"Plane3\",\"plane\":{\"line\":{\"curve\":\"l16\",\"sketch\":1,\"type\":\"sketch_curve\"},\"point\":{\"point\":\"p55\",\"sketch\":1,\"type\":\"sketch_point\"},\"type\":\"square_to_line\"},\"type\":\"construction_plane\"}",
    "{\"id\":30,\"name\":\"Sketch4\",\"plane\":{\"base\":{\"feature\":29,\"type\":\"construction\"},\"type\":\"flipped\"},\"sketch\":{\"points\":[{\"id\":\"p4\",\"pos\":[-2.220446049250313e-16,-15.99999999999989]},{\"id\":\"p5\",\"pos\":[14.600000000000001,-14.200000000000001]},{\"id\":\"p6\",\"pos\":[38.457004845336314,-5.684356886366148]},{\"id\":\"p7\",\"pos\":[57.9371325666453,-1.8579818629877178]},{\"id\":\"p8\",\"pos\":[60.69641152010827,-1.3863732559230812]},{\"id\":\"p9\",\"pos\":[62.73838243190767,-0.5877531496734826]},{\"id\":\"p1\",\"pos\":[63.04742849343302,0.0]}],\"curves\":[{\"degree\":3,\"id\":\"s1\",\"pts\":[0,1,2,3,4,5,6],\"type\":\"spline\"}],\"constraints\":[]},\"type\":\"sketch\"}",
    "{\"id\":37,\"name\":\"Plane6\",\"plane\":{\"line\":{\"curve\":\"l2\",\"sketch\":1,\"type\":\"sketch_curve\"},\"point\":{\"point\":\"p48\",\"sketch\":1,\"type\":\"sketch_point\"},\"type\":\"square_to_line\"},\"type\":\"construction_plane\"}",
    "{\"id\":38,\"name\":\"Sketch7\",\"plane\":{\"feature\":37,\"type\":\"construction\"},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[-3.0160673639055235,-3.883622918011135e-30]},{\"id\":\"p6\",\"pos\":[-1.8107810165200449,-2.6488075754807143]},{\"id\":\"p2\",\"pos\":[-0.8133061536209139,-6.39182662639125]},{\"id\":\"p7\",\"pos\":[-1.1616464990417747,-7.576543322919068]},{\"id\":\"p3\",\"pos\":[-1.8104493384990497,-8.729906689062219]},{\"id\":\"p8\",\"pos\":[-2.7488724111862584,-10.269928073727925]},{\"id\":\"p4\",\"pos\":[-3.297060611414542,-12.70078508294769]},{\"id\":\"p9\",\"pos\":[-2.8743186654383264,-14.582962236926079]},{\"id\":\"p10\",\"pos\":[-2.079698652712468,-15.597758028832752]},{\"id\":\"p5\",\"pos\":[0.0,-16.0]}],\"curves\":[{\"degree\":3,\"id\":\"s1\",\"pts\":[0,1,2,3,4,5,6,7,8,9],\"type\":\"spline\"}],\"constraints\":[]},\"type\":\"sketch\"}",
    "{\"body_names\":[\"Body5\"],\"id\":42,\"name\":\"Boundary3\",\"operation\":\"new_body\",\"type\":\"surface_network\",\"u\":[{\"curves\":[\"s1\"],\"sketch\":28},{\"curves\":[\"s1\"],\"sketch\":30}],\"v\":[{\"curves\":[\"s1\"],\"sketch\":1},{\"curves\":[\"s1\"],\"sketch\":38}]}",
  ]
  let model = @build.Model::open(design(features))
  let net = model.features()[features.length() - 1]
  assert_false(net.outcome is Made)
  inspect(
    net.reason().unwrap_or(""),
    content="the operation failed: boundary surface: the fit of the surface through the curves failed: the knot vector is not valid here",
  )
}
