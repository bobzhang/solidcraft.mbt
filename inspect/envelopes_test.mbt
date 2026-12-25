// Ported from crates/engine/src/cmd/interference_tests.rs, clearance_tests.rs and
// crates/engine/src/tests.rs.

///|
/// The step that makes the envelope of a component.
fn enveloped(
  id : Int32,
  component : Int32,
  name : String,
  margin~ : String = "0",
) -> String {
  "{\"id\":\{id},\"name\":\"Env\{id}\",\"type\":\"bounding_solid\",\"bodies\":[],\"margin\":\"\{margin}\",\"contents\":true,\"param_names\":[\"m\{id}\"],\"component\":\{component},\"body_names\":[\"\{name}\"]}"
}

///|
/// A bought part (11) of a 10 mm housing with a 4 mm insert (12) in it, its envelope, and more in
/// the design itself.
fn bought(more : Array[String]) -> @build.Model raise {
  assembled(
    [(1, 0, ""), (2, 1, "")],
    [placed(11, 1, 0, "0,0,0", ""), placed(12, 2, 1, "0,0,0", "")],
    [
      boxed(31, "0,0,0", "10,10,10", 1),
      boxed(32, "8,3,3", "4,4,4", 2),
      enveloped(33, 1, "Envelope"),
      ..more,
    ],
  )
}

///|
fn pairs_of(overlaps : Array[@inspect.Overlap]) -> Array[String] {
  overlaps.map(o => "\{o.a}|\{o.b} \{(o.volume * 1.0e6).round() / 1.0e6}")
}

///|
test "an envelope stands in for its component's bodies when asked" {
  // Over the insert's end, above the housing: inside the envelope only.
  let model = bought([boxed(34, "10.5,0,0", "1,1,1", 0)])
  let all = @inspect.interference(model)
  assert_eq(pairs_of(all.overlaps), ["Body31|Body32 32"])
  assert_eq(all.bodies, 3)
  let stood = @inspect.interference(model, envelopes=true)
  assert_eq(pairs_of(stood.overlaps), ["Envelope|Body34 1"])
  assert_eq(stood.bodies, 2)
  // Named, it is compared, but not with the housing it is around.
  let named = @inspect.interference(model, among={
    bodies: ["Envelope", "Body31", "Body34"],
    against: None,
    skip_within: None,
  })
  assert_eq(pairs_of(named.overlaps), ["Envelope|Body34 1"])
}

///|
test "clearances with an envelope" {
  let model = bought([boxed(34, "13.5,0,0", "10,10,10", 0)])
  let near = (c : @inspect.Clearance) => {
    c.near.map(n => "\{n.a}|\{n.b} \{n.distance}")
  }
  let all = @inspect.clearance(model, gap=2.0)
  assert_eq(pairs_of(all.overlaps), ["Body31|Body32 32"])
  assert_eq(near(all), ["Body32|Body34 1.5"])
  let stood = @inspect.clearance(model, gap=2.0, envelopes=true)
  assert_true(stood.overlaps.is_empty())
  assert_eq(near(stood), ["Envelope|Body34 1.5"])
  // A body named inside an envelope means the envelope.
  let named = @inspect.clearance(model, gap=2.0, envelopes=true, among={
    bodies: ["Body34"],
    against: Some(["Body32"]),
    skip_within: None,
  })
  assert_eq(near(named), ["Envelope|Body34 1.5"])
}

///|
test "a body outside its component's envelope is compared on its own" {
  let model = bought([
    boxed(34, "100,0,0", "10,10,10", 1),
    boxed(35, "105,0,0", "10,10,10", 0),
  ])
  let stood = @inspect.interference(model, envelopes=true)
  assert_eq(pairs_of(stood.overlaps), ["Body34|Body35 500"])
}

///|
test "a small overlap with a large envelope" {
  let big = (
    more : Array[String],
    parts : Array[(Int32, Int32, String)],
    places : Array[String],
  ) => {
    assembled(
      [(1, 0, ""), ..parts],
      [placed(11, 1, 0, "0,0,0", ""), ..places],
      [
        boxed(31, "0,0,0", "2000,2000,2000", 1),
        enveloped(33, 1, "Envelope"),
        ..more,
      ],
    )
  }
  let found = @inspect.interference(
    big([boxed(34, "1998,0,0", "4,4,4", 0)], [], []),
    envelopes=true,
  )
  assert_eq(pairs_of(found.overlaps), ["Envelope|Body34 32"])
  // Two that share too little to count at their size are not passed as clear.
  let sliver = @inspect.interference(
    big(
      [
        boxed(34, "1999.5,1999.5,1999.5", "2000,2000,2000", 2),
        enveloped(35, 2, "Second"),
      ],
      [(2, 0, "")],
      [placed(12, 2, 0, "0,0,0", "")],
    ),
    envelopes=true,
  )
  assert_true(sliver.overlaps.is_empty())
  assert_eq(sliver.below, 0)
  assert_eq(sliver.unchecked.map(u => (u.a, u.b)), [
    ("Envelope", Some("Second")),
  ])
}

///|
test "an envelope bounds the parts where they are placed" {
  // A plate with a pin placed twice.
  let made = (whole : String, second : String, more : Array[String]) => {
    assembled(
      [(1, 0, ""), (2, 1, "")],
      [
        placed(11, 1, 0, whole, ""),
        placed(12, 2, 1, "0,0,0", ""),
        placed(13, 2, 1, second, ""),
      ],
      [
        boxed(31, "0,0,0", "10,10,10", 1),
        boxed(32, "0,0,10", "2,2,4", 2),
        enveloped(33, 1, "Envelope"),
        ..more,
      ],
    )
  }
  let reach = (model : @build.Model) => {
    let b = model.bodies().iter().find_first(b => b.name == "Envelope").unwrap()
    let (lo, hi) = b.bounds().unwrap()
    [lo, hi].map(p => {
      [p.x, p.y, p.z].map(x => (x * 1.0e9).round() / 1.0e9 + 0.0)
    })
  }
  assert_eq(reach(made("0,0,0", "20,0,0", [])), [[0, 0, 0], [22, 10, 14]])
  assert_eq(reach(made("100,0,0", "25,0,3", [])), [[100, 0, 0], [127, 10, 17]])
  // A cut that names no bodies works on the parts, never on the envelope.
  let cut = "{\"id\":34,\"name\":\"Cut\",\"type\":\"box\",\"corner\":[8,8,8],\"length\":\"4\",\"width\":\"4\",\"height\":\"4\",\"operation\":\"cut\",\"param_names\":[\"a34\",\"b34\",\"c34\"],\"component\":1}"
  let model = made("0,0,0", "20,0,0", [cut])
  let volume = (name : String) => @inspect.masses(model, names=[name]).volume
  near_to(volume("Body31"), 992.0)
  near_to(volume("Envelope"), 22.0 * 10.0 * 14.0)
}

///|
test "an envelope refuses a negative margin" {
  let model = assembled([(1, 0, "")], [placed(11, 1, 0, "0,0,0", "")], [
    boxed(31, "0,0,0", "10,10,10", 1),
    enveloped(33, 1, "Envelope", margin="-1"),
  ])
  assert_true(model.bodies().all(b => b.name != "Envelope"))
}
