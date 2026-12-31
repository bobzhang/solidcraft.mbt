// drawing.view.projected and drawing.view.projection_for with an axonometry.

///|
test "a pictorial view is made with its axonometry, as if it had been changed after" {
  let (d, _, bodies, at, ids) = plate_sheet()
  let front = at[1]
  let place = Some(vec2(260.0, 260.0))
  for how in [Axonometry::Dimetric, Scales(1.0, 0.9, 0.7), Isometric] {
    let (made, a) = d.add_projected(
      front,
      Diagonal(1.0, 1.0),
      place,
      bodies,
      ids,
      axonometry=how,
    )
    let (plain, b) = d.add_projected(
      front,
      Diagonal(1.0, 1.0),
      place,
      bodies,
      ids,
    )
    let changed = plain.change_view(
      b,
      { ..ViewChanges::none(), axonometry: Some(how), },
      bodies,
    )
    assert_eq(
      made.view(a).map(v => v.kind.name()),
      changed.view(b).map(v => v.kind.name()),
    )
    let (x, y) = (made.resolve(a).basis, changed.resolve(b).basis)
    assert_true(x.x == y.x && x.y == y.y)
    let ahead = d.projection_for(front, vec2(50.0, 50.0), axonometry=how)
    assert_true(ahead.x == x.x && ahead.y == x.y)
    // A side's view has none: refused when it is made, passed over when it is asked after.
    if !(how is Isometric) {
      assert_true(
        refused_as("only a pictorial view has an axonometry", () => {
          d.add_projected(front, Side(Left), None, bodies, ids, axonometry=how)
          |> ignore
        }),
      )
      assert_true(
        d.projection_for(front, vec2(50.0, 0.0), axonometry=how).lined_up,
      )
    }
  }
  assert_true(
    refused_as("more than the other two allow", () => {
      d.add_projected(
        front,
        Diagonal(1.0, 1.0),
        place,
        bodies,
        ids,
        axonometry=Scales(1.0, 0.1, 0.1),
      )
      |> ignore
    }),
  )
}
