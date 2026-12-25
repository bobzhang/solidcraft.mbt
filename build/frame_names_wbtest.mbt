///|
fn names_shown(names : Map[String, String]) -> String {
  let all = names.to_array().map(p => "\{p.0}=\{p.1}")
  all.sort()
  all.join(", ")
}

///|
/// A rail and a brace across it, the brace split by it, with `names`.
fn rail_and_brace_named(names : String) -> Array[String] {
  [
    members_between(
      2,
      "Rail",
      [
        (p3(0.0, 0.0, 0.0), p3(600.0, 0.0, 0.0)),
        (p3(300.0, -200.0, 0.0), p3(300.0, 200.0, 0.0)),
      ],
      profile="{\"kind\":\"rect_tube\",\"size\":\"SHS 80x80x5\"}",
      more=",\"corner\":\"auto\"\{names}",
    ),
  ]
}

///|
fn member_shown(model : Model, body : String) -> String {
  match model.frame_member_of(body) {
    Some((feature, line)) => "\{feature}:\{line}"
    None => "none"
  }
}

///|
test "new_members_are_pinned_and_overlap_pieces_later" {
  let model = trim_model(rail_and_brace_named(""))
  all_made(model)
  let made = model
    .own_bodies()
    .map(b => "\{member_shown(model, b.name)} \{b.name}")
  assert_eq(
    made.join(", "),
    "2:pair1 Rail, 2:pair2 Rail (2), 2:pair2>pair1 Rail (2) · Rail",
  )
  assert_eq(names_shown(model.new_frame_names(2)), "pair1=Rail, pair2=Rail (2)")
  assert_eq(
    names_shown(model.frame_names(2)),
    "pair1=Rail, pair2=Rail (2), pair2>pair1=Rail (2) · Rail",
  )
  assert_eq(member_shown(model, "Nothing"), "none")
  assert_eq(model.frame_names(1).length(), 0)
  assert_eq(model.new_frame_names(99).length(), 0)
}

///|
test "member_pins_keep_the_names_given" {
  let names = ",\"names\":{\"pair1\":\"Rail\",\"pair2\":\"Brace\",\"pair2>pair1\":\"Upper\"}"
  let model = trim_model(rail_and_brace_named(names))
  all_made(model)
  assert_eq(
    names_shown(model.frame_names(2)),
    "pair1=Rail, pair2=Brace, pair2>pair1=Upper",
  )
  assert_eq(member_shown(model, " Upper "), "2:pair2>pair1")
}
