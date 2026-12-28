// Profiles raised and sunk. Each volume is worked out by hand: over a round wall a wrapped
// profile of area A stands for A (R² - r²) / 2r. The web app 0.70.0 gave the same, and refused
// the same.

///|
fn badge_sketch(points : String, plane : String) -> String {
  let ps = points.split(" ").to_array()
  let n = ps.length()
  let points = ps.mapi((i, p) => "{\"id\":\"p\{i}\",\"pos\":[\{p}]}").join(",")
  let curves = Array::makei(n, i => {
    "{\"id\":\"l\{i}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{(i + 1) % n + 1},\"construction\":false}"
  }).join(",")
  "{\"id\":3,\"name\":\"Badge\",\"type\":\"sketch\",\"plane\":\{plane},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},\{points}],\"curves\":[\{curves}],\"constraints\":[]}}"
}

///|
fn plane_beside(plane : String, distance : String) -> String {
  "{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"\{plane}\"},\"distance\":\"\{distance}\"}"
}

///|
fn emboss_of(more : String) -> String {
  "{\"id\":4,\"name\":\"Emboss4\",\"type\":\"emboss\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"depth\":\"1\"\{more}}"
}

///|
fn onto_face(name : String, at : String) -> String {
  ",\"face\":{\"body\":\"Body1\",\"at\":[\{at}]},\"face_names\":[\"\{name}\"]"
}

///|
const SUNK : String = ",\"deboss\":true"

///|
/// A rod of radius 10 along z, 20 tall.
fn rod() -> String {
  round_body(
    "\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"20\"",
  )
}

///|
const ROUND : String = "F1:side"

///|
test "straight from the sketch and onto a flat face" {
  let plate = box(1, "0,0,0", "40 30 10", "new_body")
  let near_ = badge_sketch("5,5 15,5 15,12 5,12", plane_beside("XY", "10"))
  let above = badge_sketch("5,5 15,5 15,12 5,12", plane_beside("XY", "30"))
  let top = onto_face("F1:+z", "20,20,10")
  near(after([plate, near_, emboss_of("")]), 12070.0)
  near(after([plate, near_, emboss_of(SUNK)]), 11930.0)
  near(after([plate, above, emboss_of(top)]), 12070.0)
  near(after([plate, above, emboss_of(top + SUNK)]), 11930.0)
  // Half of it turned off the plate.
  near(
    after([
      plate,
      badge_sketch("30,5 40,5 40,10 30,10", plane_beside("XY", "10")),
      emboss_of(",\"offset_x\":\"5\",\"angle\":\"90\"\{SUNK}"),
    ]),
    12000.0 - 25.0,
  )
  let off = opened([
    plate,
    badge_sketch("35,5 45,5 45,12 35,12", plane_beside("XY", "10")),
    emboss_of(top),
  ])
  assert_true(off.features()[2].outcome is Failed(_))
}

///|
test "wrapped round a rod" {
  let whole = 2000.0 * PI
  let badge = badge_sketch("-3,-12 7,-12 7,-6 -3,-6", plane_beside("XZ", "10"))
  let at = onto_face(ROUND, "0,10,8")
  near(after([rod(), badge, emboss_of(at)]), whole + 60.0 * 21.0 / 20.0)
  near(after([rod(), badge, emboss_of(at + SUNK)]), whole - 60.0 * 19.0 / 20.0)
  // Of its 10 along the wall, 3 are where x is less than 0.
  let half = [
    rod(),
    badge,
    emboss_of(at),
    box(5, "0,-30,-5", "40 60 40", "cut"),
  ]
  near(after(half), whole / 2.0 + 18.0 * 21.0 / 20.0)
  let bent = badge_sketch(
    "-3,-12 8,-12 8,-8 2,-8 2,-4 -3,-4",
    plane_beside("XZ", "10"),
  )
  near(after([rod(), bent, emboss_of(at)]), whole + 64.0 * 21.0 / 20.0)
  // Over the end of the rod nothing is raised, but a groove runs out.
  let over = badge_sketch("-3,-22 4,-22 4,-6 -3,-6", plane_beside("XZ", "10"))
  assert_true(
    opened([rod(), over, emboss_of(at)]).features()[2].outcome is Failed(_),
  )
  near(after([rod(), over, emboss_of(at + SUNK)]), whole - 98.0 * 19.0 / 20.0)
}

///|
test "slanted and round profiles wrapped round a rod" {
  let whole = 2000.0 * PI
  let at = onto_face(ROUND, "0,10,8")
  let slanted = badge_sketch("-3,-12 7,-12 3,-6", plane_beside("XZ", "10"))
  near(after([rod(), slanted, emboss_of(at)]), whole + 30.0 * 21.0 / 20.0)
  near(
    after([rod(), slanted, emboss_of(at + SUNK)]),
    whole - 30.0 * 19.0 / 20.0,
  )
  // Over the end of the rod only what is upright runs out.
  let over = badge_sketch("-3,-22 7,-22 3,-6", plane_beside("XZ", "10"))
  for more in ["", SUNK] {
    let model = opened([rod(), over, emboss_of(at + more)])
    assert_true(model.features()[2].outcome is Failed(_))
  }
}

///|
/// A bore in a block, its seam at the side of the profile: a raised one can't cross it.
test "a wall that can't be turned keeps its seam" {
  let block = box(1, "-14,-14,0", "28 30 27", "new_body")
  let bore = cylinder(2, "0,0,-1", "9", "29", "cut")
  let at = onto_face("F2:side", "8.532874972873124,2.861825413493193,7.5")
  let plane = "{\"type\":\"custom\",\"plane\":{\"origin\":[7.794228634059948,4.499999999999999,6.5],\"x_dir\":[-0.49999999999999994,0.8660254037844387,0],\"y_dir\":[0,0,1]}}"
  let badge = badge_sketch("0,-2.5 4.5,-2.5 4.5,2 0,2", plane)
  let turned = emboss_of("\{at},\"offset_x\":\"0.5\",\"angle\":\"45 deg\"")
  let model = opened([block, bore, badge, turned])
  guard! model.features()[3].outcome is Failed(why)
  assert_true(
    why.contains("profile crosses a cylinder seam or endcap boundary"),
  )
}

///|
test "what a wrap can't take is said" {
  // From inside, the sketch looks the wrong way.
  let badge = badge_sketch("-3,-12 7,-12 7,-6 -3,-6", plane_beside("XZ", "-10"))
  let model = opened([rod(), badge, emboss_of(onto_face(ROUND, "0,-10,8"))])
  assert_true(model.features()[2].outcome is Failed(_))
}

///|
/// The volumes SolidCraft 0.70.0 gives; the first two also by integrating the depth over the
/// turned rectangle.
test "a profile turned on a round wall" {
  let post = round_body(
    "\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"15\",\"height\":\"35\"",
  )
  let badge = badge_sketch(
    "-6,-22 6,-22 6,-12 -6,-12",
    plane_beside("XZ", "30"),
  )
  let side = onto_face("F1:side", "7.383027481610895,-13.057141,13.136727")
  let made = more => {
    let emboss = emboss_of("\{side}\{more}").replace(
      old="\"depth\":\"1\"",
      new="\"depth\":\"1.5\"",
    )
    after([post, badge, emboss])
  }
  near(made(",\"angle\":\"30 deg\"\{SUNK}"), 24554.6071665)
  near(made(",\"angle\":\"45 deg\"\{SUNK}"), 24555.0513989)
  near(made(",\"angle\":\"30 deg\""), 24924.4031449)
  near(made(",\"angle\":\"90 deg\""), 24923.2195927)
}

///|
/// A rod of radius 7, more than half of it left: its wall is in two pieces, closed at 35.13
/// degrees. The volumes and refusals are those of SolidCraft 0.70.0.
test "a wall in pieces takes a wrap on the piece the sketch touches" {
  let steps = (points : String, more : String) => {
    [
      cylinder(1, "0,0,0", "7", "33", "new_body"),
      box(2, "-40.5,-40,-1", "40 80 35", "cut"),
      badge_sketch(
        points, "{\"type\":\"custom\",\"plane\":{\"origin\":[7,0,24],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}}",
      ),
      emboss_of(
        onto_face("F1:side#1", "6.991251822764764,0.3498541848947483,24.5") +
        more,
      ),
    ]
  }
  let refused = (points : String, more : String, why : String) => {
    let model = opened(steps(points, more))
    guard! model.features()[3].outcome is Failed(said)
    assert_true(said.contains(why))
  }
  // Up to the side of the piece.
  let near_side = "1,-4 4.29116,-4 4.29116,-1 1,-1"
  near(after(steps(near_side, "")), 2770.78108125 + 3.29116 * 3.0 * 15.0 / 14.0)
  // Across it: a groove goes on past it, nothing raised does, nor what is slanted.
  let across = "1,-4 6,-4 6,-1 1,-1"
  near(after(steps(across, SUNK)), 2756.85250982)
  refused(across, "", "runs past a side edge of the cylindrical wall")
  refused("1,-4 4.5,-5 4,-1.5", SUNK, "takes only lines along the axis")
  refused("1,-4 4.5,-5 4,-1.5", "", "it is 3.50 mm wide round the wall")
  // Wider than the wall.
  near(after(steps("-14,-4 14,-4 14,-1 -14,-1", SUNK)), 2706.51704025)
  // On the other piece it is laid from the sketch.
  near(after(steps("5,-4 8,-4 8,-1 5,-1", "")), 2779.84247255)
  near(after(steps("5,-4 8,-4 7,-1", SUNK)), 2766.25988842)
}

///|
/// A step above the wall is no bore the depth could reach. Worked out by hand.
test "sunk into a stepped rod" {
  let plane = "{\"type\":\"custom\",\"plane\":{\"origin\":[9,0,15],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}}"
  let steps = [
    cylinder(1, "0,0,0", "9", "23", "new_body"),
    cylinder(2, "0,0,23", "8", "8", "join"),
    badge_sketch("-2,-2 2,-2 1,2", plane),
    emboss_of(onto_face("F1:side", "9,0,15.5") + SUNK),
  ]
  near(after(steps), PI * (81.0 * 23.0 + 64.0 * 8.0) - 8.0 * 17.0 / 18.0)
}

///|
/// Port of `a_wrap_carries_on_onto_a_tangent_plane`, `a_wrap_carries_on_onto_a_tangent_plane_a_cut_has_notched`
/// and `the_wrap_onto_a_plane_stops_at_its_end_and_takes_a_chamfered_edge` (emboss.rs): a round
/// end of radius 10 on a block, its wall 5 pi round to either side of the sketch.
test "a wrap goes on onto a tangent plane" {
  let seam = 5.0 * PI
  let steps = (long : Int32, points : String, more : String) => {
    [
      cylinder(1, "0,0,0", "10", "20", "new_body"),
      box(2, "0,-10,0", "\{long} 20 20", "join"),
      badge_sketch(
        points, "{\"type\":\"custom\",\"plane\":{\"origin\":[-10,0,10],\"x_dir\":[0,-1,0],\"y_dir\":[0,0,1]}}",
      ),
      emboss_of(onto_face("F1:side", "-10,0,10.5") + more),
    ]
  }
  let whole = (long : Double) => (PI * 50.0 + 20.0 * long) * 20.0
  // From 12 to 20 along the wall: a slice of a ring, and a box on the plane.
  let (on_wall, on_plane) = ((seam - 12.0) * 6.0, (20.0 - seam) * 6.0)
  for points in ["12,-3 20,-3 20,3 12,3", "-20,-3 -12,-3 -12,3 -20,3"] {
    near(
      after(steps(15, points, "")),
      whole(15.0) + on_wall * 21.0 / 20.0 + on_plane,
    )
    near(
      after(steps(15, points, SUNK)),
      whole(15.0) - on_wall * 19.0 / 20.0 - on_plane,
    )
  }
  // A slanted one, whose half height falls from 3 to 0 over 9.
  let half = (x : Double) => 3.0 * (22.0 - x) / 9.0
  let on_plane = half(seam) * (22.0 - seam)
  near(
    after(steps(15, "13,-3 22,0 13,3", "")),
    whole(15.0) + (27.0 - on_plane) * 21.0 / 20.0 + on_plane,
  )
  let refused = (long : Int32, points : String, why : String) => {
    let all = steps(15, points, "")
    let short = box(9, "\{long},-20,-1", "20 40 22", "cut")
    let model = opened([all[0], all[1], short, all[2], all[3]])
    guard! model.features()[4].outcome is Failed(said)
    assert_true(said.contains(why))
  }
  // Past the plane's far end, with a corner on the line between, and into a notch.
  refused(5, "12,-3 21.8,-3 21.8,3 12,3", "with the planes tangent to it")
  refused(5, "12,-3 \{seam},-3 \{seam},3 12,3", "touches the seam")
  let notch = (at : String) => {
    let all = steps(15, "12,-3 20,-3 20,3 12,3", "")
    let cut = box(9, at, "2 2 20", "cut")
    [all[0], all[1], cut, all[2], all[3]]
  }
  near(
    after(notch("10,-11,17")),
    whole(15.0) - 2.0 * 3.0 + on_wall * 21.0 / 20.0 + (20.0 - seam) * 6.0,
  )
  let model = opened(notch("2,-11,12"))
  guard! model.features()[4].outcome is Failed(said)
  assert_true(said.contains("an edge of a plane tangent"))
}

///|
/// A rod of radius `r` with a corner cut out of its wall, which parts it; the pick on the wall as
/// it was at radius 6. Before a copy could split a wall, its name meant the piece the pick is on.
fn parted_wall(format : Int32, r : String) -> String raise {
  let model = @build.Model::open(
    @utf8.encode(
      [
        "{\"format\":\"solidcraft/\{format}\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[",
        [
          cylinder(1, "0,0,0", r, "33", "new_body"),
          box(2, "2.7,-5.75,0", "4 4 60", "cut"),
          badge_sketch(
            "-2,1 2,1 2,5 -2,5", "{\"type\":\"custom\",\"plane\":{\"origin\":[0,6,10],\"x_dir\":[-1,0,0],\"y_dir\":[0,0,1]}}",
          ),
          emboss_of(onto_face("F1:side", "0,6,12")),
        ].join(","),
        "]}",
      ].join(""),
    ),
  )
  model.features()[3].reason().unwrap_or("made")
}

///|
test "a parted wall is found by its whole name only where an old pick still lies" {
  let lost = "Emboss4: the reference `F1:side` no longer exists as it was picked; reselect it"
  assert_eq(parted_wall(74, "6"), "made")
  assert_eq(parted_wall(74, "6.3"), lost)
  assert_eq(parted_wall(99, "6"), lost)
}
