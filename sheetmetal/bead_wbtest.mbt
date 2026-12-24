// The tests of crates/feature-sheet-metal/src/flat/bead_tests.rs, on a plate 1 thick whose chart
// lies where the world's axes do.

///|
fn rib(
  a : @values.Vec2,
  b : @values.Vec2,
  far : Bool,
  shape : BeadShape,
) -> Bead {
  { names: ("F1:", ":l0"), panel: 0, a, b, far, shape, }
}

///|
/// 2 deep and 10 wide, 45 degrees, radii 1, ramps 6 long.
let plain_rib : BeadShape = {
  depth: 2.0,
  width: 10.0,
  angle: PI / 4.0,
  base_radius: 1.0,
  crown_radius: 1.0,
  end_length: 6.0,
}

///|
fn rib_along_y(far : Bool, shape : BeadShape) -> Bead {
  rib(v2(50.0, 40.0), v2(50.0, 360.0), far, shape)
}

///|
test "the footprint is the width, the centreline and the base bends' setbacks" {
  let b = rib_along_y(false, plain_rib)
  let foot = b.plan(1.0).footprint(b)
  let (lo, hi) = box_of(foot.map(s => s.start()))
  let half = 5.0 + @det.tan(PI / 8.0)
  let past = @det.tan(@det.atan(2.0 / 6.0) / 2.0)
  assert_true((hi.x - lo.x - 2.0 * half).abs() < 1.0e-12)
  assert_true(((lo.x + hi.x) / 2.0 - 50.0).abs() < 1.0e-12)
  assert_true((lo.y - (40.0 - past)).abs() < 1.0e-12)
  assert_true((hi.y - (360.0 + past)).abs() < 1.0e-12)
}

///|
test "a folded bead has its 26 faces where their parts say" {
  for far in [false, true] {
    let b = rib_along_y(far, plain_rib)
    let net : Net = { vertices: [], edges: [], faces: [], }
    let place : @geom.Rigid3 = {
      x: v3(1.0, 0.0, 0.0),
      y: v3(0.0, 1.0, 0.0),
      z: v3(0.0, 0.0, 1.0),
      shift: v3(0.0, 0.0, 0.0),
    }
    let roles = net.form(b, 1.0, place)
    assert_eq(roles.length(), 26)
    assert_eq(net.faces.length(), 26)
    for i, r in roles {
      assert_true(roles.search(r) == Some(i))
    }
    let middle = (role : String) => {
      guard! roles.search(role) is Some(i)
      let mut sum = v3(0.0, 0.0, 0.0)
      let l = net.faces[i].loops[0]
      for u in l {
        sum = sum + net.edges[u.edge].middle
      }
      sum.scale(1.0 / l.length().to_double())
    }
    // the way out of the face it stands out of, whose height is 0 or the thickness
    let (on, way) = if far { (1.0, 1.0) } else { (0.0, -1.0) }
    let (raised, under) = if far {
      ("bottom", "top")
    } else {
      ("top", "bottom")
    }
    assert_true(((middle("crown." + raised).z - on) * way - 2.0).abs() < 1.0e-9)
    assert_true(((middle("crown." + under).z - on) * way - 1.0).abs() < 1.0e-9)
    // from the sheet's surface, which faces down, along +y: left is +x
    for side in ["top", "bottom"] {
      for part in ["base_bend", "flank", "crown_bend"] {
        assert_true(middle("left.\{part}.\{side}").x > 50.0)
        assert_true(middle("right.\{part}.\{side}").x < 50.0)
      }
      for part in ["base_bend", "ramp", "crown_bend"] {
        assert_true(middle("start.\{part}.\{side}").y < 200.0)
        assert_true(middle("end.\{part}.\{side}").y > 200.0)
      }
    }
  }
}

///|
test "sections that do not fit are refused" {
  let why = (b : Bead, t : Double) => {
    try {
      ignore(b.plan(t))
      ""
    } catch {
      Refused(why) => why
      _ => "?"
    }
  }
  let with_ = (shape : BeadShape) => why(rib_along_y(false, shape), 1.0)
  assert_true(
    with_({ ..plain_rib, depth: 0.5, }).contains("too shallow for its radii at"),
  )
  assert_true(with_({ ..plain_rib, width: 3.0, }).contains("leaves no crown"))
  assert_true(with_({ ..plain_rib, angle: 0.0, }).contains("between 0°"))
  assert_true(
    with_({ ..plain_rib, base_radius: 0.0, }).contains("radii must be at least"),
  )
  assert_true(
    with_({
      ..plain_rib,
      base_radius: 1.0e-3,
      crown_radius: 1.0e-3,
      angle: 0.01,
    }).contains("gentlest bend rises only"),
  )
  assert_true(
    with_({ ..plain_rib, crown_radius: 1.0e-10, }).contains(
      "radii must be at least 0.001 mm",
    ),
  )
  assert_true(
    with_({ ..plain_rib, depth: @double.not_a_number, }).contains(
      "finite sizes",
    ),
  )
  let short = rib(v2(50.0, 40.0), v2(50.0, 50.0), false, plain_rib)
  assert_true(why(short, 1.0).contains("a bead 10.0000 long is too short"))
  let none = rib(v2(50.0, 40.0), v2(50.0, 40.0), false, plain_rib)
  assert_eq(why(none, 1.0), "a bead's centreline has no length")
}

///|
test "an outline is placed against the footprint exactly" {
  let b = rib_along_y(false, plain_rib)
  let foot = b.plan(1.0).footprint(b)
  let half = 5.0 + @det.tan(PI / 8.0)
  let square = (x : Double, y : Double, s : Double) => {
    @values.Loop2::polygon([
      v2(x, y),
      v2(x + s, y),
      v2(x + s, y + s),
      v2(x, y + s),
    ]).segs
  }
  let ring = (x : Double) => @values.Loop2::circle(v2(x, 200.0), 3.0).segs
  let lies = (l : Array[@values.Seg2], near : Double) => {
    match footprint_against(foot, l, near) {
      Clear => "clear"
      Meets => "meets"
      Inside => "inside"
      Around => "around"
    }
  }
  assert_eq(lies(square(70.0, 100.0, 10.0), 0.0), "clear")
  assert_eq(lies(square(52.0, 100.0, 10.0), 0.0), "meets")
  assert_eq(lies(square(48.0, 100.0, 2.0), 0.0), "around")
  assert_eq(lies(square(30.0, 20.0, 360.0), 0.0), "inside")
  let hair = 5.0e-4
  assert_eq(lies(square(50.0 + half + hair, 100.0, 10.0), 0.0), "clear")
  assert_eq(lies(ring(50.0 + half + hair + 3.0), 0.0), "clear")
  assert_eq(lies(ring(50.0 + half - hair + 3.0), 0.0), "meets")
  assert_eq(lies(square(70.0, 100.0, 10.0), 10.0), "clear")
  assert_eq(lies(square(70.0, 100.0, 10.0), 15.0), "meets")
}

///|
test "the flank angle leaves the crown asked for" {
  assert_true((bead_flank_angle(2.0, 10.0, 6.0) - PI / 4.0).abs() < 1.0e-12)
  for crown in [10.0, -1.0] {
    let refused = try bead_flank_angle(2.0, 10.0, crown) catch {
      Refused(_) => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}
