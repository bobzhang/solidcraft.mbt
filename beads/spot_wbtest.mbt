// The original's tests of spot welds, with their numbers
// (`crates/feature-weld/src/weld_spot_tests.rs` and `weld_fusion_tests.rs`).

///|
let looks : ReadOnlyArray[String] = [
  "marks", "ball", "marks_ball", "marks_pin", "pin", "dent",
]

///|
let up_axis : Vec3 = vec3(0.0, 0.0, 1.0)

///|
fn like(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-6 * b.abs()
}

///|
fn spot_pieces(
  look : String,
  thicknesses : Array[Double],
  d : Double,
  at~ : Vec3 = vec3(0.0, 0.0, 0.0),
  normal~ : Vec3 = up_axis,
) -> Array[Part] raise Refusal {
  SpotLayout::of(at, thicknesses, [], d, SpotStyle::of(look)).pieces(
    { at, normal, },
    None,
  )
}

///|
fn total(pieces : Array[Part]) -> Double raise {
  let mut sum = 0.0
  for p in pieces {
    p.brep.validate_built()
    sum += p.volume()
  }
  sum
}

///|
/// A flat ring between radii `a` and `b`, `h` high.
fn ring(a : Double, b : Double, h : Double) -> Double {
  PI * (b * b - a * a) * h
}

///|
fn cubed_root(x : Double) -> Double {
  x * x.sqrt()
}

///|
/// Between a face and a sphere's cap `rim` off it at radius `ro` and `middle` on the axis, from
/// radius `a` to `b`.
fn dish_zone(
  a : Double,
  b : Double,
  rim : Double,
  middle : Double,
  ro : Double,
) -> Double {
  let c = rim - middle
  let rs = (ro * ro + c * c) / (2.0 * c)
  let zc = middle + rs
  PI * zc * (b * b - a * a) +
  2.0 * PI / 3.0 * (cubed_root(rs * rs - b * b) - cubed_root(rs * rs - a * a))
}

///|
fn zone_volumes(look : String, d : Double) -> Array[Double] {
  let r = [0.0, 0.55 * d / 2.0, d / 2.0, 1.05 * d / 2.0]
  Array::makei(3, i => {
    if look == "dent" {
      dish_zone(r[i], r[i + 1], 0.04 * d, 0.004 * d, r[3])
    } else {
      ring(r[i], r[i + 1], 0.006 * d)
    }
  })
}

///|
/// The volume of all the bodies of a look on sheets `tu` over `tl`.
fn look_volume(look : String, tu : Double, tl : Double, d : Double) -> Double {
  let mut v = 0.0
  let ball = match look {
    "ball" => d / 2.0
    "marks_ball" => 0.6 * d / 2.0
    _ => 0.0
  }
  let beyond = (t : Double) => {
    let past = (ball - t).max(0.0)
    past * past * PI * (2.0 * ball + t) / 3.0
  }
  v += 4.0 / 3.0 * PI * ball * ball * ball - beyond(tu) - beyond(tl)
  let (r, dish) = match look {
    "marks_pin" => (0.55 * d / 2.0, 0.0)
    "pin" => (d / 2.0, 0.3)
    _ => (0.0, 0.0)
  }
  let cap = (t : Double) => {
    let c = (dish * t).min(r)
    PI * c * (3.0 * r * r + c * c) / 6.0
  }
  v += PI * r * r * (tu + tl) - cap(tu) - cap(tl)
  let one = zone_volumes(look, d).fold(init=0.0, (a, b) => a + b)
  for t in [tu, tl] {
    if look != "ball" || ball <= t {
      v += one
    }
  }
  v
}

///|
test "the marks lie on both outer faces as core, band and edge" {
  let got = spot_pieces("marks", [1.5, 1.0], 5.0)
  assert_eq(got.length(), 6)
  let want = zone_volumes("marks", 5.0)
  for i, piece in got {
    assert_true(like(piece.volume(), want[i % 3]))
    let (lo, hi) = piece.bounds()
    if i < 3 {
      assert_true((lo.z - 1.0).abs() < 1.0e-9)
    } else {
      assert_true((hi.z + 1.5).abs() < 1.0e-9)
    }
  }
}

///|
test "every look has its closed-form volume" {
  let sizes = [
    (1.0, 1.5, 5.0),
    (2.0, 2.0, 7.0),
    (1.0, 1.5, 40.0),
    (3.0, 3.0, 1.0),
    (1.0, 1.0, 0.05),
    (8.0, 8.0, 14.142135623730951),
    (1.0, 8.0, 14.142135623730951),
  ]
  for
    place in [
      (vec3(0.0, 0.0, 0.0), up_axis),
      (vec3(10.0, -3.0, 7.0), vec3(1.0, 2.0, -2.0).scale(1.0 / 3.0)),
    ] {
    for size in sizes {
      let (tu, tl, d) = size
      for look in looks {
        let got = total(
          spot_pieces(look, [tl, tu], d, at=place.0, normal=place.1),
        )
        assert_true(like(got, look_volume(look, tu, tl, d)))
      }
    }
  }
}

///|
test "a ball that does not reach a face gets marks there" {
  let d = 5.0 * (8.0 : Double).sqrt()
  let count = (tu : Double, tl : Double) => {
    spot_pieces("ball", [tl, tu], d).length()
  }
  assert_eq(count(8.0, 8.0), 7)
  assert_eq(count(1.0, 8.0), 4)
  assert_eq(count(1.0, 1.5), 1)
}

///|
test "a spot through a stack reaches both outer faces" {
  for t in [[1.0, 1.5, 1.0], [2.0, 0.8, 1.2, 3.0]] {
    let (first, last) = (t[0], t[t.length() - 1])
    let above = t[1:].fold(init=0.0, (a, b) => a + b)
    let least = t.fold(init=100.0, (a, b) => a.min(b))
    let d = 5.0 * least.sqrt()
    for look in ["marks", "marks_pin", "pin", "dent"] {
      let r = match look {
        "marks_pin" => 0.55 * d / 2.0
        "pin" => d / 2.0
        _ => 0.0
      }
      let want = look_volume(look, last, first, d) + PI * r * r * (above - last)
      assert_true(like(total(spot_pieces(look, t, d)), want))
    }
  }
}

///|
fn refusal_of(f : () -> Unit raise) -> String {
  try {
    f()
    ""
  } catch {
    Refused(why) => why
    _ => "?"
  }
}

///|
test "sizes a spot can't have are refused" {
  let nan = 0.0 / 0.0
  let why = (look : String, t : Array[Double], d : Double) => {
    refusal_of(() => ignore(spot_pieces(look, t, d)))
  }
  for t in [0.0, -1.0, nan, 1.0 / 0.0] {
    for stack in [[t, 1.0], [1.5, t], [1.5, 1.0, t]] {
      assert_true(why("marks", stack, 5.0) != "")
    }
    assert_true(why("marks", [1.5, 1.0], t) != "")
  }
  assert_true(why("marks", [1.5], 5.0) != "")
  for look in ["ball", "marks_ball"] {
    assert_eq(
      why(look, [1.5, 1.0, 1.0], 5.0),
      "a spot ball on more than two sheets",
    )
  }
  for look in looks {
    for
      size in [
        (1.0, 1.5, 1.0e200),
        (1.0e200, 1.5, 5.0),
        (1.0, 1.5, 1.0e-10),
        (1.0e-9, 1.5, 5.0),
      ] {
      assert_true(why(look, [size.1, size.0], size.2) != "")
    }
  }
}

///|
/// A 40 by 40 sheet from `z` up `t`, centred on the z axis.
fn sheet(z : Double, t : Double) -> Part raise {
  block(vec3(-20.0, -20.0, z), vec3(40.0, 40.0, t))
}

///|
fn block(corner : Vec3, size : Vec3) -> Part raise {
  Part::new("", @primitives.make_box(corner, size).brep)
}

///|
/// A block given in a frame at (0, 0, 1.5) turned `angle` round the y axis.
fn leaning_block(corner : Vec3, size : Vec3, angle : Double) -> Part raise {
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  extruded(
    {
      origin: vec3(0.0, 0.0, 1.5),
      x: vec3(c, 0.0, -s),
      y: vec3(0.0, 1.0, 0.0),
    },
    polygon([
      { x: corner.x, y: corner.y, },
      { x: corner.x + size.x, y: corner.y, },
      { x: corner.x + size.x, y: corner.y + size.y, },
      { x: corner.x, y: corner.y + size.y, },
    ]),
    corner.z,
    corner.z + size.z,
  )
}

///|
/// The site of a spot at `p` on the first sheet.
fn site(
  sheets : Array[Part],
  p : Vec3,
  d : Double,
  strict~ : Bool = true,
) -> Result[SpotSite, SpotWhy] raise {
  flat_site(sheets, sheets[0].face_at(p).unwrap(), p, d, strict)
}

///|
fn told(found : Result[SpotSite, SpotWhy]) -> String {
  match found {
    Ok(_) => ""
    Err(why) => why.text()
  }
}

///|
test "a spot's sheets come in stack order from the picked face" {
  let (a, b, c) = (sheet(0.0, 1.0), sheet(1.0, 2.0), sheet(3.0, 0.8))
  guard site([a, c, b], vec3(0.0, 0.0, 0.0), 5.0) is Ok(s) else {
    fail("no site")
  }
  assert_true(length(s.frame.normal - up_axis) < 1.0e-9)
  assert_true(length(s.frame.at - up_axis) < 1.0e-9)
  assert_eq(s.sheets.map(x => x.sheet), [0, 2, 1])
  for i, t in [1.0, 2.0, 0.8] {
    assert_true((s.sheets[i].thickness() - t).abs() < 1.0e-9)
  }
}

///|
test "sheets apart or overlapping are refused, or built as found" {
  let origin = vec3(0.0, 0.0, 0.0)
  let lower = sheet(0.0, 1.5)
  let apart = sheet(2.0, 1.0)
  let sunk = sheet(1.0, 1.0)
  assert_true(site([lower, apart], origin, 5.0) is Err(Apart(_)))
  assert_true(site([lower, sunk], origin, 5.0) is Err(Pressed(_)))
  guard site([lower, apart], origin, 5.0, strict=false) is Ok(s) &&
    s.faults is [Off(sheet=1, by~)] else {
    fail("no gap")
  }
  assert_true((by - 0.5).abs() < 1.0e-9)
  let layout = (look : String) => {
    SpotLayout::of(
      s.frame.at,
      s.sheets.map(x => x.thickness()),
      s.gaps,
      5.0,
      SpotStyle::of(look),
    )
  }
  let marks = layout("marks").pieces(s.frame, s.tilted)
  // the marks lie on the faces as they are, the ball in the middle of the gap
  assert_true((marks[0].bounds().0.z - 3.0).abs() < 1.0e-9)
  assert_true(marks[3].bounds().1.z.abs() < 1.0e-9)
  let ball = layout("marks_ball").pieces(s.frame, s.tilted)[0]
  // a ball of radius 1.5 less its cap past 1.25
  let past = 0.25 * 0.25 * PI * (3.0 + 1.25) / 3.0
  assert_true(like(ball.volume(), 4.0 / 3.0 * PI * 3.375 - past))
  guard site([lower, sunk], origin, 5.0, strict=false) is Ok(s) &&
    s.faults is [Into(sheet=1, by~)] else {
    fail("no overlap")
  }
  assert_true((by - 0.5).abs() < 1.0e-9)
  assert_true(
    site([lower, sheet(0.25, 1.0)], origin, 5.0, strict=false)
    is Err(Pressed(_)),
  )
}

///|
test "a tilted sheet takes a spot with its marks on the tilted face" {
  let origin = vec3(0.0, 0.0, 0.0)
  let lower = sheet(0.0, 1.5)
  let five = 5.0 * PI / 180.0
  let tilted = leaning_block(
    vec3(-20.0, -20.0, 0.0),
    vec3(40.0, 40.0, 1.0),
    five,
  )
  assert_true(
    told(site([lower, tilted], origin, 5.0)).has_suffix(
      "is not square to the spot's line",
    ),
  )
  guard site([lower, tilted], origin, 5.0, strict=false) is Ok(s) else {
    fail("no site")
  }
  assert_eq(s.faults.length(), 2)
  for fault in s.faults {
    guard fault is Leaning(sheet=1, angle~) else { fail("not leaning") }
    assert_true((angle - five).abs() < 1.0e-9)
  }
  guard s.tilted is Some(face) else { fail("not tilted") }
  assert_true(
    length(face.normal - vec3(@det.sin(five), 0.0, @det.cos(five))) < 1.0e-9,
  )
  let marks = SpotLayout::of(
    s.frame.at,
    s.sheets.map(x => x.thickness()),
    s.gaps,
    5.0,
    SpotStyle::of("marks"),
  ).pieces(s.frame, s.tilted)
  assert_true(like(marks[2].volume(), marks[5].volume()))
}

///|
test "a tilted face's room is measured from the line" {
  let origin = vec3(0.0, 0.0, 0.0)
  let sheets = [
    sheet(0.0, 1.5),
    leaning_block(vec3(-10.0, -10.0, 0.0), vec3(13.0, 20.0, 0.2), PI / 3.0),
  ]
  let why = told(site(sheets, origin, 5.0, strict=false))
  assert_true((fitting(why) - 3.0).abs() < 1.0e-6)
  guard site(sheets, origin, 2.9, strict=false) is Ok(s) else {
    fail("no site")
  }
  assert_true((s.room - 1.5).abs() < 1.0e-6)
  assert_eq(s.faults.length(), 2)
}

///|
/// The size a refusal names.
fn fitting(why : String) -> Double raise {
  guard why.find("at most ") is Some(at) else { fail("no size in: " + why) }
  let rest = why[at + 8:].to_owned()
  @string.parse_double(rest.split(" ").collect()[0])
}

///|
test "a stack that doesn't take the spot says why" {
  let origin = vec3(0.0, 0.0, 0.0)
  let (lower, upper) = (sheet(0.0, 1.5), sheet(1.5, 1.0))
  let aside = block(vec3(50.0, 0.0, 0.0), vec3(5.0, 5.0, 1.0))
  assert_eq(
    told(site([lower, upper, aside], origin, 5.0)),
    "the spot's line misses sheet 2",
  )
  assert_eq(
    told(site([lower, upper, sheet(-5.0, 1.0)], origin, 5.0)),
    "the spot's picked face is not an outer face: sheet 2 lies beyond it",
  )
  let face = upper.face_at(vec3(0.0, 0.0, 2.5)).unwrap()
  assert_eq(
    told(flat_site([upper, lower], face, vec3(30.0, 0.0, 2.5), 5.0, true)),
    "the spot's point is not on the picked face",
  )
  let small = block(vec3(-1.5, -1.5, 1.5), vec3(3.0, 3.0, 1.0))
  assert_true(
    told(site([lower, small], origin, 5.0)).has_suffix("at most 3 fits"),
  )
  // near the edge the marks' outer ring is drawn only as far as there is room
  guard site([lower, small], origin, 2.9) is Ok(s) else { fail("no site") }
  assert_true((s.room - 1.5).abs() < 1.0e-6)
  let style = SpotStyle::of("marks").within(2.9, s.room)
  let marks = SpotLayout::of(s.frame.at, [1.5, 1.0], [], 2.9, style).pieces(
    s.frame,
    None,
  )
  assert_eq(marks.length(), 6)
  for m in marks {
    assert_true(m.bounds().1.x <= 1.5 + 1.0e-6)
  }
}

///|
test "a fusion spot has its cap and its zone" {
  let origin = vec3(0.0, 0.0, 0.0)
  let sheets = [sheet(0.0, 1.0), sheet(1.0, 1.5)]
  guard site(sheets, origin, 3.0) is Ok(s) else { fail("no site") }
  for tapered in [false, true] {
    let (top, bottom) = if tapered { (1.5, 0.525) } else { (1.05, 1.05) }
    guard fusion_spot(s, 3.0, tapered) is [cap, zone] else {
      fail("not two bodies")
    }
    let (a, h) = (1.5, 0.24)
    assert_true(like(cap.volume(), PI * h * (3.0 * a * a + h * h) / 6.0))
    let l = 1.0 + FUSION_DEPTH * 1.5
    assert_true(
      like(
        zone.volume(),
        PI * l * (top * top + top * bottom + bottom * bottom) / 3.0,
      ),
    )
    let (lo, hi) = zone.bounds()
    assert_true(lo.z.abs() < 1.0e-9)
    assert_true((hi.z - l).abs() < 1.0e-9)
    assert_true((cap.bounds().0.z + h).abs() < 1.0e-9)
  }
}

///|
/// A cap of a sphere's shell about +z between radii `ri` and `ro`, out to the angle `cap`.
fn dome(ri : Double, ro : Double, cap : Double) -> Part raise {
  let at = (r : Double) => {
    ({ x: r * @det.sin(cap), y: r * @det.cos(cap), } : Vec2)
  }
  turned_round(vec3(0.0, 0.0, 0.0), up_axis, [
    Line(a={ x: 0.0, y: ri, }, b={ x: 0.0, y: ro, }),
    Arc(center={ x: 0.0, y: 0.0, }, radius=ro, start=PI / 2.0, sweep=-cap),
    Line(a=at(ro), b=at(ri)),
    Arc(center={ x: 0.0, y: 0.0, }, radius=ri, start=PI / 2.0 - cap, sweep=cap),
  ])
}

///|
/// A sector of a pipe's wall about z between radii `ri` and `ro`, 30 long.
fn shell(ri : Double, ro : Double, angle : Double) -> Part raise {
  let at = (r : Double) => {
    ({ x: r * @det.cos(angle), y: r * @det.sin(angle), } : Vec2)
  }
  extruded(
    along_z,
    {
      outer: {
        segs: [
          Line(a={ x: ri, y: 0.0, }, b={ x: ro, y: 0.0, }),
          Arc(center={ x: 0.0, y: 0.0, }, radius=ro, start=0.0, sweep=angle),
          Line(a=at(ro), b=at(ri)),
          Arc(center={ x: 0.0, y: 0.0, }, radius=ri, start=angle, sweep=-angle),
        ],
      },
      holes: [],
    },
    -15.0,
    15.0,
  )
}

///|
/// The direction at `polar` from +z, 1 round it.
fn radial(polar : Double) -> Vec3 {
  vec3(
    @det.sin(polar) * @det.cos(1.0),
    @det.sin(polar) * @det.sin(1.0),
    @det.cos(polar),
  )
}

///|
/// Between spheres of radii `a` and `b` round the origin, within `rho` of a line through it.
fn sphere_disc(a : Double, b : Double, rho : Double) -> Double {
  let cap = (r : Double) => r * r * r - cubed_root(r * r - rho * rho)
  2.0 * PI / 3.0 * (cap(b) - cap(a))
}

///|
/// A curved site on a dome of two shells, picked on its top `polar` off its middle; the upper
/// shell comes first.
fn on_dome(
  polar : Double,
  d : Double,
  lower_cap~ : Double = 0.5,
) -> (Array[Part], Result[SpotSite, SpotWhy]) raise {
  let sheets = [dome(51.5, 52.5, 0.5), dome(50.0, 51.5, lower_cap)]
  let out = radial(polar)
  let hit = sheets[0].hits_from(out.scale(60.0), -out)[0]
  (sheets, curved_site(sheets, hit.face, hit.point, d))
}

///|
fn pieces_on(
  sheets : Array[Part],
  site : SpotSite,
  d : Double,
  style : SpotStyle,
) -> Array[Part] raise {
  match curved_pieces(sheets, site, d, style) {
    Ok(pieces) => pieces
    Err(why) => fail(why.text())
  }
}

///|
/// The volume between a sphere of radius `rf` crossed by the axis and its tangent plane there,
/// from `a` to `b` off the axis.
fn sag_volume(rf : Double, s : Double, a : Double, b : Double) -> Double {
  s *
  (
    2.0 * PI / 3.0 * (cubed_root(rf * rf - a * a) - cubed_root(rf * rf - b * b)) -
    PI * rf * (b * b - a * a)
  )
}

///|
test "on a dome the marks, the pin, the ball and the dent are their closed form" {
  let d = 5.0
  let (sheets, found) = on_dome(0.25, d)
  guard found is Ok(site) else { fail(told(found)) }
  assert_true(length(site.frame.normal + radial(0.25)) < 1.0e-9)
  let h = 0.006 * d
  let radii = [0.0, 0.55 * d / 2.0, d / 2.0, 1.05 * d / 2.0]
  let marks = pieces_on(sheets, site, d, SpotStyle::of("marks"))
  assert_eq(marks.length(), 6)
  for i, m in marks {
    // the last sheet's outer face, the concave underside, comes first
    let (a, b) = if i < 3 { (50.0 - h, 50.0) } else { (52.5, 52.5 + h) }
    let z = i % 3
    assert_true(
      like(
        m.volume(),
        sphere_disc(a, b, radii[z + 1]) - sphere_disc(a, b, radii[z]),
      ),
    )
    m.brep.validate_built()
  }
  let pin = pieces_on(sheets, site, d, SpotStyle::of("marks_pin"))[0]
  assert_true(like(pin.volume(), sphere_disc(50.0, 52.5, 0.55 * d / 2.0)))
  let ball = pieces_on(sheets, site, d, SpotStyle::of("ball"))
  assert_eq(ball.length(), 1)
  let (r, off) = (d / 2.0, length(site.frame.at))
  let lens = (big : Double) => {
    let k = big + r - off
    PI *
    k *
    k *
    (
      off * off +
      2.0 * off * r -
      3.0 * r * r +
      2.0 * off * big +
      6.0 * r * big -
      3.0 * big * big
    ) /
    (12.0 * off)
  }
  assert_true(like(ball[0].volume(), lens(52.5) - lens(50.0)))
  let dent = pieces_on(sheets, site, d, SpotStyle::of("dent"))
  assert_eq(dent.length(), 6)
  for i, m in dent {
    let (rf, s) = if i < 3 { (50.0, -1.0) } else { (52.5, 1.0) }
    let (a, b) = (radii[i % 3], radii[i % 3 + 1])
    assert_true(
      like(
        m.volume(),
        dish_zone(a, b, 0.04 * d, 0.004 * d, radii[3]) - sag_volume(rf, s, a, b),
      ),
    )
  }
}

///|
test "a dome's rim limits a spot" {
  let (_, found) = on_dome(0.47, 5.0)
  let want = 2.0 * 50.0 * @det.sin(0.03)
  assert_true((fitting(told(found)) - want).abs() < 1.0e-6)
  assert_true(on_dome(0.47, 0.99 * want).1 is Ok(_))
  // 1.02 of the radius from the nearest rim: the marks' outer ring goes that far
  let d = 5.0
  let room = 1.02 * d / 2.0
  let polar = 0.5 - @det.asin(room / 51.5)
  let (sheets, found) = on_dome(polar, d, lower_cap=0.6)
  guard found is Ok(site) else { fail(told(found)) }
  assert_true((site.room - room).abs() < 1.0e-6)
  let style = SpotStyle::of("marks").within(d, site.room)
  let marks = pieces_on(sheets, site, d, style)
  let h = 0.006 * d
  let radii = [0.0, 0.55 * d / 2.0, d / 2.0, room]
  assert_eq(marks.length(), 6)
  for i, m in marks {
    let (a, b) = if i < 3 { (50.0 - h, 50.0) } else { (52.5, 52.5 + h) }
    let z = i % 3
    assert_true(
      like(
        m.volume(),
        sphere_disc(a, b, radii[z + 1]) - sphere_disc(a, b, radii[z]),
      ),
    )
  }
}

///|
test "dished marks a small pipe curves into are refused with a size that builds" {
  let sheets = [shell(2.0, 2.8, 2.5), shell(2.8, 3.6, 2.5)]
  let out = vec3(@det.cos(1.25), @det.sin(1.25), 0.0)
  let hit = sheets[0].hits_from(vec3(0.0, 0.0, 0.0), out)[0]
  let site = (d : Double) => {
    match curved_site(sheets, hit.face, hit.point, d) {
      Ok(site) => site
      Err(why) => fail(why.text())
    }
  }
  let style = SpotStyle::of("dent")
  guard curved_pieces(sheets, site(1.2), 1.2, style) is Err(why) else {
    fail("not refused")
  }
  let fits = fitting(why.text())
  assert_true(fits < 1.2 && fits > 0.0)
  let fits = fits - 1.0e-3
  assert_eq(pieces_on(sheets, site(fits), fits, style).length(), 6)
}

///|
test "a projection has its dimple on the picked face" {
  let sheets = [sheet(1.5, 1.0), sheet(0.0, 1.5)]
  let face = sheets[0].face_at(vec3(0.0, 0.0, 2.5)).unwrap()
  let places = [vec3(-10.0, 0.0, 2.5), vec3(10.0, 0.0, 2.5)]
  let want = [..zone_volumes("marks", 4.0), ..zone_volumes("dent", 4.0)]
  // touching, and half a millimetre apart
  for low in [sheets[1], sheet(-0.5, 1.5)] {
    let found = projections_on([sheets[0], low], face, places, 4.0)
    assert_eq(found.length(), 2)
    for one in found {
      assert_eq(one.0.length(), 6)
      for i, piece in one.0 {
        assert_true(like(piece.volume(), want[i]))
      }
    }
    assert_eq(
      found[0].1.length(),
      if physical_equal(low, sheets[1]) {
        0
      } else {
        1
      },
    )
  }
}
