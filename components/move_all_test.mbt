// Several placements moved as one, as Align Scan does. SolidCraft puts the same parts to the same
// places and refuses the same choices.

///|
/// A quarter turn about z and a shift.
fn turned() -> @joints.Mat {
  @joints.Mat::from_columns([
    [0, 1, 0, 0],
    [-1, 0, 0, 0],
    [0, 0, 1, 0],
    [7, -3, 2, 1],
  ]).unwrap()
}

///|
/// A second placement of `Outer`, for choices that share its component.
fn twice() -> @build.Model raise {
  let m = nested()
  @components.copy_occurrence(
    m,
    @components.Active::design(),
    21,
    by=(0, 0, 90),
  )
  |> ignore
  m
}

///|
test "a nested part is moved in the design's axes" {
  let m = nested()
  @components.move_all(m, [[21, 31]], turned())
  // Its corner was at 90,0,40: only it has moved.
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at -3,87,42
    ),
  )
}

///|
test "what is under another goes along with it" {
  let both = nested()
  @components.move_all(both, [[21], [21, 31], [21]], turned())
  let one = nested()
  @components.move_all(one, [[21]], turned())
  assert_eq(seen(both), seen(one))
}

///|
test "choices that can't be moved together leave the design as it was" {
  let m = twice()
  let before = m.design.save()
  let copy = match m.design.root().get("occurrences") {
    Some(Array([.., { "id": Number(id, ..), .. }])) => id.to_uint64()
    _ => 0
  }
  let try_all = (paths : Array[Array[UInt64]]) => {
    refused(() => @components.move_all(m, paths, turned()))
  }
  assert_eq(
    try_all([[21], [copy, 31]]),
    "cannot align an occurrence together with a nested occurrence inside a shared component definition; align the parent occurrences instead",
  )
  assert_eq(
    try_all([[21, 31], [copy, 31]]),
    "cannot align two placements of the same shared child occurrence at once; align their parent occurrences instead",
  )
  assert_eq(try_all([[99]]), "no occurrence `99`")
  assert_eq(try_all([[]]), "occurrence path is empty")
  assert_eq(try_all([]), "give 1 to 64 occurrences")
  assert_eq(m.design.save(), before)
  // A grounded one among them keeps all where they are.
  @components.ground(m, copy, true)
  let before = m.design.save()
  assert_true(try_all([[21], [copy]]).contains("is grounded"))
  assert_eq(m.design.save(), before)
  @components.move_all(m, [[21], [copy]], turned(), move_grounded=true)
}
