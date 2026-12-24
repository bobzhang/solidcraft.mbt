// Positions captured in the timeline. Where the original puts the parts of the same designs was
// compared through its commands.

///|
/// Move the part with the texts `by`, as a step of the timeline.
fn capture(
  model : @build.Model,
  occurrence : UInt64,
  by : FixedArray[String],
  world~ : Bool = false,
) -> UInt64 raise {
  @components.capture_position(model, @components.Active::design(), [
    {
      occurrence,
      by,
      origin: None,
      axis: None,
      angle: None,
      world,
      path: None,
    },
  ])
}

///|
test "a captured position holds from its step on" {
  let m = nested()
  let before = seen(m)
  let id = capture(m, 21, ["5", "0", "0"])
  let after = seen(m)
  inspect(
    before,
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 90,0,40
    ),
  )
  inspect(
    after,
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 95,50,0, Body3 of 30 at 95,0,40
    ),
  )
  // Before the step the part stands where it was made.
  m.set_marker(m.features().length() - 1)
  assert_eq(seen(m), before)
  m.set_marker(m.features().length())
  assert_eq(seen(m), after)
  // So it does when the step is left out, and the design's file says so.
  m.design.suppress_feature(id, true)
  m.update()
  assert_eq(seen(m), before)
  m.design.suppress_feature(id, false)
  m.update()
  assert_eq(seen(m), after)
  assert_eq(seen(@build.Model::open(m.save())), after)
  // Without the step nothing is left of it.
  m.design.delete_feature(id) |> ignore
  m.update()
  assert_eq(seen(m), before)
  assert_false(
    m.design
    .root()
    .get("occurrences")
    .unwrap()
    .stringify()
    .contains("base_transform"),
  )
}

///|
test "a part inside another moves along the design's axes" {
  let m = nested()
  capture(m, 31, ["0", "0", "3"], world=true) |> ignore
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 90,0,43
    ),
  )
  capture(m, 31, ["0", "2 * 1 mm", "0"]) |> ignore
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 88,0,43
    ),
  )
}

///|
test "what can't be captured changes nothing" {
  let m = nested()
  let before = m.save()
  let why = (id, by) => {
    try capture(m, id, by) |> ignore catch {
      @timeline.Refused(why) => why
      _ => "?"
    } noraise {
      _ => "done"
    }
  }
  inspect(
    why(99, ["1", "0", "0"]),
    content=(
      #|no occurrence `99`
    ),
  )
  inspect(
    why(21, ["nope", "0", "0"]),
    content=(
      #|expression: unknown parameter `nope`
    ),
  )
  inspect(
    why(21, ["1e12", "0", "0"]),
    content=(
      #|the position is out of range
    ),
  )
  assert_eq(m.save(), before)
}
