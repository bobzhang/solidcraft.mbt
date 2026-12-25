// Ruled Surface: the tests of crates/kernel-solidcore/src/surface_ruled.rs that look at the far curves. The
// original lofts its skins; here each is a cubic net with a knot repeated to its degree at the middle, as its
// lofts have, and the cup's saddle is a rational net of the same kind.

///|
/// A cubic skin over two spans of x, 0 to 300 to 600, whose sections are arcs of ellipses up to `reach`.
fn skin_with_a_joint(
  radii : Array[(Double, Double)],
  reach : Double,
) -> @brep.Brep raise {
  // each section as a cubic Bézier through the arc's thirds, near enough: only the joint matters
  let section = (x : Double, r : (Double, Double)) => {
    let k = 4.0 / 3.0 * @det.tan(reach / 4.0)
    let (s, c) = @det.sin_cos(reach)
    [
      v3(x, 0.0, r.1),
      v3(x, r.0 * k, r.1),
      v3(x, r.0 * (s - k * c), r.1 * (c + k * s)),
      v3(x, r.0 * s, r.1 * c),
    ]
  }
  let own = radii.mapi((i, r) => section(300.0 * i.to_double(), r))
  // the spans along x, smooth at the middle: the slope there is the outer sections' difference
  let rows : Array[Array[@values.Vec3]] = [[], [], [], [], [], [], []]
  for j in 0..<4 {
    let (a, b, c) = (own[0][j], own[1][j], own[2][j])
    let slope = (c - a).scale(1.0 / 6.0)
    let third = v3(100.0, 0.0, 0.0)
    let col = [a, a + third, b - slope, b, b + slope, c - third, c]
    for i, p in col {
      rows[i].push(p)
    }
  }
  let u_knots = [0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0, 1.0]
  let v_knots = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let net = Net::new(1.0e-7)
  let corner = [
    net.point_at(rows[0][0]),
    net.point_at(rows[6][0]),
    net.point_at(rows[6][3]),
    net.point_at(rows[0][3]),
  ]
  let along = (j : Int32) => {
    ({ knots: u_knots, points: rows.map(r => hp(r[j], 1.0)), } : Form)
  }
  let across = (i : Int32) => {
    ({ knots: v_knots, points: rows[i].map(p => hp(p, 1.0)), } : Form)
  }
  let unit = (0.0, 1.0)
  net.ringed(
    Spline(u_knots~, v_knots~, points=rows),
    Some((unit, unit)),
    [
      (
        along(0),
        (corner[0], corner[1]),
        true,
        uv_line(v2(0.0, 0.0), v2(1.0, 0.0), unit),
      ),
      (
        across(6),
        (corner[1], corner[2]),
        true,
        uv_line(v2(1.0, 0.0), v2(1.0, 1.0), unit),
      ),
      (
        along(3),
        (corner[3], corner[2]),
        false,
        uv_line(v2(0.0, 1.0), v2(1.0, 1.0), unit),
      ),
      (
        across(0),
        (corner[0], corner[3]),
        false,
        uv_line(v2(0.0, 0.0), v2(0.0, 1.0), unit),
      ),
    ],
    { origins: [], change: Generated, },
  )
  net.made().body
}

///|
fn joints_of(c : Form) -> Array[Double] {
  let out = []
  for i in 1..<(c.knots.length() - 1) {
    let t = c.knots[i]
    if t > c.knots[0] &&
      t < c.knots[c.knots.length() - 1] &&
      !out.contains(t) &&
      c.knots.filter(x => x == t).length() >= c.degree() {
      out.push(t)
    }
  }
  out
}

///|
test "a_far_curve_is_smooth_where_its_edge_repeats_a_knot" {
  let skins = [
    // this skin leaves its edge straight down all along, where the original's fitted one turns: an exact strip
    (
      [(120.0, 120.0), (142.0, 142.0), (115.0, 115.0)],
      PI / 2.0,
      ([Normal] : Array[RuledMode]),
    ),
    ([(120.0, 100.0), (142.0, 130.0), (115.0, 90.0)], 1.2, [Normal, Tangent]),
  ]
  for skin in skins {
    let (radii, reach, modes) = skin
    let body = skin_with_a_joint(radii, reach)
    let (s, c) = @det.sin_cos(reach)
    let middle = v3(300.0, radii[1].0 * s, radii[1].1 * c)
    for mode in modes {
      let r : Ruled = {
        distance: 20.0,
        mode,
        flip: false,
        corners: Mitre,
        face: [0],
      }
      let (strips, _, _) = ruled_strips(body, [middle], r, [])
      guard strips is [strip] else { fail("one strip") }
      let own = ruled_base(body.edges[strip.edge], true)
      assert_eq(joints_of(own), [0.5])
      assert_true(joints_of(strip.base).is_empty())
      assert_eq(strip.base.points.length() + 1, own.points.length())
      assert_eq(strip.top.knots, strip.base.knots)
      assert_true(strip.base.along(0.5).0.dist(middle) < 1.0e-9)
      let sides = (f : Form) => {
        (f.along(0.5 - 1.0e-9).1, f.along(0.5 + 1.0e-9).1)
      }
      let (before, after) = sides(strip.base)
      assert_true(
        before.cross(after).len() <= 1.0e-6 * before.len() * after.len(),
      )
      let (far_before, far_after) = sides(strip.top)
      assert_true(
        far_before.cross(far_after).len() <=
        1.0e-6 * far_before.len() * far_after.len(),
      )
      assert_true(far_before.dot(far_after) > 0.0)
      let ratio = before.len() / after.len()
      let far_ratio = far_before.len() / far_after.len()
      assert_true((far_ratio - ratio).abs() <= 1.0e-6 * ratio)
      let made = ruled_surface(body, [middle], r, []).body
      made.validate_built()
      assert_eq(made.faces.length(), 1)
      // handles for the edge's own knots: taken as they are, on those knots
      let old = Array::makei(own.points.length() - 2, i => {
        v3((i + 1).to_double(), 0.0, 0.0)
      })
      let (kept, _, _) = ruled_strips(body, [middle], r, [Some(old)])
      assert_eq(kept[0].top.knots, own.knots)
      for i, p in old {
        assert_true(plain(kept[0].top.points[i + 1]).dist(p) < 1.0e-12)
      }
    }
  }
}

///|
/// Lifting every handle by 1 gives the far curve those points and the same corners.
test "a_strip_off_a_curved_face_is_ruled_to_its_far_curve" {
  let body = skin_with_a_joint(
    [(120.0, 100.0), (142.0, 130.0), (115.0, 90.0)],
    1.2,
  )
  let (s, c) = @det.sin_cos(1.2)
  let edge = [v3(300.0, 142.0 * s, 130.0 * c)]
  let r : Ruled = {
    distance: 3.0,
    mode: Normal,
    flip: false,
    corners: Mitre,
    face: [],
  }
  let (strips, _, _) = ruled_strips(body, edge, r, [])
  let before = strips[0].top.points.map(plain)
  let lifted = before[1:before.length() - 1]
    .to_owned()
    .map(p => p + v3(0.0, 0.0, 1.0))
  let made = ruled_surface(body, edge, r, [Some(lifted)]).body
  made.validate_built()
  let (moved, _, _) = ruled_strips(body, edge, r, [Some(lifted)])
  let after = moved[0].top.points.map(plain)
  assert_eq(after.length(), lifted.length() + 2)
  assert_eq(after[0], before[0])
  assert_eq(after[after.length() - 1], before[before.length() - 1])
  for i in 0..<=32 {
    let p = moved[0].top.along(i.to_double() / 32.0).0
    let mut near = @double.infinity
    for e in made.edges {
      let (a, b) = e.interval
      let (_, d) = nearest_on(e.parameters(), (a, b), p)
      near = fmin(near, d)
    }
    assert_true(near < 1.0e-6)
  }
  let rose = moved[0].top.along(0.5).0.dist(strips[0].top.along(0.5).0)
  assert_true(rose > 0.1)
  assert_true(
    try ruled_strips(body, edge, r, [Some([v3(0.0, 0.0, 0.0)])]) catch {
      e =>
        e.to_string() ==
        "edge 1 of the chain takes \{lifted.length()} far-curve handles"
    } noraise {
      _ => false
    },
  )
}
