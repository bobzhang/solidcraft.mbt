// The tests of `in_line.rs`.

///|
fn stroke(ax : Double, ay : Double, bx : Double, by : Double) -> @values.Seg2 {
  Line(a=@values.vec2(ax, ay), b=@values.vec2(bx, by))
}

///|
/// From (5, 0) along +x: the segment under it, the two it meets end to end (one 0.005
/// short of touching, within `ALONG_MM`), and one drawn backwards, chain into -4 to
/// 30, whatever order they come in. One 10 past the chain's end, one 0.5 off the line
/// and running beside it, one across it, a slanted one through the point and an arc
/// are not in line.
test "in line reach chains touching collinear strokes and ignores parallel offset ones" {
  let v = @values.vec2
  let segs : Array[@values.Seg2] = [
    stroke(25.005, 0.0, 30.0, 0.0),
    stroke(10.0, 0.0, 25.0, 0.0),
    stroke(40.0, 0.0, 50.0, 0.0),
    stroke(-5.0, 0.5, 60.0, 0.5),
    stroke(5.0, -3.0, 5.0, 3.0),
    stroke(0.0, -1.0, 10.0, 1.0),
    Arc(center=v(5.0, 3.0), radius=3.0, start=0.0, sweep=3.0),
    stroke(0.0, 0.0, 10.0, 0.0),
    stroke(0.0, 0.0, -4.0, 0.0),
  ]
  let lines = () => segs.iter()
  let close = (a : @values.Vec2, b) => a.dist(b) < 1.0e-12
  let p = v(5.0, 0.0)
  let u = v(1.0, 0.0)
  let (behind, ahead) = in_line_reach(p, u, lines).unwrap()
  assert_true(close(behind, v(-4.0, 0.0)) && close(ahead, v(30.0, 0.0)))
  // Against the ray, the same span with its ends the other way round.
  let (behind, ahead) = in_line_reach(p, -u, lines).unwrap()
  assert_true(close(behind, v(30.0, 0.0)) && close(ahead, v(-4.0, 0.0)))
  // A point on a segment's end is held by it; a point 5 past the chain's end is held
  // by none.
  let (_, ahead) = in_line_reach(v(40.0, 0.0), u, lines).unwrap()
  assert_true(close(ahead, v(50.0, 0.0)))
  assert_eq(in_line_reach(v(35.0, 0.0), u, lines), None)
  // 0.02 off the line, every segment is off it too.
  assert_eq(in_line_reach(v(5.0, 0.02), u, lines), None)
  assert_eq(in_line_reach(p, u, () => Iter::empty()), None)
}

///|
/// The work an extension line costs, counted, not timed: the segments read. One pass
/// reads every line of the view, so a lone edge in line costs two passes (one finds
/// it, one finds nothing more) and a point on no edge one. A chain of `k` links met
/// farthest first, the worst order, costs `k + 1`, and no chain more than
/// `MOST_PASSES`: 200 strokes off the line stand for the rest of a busy view.
test "in line reach reads each line once a pass" {
  // Link `i` runs from x = i to x = i + 1 on y = 0; listed farthest first.
  let view = (k : Int32) => {
    let out : Array[@values.Seg2] = []
    for i in 0..<k {
      let x = (k - 1 - i).to_double()
      out.push(stroke(x, 0.0, x + 1.0, 0.0))
    }
    for i in 0..<200 {
      let y = 1.0 + i.to_double()
      out.push(stroke(0.0, y, 5.0, y))
    }
    out
  }
  let count = (p, segs : Array[@values.Seg2]) => {
    let mut reads = 0
    let counted = () => {
      segs
      .iter()
      .map(s => {
        reads += 1
        s
      })
    }
    let found = in_line_reach(p, @values.vec2(1.0, 0.0), counted)
    let ahead = match found {
      Some((_, ahead)) => Some(ahead.x)
      None => None
    }
    (ahead, reads / segs.length())
  }
  let at = @values.vec2(0.5, 0.0)
  assert_eq(count(at, view(1)), (Some(1.0), 2), msg="a lone edge: two passes")
  assert_eq(
    count(@values.vec2(0.5, 0.5), view(1)),
    (None, 1),
    msg="on no edge: one pass",
  )
  assert_eq(
    count(at, view(4)),
    (Some(4.0), 5),
    msg="four links met farthest first",
  )
  assert_eq(
    count(at, view(100)),
    (Some(MOST_PASSES.to_double()), MOST_PASSES),
    msg="capped",
  )
}

///|
/// The segment's ends from the point along the ray, in its own order, only for a
/// straight segment along the ray's line: parallel within 1e-9 and each end within
/// `ALONG_MM` of it.
test "along line gives a segment's ends on the ray's line only" {
  let p = @values.vec2(1.0, 2.0)
  let u = @values.vec2(0.0, 1.0)
  assert_eq(along_line(p, u, stroke(1.0, 5.0, 1.0, 3.0)), Some((3.0, 1.0)))
  assert_eq(along_line(p, u, stroke(1.009, 5.0, 1.009, 3.0)).unwrap().0, 3.0)
  assert_eq(along_line(p, u, stroke(1.02, 5.0, 1.02, 3.0)), None)
  assert_eq(
    along_line(p, u, stroke(1.0, 5.0, 1.0, 5.0)),
    None,
    msg="no length, no direction",
  )
  assert_eq(
    along_line(p, u, stroke(0.0, 2.0, 3.0, 2.0)),
    None,
    msg="across the ray",
  )
}

///|
/// Hostile numbers find nothing and never panic: a point or a direction that is not
/// finite, segments with ends that are not finite or are huge, and a zero direction.
test "in line reach survives hostile numbers" {
  let bad = [
    @double.not_a_number,
    @double.infinity,
    @double.neg_infinity,
    @double.max_value,
    -@double.max_value,
    0.0,
    1.0e300,
  ]
  let segs = [stroke(0.0, 0.0, 10.0, 0.0)]
  for x in bad {
    for y in bad {
      segs.push(stroke(x, y, y, x))
      segs.push(stroke(0.0, 0.0, x, y))
    }
  }
  let lines = () => segs.iter()
  for x in bad {
    for y in bad {
      let p = @values.vec2(x, y)
      for u in [@values.vec2_x, p, @values.vec2_zero] {
        in_line_reach(p, u, lines) |> ignore
      }
    }
  }
  // A finite point on the finite segment still finds it among them.
  let (behind, ahead) = in_line_reach(
    @values.vec2(2.0, 0.0),
    @values.vec2_x,
    lines,
  ).unwrap()
  assert_true(behind.x <= 0.0 && ahead.x >= 10.0)
}
