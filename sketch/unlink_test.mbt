// Ported from `crates/engine/src/cmd/sketch_constraints_tests.rs`.

///|
test "a curve leaves the chain and the rest hangs together" {
  for by in ([Equal, Parallel] : Array[@sketch.LinkedBy]) {
    let sk = @sketch.Sketch::new()
    let lines = [10.0, 15, 20, 25].mapi((i, x) => {
      let y = 5.0 * i.to_double()
      sk.add_line_pts(sk.add_point(v(0, y)), sk.add_point(v(x, y)))
    })
    let link = (a : Int32, b : Int32) => {
      match by {
        Equal => @sketch.ConstraintKind::Equal(a~, b~)
        Parallel => Parallel(a~, b~)
      }
    }
    // 0 - 1 - 2, and 3 on 1 too.
    for pair in [(0, 1), (1, 2), (3, 1)] {
      sk.add_constraint(link(lines[pair.0], lines[pair.1])) |> ignore
    }
    let id = sk.curves[lines[1]].id
    let (removed, added) = sk.unlink_curve(id, by)
    assert_eq(removed.length(), 3)
    assert_eq(added.length(), 2)
    assert_true(
      sk.constraints.map(c => c.kind) ==
      [link(lines[0], lines[2]), link(lines[0], lines[3])],
    )
    assert_true(sk.solve().ok())
    let said = (curve : String) => {
      try sk.unlink_curve(curve, by) |> ignore catch {
        @sketch.SketchError::Invalid(why) => why
        _ => "another refusal"
      } noraise {
        _ => "unlinked"
      }
    }
    assert_eq(said(id), "curve `\{id}` has no matching group constraints")
    assert_eq(said("nope"), "unknown curve `nope`")
    // An end of the chain leaves nothing to join.
    let (removed, added) = sk.unlink_curve(sk.curves[lines[3]].id, by)
    assert_true(removed.length() == 1 && added.is_empty())
  }
}
