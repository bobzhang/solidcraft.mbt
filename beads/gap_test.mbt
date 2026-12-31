// Fillets between two parts that don't quite touch: an 8 mm plate standing on a 5 mm base.

///|
const PI : Double = 3.141592653589793

///|
fn plate_on_base(z : Double, h : Double) -> Array[(String, @brep.Brep)] raise {
  [
    ("base", block([-30.0, -30.0, -5.0], [30.0, 30.0, 0.0])),
    ("plate", block([-4.0, -20.0, z], [4.0, 20.0, h + z])),
  ]
}

///|
/// The base's top and the plate's side that looks along +x.
fn base_and_side(
  parts : Array[(String, @brep.Brep)],
  z : Double,
) -> Array[@weld.Pick] raise {
  [
    face("base", parts[0].1, [0.0, 0.0, 1.0], [15.0, 0.0, 0.0]),
    face("plate", parts[1].1, [1.0, 0.0, 0.0], [4.0, 0.0, z]),
  ]
}

///|
fn apart(
  z : Double,
  legs : Double,
  standard~ : String = "iso2553_2019_a",
  band? : Double,
) -> (@weld.Settings, Array[(String, @brep.Brep)]) raise {
  let parts = plate_on_base(z, 40.0)
  let s = fillet([("z", legs)], base_and_side(parts, z + 14.0), edit=s => {
    ..flat_by_leg(s),
    symbol_standard: standard,
    tolerances: match band {
      Some(b) => { "gap": b }
      None => s.tolerances
    },
  })
  (s, parts)
}

///|
fn says(made : @beads.Built, words : String) -> Bool {
  texts(made).iter().any(t => t.contains(words))
}

///|
test "within the silent band the legs are as asked, past it they grow by the whole gap" {
  // ISO 5817 level C, 5 mm thick, a = 6 / √2: silent up to 0.5 + 0.2 a = 1.35
  for case in [(0.5, 6.0, false), (1.3, 6.0, false), (2.0, 8.0, true)] {
    let (gap, legs, grown) = case
    let (s, parts) = apart(gap, 6.0)
    let made = built(s, parts)
    assert_eq(made.beads.length(), 1)
    assert_true(near(volume(made.beads), legs * legs * 20.0, 1.0e-6))
    assert_eq(
      says(made, "both legs grow by the gap, from 6.00 to 8.00 mm"),
      grown,
    )
  }
  // AWS D1.1 7.21.1: past 1.6 mm the legs grow by the whole gap, up to 5 mm
  let (s, parts) = apart(3.0, 6.0, standard="aws_a2_4_2020")
  assert_true(near(volume(built(s, parts).beads), 1620.0, 1.0e-6))
}

///|
test "past the standard's limit the gap is refused, naming how far to close it" {
  // ISO: past level D, 1 + 0.3 a = 2.27
  let (s, parts) = apart(3.0, 6.0)
  assert_true(refusal(s, parts).contains("close it by 0.73 mm"))
  // AWS: past 5 mm, whatever the user's own silent band
  let (s, parts) = apart(5.5, 6.0, standard="aws_a2_4_2020", band=6.0)
  assert_false(refusal(s, parts).has_prefix("built"))
}

///|
test "legs shorter than a gap within the silent band are refused" {
  let (s, parts) = apart(4.0, 1.0, standard="aws_a2_4_2020", band=5.0)
  assert_false(refusal(s, parts).has_prefix("built"))
}

///|
test "an overlap is welded on the outer faces and told" {
  let (s, parts) = apart(-0.3, 6.0)
  let made = built(s, parts)
  assert_true(near(volume(made.beads), 720.0, 1.0e-6))
  assert_true(says(made, "One part reaches 0.30 mm into the other"))
}

///|
/// A box from `lo` to `hi`, turned by `degrees` about `axis` through `about`.
fn turned(
  lo : Array[Double],
  hi : Array[Double],
  about : Array[Double],
  axis : Array[Double],
  degrees : Double,
) -> @brep.Brep raise {
  let turn = (p : Vec3) => {
    @geom.rotate_about(p, at(about), at(axis), degrees * PI / 180.0)
  }
  let origin = turn(vec3(0.0, 0.0, 0.0))
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      { x: lo[0], y: lo[1], },
      { x: hi[0], y: lo[1], },
      { x: hi[0], y: hi[1], },
      { x: lo[0], y: hi[1], },
    ]),
    holes: [],
  }
  let plane : @values.Plane = {
    origin,
    x: turn(vec3(1.0, 0.0, 0.0)) - origin,
    y: turn(vec3(0.0, 1.0, 0.0)) - origin,
  }
  @extrude.extrude_region(plane, region, lo[2], hi[2]).brep
}

///|
let gap : Double = 0.5

///|
test "a leg past its face's oblique end is cut along it" {
  // a plate turned by 30° stands across the base and past it: at one end the leg on the base runs
  // 3 mm past its side, a wedge of tan 30° × legs² / 2 × legs / 3 less
  let parts = [
    ("base", block([-30.0, -30.0, -5.0], [30.0, 30.0, 0.0])),
    (
      "plate",
      turned(
        [-4.0, -60.0, gap],
        [4.0, 60.0, 40.0],
        [0.0, 0.0, 0.0],
        [0.0, 0.0, 1.0],
        30.0,
      ),
    ),
  ]
  let (c, s) = (@det.cos(PI / 6.0), 0.5)
  let line = [
    face("base", parts[0].1, [0.0, 0.0, 1.0], [15.0 * c, 15.0 * s, 0.0]),
    face("plate", parts[1].1, [c, s, 0.0], [4.0 * c, 4.0 * s, 20.0]),
  ]
  let made = built(fillet([("z", 6.0)], line, edit=flat_by_leg), parts)
  let want = 18.0 * 60.0 / c - s / c * 18.0 * 2.0
  inspect((volume(made.beads) - want).abs() <= 1.0e-6 * want, content="true")
}

///|
test "a leg past its rising face's leaning end is cut along it" {
  // a plate leaning by 30° along the joint, its foot cut flat
  let leaning = turned(
    [-4.0, -20.0, -20.0],
    [4.0, 20.0, 60.0],
    [0.0, 0.0, 0.0],
    [1.0, 0.0, 0.0],
    30.0,
  )
  let below = block([-60.0, -60.0, -40.0], [60.0, 60.0, gap])
  let parts = [
    ("base", block([-40.0, -40.0, -5.0], [40.0, 40.0, 0.0])),
    ("plate", op(leaning, below, Difference)),
  ]
  let line = [
    face("base", parts[0].1, [0.0, 0.0, 1.0], [15.0, 0.0, 0.0]),
    face("plate", parts[1].1, [1.0, 0.0, 0.0], [4.0, 0.0, 14.0]),
  ]
  let made = built(fillet([("z", 6.0)], line, edit=flat_by_leg), parts)
  let c = @det.cos(PI / 6.0)
  // the plate's side starts above the gap: the wedge cut off is of the leg from there on
  let leg = 6.0 - gap
  let want = 18.0 * 40.0 / c - 0.5 / c * leg * leg * leg / 6.0
  inspect((volume(made.beads) - want).abs() <= 1.0e-6 * want, content="true")
}

///|
test "an obtuse corner at a leaning plate's flat cut foot" {
  let leaning = turned(
    [-4.0, -20.0, -20.0],
    [4.0, 20.0, 60.0],
    [0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    34.0,
  )
  let below = block([-60.0, -30.0, -40.0], [60.0, 30.0, gap])
  let parts = [
    ("base", block([-30.0, -30.0, -5.0], [30.0, 30.0, 0.0])),
    ("plate", op(leaning, below, Difference)),
  ]
  let a = 34.0 * PI / 180.0
  let (c, s) = (@det.cos(a), @det.sin(a))
  // up the side that looks along -x
  let line = [
    face("base", parts[0].1, [0.0, 0.0, 1.0], [-20.0, 0.0, 0.0]),
    face("plate", parts[1].1, [-c, 0.0, s], [
      -4.0 * c + 20.0 * s,
      0.0,
      4.0 * s + 20.0 * c,
    ]),
  ]
  let made = built(fillet([("z", 6.0)], line, edit=flat_by_leg), parts)
  let want = 18.0 * c * 40.0
  inspect((volume(made.beads) - want).abs() <= 1.0e-6 * want, content="true")
}

///|
test "a tab proud of its slot takes legs up to its top and says so" {
  let plate = block([0.0, -20.0, -10.0], [40.0, 20.0, 0.0])
  for
    case in [
      (3.0, ("a", 3.0), 1.5, "4.24"),
      (4.5, ("z", 6.0), 2.0, "1.50 mm short"),
    ] {
    let (top, size, z, words) = case
    let parts = [
      ("tab", block([-8.3, -20.0, -20.0], [-0.3, 20.0, top])),
      ("plate", plate),
    ]
    let line = [
      face("tab", parts[0].1, [1.0, 0.0, 0.0], [-0.3, 0.0, z]),
      face("plate", plate, [0.0, 0.0, 1.0], [10.0, 0.0, 0.0]),
    ]
    let made = built(
      fillet([size], line, edit=s => { ..s, face: "flat", }),
      parts,
    )
    let (_, hi) = box_of(made.beads[0])
    assert_true(near(hi.z, top, 1.0e-6))
    assert_true(
      texts(made)
      .iter()
      .any(t => t.contains(words) && t.contains("tab") && t.contains("4.5.2.9")),
    )
  }
}

///|
test "a tab through a slot is welded round on top in one piece" {
  // T264: the four beads and a quarter turn at each corner
  let ring = 178.86246173744684
  let plate = block([-30.0, -30.0, -6.0], [30.0, 30.0, 0.0])
  for clearance in [0.0, 0.3] {
    let (x, y) = (10.0 + clearance, 3.0 + clearance)
    let parts = [
      ("plate", op(plate, block([-x, -y, -7.0], [x, y, 1.0]), Difference)),
      ("tab", block([-10.0, -3.0, -40.0], [10.0, 3.0, 3.0])),
    ]
    let line = []
    for n in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
      line.push(
        face("tab", parts[1].1, [n.0, n.1, 0.0], [10.0 * n.0, 3.0 * n.1, 1.5]),
      )
      line.push(
        face("plate", parts[0].1, [0.0, 0.0, 1.0], [20.0 * n.0, 15.0 * n.1, 0.0]),
      )
    }
    let made = built(fillet([("z", 2.5)], line, edit=flat_by_leg), parts)
    assert_eq(made.beads.length(), 1)
    assert_true(near(volume(made.beads), ring, 1.0e-6 * ring))
  }
}

///|
/// A block of 20 by 8 mm on a base 5 mm thick left of x = 0 and 2 mm thick right of it, and the
/// fillet along the block's two short sides.
fn on_step(
  right_top : Double,
  foot : Double,
  legs : Double,
) -> @beads.Built raise {
  let left = block([-30.0, -30.0, -5.0], [0.0, 30.0, 0.0])
  let right = block([0.0, -30.0, right_top - 2.0], [30.0, 30.0, right_top])
  let parts = [
    ("base", op(left, right, Union)),
    ("block", block([-10.0, -4.0, foot], [10.0, 4.0, foot + 40.0])),
  ]
  let line = [
    face("block", parts[1].1, [-1.0, 0.0, 0.0], [-10.0, 0.0, foot + 20.0]),
    face("base", parts[0].1, [0.0, 0.0, 1.0], [-20.0, 0.0, 0.0]),
    face("block", parts[1].1, [1.0, 0.0, 0.0], [10.0, 0.0, foot + 20.0]),
    face("base", parts[0].1, [0.0, 0.0, 1.0], [20.0, 0.0, right_top]),
  ]
  built(fillet([("z", legs)], line, edit=flat_by_leg), parts)
}

///|
test "one silent band sizes every bead alike" {
  // legs 2.5, both sides 0.6 apart: past the thin side's band, not the thick side's
  let made = on_step(0.0, 0.6, 2.5)
  assert_eq(made.beads.length(), 1)
  let (lo, hi) = box_of(made.beads[0])
  assert_true(near(lo.x, -13.1, 1.0e-6) && near(hi.x, 13.1, 1.0e-6))
  assert_true(says(made, "both legs grow by the gap, from 2.50 to 3.10 mm"))
}
