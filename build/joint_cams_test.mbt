// Cams: `crates/engine/src/cmd/joints_cam_tests.rs`. A disc whose centre is 10 mm from its axis puts
// a knife on a line `h` from the axis at 10 cos θ + √(R² - (h - 10 sin θ)²), a roller where a knife on
// a disc a radius larger would be, a flat face at 10 cos θ + R.

///|
/// The base (occurrence 51) is grounded; the cam (52) is a disc of radius `rc` about (10, 0) on the
/// joint `Cam` about Z, drawn in sketch 2. The others are drawn where they start. With `still` the cam
/// is grounded and the base turns.
fn cam_design(
  others : Array[(String, String)],
  still~ : Bool = false,
) -> (@build.Model, UInt64) raise {
  let features = StringBuilder()
  let components = StringBuilder()
  let occurrences = StringBuilder()
  for k, part in others {
    let id = k + 3
    features.write_string(
      ",{\"id\":\{id + 10},\"name\":\"F\{id}\",\"component\":\{id},\"operation\":\"new_body\",\"body_names\":[\"Body\{id}\"],\{part.1}}",
    )
    components.write_string(",{\"id\":\{id},\"name\":\"\{part.0}\"}")
    occurrences.write_string(
      ",{\"id\":\{id + 50},\"component\":\{id},\"parent\":0,\"name\":\"\{part.0}:1\",\"grounded\":\{part.0 == "Guide"},\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}",
    )
  }
  let text =
    #|{"format":"solidcraft/99","name":"cam","units":"mm","params":[{"name":"rc","expr":"30 mm","unit":"mm","model":false},{"name":"th","expr":"5 mm","unit":"mm","model":false}],"features":[{"id":1,"name":"Box1","component":1,"type":"box","corner":[-90,-90,-20],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"CamSketch","component":2,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"c1.center","pos":[10,0],"fixed":true}],"curves":[{"id":"c1","type":"circle","c":1,"r":30,"construction":false}],"constraints":[{"id":"d1","type":"radius","c":0,"value":30,"param":"rc"}],"counters":{"c":1,"d":1}}},{"id":3,"name":"Extrude3","component":2,"type":"extrude","sketch":2,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"th"},"body_names":["Body2"]}@F],"next_id":100,"components":[{"id":1,"name":"Base"},{"id":2,"name":"Cam"}@C],"occurrences":[{"id":51,"component":1,"parent":0,"name":"Base:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true},{"id":52,"component":2,"parent":0,"name":"Cam:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}@O]}
  let text = text
    .replace(old="@F", new=features.to_string())
    .replace(old="@C", new=components.to_string())
    .replace(old="@O", new=occurrences.to_string())
  let text = if still {
    text
    .replace(old="\"grounded\":true}", new="\"grounded\":@}")
    .replace(old="\"grounded\":false}", new="\"grounded\":true}")
    .replace(old="\"grounded\":@}", new="\"grounded\":false}")
  } else {
    text
  }
  let model = @build.Model::open(@utf8.encode(text))
  let cam = joined_as_built(model, Revolute, 51, 52, (0, 0, 0), (0, 0, 1))
  (model, cam)
}

///|
fn brick(
  corner : (Double, Double, Double),
  size : (Double, Double, Double),
) -> String {
  "\"type\":\"box\",\"corner\":[\{corner.0},\{corner.1},\{corner.2}],\"length\":\"\{size.0}\",\"width\":\"\{size.1}\",\"height\":\"\{size.2}\""
}

///|
/// A bar of 20 along X on the line y = `h`, its end at x = `tip`, sliding on the base (occurrence 53).
fn with_tappet(
  h : Double,
  tip : Double,
) -> (@build.Model, UInt64, UInt64) raise {
  let (model, cam) = cam_design([("Tappet", brick((tip, h - 2, 0), (20, 4, 5)))])
  let slider = joined_as_built(model, Slider, 51, 53, (0, h, 2.5), (1, 0, 0))
  (model, cam, slider)
}

///|
fn deg_sin(deg : Double) -> Double {
  @det.sin(deg * 3.141592653589793 / 180)
}

///|
fn deg_cos(deg : Double) -> Double {
  @det.cos(deg * 3.141592653589793 / 180)
}

///|
/// Where a knife stands on the disc of radius `r` turned by `deg`.
fn knife_at(deg : Double, h : Double, r : Double) -> Double {
  let off = h - 10 * deg_sin(deg)
  10 * deg_cos(deg) + (r * r - off * off).sqrt()
}

///|
/// A joint's value in degrees or mm.
fn value_of(model : @build.Model, id : UInt64) -> Double raise {
  let assembly = model.joints()
  let value = assembly.joint_values().get(id).unwrap()[0]
  if assembly.joint(id).unwrap().kind.is_angle(0) {
    value * 180 / 3.141592653589793
  } else {
    value
  }
}

///|
fn turn_to(model : @build.Model, joint : UInt64, deg : Double) -> Unit raise {
  let moved = model.drive_joint(joint, Index(0, deg.to_string()))
  assert_eq(moved.placed.solution.conflicts.length(), 0)
}

///|
fn on_sketch(
  model : @build.Model,
  follower? : @joints.Follower,
  tip? : @joints.Origin,
  flip? : Bool,
) -> @joints.NewCoupling raise {
  Cam(profile=Some(model.cam_sketch(2)), follower~, tip~, flip~)
}

///|
fn assert_near(
  got : Double,
  want : Double,
  by~ : Double = 1.0e-3,
) -> Unit raise {
  if !((got - want).abs() < by) {
    fail("\{got} is not \{want}")
  }
}

///|
/// Where a point of an occurrence that started where it is drawn is now.
fn place_now(
  model : @build.Model,
  occurrence : UInt64,
  p : @values.Vec3,
) -> @values.Vec3 raise {
  model.joint_setting().world(occurrence).point(p)
}

///|
test "a knife rides an eccentric disc" {
  for h in [0.0, 6.0] {
    let tip = knife_at(0, h, 30)
    let (model, cam, tappet) = with_tappet(h, tip)
    let made = model.couple_joints(cam, tappet, on_sketch(model))
    guard made.ride
      is Some({ reverse, off_axis: Some(off), travel: Some((lo, hi)), }) else {
      fail("no cam")
    }
    assert_eq((made.link, reverse), (0, false))
    assert_near(off, h, by=1.0e-9)
    // It stays where it is.
    assert_near(value_of(model, tappet), 0, by=1.0e-9)
    let mut least = @double.infinity
    let mut most = -least
    for k in 0..<3600 {
      let v = knife_at(k.to_double() / 10, h, 30)
      least = smaller(least, v)
      most = larger(most, v)
    }
    assert_near(hi - lo, most - least, by=2.0e-3)
    for deg in [30.0, 90, 135, 200, 300, -45, 400] {
      turn_to(model, cam, deg)
      let want = knife_at(deg, h, 30)
      assert_near(value_of(model, tappet), want - tip)
      let end = place_now(model, 53, @values.vec3(tip, h, 2.5))
      assert_near(end.x, want)
      assert_near(end.y, h, by=1.0e-9)
    }
  }
}

///|
/// The slider is 9 mm beside the tappet's line, the tappet its a side.
test "a follower on a guide of its own rides the line of its tip" {
  let h = 6.0
  let tip = knife_at(0, h, 30)
  let (model, cam) = cam_design([
    ("Guide", brick((70, 20, 0), (10, 10, 10))),
    ("Tappet", brick((tip, h - 2, 0), (20, 4, 5))),
  ])
  let slider = joined_as_built(
    model,
    Slider,
    54,
    53,
    (0, h + 9, 2.5),
    (1, 0, 0),
  )
  let at = @joints.Origin::new(
    54,
    Point(point=@values.vec3(tip, h, 2.5), z=None, x=None),
  )
  let made = model.couple_joints(cam, slider, on_sketch(model, tip=at))
  assert_near(made.ride.unwrap().off_axis.unwrap(), h, by=1.0e-9)
  for deg in [70.0, 160, 290] {
    turn_to(model, cam, deg)
    let end = place_now(model, 54, @values.vec3(tip, h, 2.5))
    assert_near(end.x, knife_at(deg, h, 30))
  }
}

///|
test "rollers and flat faces ride their circles" {
  let tip = knife_at(0, 0, 35)
  let (model, cam, tappet) = with_tappet(0, tip)
  let roller = on_sketch(model, follower=Roller(Expression("5 mm")))
  ignore(model.couple_joints(cam, tappet, roller))
  for deg in [60.0, 150, 250] {
    turn_to(model, cam, deg)
    assert_near(value_of(model, tappet), knife_at(deg, 0, 35) - tip)
  }
  let (model, cam, tappet) = with_tappet(3, 40)
  ignore(model.couple_joints(cam, tappet, on_sketch(model, follower=Flat)))
  for deg in [60.0, 150, 250] {
    turn_to(model, cam, deg)
    assert_near(value_of(model, tappet), 10 * deg_cos(deg) - 10)
  }
  // Its table is worked out again when the sketch changes.
  ignore(model.set_parameter("rc", "32 mm"))
  ignore(model.solve_joints())
  assert_near(value_of(model, tappet), 10 * deg_cos(250) - 8)
}

///|
test "picked edges give the sketch's table" {
  let at = (x : Double, y : Double, z : Double) => @values.vec3(x, y, z)
  let table = (pick : @values.Vec3?) => {
    let (model, cam, tappet) = with_tappet(0, 40)
    let coupling = match pick {
      None => on_sketch(model)
      Some(p) =>
        Cam(
          profile=Some(model.cam_edges(52, [p])),
          follower=None,
          tip=None,
          flip=None,
        )
    }
    ignore(model.couple_joints(cam, tappet, coupling))
    (model, cam, tappet, model.joints().links[0])
  }
  let (_, _, _, sketch) = table(None)
  let (model, cam, tappet, edges) = table(Some(at(10, 30, 5)))
  assert_eq((sketch.lift.length(), edges.lift.length()), (360, 360))
  for k, v in sketch.lift {
    assert_near(edges.lift[k], v)
  }
  assert_near(edges.offset, sketch.offset)
  assert_true(
    edges.coupling is Some(Cam({ profile: Edges(names=[name], ..), .. })) &&
    name != "",
  )
  // A thicker, larger cam: the edge is found at its new height, and its loop with it.
  ignore(model.set_parameter("rc", "32 mm"))
  ignore(model.set_parameter("th", "7 mm"))
  ignore(model.solve_joints())
  turn_to(model, cam, 90)
  assert_near(value_of(model, tappet), knife_at(90, 0, 32) - 40)
}

///|
/// Where circles of radius `r` about `p` and `s` about `q` meet.
fn circles_meet(
  p : (Double, Double),
  r : Double,
  q : (Double, Double),
  s : Double,
) -> Array[(Double, Double)] {
  let (dx, dy) = (q.0 - p.0, q.1 - p.1)
  let l = (dx * dx + dy * dy).sqrt()
  let a = (r * r - s * s + l * l) / (2 * l)
  let h = (r * r - a * a).sqrt()
  let (mx, my) = (p.0 + dx * a / l, p.1 + dy * a / l)
  [(mx - dy * h / l, my + dx * h / l), (mx + dy * h / l, my - dx * h / l)]
}

///|
fn in_a_turn(a : Double) -> Double {
  let turn = 6.283185307179586
  a - turn * (a / turn).floor()
}

///|
/// An arm of 50 about (-50, 40) with a roller of 5: its centre is where the arm's circle meets the one
/// of 35 about the cam's centre, the meeting it turns into first from pointing away from the axis.
test "a swinging roller rides its circle" {
  let pivot = (-50.0, 40.0)
  let angle = (p : (Double, Double)) => @det.atan2(p.1 - pivot.1, p.0 - pivot.0)
  let away = @det.atan2(pivot.1, pivot.0)
  let near = (a : Double) => {
    let a = in_a_turn(a + 3.141592653589793) - 3.141592653589793
    a
  }
  let centre = (deg : Double, turn : Double) => {
    let c = (10.0 * deg_cos(deg), 10.0 * deg_sin(deg))
    let both = circles_meet(pivot, 50, c, 35)
    let swept = (p : (Double, Double)) => in_a_turn(turn * (angle(p) - away))
    if swept(both[0]) < swept(both[1]) {
      both[0]
    } else {
      both[1]
    }
  }
  let both = circles_meet(pivot, 50, (10, 0), 35)
  let start = if near(angle(both[0]) - away).abs() <
    near(angle(both[1]) - away).abs() {
    both[0]
  } else {
    both[1]
  }
  let turn = if near(angle(start) - away) < 0 { -1.0 } else { 1.0 }
  let (model, cam) = cam_design([
    ("Arm", brick((start.0 - 2, start.1 - 2, 0), (4, 4, 5))),
  ])
  let arm = joined_as_built(model, Revolute, 51, 53, (-50, 40, 2.5), (0, 0, 1))
  let roller = @joints.Follower::Roller(Length(5))
  let refused = Err(
    model.couple_joints(cam, arm, on_sketch(model, follower=roller)),
  ) catch {
    e => Ok(e)
  }
  assert_true(
    refused is Ok(@joints.JointError::Invalid(why)) &&
    why.contains("needs `tip`"),
  )
  let tip = @joints.Origin::new(
    53,
    Point(point=@values.vec3(start.0, start.1, 2.5), z=None, x=None),
  )
  let made = model.couple_joints(
    cam,
    arm,
    on_sketch(model, follower=roller, tip~),
  )
  let ride = made.ride.unwrap()
  assert_eq((ride.reverse, ride.off_axis), (turn < 0, None))
  for deg in [40.0, 120, 210, 330] {
    turn_to(model, cam, deg)
    let want = centre(deg, turn)
    assert_near(
      value_of(model, arm),
      near(angle(want) - angle(start)) * 180 / 3.141592653589793,
    )
    let at = place_now(model, 53, @values.vec3(start.0, start.1, 2.5))
    assert_near(at.x, want.0)
    assert_near(at.y, want.1)
  }
  let table = model.joints().links[0].lift
  // The roller's round face picked gives where it touches and its radius: the same table.
  let (model, cam) = cam_design([
    (
      "Arm",
      "\"type\":\"cylinder\",\"base\":[\{start.0},\{start.1},0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"5\"",
    ),
  ])
  let arm = joined_as_built(model, Revolute, 51, 53, (-50, 40, 2.5), (0, 0, 1))
  let face = model.round_size(53, @values.vec3(start.0 + 5, start.1, 2.5))
  ignore(model.couple_joints(cam, arm, on_sketch(model, follower=Roller(face))))
  for k, v in model.joints().links[0].lift {
    assert_near(v, table[k], by=1.0e-6)
  }
}

///|
/// Why a cam is refused.
fn cam_refusal(act : () -> @joints.Linked raise) -> String {
  try {
    ignore(act())
    "made"
  } catch {
    @joints.JointError::Invalid(why) => why
    e => "\{e}"
  }
}

///|
test "what a cam can't be made from is refused" {
  let (model, cam, tappet) = with_tappet(0, 40)
  let before = model.save()
  let at = (x : Double, z : Double) => @values.vec3(x, 0, z)
  let said = (a : UInt64, b : UInt64, coupling : @joints.NewCoupling) => {
    cam_refusal(() => model.couple_joints(a, b, coupling))
  }
  assert_true(
    said(
      cam,
      tappet,
      Cam(
        profile=Some(model.cam_edges(52, [at(40, 5), at(40, 0)])),
        follower=None,
        tip=None,
        flip=None,
      ),
    ).contains("closed loop"),
  )
  assert_eq(
    said(tappet, cam, on_sketch(model)),
    "the cam (a) turns on a revolute joint",
  )
  assert_eq(said(cam, cam, on_sketch(model)), "couple two different joints")
  assert_true(
    said(cam, tappet, Cam(profile=None, follower=None, tip=None, flip=None)).has_prefix(
      "`profile` is required",
    ),
  )
  for radius in [@joints.Size::Length(-1), Expression("nope"), Length(1.0e300)] {
    assert_not_eq(
      said(cam, tappet, on_sketch(model, follower=Roller(radius))),
      "made",
    )
  }
  assert_eq(
    cam_refusal(() => {
      ignore(model.cam_sketch(2, index=7))
      fail("found")
    }),
    "the sketch has no such closed profile (an open curve makes none)",
  )
  assert_eq(model.save(), before)
  let (far, cam, tappet) = with_tappet(50, 0)
  assert_eq(
    cam_refusal(() => far.couple_joints(cam, tappet, on_sketch(far))),
    "cam: the follower's line misses the cam at some angles",
  )
}

///|
test "a cam is saved and opened with its table" {
  let (model, cam, tappet) = with_tappet(0, 40)
  let roller = on_sketch(model, follower=Roller(Length(2)))
  ignore(model.couple_joints(cam, tappet, roller))
  turn_to(model, cam, 30)
  let saved = model.save()
  let back = @build.Model::open(saved)
  assert_eq(back.joints().links, model.joints().links)
  assert_eq(back.joints().links[0].lift.length(), 360)
  turn_to(model, cam, 200)
  turn_to(back, cam, 200)
  assert_eq(back.joints().joints, model.joints().joints)
}

///|
test "a cam that is replaced keeps what it isn't given" {
  let tip = knife_at(0, 0, 35)
  let (model, cam, tappet) = with_tappet(0, tip)
  let roller = on_sketch(model, follower=Roller(Expression("5 mm")))
  ignore(model.couple_joints(cam, tappet, roller))
  turn_to(model, cam, 60)
  let now = () => {
    guard model.joints().links[0].coupling is Some(Cam(cam)) else {
      fail("not a cam")
    }
    cam
  }
  let first = now()
  let same = (flip : Bool?) => {
    model.couple_joints(
      cam,
      tappet,
      Cam(profile=None, follower=None, tip=None, flip~),
      replace=0,
    )
  }
  assert_eq(same(Some(true)).link, 0)
  let flipped = now()
  assert_eq({ ..flipped, reverse: first.reverse, }, first)
  assert_eq(first.follower, Roller(Expression("5 mm")))
  assert_not_eq(flipped.reverse, first.reverse)
  turn_to(model, cam, 60)
  let on_this_side = value_of(model, tappet)
  ignore(same(None))
  assert_eq(now(), flipped)
  turn_to(model, cam, 60)
  assert_near(value_of(model, tappet), on_this_side)
}

///|
fn smaller(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn larger(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The part that turns has the follower's guide. The joint's value is the cam's turn as that part sees
/// it, so the follower stands as on a turning cam. A guide on the cam's side would turn with the
/// outline.
test "a cam that stands still drives a follower on a turning part" {
  let h = 6.0
  let tip = knife_at(0, h, 30)
  let tappet = ("Tappet", brick((tip, h - 2, 0), (20, 4, 5)))
  let (model, turret) = cam_design([tappet], still=true)
  let slider = joined_as_built(model, Slider, 51, 53, (0, h, 2.5), (1, 0, 0))
  ignore(model.couple_joints(turret, slider, on_sketch(model)))
  for deg in [50.0, 140, 260] {
    turn_to(model, turret, deg)
    assert_near(value_of(model, slider), knife_at(deg, h, 30) - tip)
  }
  let (model, cam) = cam_design([tappet])
  let on_cam = joined_as_built(model, Slider, 52, 53, (0, h, 2.5), (1, 0, 0))
  assert_true(
    cam_refusal(() => model.couple_joints(cam, on_cam, on_sketch(model))).contains(
      "turns with the cam",
    ),
  )
}

///|
/// The tappet pushes a crank of 20 about (95, 0) by a rod of 40: the loop turns the crank to where the
/// rod's circle meets the crank's, on the side it started on.
test "a cam drives a closed loop" {
  let tip = knife_at(0, 0, 30)
  let end = tip + 20
  let crank_pin = (x : Double) => {
    let both = circles_meet((95, 0), 20, (x, 0), 40)
    if both[0].1 > 0 {
      both[0]
    } else {
      both[1]
    }
  }
  let pin = crank_pin(end)
  let (model, cam) = cam_design([
    ("Tappet", brick((tip, -2, 0), (20, 4, 5))),
    ("Rod", brick((end - 1, -1, 10), (2, 2, 2))),
    ("Crank", brick((pin.0 - 1, pin.1 - 1, 10), (2, 2, 2))),
  ])
  let up = (0.0, 0.0, 1.0)
  let slider = joined_as_built(model, Slider, 51, 53, (0, 0, 2.5), (1, 0, 0))
  ignore(joined_as_built(model, Revolute, 51, 55, (95, 0, 2.5), up))
  ignore(joined_as_built(model, Revolute, 53, 54, (end, 0, 2.5), up))
  ignore(joined_as_built(model, Revolute, 54, 55, (pin.0, pin.1, 2.5), up))
  ignore(model.couple_joints(cam, slider, on_sketch(model)))
  for deg in [45.0, 120, 180] {
    turn_to(model, cam, deg)
    let want = crank_pin(end + knife_at(deg, 0, 30) - tip)
    let at = place_now(model, 55, @values.vec3(pin.0, pin.1, 2.5))
    assert_near(at.x, want.0)
    assert_near(at.y, want.1)
  }
}

///|
/// The nearest edge is taken, and its name finds it again.
test "an edge picked beside the cam" {
  let (model, cam, tappet) = with_tappet(0, 40)
  let beside = model.cam_edges(52, [@values.vec3(10, 45, 5)])
  assert_true(beside is Edges(names=[name], ..) && name != "")
  ignore(
    model.couple_joints(
      cam,
      tappet,
      Cam(profile=Some(beside), follower=None, tip=None, flip=None),
    ),
  )
  turn_to(model, cam, 90)
  assert_near(value_of(model, tappet), knife_at(90, 0, 30) - 40)
}
