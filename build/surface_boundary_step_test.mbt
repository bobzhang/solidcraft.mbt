// Boundary surfaces through a loop of sketch curves: from the original's
// crates/engine/src/cmd/surface_boundary.rs and surface_boundary_tests.rs, the designs its
// commands would make. The two sides' normals and curvature are measured in `surfaces`.

///|
fn boundary(id : Int32, curves : Array[String], more~ : String = "") -> String {
  let curves = curves.map(c => "\"\{c}\"").join(",")
  "{\"id\":\{id},\"name\":\"Net\{id}\",\"type\":\"surface_boundary\",\"sketch\":1,\"curves\":[\{curves}],\"body_names\":[\"Net\"]\{more}}"
}

///|
fn on_ground(
  lines : Array[(Double, Double, Double, Double)],
  arcs~ : Array[(Double, Double, Double, Double, Double, Double)] = [],
) -> String {
  drawn_on(1, "0,0,0", "1,0,0", "0,1,0", lines, arcs~)
}

///|
/// The lowest and the highest point of `Net`.
fn net_span(model : @build.Model) -> (@values.Vec3, @values.Vec3) raise {
  guard body(model, "Net").shape.brep is Some(brep) else { fail("no record") }
  let mesh = @tess.tessellate(brep, Export(Fine))
  let mut lo = mesh.positions[0]
  let mut hi = lo
  let least = (a : Double, b : Double) => if a < b { a } else { b }
  let most = (a : Double, b : Double) => if a > b { a } else { b }
  for p in mesh.positions {
    lo = @values.vec3(least(lo.x, p.x), least(lo.y, p.y), least(lo.z, p.z))
    hi = @values.vec3(most(hi.x, p.x), most(hi.y, p.y), most(hi.z, p.z))
  }
  (lo, hi)
}

///|
test "three and four curve loops are flat patches" {
  let triangle : Array[Array[(Double, Double, Double, Double)]] = [
    [(0, 0, 20, 0), (20, 0, 10, 15), (10, 15, 0, 0)],
    [(0, 0, 20, 0), (20, 0, 10, 15), (0, 0, 10, 15)],
    [(20, 0, 0, 0), (20, 0, 10, 15), (10, 15, 0, 0)],
    [(0, 0, 20, 0), (10, 15, 20, 0), (10, 15, 0, 0)],
  ]
  let square : Array[Array[(Double, Double, Double, Double)]] = [
    [(0, 0, 10, 0), (10, 0, 10, 10), (10, 10, 0, 10), (0, 10, 0, 0)],
    [(0, 0, 10, 0), (10, 10, 10, 0), (10, 10, 0, 10), (0, 0, 0, 10)],
  ]
  for c in [(triangle, 150.0), (square, 100.0)] {
    let (loops, want) = c
    for lines in loops {
      for order in ["g0", "g1", "g3"] {
        let names = lines.mapi((i, _) => "l\{i + 1}")
        let orders = names.map(_ => "\"\{order}\"").join(",")
        let model = @build.Model::open(
          design([
            on_ground(lines),
            boundary(2, names, more=",\"orders\":[\{orders}]"),
          ]),
        )
        made(model, 1)
        about(net_area(model), want, 1.0e-6)
      }
    }
  }
  // a square with a half circle for its top
  let model = @build.Model::open(
    design([
      on_ground([(0, 0, 10, 0), (10, 0, 10, 10), (0, 10, 0, 0)], arcs=[
        (5, 10, 10, 10, 0, 10),
      ]),
      boundary(2, ["l1", "l2", "a1", "l3"]),
    ]),
  )
  made(model, 1)
  about(net_area(model), 100.0 + 12.5 * 3.141592653589793, 2.0e-3)
}

///|
/// A side that a Break has cut in pieces is one side still.
test "a side in pieces is one side of a loop" {
  let model = @build.Model::open(
    design([
      on_ground([
        (0, 0, 4, 0),
        (4, 0, 7, 0),
        (7, 0, 10, 0),
        (10, 0, 10, 10),
        (10, 10, 0, 10),
        (0, 10, 0, 0),
      ]),
      boundary(2, ["l1", "l2", "l3", "l4", "l5", "l6"]),
    ]),
  )
  made(model, 1)
  about(net_area(model), 100.0, 1.0e-6)
}

///|
test "a crown raises the middle of a loop patch and keeps its edges" {
  let apex = 10.0 * 3.0.sqrt()
  let sketch = on_ground([
    (0, 0, 20, 0),
    (20, 0, 20, 20),
    (20, 20, 0, 20),
    (0, 20, 0, 0),
    (40, 0, 60, 0),
    (60, 0, 50, apex),
    (50, apex, 40, 0),
  ])
  let square = ["l1", "l2", "l3", "l4"]
  let flat = @build.Model::open(
    design([sketch, boundary(2, square, more=",\"crown\":0")]),
  )
  about(net_area(flat), 400.0, 1.0e-9)
  for crown in [0.5, -0.5] {
    let model = @build.Model::open(
      design([sketch, boundary(2, square, more=",\"crown\":\{crown}")]),
    )
    made(model, 1)
    assert_true(net_area(model) > 401.0)
    assert_eq(counts(body(model, "Net")), counts(body(flat, "Net")))
    let (lo, hi) = net_span(model)
    for d in [lo.x, lo.y, hi.x - 20.0, hi.y - 20.0] {
      assert_true(d.abs() < 1.0e-6)
    }
    let (near, far) = if crown > 0.0 { (lo.z, hi.z) } else { (-hi.z, -lo.z) }
    // The mesh has no vertex at the very top: it comes within a chord of it.
    assert_true(near > -1.0e-6 && far <= 20.4 + 1.0e-9 && far > 20.4 * 0.99)
  }
  let model = @build.Model::open(
    design([sketch, boundary(2, ["l5", "l6", "l7"], more=",\"crown\":1")]),
  )
  made(model, 1)
  assert_true(net_area(model) > 100.0 * 3.0.sqrt() + 1.0)
  let peak = 10.2 * 7.0.sqrt()
  let (lo, hi) = net_span(model)
  assert_true(lo.z > -1.0e-6 && hi.z <= peak + 1.0e-9 && hi.z > peak * 0.99)
}

///|
test "two curves are the sides of a flat strip" {
  let sketch = on_ground([(0, 0, 30, 0), (0, 20, 30, 20)])
  for more in ["", ",\"orders\":[\"g0\",\"g3\"],\"crown\":1.5,\"samples\":8"] {
    let model = @build.Model::open(
      design([sketch, boundary(2, ["l1", "l2"], more~)]),
    )
    made(model, 1)
    about(net_area(model), 600.0, 1.0e-9)
  }
}

///|
test "loops that can't be built say why" {
  let sketch = on_ground([
    (0, 0, 10, 0),
    (0, 5, 10, 5),
    (10, 0, 10, 5),
    (10, 5, 0, 5),
    (0, 5, 0, 0),
    (3, 3, 4, 4),
    (0, 8, 1, 9),
  ])
  let say = (curves : Array[String], more : String) => {
    reason(@build.Model::open(design([sketch, boundary(2, curves, more~)])), 1)
  }
  assert_eq(say(["l1", "nope"], ""), "unknown sketch curve `nope`")
  assert_eq(
    say(["l1"], ""),
    "a boundary runs through the middle of the loop: no patch can leave it",
  )
  assert_eq(
    say(["l1", "l3", "l4", "l5", "l7"], ""),
    "a loop patch takes three or four curves",
  )
  assert_eq(
    say(["l1", "l2"], ",\"crown\":5"),
    "invalid input: a boundary patch's crown must be between -0.9 and 3",
  )
  assert_eq(
    say(["l1", "l3", "l4", "l5"], ",\"crown\":5"),
    "invalid input: a patch's crown must be between -0.9 and 3",
  )
  assert_eq(
    say(["l1", "l2"], ",\"samples\":600"),
    "invalid input: a boundary patch needs 2 to 512 stations per boundary, 600 given",
  )
  assert_true(say(["l1", "l3", "l6"], "").contains("curve `l"))
}
