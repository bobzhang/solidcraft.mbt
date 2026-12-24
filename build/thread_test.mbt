// Threads that are only noted and their chamfered ends. The volumes are worked out by hand; the
// web app 0.70.0 gave the same, but at an end that already opens into a cone, where the
// original's newer source and its tests are followed (#33713).

///|
fn thread(face : String, more : String) -> String {
  "{\"id\":9,\"name\":\"Thread9\",\"type\":\"thread\",\"face\":[\{face}],\"modeled\":false\{more}}"
}

///|
let bar : String = cylinder(1, "0,0,0", "5", "20", "new_body")

///|
/// What a 45 degree chamfer `d` deep takes off a shaft's end, or out of a hole's.
fn end_ring(radius : Double, d : Double, hole~ : Bool = false) -> Double {
  let middle = if hole { radius + d / 3.0 } else { radius - d / 3.0 }
  @values.TAU / 2.0 * d * d * middle
}

///|
/// ISO 4753: down to the root of the thread.
fn iso_tip(pitch : Double) -> Double {
  17.0 / 24.0 * pitch * 3.0.sqrt() / 2.0
}

///|
fn thread_refusal(steps : Array[String]) -> String raise {
  let model = opened(steps)
  guard! model.features()[steps.length() - 1].outcome is Failed(why)
  why
}

///|
test "a noted thread changes nothing but its chamfered ends" {
  let whole = @values.TAU / 2.0 * 25.0 * 20.0
  let end = end_ring(5.0, iso_tip(1.5))
  let cut = (more : String) => after([bar, thread("5,0,10", more)])
  near(cut(",\"designation\":\"M10\""), whole)
  near(
    cut(",\"designation\":\"M10\",\"tip\":\"start\",\"cone_tip\":true"),
    whole - end,
  )
  near(cut(",\"tip\":\"both\",\"cone_tip\":true"), whole - 2.0 * end)
  // The ring of designs from before `cone_tip`.
  near(cut(",\"tip\":\"both\""), whole - 2.0 * end)
  near(
    cut(",\"tip\":\"end\",\"cone_tip\":true,\"chamfer_depth\":\"1.2\""),
    whole - end_ring(5.0, 1.2),
  )
}

///|
test "the ends of threaded holes" {
  let plate = box(1, "-15,-15,0", "30 30 20", "new_body")
  let hole = (z : String) => cylinder(2, "0,0,\{z}", "3.4", "30", "cut")
  // To 17/15 of the thread's depth, from its crest.
  let deep = 5.0 / 8.0 * 1.25 * 3.0.sqrt() / 2.0
  let end = end_ring(3.4, 4.0 - deep + deep * 17.0 / 15.0 - 3.4, hole=true)
  let more = ",\"tip\":\"both\",\"cone_tip\":true"
  let bore = @values.TAU / 2.0 * 3.4 * 3.4
  near(
    after([plate, hole("-1"), thread("3.4,0,10", more)]),
    18000.0 - bore * 20.0 - 2.0 * end,
  )
  // A blind hole's bottom is no free end.
  near(
    after([plate, hole("8"), thread("3.4,0,15", more)]),
    18000.0 - bore * 12.0 - end,
  )
  // A bore a cross hole parts is still one.
  let across = "{\"id\":3,\"name\":\"Across\",\"type\":\"cylinder\",\"base\":[0,-20,10],\"axis\":[0,1,0],\"radius\":\"5\",\"height\":\"40\",\"operation\":\"cut\"}"
  let parted = [plate, hole("-1"), across]
  near(after([..parted, thread("3.4,0,2", more)]), after(parted) - 2.0 * end)
}

///|
test "an end that already opens into a cone" {
  // `thread-on-countersink-before-33713.sc`: 4498.9307 less the end without a countersink.
  let steps = [
    box(1, "-10,-10,0", "20 20 12", "new_body"),
    cylinder(2, "0,0,-1", "2.5", "20", "cut"),
    "{\"id\":3,\"name\":\"Sink\",\"type\":\"cone\",\"base\":[0,0,9.5],\"axis\":[0,0,1],\"radius\":\"2.5\",\"top_radius\":\"5\",\"height\":\"2.5\",\"operation\":\"cut\"}",
    thread(
      "2.5,0,5", ",\"designation\":\"M5\",\"tip\":\"both\",\"cone_tip\":true,\"chamfer_depth\":\"1\"",
    ),
  ]
  assert_true((after(steps) - 4496.2150).abs() < 1.0e-3)
  // A broken edge takes the whole chamfer all the same.
  let edge = "{\"id\":3,\"name\":\"Break\",\"type\":\"chamfer\",\"edges\":[[5,0,20]],\"distance\":\"0.2\"}"
  let more = ",\"designation\":\"M10\",\"tip\":\"end\",\"cone_tip\":true"
  near(
    after([bar, edge, thread("5,0,10", more)]),
    @values.TAU / 2.0 * 500.0 - end_ring(5.0, iso_tip(1.5)),
  )
  // A larger one is left as it was made.
  let edge = edge.replace(old="0.2", new="1.5")
  near(
    after([bar, edge, thread("5,0,10", more)]),
    @values.TAU / 2.0 * 500.0 - end_ring(5.0, 1.5),
  )
}

///|
test "threads that do not fit" {
  assert_eq(
    thread_refusal([bar, thread("5,0,10", ",\"designation\":\"M20\"")]),
    "an M20 thread does not fit a 10.00 mm shaft; this shaft takes M10",
  )
  assert_eq(
    thread_refusal([bar, thread("0,0,20", "")]),
    "Thread needs the round wall of a hole or shaft; for a threaded hole in this face, use Hole with a thread.",
  )
  assert_eq(
    thread_refusal([
      bar,
      thread("5,0,10", ",\"length\":\"8\",\"tip\":\"both\",\"cone_tip\":true"),
    ]),
    "both ends of the face are free: say which end the thread starts from (`from`, a point near that end)",
  )
  assert_eq(
    thread_refusal([
      bar,
      thread(
        "5,0,10", ",\"length\":\"8\",\"from\":[5,0,0],\"tip\":\"end\",\"cone_tip\":true",
      ),
    ]),
    "the far end of the thread is not a free end: the thread stops inside the face or meets material beyond it",
  )
}
