///|
/// Thread sizes that are threads themselves, by the spellings the thread catalogue reads.
test "names that are threads" {
  let threads = [
    // metric: a coarse pitch, any other, several starts
    "M8", "m8", "M1", "M68", "M08", "M8LH", "M8lh", "M8x1", "M6x1", "M7x5", "M10000x1",
    "MJ8x1", "MJ7x6", "M16xPh4P2", "M16xPh16P2", "M8.x1", "M8.LH",
    // pipes
     "G1", "G6", "G1A", "g2b", "R1", "Rc1", "Rp4", "BSPP2", "BSPP2A", "BSPT3",
    // trapezoidal, metric buttress, square
     "Tr40", "Tr8", "TR40X7", "Tr25x5", "Tr355x2", "S50", "S10", "S50x8", "S7x3",
    "Sq40", "Sq40x7", "Sq22x5", "Sq100",
    // knuckle, conduit, BA, wire inserts
     "Rd40", "Rd8", "Rd34", "Rd58", "Rd105", "Rd200", "Pg7", "Pg21", "Pg48", "BA0",
    "BA25", "BA006", "M8x1STI", "M20e0x2STI", "M10x1sti", "M39x3STILH",
    // custom
     "Custom20x2x60", "CustomTr20x2", "customacme20x5", "CustomS20x5", "CustomButt20x5",
    "CustomSquare20x5", "Custom20x2x20", "Custom20x2x90", "Custom0000000000020x2x60",
  ]
  for name in threads {
    assert_true(is_literal_thread_size(name), msg=name)
    assert_true(is_literal_thread_size(" \{name}\t"), msg=name)
  }
}

///|
test "names that are no threads" {
  let names = [
    // no coarse pitch, no root, no whole number of starts from 1 to 8
    "M13", "M100", "M0", "M8x0", "M8x7", "MJ8", "MJ8x7", "M10001x1", "M16xPh4P3",
    "M16xPh18P2", "M16xPh2P4", "M", "Mx1", "M8x", "M8x1x1", "M8y1", "M1234567890x1",
    // sizes the standards lack
     "G7", "G01", "G1C", "R1A", "Rp1B", "BSPT1A", "G", "Tr13", "Tr300x1", "Tr40x11",
    "Tr356x2", "Tr3x3", "S8", "S11", "S180", "S200", "S50x29", "S10001x2", "Sq34",
    "Sq20", "Sq40x6", "Sq105", "Rd13", "Rd14", "Rd135", "Rd56", "Rd2000", "Rd40x6",
    "Pg13", "Pg8", "Pg100", "BA26", "BA1234", "BA", "M8x2STI", "M9x1STI", "M8STI",
    "M8ex1STI",
    // custom threads that leave nothing, and an angle out of range
     "Custom20x2", "Custom20x2x19", "Custom20x2x91", "Custom2x3x60", "Custom20x20x60",
    "CustomTr3x3", "CustomSquare3x3", "CustomV20x2", "CustomFoo20x2", "Custom", "Custom10001x2x60",
    "Custom0x2x60",
    // no threads at all
     "size_name", "k", "Label", "M8_1", "Größe", "M８", "LH", "STI", "M8.k", "a.b",
  ]
  for name in names {
    assert_false(is_literal_thread_size(name), msg=name)
  }
}

///|
/// A designation that is no name is no words expression that reads a parameter either, so
/// it is not asked about.
test "designations that are no names read nothing" {
  for
    size in [
      "M8x1.25", "M8-6g", "1/4-20 UNC", "G 1/2", "Tr 40x7", "BA 6", "6BA", "Rd40x1/6",
      "#10-32 UNF", "1 1/4-12 UN", "Custom 10x1.5x60", "Pg13.5", "M16x4(P2)", "M8 x 1",
    ] {
    assert_eq(@paramtext.references(size), [], msg=size)
  }
}

///|
/// Numbers as Rust writes them.
test "step numbers" {
  let cases : Array[(Double, String)] = [
    (0, "0"),
    (-0.0, "-0"),
    (3, "3"),
    (-2.5, "-2.5"),
    (0.1, "0.1"),
    (1.0e-7, "0.0000001"),
    (-1.25e-10, "-0.000000000125"),
    (1.0e21, "1000000000000000000000"),
    (1.2345e22, "12345000000000000000000"),
    (123456789.125, "123456789.125"),
    (9007199254740993, "9007199254740992"),
  ]
  for row in cases {
    assert_eq(number_text(row.0), row.1)
  }
  assert_eq(number_text(1.7976931348623157e308).length(), 309)
}

///|
fn read(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true)
}

///|
/// The texts of a design's places after a parameter is renamed, each by the way its place
/// reads.
fn renamed(
  text : String,
  old : String,
  new : String,
  texts~ : Array[String] = [],
) -> Array[String] raise {
  let document = read(text)
  assert_eq(rename_problem(document, old, new), None)
  let is_text = texts.contains(old)
  places(document, @set.Set(texts)).map(place => {
    match place.reads {
      Numeric | UnlistedNumeric => @expr.rename_reference(place.text, old, new)
      NumericOverride =>
        if is_text {
          place.text
        } else {
          @expr.rename_reference(place.text, old, new)
        }
      Curve =>
        if old == "step" || old == "t" {
          place.text
        } else {
          @expr.rename_reference(place.text, old, new)
        }
      Text | TextOverride | UnlistedText =>
        @paramtext.rename_reference(place.text, old, new)
      TypedOverride => place.text
      Name => if place.text == old { new } else { place.text }
      RuleField(field) =>
        if old == "Thickness" && field != "thickness" {
          place.text
        } else {
          @expr.rename_reference(place.text, old, new)
        }
    }
  })
}

///|
fn problem(text : String, old : String, new : String) -> String raise {
  rename_problem(read(text), old, new).unwrap_or("")
}

///|
/// `thread_size_rename_refuses_literal_collisions_without_changing_document` of `params.rs`.
test "renaming refuses to make a thread size literal" {
  for
    kind in [
      "\"type\": \"thread\", \"face\": [0, 0, 0], \"designation\"", "\"type\": \"hole\", \"position\": [0, 0, 0], \"direction\": [0, 0, -1], \"diameter\": \"5\", \"thread\"",
    ] {
    let design = size => {
      "{\"features\": [{\"id\": 1, \"name\": \"Thread1\", \{kind}: \"\{size}\"}]}"
    }
    for new in ["M8", "M6x1", " M8 "] {
      let name = new.trim().to_owned()
      assert_eq(
        problem(design("size_name"), "size_name", new),
        "renaming `size_name` to `\{name}` would make Thread1's size the literal \{name}; pick another name",
      )
    }
    assert_eq(problem(design("size_name"), "size_name", "other"), "")
    assert_eq(problem(design("size_name"), "other", "M8"), "")
    assert_eq(problem(design("size_name + ''"), "size_name", "M8"), "")
    // A parameter that shares a literal's name leaves the literal alone.
    assert_eq(problem(design("M8"), "M8", "other_size"), "")
    assert_eq(renamed(design("M8"), "M8", "other_size"), [])
  }
}

///|
/// `thread_size_expressions_track_parameter_users_and_renames` of `params.rs`.
test "thread sizes follow a renamed parameter" {
  let design =
    #|{"features": [{"id": 1, "name": "Tap", "type": "thread", "designation": "size_name + ''"},
    #|  {"id": 2, "name": "Tap2", "type": "hole", "thread": "size_name + ''"}]}
  assert_eq(renamed(design, "size_name", "new_size"), [
    "new_size + ''", "new_size + ''",
  ])
  assert_eq(
    users(places(read(design), @set.Set([])), place => {
      @paramtext.references(place.text).contains("size_name")
    }),
    ["Tap (Thread size)", "Tap2 (Thread size)"],
  )
}

///|
/// `renaming_numeric_param_keeps_text_study_param_values_unchanged` of `params.rs`.
test "a typed value for a text parameter stays" {
  let design =
    #|{"assembly": {"studies": [{"id": 1, "name": "S", "steps": 10, "keys": [], "params": [
    #|  {"step": 0, "name": "caption", "value": "width"}, {"step": 0, "name": "height", "value": "width * 2"}]}]}}
  assert_eq(renamed(design, "width", "span", texts=["caption"]), [
    "caption", "width", "height", "span * 2",
  ])
}

///|
/// The motion study of `namespace_rename_rewrites_built_motion_text_and_preflights_length_limits`
/// of `params.rs`, a parameter at a time.
test "built words for a text parameter follow" {
  let design =
    #|{"assembly": {"studies": [{"id": 1, "name": "Study", "steps": 10, "keys": [], "params": [
    #|  {"step": 0, "name": "tag", "value": "'Part ' + servo.label + '-' + number(servo.hole, 0)"},
    #|  {"step": 5, "name": "servo.label", "value": "servo.label"}]}]}}
  let texts = ["tag", "servo.label"]
  assert_eq(renamed(design, "servo.label", "motor.label", texts~), [
    "tag", "'Part ' + motor.label + '-' + number(servo.hole, 0)", "motor.label",
    "servo.label",
  ])
  assert_eq(
    renamed(design, "servo.hole", "motor.hole", texts~)[1],
    "'Part ' + servo.label + '-' + number(motor.hole, 0)",
  )
}

///|
let curve : String =
  #|{"assembly": {"studies": [{"id": 1, "name": "S", "steps": 10, "keys": [
  #|  {"joint": 1, "index": 0, "points": [[0, 0], [10, 40]], "curves": ["travel * t^2 + step"]}]}]}}

///|
/// `easings_and_step_t_curves_evaluate_segments_and_protect_local_vars` of `motion.rs`.
test "curves keep their own variables" {
  assert_eq(renamed(curve, "t", "thick"), ["travel * t^2 + step"])
  assert_eq(renamed(curve, "travel", "stroke"), ["stroke * t^2 + step"])
  for new in ["t", "step"] {
    assert_eq(
      problem(curve, "travel", new),
      "`travel` can't be renamed to `\{new}`: motion study curve formulas reserve `\{new}` for local step/progress",
    )
    assert_eq(problem(curve, "unused", new), "")
  }
  assert_eq(problem(curve, "t", "step"), "")
  let places = places(read(curve), @set.Set([]))
  assert_eq(users(places, place => place.reads_parameter("travel")), [
    "joint 1 (motion study S curve)",
  ])
  assert_eq(users(places, place => place.reads_parameter("t")), [])
}

///|
/// `config_and_param_keys_round_trip_resolve_at_steps_and_follow_param_renames` of `motion.rs`.
test "parameters a study changes follow" {
  let design =
    #|{"assembly": {"studies": [{"id": 2, "name": "Modes", "steps": 20, "keys": [],
    #|  "configs": [{"step": 0, "config": "Closed"}, {"step": 10, "config": "Open"}], "params": [
    #|  {"step": 0, "name": "gap", "value": "base * 1"}, {"step": 5, "name": "gap", "value": "base * 2"},
    #|  {"step": 15, "name": "angle", "value": "45 deg"}]}]}}
  let places = places(read(design), @set.Set([]))
  let user = name => "configuration column motion study `Modes` param `\{name}`"
  let of_ = name => users(places, place => place.reads_parameter(name))
  assert_eq(of_("base"), [user("gap"), user("gap")])
  assert_eq(of_("gap"), [user("gap"), user("gap")])
  assert_eq(of_("angle"), [user("angle")])
  assert_eq(renamed(design, "base", "root_span")[1], "root_span * 1")
  assert_eq(renamed(design, "gap", "clearance")[0], "clearance")
}

///|
/// `a_quantity_uses_its_parameters_as_any_expression_does` and
/// `a_part_number_built_from_parameters_follows_them` of `bom_tests.rs`.
test "quantities and part numbers follow" {
  let design =
    #|{"metadata": {"part_number_expression": "'KIT-' + number(k * 2, 0)"}, "components": [
    #|  {"id": 1, "name": "Cable", "metadata": {"bom_quantity": "2 * span"}},
    #|  {"id": 2, "name": "Strip", "metadata": {"part_number_expression": "code + '-' + number(k, 0)"}}]}
  let places = places(read(design), @set.Set([]))
  let of_ = name => {
    users(places, place => {
      place.reads_parameter(name) ||
      (place.reads is Text && @paramtext.references(place.text).contains(name))
    })
  }
  assert_eq(of_("span"), ["component Cable (quantity)"])
  assert_eq(of_("k"), [
    "the design's part number", "component Strip (part number)",
  ])
  assert_eq(of_("code"), ["component Strip (part number)"])
  assert_eq(renamed(design, "span", "width")[0], "2 * width")
  assert_eq(renamed(design, "k", "pins"), [
    "2 * span", "'KIT-' + number(pins * 2, 0)", "code + '-' + number(pins, 0)",
  ])
}

///|
/// `rule_references_follow_rename_and_prevent_delete` of `config_rules.rs`.
test "configuration rules follow" {
  let design =
    #|{"configs": {"columns": [], "rows": [], "rules": [{"id": "derive", "name": "derive",
    #|  "condition": {"type": "parameter", "parameter": "width", "operator": "ge", "expression": "depth"},
    #|  "effect": {"type": "drive_parameter", "parameter": "depth", "expression": "width / 2"}}]}}
  assert_eq(renamed(design, "width", "span"), [
    "span", "depth", "depth", "span / 2",
  ])
}

///|
test "configuration cells follow by what their column is" {
  let design =
    #|{"configs": {"columns": [{"param": "w"}, {"param": "label"}], "rows": [
    #|  {"id": 1, "name": "A", "cells": ["k * label", "'A' + number(k) + label"]},
    #|  {"id": 2, "name": "B", "cells": ["1", "k"]}]}}
  assert_eq(renamed(design, "k", "n", texts=["label"]), [
    "w", "n * label", "1", "label", "'A' + number(n) + label",
  ])
  // An expression never reads a text parameter.
  assert_eq(renamed(design, "label", "l", texts=["label"]), [
    "w", "k * label", "1", "l", "'A' + number(k) + l",
  ])
}

///|
test "rules keep their own thickness" {
  let design =
    #|{"sheet": {"rules": [{"name": "Steel", "thickness": "wall", "bend_radius": "wall * 2", "gap": "Thickness + wall"}]},
    #| "plastic": {"rules": [{"name": "ABS", "thickness": "wall", "draft": "wall"}]}}
  assert_eq(
    problem(design, "wall", "Thickness"),
    "`wall` can't be renamed to `Thickness`: sheet metal rule Steel (bend_radius), sheet metal rule Steel (gap), plastic rule ABS (draft) would read the rule's thickness instead",
  )
  assert_eq(problem(design, "wall", "wall2"), "")
  assert_eq(problem(design, "Thickness", " Thickness"), "")
  assert_eq(
    problem(
      (
        #|{"sheet": {"rules": [{"name": "Steel", "thickness": "wall"}]}}
      ),
      "wall",
      "Thickness",
    ),
    "",
  )
  assert_eq(renamed(design, "Thickness", "t2"), [
    "wall", "wall * 2", "Thickness + wall", "wall", "wall",
  ])
}

///|
test "a damaged design gives no reason" {
  for text in ["3", "{\"features\": 3}", "{\"assembly\": 3}", "{\"sheet\": 3}"] {
    for new in ["Thickness", "step", "M8"] {
      assert_eq(problem(text, "k", new), "")
    }
  }
}
