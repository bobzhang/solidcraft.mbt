// The geometry of cams: the tests of `crates/doc/src/joints_cam.rs`.

///|
fn round_outline(c : @values.Vec2, r : Double, n : Int32) -> Outline {
  @geom.Ring::new(
    Array::makei(n, k => {
      c + at_angle(TAU * k.to_double() / n.to_double()).scale(r)
    }),
  )
}

///|
fn sin(a : Double) -> Double {
  @det.sin_cos(a).0
}

///|
fn cos(a : Double) -> Double {
  @det.sin_cos(a).1
}

///|
fn sq(v : Double) -> Double {
  v * v
}

///|
fn is_near(got : Double?, want : Double, by : Double) -> Bool {
  got is Some(v) && (v - want).abs() < by
}

///|
/// A disc of radius 30, its centre 10 from the axis: a knife on a line `h` from the axis stands at
/// 10 cos θ + √(30² - (h - 10 sin θ)²), a roller of 5 as a knife on a disc of 35, a flat face at
/// 10 cos θ + 30.
test "a sliding follower rides an eccentric disc" {
  let (e, r) = (10.0, 30.0)
  let outline = round_outline(@values.vec2(e, 0.0), r, 4096)
  for k in 0..<72 {
    let th = TAU * k.to_double() / 72.0 - 0.3
    let d = turned(@values.vec2(1.0, 0.0), -th)
    for h in [0.0, 6.0, -12.0] {
      let g = turned(@values.vec2(0.0, h), -th)
      for roller in [0.0, 5.0] {
        let want = e * cos(th) + (sq(r + roller) - sq(h - e * sin(th))).sqrt()
        assert_true(
          is_near(
            first_contact_along(outline, g, d, roller, false),
            want,
            1.0e-4,
          ),
        )
      }
    }
    assert_true(
      is_near(
        first_contact_along(outline, @values.vec2(0.0, 0.0), d, 0.0, true),
        e * cos(th) + r,
        1.0e-4,
      ),
    )
  }
  for roller in [0.0, 5.0] {
    let past = first_contact_along(
      outline,
      @values.vec2(0.0, 50.0),
      @values.vec2(1.0, 0.0),
      roller,
      false,
    )
    assert_eq(past, None)
  }
}

///|
/// An arm of 50 about (-50, 40) with a roller of 5 on the same cam: the roller's centre is where the
/// arm's circle meets the one of 35 about the cam's centre, the first met from pointing away.
test "a swinging follower meets the circle a radius out" {
  let (e, r, roller) = (10.0, 30.0, 5.0)
  let (pivot, arm) = (@values.vec2(-50.0, 40.0), 50.0)
  let start = pivot.angle()
  for k in 0..<36 {
    let c = at_angle(TAU * k.to_double() / 36.0).scale(e)
    let outline = round_outline(c, r, 4096)
    let dv = c - pivot
    let l = dv.len()
    let a = (arm * arm - sq(r + roller) + l * l) / (2.0 * l)
    let m = pivot + dv.scale(a / l)
    let n = dv.perp().scale((arm * arm - a * a).sqrt() / l)
    for turn in [1.0, -1.0] {
      let swept = (p : @values.Vec2) => {
        rem_euclid(turn * ((p - pivot).angle() - start), TAU)
      }
      let swing = Swing::{ outline, pivot, arm, r: roller, start, turn, }
      assert_true(
        is_near(swing.first(), fmin(swept(m + n), swept(m - n)), 1.0e-5),
      )
    }
  }
}

///|
fn outline_of(points : Array[(Double, Double)]) -> Outline {
  @geom.Ring::new(points.map(p => @values.vec2(p.0, p.1)))
}

///|
/// A C whose two arms both cross the tip's circle: resting on the second arm, it stays there.
test "a swinging follower stays on the part it rides" {
  let outline = outline_of([
    (-10.0, 20.0),
    (30.0, 20.0),
    (30.0, 14.0),
    (-4.0, 14.0),
    (-4.0, -14.0),
    (30.0, -14.0),
    (30.0, -20.0),
    (-10.0, -20.0),
  ])
  let swing = Swing::{
    outline,
    pivot: @values.vec2(40.0, 0.0),
    arm: 22.0,
    r: 0.0,
    start: 0.0,
    turn: 1.0,
  }
  let on = (t : Double) => sin(t) * 22.0
  let first = swing.first().unwrap()
  let second = swing
    .touches()
    .iter()
    .find_first(t => on(t) < 0.0 && t > first)
    .unwrap()
  assert_true(on(first) > 0.0 && second > first)
  assert_true(is_near(swing.next(second, 1.0e-9), second, 1.0e-12))
  // A knife on an edge touches it; just inside, it is in it.
  let square = outline_of([(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)])
  let knife = Swing::{
    outline: square,
    pivot: @values.vec2(0.0, -4.0),
    arm: 3.0,
    r: 0.0,
    start: HALF_PI,
    turn: 1.0,
  }
  assert_false(knife.overlaps(0.0, 1.0e-9))
  assert_true({ ..knife, arm: 3.01, }.overlaps(0.0, 1.0e-9))
  // A small outline far from the origin keeps its area.
  let far = @geom.Ring::new(
    square
    .iter()
    .map(p => p.scale(0.004) + @values.vec2(524288.0, 524288.0))
    .to_array(),
  )
  assert_true((area_in(far) - 6.4e-5).abs() < 1.0e-12)
  // An arm that can't reach, and one that starts on the cam.
  let disc = round_outline(@values.vec2(10.0, 0.0), 30.0, 512)
  let pivot = @values.vec2(-50.0, 40.0)
  let short = Swing::{
    outline: disc,
    pivot,
    arm: 5.0,
    r: 0.0,
    start: pivot.angle(),
    turn: 1.0,
  }
  assert_eq(short.first(), None)
  let on_it = Swing::{
    ..short,
    pivot: @values.vec2(10.0, 0.0),
    arm: 10.0,
    start: 0.0,
  }
  assert_eq(on_it.first(), None)
}

///|
/// An arm whose touch goes away in the middle of the turn and lands on another lobe jumps, though
/// it comes back after the turn.
test "a follower that jumps is refused" {
  let around = (outline : Outline, pivot : @values.Vec2, arm : Double) => {
    let start = pivot.angle()
    over_a_turn(
      (u, before) => {
        let q = -TAU * u / 360.0
        let swing = Swing::{
          outline,
          pivot: turned(pivot, q),
          arm,
          r: 0.0,
          start: start + q,
          turn: 1.0,
        }
        let found = match before {
          None => swing.first()
          Some(v) => swing.next(v, 1.0e-9)
        }
        guard found is Some(t) else { raise cam_error("misses") }
        t
      },
      true,
      1.0e-6,
    ).length()
  }
  let lobes = @geom.Ring::new(
    Array::makei(240, k => {
      let t = TAU * k.to_double() / 240.0
      at_angle(t).scale(28.0 + 2.0 / 3.0 + 13.0 * cos(3.0 * t))
    }),
  )
  let said = try {
    ignore(around(lobes, @values.vec2(35.0, 0.0), 20.0))
    ""
  } catch {
    Invalid(why) => why
    _ => "?"
  }
  assert_true(said.contains("jump"))
  let disc = round_outline(@values.vec2(10.0, 0.0), 30.0, 2048)
  assert_eq(around(disc, @values.vec2(-50.0, 40.0), 50.0), 361)
}

///|
test "a table reads smoothly between its samples" {
  let table = Array::makei(CAM_SAMPLES, k => cos(TAU * k.to_double() / 360.0))
  for x in [0.0, 0.0123, 1.0, 3.1, -2.5, 6.2, 40.0, -1.0e5] {
    assert_true((lift_at(table, x) - cos(x)).abs() < 1.0e-6)
  }
  assert_true(lift_at([], 1.0).is_nan())
  assert_true(lift_at(table, @double.not_a_number).is_nan())
  assert_true(lift_at(table, @double.infinity).is_nan())
  // Flat up to a rise: never below it, nor past its top.
  let step = Array::makei(CAM_SAMPLES, k => {
    if k >= 100 && k < 160 {
      30.0 + 0.9 * (k - 99).to_double()
    } else {
      30.0
    }
  })
  for k in 0..<36000 {
    let v = lift_at(step, TAU * k.to_double() / 36000.0)
    assert_true(v >= 30.0 - 1.0e-12 && v <= 84.0 + 1.0e-12)
  }
  assert_true(@values.is_finite(lift_at([2.0], 1.0e300)))
}

///|
fn plain_joint(
  id : Int32,
  name : String,
  kind : Kind,
  a : Int32,
  b : Int32,
) -> Joint {
  let side = (o : Int32) => {
    Origin::new(o.to_uint64(), Point(point=@values.vec3_zero, z=None, x=None))
  }
  Joint::new(id.to_uint64(), name, kind, side(a), side(b))
}

///|
fn plain_part(id : Int32, name : String, grounded : Bool) -> Part {
  {
    id: id.to_uint64(),
    name,
    component: id.to_uint64(),
    parent: 0,
    grounded,
    transform: Mat::identity(),
  }
}

///|
/// 1 is the frame, 2 the cam, 3 to 6 rigid joints to the guide 7, 8 the piston of a crank.
test "the guide is the side fewer moving joints from the frame" {
  let parts = (grounded : Int32) => {
    parts_only(
      Array::makei(10, i => plain_part(i + 1, "O\{i + 1}", i + 1 == grounded)),
    )
  }
  let joints = [
    plain_joint(1, "J1", Revolute, 1, 2),
    plain_joint(2, "J2", Rigid, 1, 3),
    plain_joint(3, "J3", Rigid, 3, 4),
    plain_joint(4, "J4", Rigid, 4, 5),
    plain_joint(5, "J5", Rigid, 5, 7),
    plain_joint(6, "J6", Slider, 8, 7),
    plain_joint(7, "J7", Revolute, 1, 9),
    plain_joint(8, "J8", Revolute, 9, 10),
    plain_joint(9, "J9", Revolute, 10, 8),
  ]
  let (cam, follower) = (joints[0], joints[5])
  let all = { ..Assembly::empty(), joints, }
  assert_false(parts(1).follower_is_b(all, cam, follower, 1, 2))
  // A guide joined only to the cam turns with it.
  let few = joints[:6].to_owned()
  few[1] = plain_joint(2, "J2", Rigid, 2, 3)
  let few = { ..all, joints: few, }
  let refused = Ok(parts(2).follower_is_b(few, cam, follower, 1, 2)) catch {
    e => Err(e)
  }
  assert_true(
    refused is Err(Invalid(why)) && why.contains("turns with the cam's profile"),
  )
}

///|
/// An outline picked on a part that slides, or on one the cam's joint doesn't turn.
test "a refusal names the part the outline is on" {
  let names : Map[UInt64, String] = {
    1: "Base",
    4: "Link4",
    5: "Component5",
    6: "Component6",
    7: "Component7",
  }
  let setting = {
    ..parts_only(
      [1, 4, 5, 6, 7].map(i => plain_part(i, "Occurrence\{i}", i == 1)),
    ),
    names,
  }
  let assembly = {
    ..Assembly::empty(),
    joints: [
      plain_joint(1, "Slider Joint1", Slider, 1, 6),
      plain_joint(2, "Revolute Joint1", Revolute, 1, 4),
      plain_joint(4, "Revolute Joint4", Revolute, 4, 5),
      plain_joint(7, "Rigid Joint7", Rigid, 1, 7),
    ],
  }
  let on = (occurrence : UInt64) => {
    CamProfile::Edges(occurrence~, picks=[@values.vec3_zero], names=[])
  }
  let said = (occurrence : UInt64) => {
    let same = Mat::identity()
    try {
      ignore(
        setting.cam_outline(
          assembly,
          assembly.joints[2],
          on(occurrence),
          same,
          same,
        ),
      )
      ""
    } catch {
      Invalid(why) => why
      _ => "?"
    }
  }
  assert_eq(
    said(6),
    "cam: the Cam joint must turn the part the profile is on; Revolute Joint4 turns Component5, while the profile is on Component6, which slides. Cams on sliding parts are not supported yet.",
  )
  assert_eq(
    said(7),
    "cam: the Cam joint must turn the part the profile is on; Revolute Joint4 turns Component5, while the profile is on Component7.",
  )
  let link = MotionLink::{
    a: 1,
    ia: 0,
    b: 4,
    ib: 0,
    ratio: 1.0,
    offset: 0.0,
    offset_expr: None,
    coupling: None,
    lift: [],
    carried_cam: false,
  }
  let cam = Cam::{ profile: on(6), follower: Knife, tip: None, reverse: false, }
  let slides = try {
    ignore(setting.cam_setup(assembly, link, cam))
    ""
  } catch {
    Invalid(why) => why
    _ => "?"
  }
  assert_eq(
    slides, "cam: cams on sliding parts are not supported yet (the cam turns on a revolute joint)",
  )
}
