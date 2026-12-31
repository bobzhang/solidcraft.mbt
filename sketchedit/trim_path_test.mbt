///|
/// Four upright lines crossed by three level ones, as SolidCraft was asked with the same path.
fn lattice() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  for x in [5.0, 15.0, 25.0, 35.0] {
    sk.add_line(@values.vec2(x, 0.0), @values.vec2(x, 40.0)) |> ignore
  }
  for y in [8.0, 20.0, 32.0] {
    sk.add_line(@values.vec2(0.0, y), @values.vec2(40.0, y)) |> ignore
  }
  sk
}

///|
test "a path trims each piece it crosses, in order" {
  let sk = lattice()
  let done = @sketchedit.trim_path(sk, [
    @values.vec2(0.0, 0.0),
    @values.vec2(20.0, 25.0),
    @values.vec2(40.0, 5.0),
  ])
  assert_eq(done.trimmed.length(), 7)
  assert_eq(done.removed.length(), 7)
  assert_true(done.skipped.is_empty())
  assert_eq(sk.curves.length(), 12)
  assert_eq(done.removed[0], [@values.vec2(5.0, 0.0), @values.vec2(5.0, 8.0)])
}

///|
test "a path that crosses nothing is refused, and the sketch stays" {
  let sk = lattice()
  let was = sk.copy()
  let refused = try {
    @sketchedit.trim_path(sk, [@values.vec2(6.0, 9.0), @values.vec2(14.0, 9.0)])
    |> ignore
    false
  } catch {
    _ => true
  } noraise {
    done => done
  }
  assert_true(refused)
  assert_true(sk == was)
}

///|
test "what hangs together with a curve" {
  let sk = lattice()
  let a = sk.add_line(@values.vec2(50.0, 0.0), @values.vec2(60.0, 0.0))
  let b = sk.add_line(@values.vec2(60.0, 0.0), @values.vec2(60.0, 10.0))
  let end = (c : Int32) => sk.curves[c].kind.ends().unwrap()
  sk.add_constraint(Coincident(p=end(a).1, q=end(b).0)) |> ignore
  assert_eq(@sketchedit.chain(sk, b), [b, a])
  assert_eq(@sketchedit.chain(sk, 0), [0])
}
