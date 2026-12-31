// Coils of a sketch's profile, and coils about a picked axis. Ported from the coil tests of
// `crates/engine/src/cmd/features_more_tests.rs`; the volumes are closed forms (Pappus for a
// screw sweep, Cavalieri for a section across the axis). Turns that meet and profiles that reach
// the axis are refused by `dress`, so what the original builds of those isn't asked here.

///|
fn coil_sketch(
  id : Int32,
  plane : String,
  points : String,
  curves : String,
) -> String {
  (
    $|{"id":\{id},"name":"S\{id}","type":"sketch","suppressed":false,"plane":\{plane},"sketch":{"constraints":[],"points":[{"id":"origin","pos":[0,0],"fixed":true},\{points}],"curves":[\{curves}]}}
  )
}

///|
/// A rectangle between two corners.
fn drawn_box(
  id : Int32,
  plane : String,
  a : (Double, Double),
  b : (Double, Double),
) -> String {
  let point = (i : Int32, x : Double, y : Double) => {
    (
      $|{"id":"p\{i}","pos":[\{x},\{y}],"fixed":false}
    )
  }
  let line = (i : Int32) => {
    (
      $|{"id":"l\{i}","type":"line","a":\{i},"b":\{i % 4 + 1},"construction":false}
    )
  }
  coil_sketch(
    id,
    plane,
    [
      point(1, a.0, a.1),
      point(2, b.0, a.1),
      point(3, b.0, b.1),
      point(4, a.0, b.1),
    ].join(","),
    [line(1), line(2), line(3), line(4)].join(","),
  )
}

///|
fn drawn_disk(id : Int32, plane : String, x : Double, r : Double) -> String {
  coil_sketch(
    id,
    plane,
    (
      $|{"id":"p1","pos":[\{x},0],"fixed":false}
    ),
    (
      $|{"id":"c1","type":"circle","c":1,"r":\{r},"construction":false}
    ),
  )
}

///|
fn origin_plane(name : String) -> String {
  (
    $|{"type":"origin","name":"\{name}"}
  )
}

///|
/// XZ moved `offset` along its normal.
fn beside_xz(offset : Double) -> String {
  (
    $|{"type":"custom","plane":{"origin":[0,\{-offset},0],"x_dir":[1,0,0],"y_dir":[0,0,1]}}
  )
}

///|
/// A coil about Z of pitch 8 unless `more` says otherwise.
fn wound(id : Int32, turns : Double, more : String) -> String {
  let pitch = if more.contains("\"pitch\"") { "" } else { "\"pitch\":\"8\"," }
  let axis = if more.contains("\"axis\"") { "" } else { "\"axis\":[0,0,1]," }
  let does = if more.contains("\"operation\"") {
    ""
  } else {
    "\"operation\":\"new_body\",\"body_names\":[\"Body\{id}\"],"
  }
  (
    $|{"id":\{id},"name":"Coil","type":"coil","suppressed":false,"base":[0,0,0],\{axis}\{pitch}\{does}"section":"circular","turns":"\{turns}",\{more}}
  )
}

///|
fn shaft_of(radius : Double, height : Double, x : Double) -> String {
  (
    $|{"id":1,"name":"Shaft","type":"cylinder","suppressed":false,"base":[\{x},0,0],"axis":[0,0,1],"radius":"\{radius}","height":"\{height}","operation":"new_body","body_names":["Body1"]}
  )
}

///|
/// The bodies of a design all of whose steps are built.
fn all_wound(features : Array[String]) -> Array[@brep.Brep] raise {
  let model = @build.Model::open(design(features))
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  model.bodies().filter_map(b => b.brep)
}

///|
fn one_wound(features : Array[String]) -> @brep.Brep raise {
  guard all_wound(features) is [one] else { fail("not one body") }
  one
}

///|
fn within(got : Double, want : Double, tolerance : Double) -> Unit raise {
  guard (got - want).abs() <= tolerance else { fail("\{got}, not \{want}") }
}

///|
fn sized(features : Array[String], want : Double) -> Unit raise {
  within(@tess.measure(one_wound(features)).volume, want, 1.0e-9 * want)
}

///|
/// What the last step is refused with.
fn unwound(features : Array[String]) -> String raise {
  let model = @build.Model::open(design(features))
  guard model.features().last() is Some(last) && last.reason() is Some(why) else {
    fail("built")
  }
  why
}

///|
test "coil_from_a_sketch_profile_sweeps_its_plane" {
  let made = one_wound([
    drawn_box(1, origin_plane("YZ"), (10.0, -0.5), (11.0, 0.5)),
    wound(2, 3.0, "\"sketch\":1"),
  ])
  let m = @tess.measure(made)
  within(m.volume, 2.0 * pi * 3.0 * 10.5, 1.0e-6)
  within(m.min.z, -0.5, 1.0e-6)
  within(m.max.z, 24.5, 1.0e-6)
}

///|
test "coil_from_a_sketch_cuts_a_thread_groove" {
  let shaft = pi * 400.0 * 40.0
  let cut = "\"sketch\":2,\"operation\":\"cut\",\"targets\":[\"Body1\"]"
  // On a plane through the axis, and across it (coil_profile_plane_across_the_axis_cuts_a_twisted_groove).
  sized(
    [
      shaft_of(20.0, 40.0, 0.0),
      drawn_box(2, origin_plane("YZ"), (18.0, 1.0), (19.0, 2.0)),
      wound(3, 3.0, cut),
    ],
    shaft - 2.0 * pi * 3.0 * 18.5,
  )
  sized(
    [
      shaft_of(20.0, 40.0, 0.0),
      drawn_box(2, origin_plane("XY"), (18.0, 1.0), (19.0, 2.0)),
      wound(3, 3.0, cut),
    ],
    shaft - 24.0,
  )
}

///|
/// The box of a quarter turn.
fn quarter_wound(
  clockwise : Bool,
  reversed : Bool,
) -> (@values.Vec3, @values.Vec3) raise {
  let m = @tess.measure(
    one_wound([
      drawn_box(1, origin_plane("YZ"), (10.0, -0.5), (11.0, 0.5)),
      wound(
        2,
        0.25,
        "\"sketch\":1,\"clockwise\":\{clockwise},\"reversed\":\{reversed}",
      ),
    ]),
  )
  (m.min, m.max)
}

///|
test "a_sketch_coil_clockwise_is_the_mirror_image" {
  let (low, high) = quarter_wound(false, false)
  let (l, h) = quarter_wound(true, false)
  within(low.x, -h.x, 1.0e-6)
  within(high.x, -l.x, 1.0e-6)
  within(low.y, l.y, 1.0e-6)
  within(high.y, h.y, 1.0e-6)
  within(low.z, l.z, 1.0e-6)
  within(high.z, h.z, 1.0e-6)
}

///|
test "coil_reverse_keeps_the_hand_and_grows_the_other_way" {
  for clockwise in [false, true] {
    let (low, high) = quarter_wound(clockwise, false)
    let (l, h) = quarter_wound(clockwise, true)
    within(low.x, -h.x, 1.0e-5)
    within(high.x, -l.x, 1.0e-5)
    within(low.z, -h.z, 1.0e-5)
    within(high.z, -l.z, 1.0e-5)
    within(low.y, l.y, 1.0e-5)
    within(high.y, h.y, 1.0e-5)
    @debug.assert_eq(high.x - low.x > 1.0, true)
  }
}

///|
test "coil_reverse_changes_propagation_independently_of_clockwise" {
  for clockwise in [false, true] {
    for reversed in [false, true] {
      let ways = "\"clockwise\":\{clockwise},\"reversed\":\{reversed}"
      let own = "\"diameter\":\"20\",\"section_size\":\"1\",\{ways}"
      let (low, high) = if reversed { (-8.5, 0.5) } else { (-0.5, 8.5) }
      for
        features in [
          [
            drawn_box(1, origin_plane("XZ"), (10.0, -0.5), (11.0, 0.5)),
            wound(2, 1.0, "\"sketch\":1,\{ways}"),
          ],
          [wound(2, 1.0, own)],
        ] {
        let m = @tess.measure(one_wound(features))
        within(m.min.z, low, 1.0e-5)
        within(m.max.z, high, 1.0e-5)
      }
    }
  }
}

///|
test "coil_accepts_the_same_axis_reference_forms_as_revolve" {
  let centreline = coil_sketch(
    8,
    origin_plane("XZ"),
    (
      #|{"id":"p1","pos":[30,0],"fixed":false},{"id":"p2","pos":[30,10],"fixed":false}
    ),
    (
      #|{"id":"l1","type":"line","a":1,"b":2,"construction":false}
    ),
  )
  for
    form in [
      (
        (
          #|{"type":"world","axis":"Z"}
        ),
        0.0,
      ),
      (
        (
          #|{"type":"line","origin":["30","0","0"],"dir":[0,0,1]}
        ),
        30.0,
      ),
      (
        (
          #|{"type":"sketch_line","sketch":8,"curve":"l1"}
        ),
        30.0,
      ),
      (
        (
          #|{"type":"model","geo":{"type":"face","at":[34,0,3],"name":"F1:side"}}
        ),
        30.0,
      ),
      (
        (
          #|{"type":"model","geo":{"type":"edge","at":[34,0,6],"name":"F1:side|F1:top"}}
        ),
        30.0,
      ),
    ] {
    let made = all_wound([
      shaft_of(4.0, 6.0, 30.0),
      centreline,
      wound(
        9,
        1.0,
        "\"axis_ref\":\{form.0},\"diameter\":\"20\",\"section_size\":\"1\"",
      ),
    ])
    guard made is [_, spring] else { fail("not two bodies") }
    let m = @tess.measure(spring)
    within(m.volume, 2.0 * pi * 10.0 * pi * 0.25, 1.0e-6)
    within((m.min.x + m.max.x) / 2.0, form.1, 1.0e-2)
  }
}

///|
test "a_sketch_coil_refuses_profiles_it_cannot_sweep" {
  let two = (a : (Double, Double), b : (Double, Double)) => {
    coil_sketch(
      1,
      origin_plane("YZ"),
      [
        (
          #|{"id":"p1","pos":[10,-2],"fixed":false},{"id":"p2","pos":[14,-2],"fixed":false},{"id":"p3","pos":[14,2],"fixed":false},{"id":"p4","pos":[10,2],"fixed":false}
        ),
        (
          $|{"id":"p5","pos":[\{a.0},\{a.1}],"fixed":false},{"id":"p6","pos":[\{b.0},\{a.1}],"fixed":false},{"id":"p7","pos":[\{b.0},\{b.1}],"fixed":false},{"id":"p8","pos":[\{a.0},\{b.1}],"fixed":false}
        ),
      ].join(","),
      (
        #|{"id":"l1","type":"line","a":1,"b":2},{"id":"l2","type":"line","a":2,"b":3},{"id":"l3","type":"line","a":3,"b":4},{"id":"l4","type":"line","a":4,"b":1},{"id":"l5","type":"line","a":5,"b":6},{"id":"l6","type":"line","a":6,"b":7},{"id":"l7","type":"line","a":7,"b":8},{"id":"l8","type":"line","a":8,"b":5}
      ),
    )
  }
  let coil = wound(2, 3.0, "\"sketch\":1")
  @debug.assert_eq(
    unwound([two((11.0, -1.0), (13.0, 1.0)), coil]).contains("without holes"),
    true,
  )
  @debug.assert_eq(
    unwound([two((16.0, -0.5), (17.0, 0.5)), coil]).contains(
      "one closed profile",
    ),
    true,
  )
}

///|
test "a_loaded_sketch_coil_cannot_also_set_the_primitive_section" {
  for
    set in [
      "\"section\":\"square\"", "\"position\":1", "\"start_angle\":\"45 deg\"", "\"end_cut\":\"square\"",
      "\"diameter\":\"40\"", "\"section_size\":\"2\"",
    ] {
    let coil = wound(2, 3.0, "\"sketch\":1,\{set}")
    let coil = if set.contains("\"section\"") {
      coil.replace(old="\"section\":\"circular\",", new="")
    } else {
      coil
    }
    let why = unwound([
      drawn_box(1, origin_plane("YZ"), (10.0, -0.5), (11.0, 0.5)),
      coil,
    ])
    @debug.assert_eq(why.contains("cannot also set"), true)
  }
  @debug.assert_eq(
    unwound([
      wound(
        2, 3.0, "\"diameter\":\"40\",\"section_size\":\"2\",\"profiles\":{\"type\":\"indices\",\"indices\":[0]}",
      ),
    ]).contains("`profiles` need a `sketch`"),
    true,
  )
}

///|
test "coil_profile_planes_keep_their_closed_form_volumes" {
  let coil = wound(2, 3.0, "\"sketch\":1")
  // coil_profile_plane_across_the_axis_is_a_twisted_extrusion
  sized([drawn_disk(1, origin_plane("XY"), 20.0, 2.0), coil], 96.0 * pi)
  // coil_profile_plane_on_xz_keeps_the_closed_form_volume
  sized([drawn_disk(1, origin_plane("XZ"), 20.0, 2.0), coil], 480.0 * pi * pi)
  // coil_profile_plane_parallel_to_the_axis_off_it_builds
  sized([drawn_disk(1, beside_xz(5.0), 20.0, 2.0), coil], 480.0 * pi * pi)
  sized(
    [
      drawn_disk(1, beside_xz(3.0), 10.0, 1.0),
      wound(2, 5.0, "\"sketch\":1,\"pitch\":\"4\""),
    ],
    100.0 * pi * pi,
  )
  // coil_profile_plane_on_xy_about_axis_x_is_a_coil
  sized(
    [
      drawn_box(1, origin_plane("XY"), (-0.5, 10.0), (0.5, 11.0)),
      wound(2, 3.0, "\"sketch\":1,\"axis\":[1,0,0]"),
    ],
    2.0 * pi * 3.0 * 10.5,
  )
}

///|
test "coil_profile_that_would_sweep_over_itself_is_refused" {
  let why = unwound([
    drawn_disk(1, beside_xz(5.0), 0.0, 2.0),
    wound(2, 3.0, "\"sketch\":1"),
  ])
  @debug.assert_eq(why.contains("would sweep over itself"), true)
}

///|
/// What a coil cut takes out of a shaft of `radius` and height 40.
fn grooved(radius : Double, start : String, section : String) -> Double raise {
  let coil = wound(
    2,
    3.0,
    "\{start},\"section_size\":\"2\",\"operation\":\"cut\",\"targets\":[\"Body1\"]",
  ).replace(old="\"section\":\"circular\"", new="\"section\":\"\{section}\"")
  let left = @tess.measure(one_wound([shaft_of(radius, 40.0, 0.0), coil]))
  pi * radius * radius * 40.0 - left.volume
}

///|
test "a_coil_cut_from_a_shafts_top_face_grooves_its_wall" {
  let from_face =
    #|"axis_ref":{"type":"model","geo":{"type":"face","at":[5,5,40],"name":"F1:top"}},"reversed":true
  for radius in [20.0, 25.0] {
    for section in ["circular", "triangle"] {
      let coil = wound(
          2,
          3.0,
          (
            $|"axis":[0,0,-1],"diameter":"\{2.0 * radius}","section_size":"2","operation":"cut","targets":["Body1"]
          ),
        )
        .replace(old="\"base\":[0,0,0]", new="\"base\":[0,0,40]")
        .replace(
          old="\"section\":\"circular\"",
          new="\"section\":\"\{section}\"",
        )
      let typed = pi * radius * radius * 40.0 -
        @tess.measure(one_wound([shaft_of(radius, 40.0, 0.0), coil])).volume
      let picked = grooved(radius, from_face, section)
      @debug.assert_eq(picked > 0.0, true)
      within(picked, typed, 1.0e-6 * typed)
    }
  }
  // a_triangle_coil_from_an_end_face_cuts_a_thread_like_groove
  @debug.assert_eq(
    grooved(20.0, from_face, "triangle") < grooved(20.0, from_face, "square"),
    true,
  )
}

///|
test "a_coil_joined_on_a_flat_face_stands_on_its_centre" {
  let block =
    #|{"id":1,"name":"Block","type":"box","suppressed":false,"corner":[0,0,0],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["Body1"]}
  let on =
    #|"axis_ref":{"type":"model","geo":{"type":"face","at":[5,5,10],"name":"F1:+z"}},"pitch":"6","section_size":"2","operation":"join","targets":["Body1"]
  @debug.assert_eq(
    unwound([block, wound(2, 2.0, on)]).contains("diameter"),
    true,
  )
  let made = one_wound([block, wound(2, 2.0, "\{on},\"diameter\":\"16\"")])
  let m = @tess.measure(made)
  within(m.max.z, 23.0, 1.0e-3)
  within(m.min.z, 0.0, 1.0e-6)
  within(m.max.x, 40.0, 1.0e-6)
}
