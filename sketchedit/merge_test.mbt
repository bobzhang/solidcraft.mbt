// From `crates/engine/src/cmd/sketch_merge_lines_tests.rs`.

///|
fn ends_at(
  sk : @sketch.Sketch,
  id : String,
) -> (@values.Vec2, @values.Vec2) raise {
  guard sk.curve_index(id) is Some(c) && sk.curves[c].kind is Line(a~, b~) else {
    fail("\{id} is not a line")
  }
  (sk.points[a].pos, sk.points[b].pos)
}

///|
test "a run of three pieces becomes one line" {
  let sk = @sketch.Sketch::new()
  let run = @sketchedit.ids_of(
    sk,
    chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(25.0, 0.0), v(40.0, 0.0)]),
  )
  let points = sk.points.length()
  let (line, removed) = @sketchedit.merge_lines(sk, [run[1], run[0], run[2]])
  assert_eq(line, run[1])
  assert_eq(removed, [run[0], run[2]])
  assert_eq(sk.curves.length(), 1)
  let (a, b) = ends_at(sk, line)
  assert_true(near(a, v(0.0, 0.0)) && near(b, v(40.0, 0.0)))
  assert_eq(sk.points.length(), points - 2)
}

///|
test "the kept line keeps its direction" {
  let sk = @sketch.Sketch::new()
  let l1 = line(sk, v(0.0, 5.0), v(10.0, 5.0))
  let l2 = line(sk, v(30.0, 5.0), v(10.0, 5.0))
  guard! sk.curves[l1].kind is Line(b=p, ..) &&
    sk.curves[l2].kind is Line(b=q, ..)
  hold(sk, Coincident(p~, q~)) |> ignore
  let ids = @sketchedit.ids_of(sk, [l2, l1])
  let (kept, _) = @sketchedit.merge_lines(sk, ids)
  assert_eq(kept, ids[0])
  let (a, b) = ends_at(sk, kept)
  assert_true(near(a, v(30.0, 5.0)) && near(b, v(0.0, 5.0)))
  assert_eq(how_many(sk, k => k is Coincident(..)), 0)
}

///|
test "a line ending between the pieces stays on the merged line" {
  let sk = @sketch.Sketch::new()
  let run = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(20.0, 0.0)])
  guard! sk.curves[run[0]].kind is Line(b=p, ..)
  let cross = line(sk, v(10.0, 0.0), v(10.0, 10.0))
  guard! sk.curves[cross].kind is Line(a=q, ..)
  hold(sk, Coincident(p~, q~)) |> ignore
  let (kept, _) = @sketchedit.merge_lines(sk, @sketchedit.ids_of(sk, run))
  guard! sk.curve_index(kept) is Some(c)
  assert_eq(how_many(sk, k => k is PointOnCurve(c=on, ..) && on == c), 1)
  assert_eq(sk.curves.length(), 2)
  assert_true(sk.solve().ok())
}

///|
test "direction relations carry over and piece lengths go" {
  let sk = @sketch.Sketch::new()
  let run = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(25.0, 0.0)])
  for l in run {
    hold(sk, Horizontal(l~)) |> ignore
  }
  hold(sk, Length(l=run[1], value=15.0)) |> ignore
  let (kept, _) = @sketchedit.merge_lines(sk, @sketchedit.ids_of(sk, run))
  assert_eq(how_many(sk, k => k is Horizontal(..)), 1)
  assert_eq(how_many(sk, k => k is Length(..)), 0)
  let (a, b) = ends_at(sk, kept)
  assert_true(near(a, v(0.0, 0.0)) && near(b, v(25.0, 0.0)))
}

///|
test "lines that are not one run are refused" {
  let sk = @sketch.Sketch::new()
  let l = @sketchedit.ids_of(
    sk,
    [
      ..chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)]),
      line(sk, v(20.0, 0.0), v(30.0, 0.0)),
      line(sk, v(5.0, 0.0), v(15.0, 0.0)),
      sk.add_circle(v(50.0, 50.0), 5.0),
    ],
  )
  for
    asked, why in {
      0: "at least two",
      1: "one straight line",
      2: "end to end",
      3: "end to end",
      4: "not a line",
    } {
    let ids = if asked == 0 { [l[0]] } else { [l[0], l[asked]] }
    try @sketchedit.merge_lines(sk, ids) catch {
      Refused(said) => assert_true(said.contains(why))
    } noraise {
      _ => fail("merged: \{why}")
    }
  }
}

///|
test "an angle to a reversed piece keeps its line in place" {
  let sk = @sketch.Sketch::new()
  let l1 = line(sk, v(0.0, 5.0), v(10.0, 5.0))
  let l2 = line(sk, v(30.0, 5.0), v(10.0, 5.0))
  let l3 = line(sk, v(10.0, 5.0), v(10.0, 15.0))
  guard! sk.curves[l1].kind is Line(b=p, ..) &&
    sk.curves[l2].kind is Line(b=q, ..) &&
    sk.curves[l3].kind is Line(a=r, ..)
  hold(sk, Coincident(p~, q~)) |> ignore
  hold(sk, Coincident(p~, q=r)) |> ignore
  hold(sk, Angle(a=l2, b=l3, value=PI / 2.0, flip=true)) |> ignore
  let third = sk.curves[l3].id
  @sketchedit.edit(sk, sk => {
    @sketchedit.merge_lines(sk, @sketchedit.ids_of(sk, [l1, l2]))
  })
  |> ignore
  assert_eq(how_many(sk, k => k is Angle(..)), 1)
  let (a, b) = ends_at(sk, third)
  assert_true(near(a, v(10.0, 5.0)) && near(b, v(10.0, 15.0)))
}
