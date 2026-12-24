// A tangency read at the point where two curves meet, from
// `crates/sketch/src/coincident_tangent_tests.rs`.

///|
fn circumcentre(
  a : @values.Vec2,
  t : @values.Vec2,
  b : @values.Vec2,
) -> @values.Vec2 {
  let d = 2.0 * (a.x * (t.y - b.y) + t.x * (b.y - a.y) + b.x * (a.y - t.y))
  let a2 = dot(a, a)
  let t2 = dot(t, t)
  let b2 = dot(b, b)
  v(
    (a2 * (t.y - b.y) + t2 * (b.y - a.y) + b2 * (a.y - t.y)) / d,
    (a2 * (b.x - t.x) + t2 * (a.x - b.x) + b2 * (t.x - a.x)) / d,
  )
}

///|
priv struct Joint {
  sk : @sketch.Sketch
  line : Int32
  arc : Int32
  line_end : Int32
  arc_start : Int32
}

///|
/// Line (0,0)-(10,0) and the arc through (10,0), (15,5), (10,10), each
/// coordinate moved by `j`; the ends are two points held together.
fn joint(j : Array[Double]) -> Joint raise {
  let sk = @sketch.Sketch::new()
  let line = sk.add_line(v(j[0], j[1]), v(10.0 + j[2], j[3]))
  let a = v(10.0 + j[4], j[5])
  let t = v(15.0 + j[6], 5.0 + j[7])
  let b = v(10.0 + j[8], 10.0 + j[9])
  let arc = sk.add_arc(circumcentre(a, t, b), a, b)
  let line_end = ends(sk, line).1
  let arc_start = ends(sk, arc).0
  hold_all(sk, [Coincident(p=line_end, q=arc_start), Tangent(a=line, b=arc)])
  |> ignore
  { sk, line, arc, line_end, arc_start, }
}

///|
/// The part along the line of the radius from `c` to `p`: how far from tangent.
fn off_square(
  sk : @sketch.Sketch,
  line : Int32,
  c : Int32,
  p : Int32,
) -> Double raise {
  let (p0, p1) = line_pts(sk, line)
  dot(at(sk, p) - center(sk, c), p1 - p0) / len(p1 - p0)
}

///|
fn Joint::error(self : Joint) -> Double raise {
  off_square(self.sk, self.line, self.arc, self.arc_start)
}

///|
fn jitter(rng : Lcg, n : Int32, amp : Double) -> Array[Double] {
  Array::makei(n, _ => if amp == 0.0 { 0.0 } else { rng.range(-amp, amp) })
}

///|
let rough : Array[Double] = [
  0.03, -0.04, 0.02, 0.05, -0.05, 0.04, 0.04, -0.03, -0.02, 0.05,
]

///|
test "coincident tangent holds in the stored points" {
  let rng = { state: 12345UL, }
  for amp in [0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 0.05, 0.1, 0.25, 0.5, 1.0, 2.0] {
    let what = "amp \{amp}"
    let jt = joint(jitter(rng, 10, amp))
    let rep = solved(jt.sk, what~)
    near(jt.error(), 0.0, 1.0e-8, what~)
    near2(at(jt.sk, jt.line_end), at(jt.sk, jt.arc_start), 1.0e-8, what~)
    assert_eq(rep.dof, 6, msg=what)
    assert_true(rep.redundant.is_empty(), msg=what)
  }
}

///|
test "coincident tangent dof does not depend on the start" {
  for j in [Array::make(10, 0.0), rough] {
    let rep = joint(j).sk.solve()
    // 4 (line) + 5 (arc) - 2 (coincident) - 1 (tangent).
    assert_eq(rep.dof, 6)
    assert_true(rep.redundant.is_empty())
    assert_true(rep.failing.is_empty())
  }
}

///|
test "a coincident chain still finds the touch point" {
  let jt = joint(rough)
  let mid = jt.sk.add_point(v(10.0, 0.0))
  jt.sk.constraints.remove(0) |> ignore
  hold_all(jt.sk, [
    Coincident(p=jt.line_end, q=mid),
    Coincident(p=mid, q=jt.arc_start),
  ])
  |> ignore
  solved(jt.sk) |> ignore
  near(jt.error(), 0.0, 1.0e-8)
}

///|
test "a duplicate dimension beside the tangent joint is still redundant" {
  let jt = joint(Array::make(10, 0.0))
  hold_all(jt.sk, [Length(l=jt.line, value=10.0), Length(l=jt.line, value=10.0)])
  |> ignore
  let rep = solved(jt.sk)
  assert_eq(rep.redundant.length(), 1)
  assert_eq(rep.dof, 5)
}

///|
test "conflicting dimensions beside the tangent joint still fail" {
  let jt = joint(Array::make(10, 0.0))
  hold_all(jt.sk, [Length(l=jt.line, value=10.0), Length(l=jt.line, value=12.0)])
  |> ignore
  let rep = jt.sk.solve()
  assert_eq(rep.status, Failed)
  assert_false(rep.failing.is_empty())
}

///|
test "a free point contact is tangent and counted the same from every start" {
  let rng = { state: 2024UL, }
  for tied in [true, false] {
    for amp in [0.0, 0.01, 0.05, 0.5, 1.0] {
      let what = "tied \{tied} amp \{amp}"
      let j = jitter(rng, 8, amp)
      let sk = @sketch.Sketch::new()
      let line = sk.add_line(
        v(-8.0 + j[0], 5.0 + j[1]),
        v((if tied { 0.0 } else { 8.0 }) + j[2], 5.0 + j[3]),
      )
      let circle = sk.add_circle(v(j[4], j[5]), 5.0)
      let p = sk.add_point(v(j[6], 5.0 + j[7]))
      hold_all(sk, [
        if tied {
          Coincident(p~, q=ends(sk, line).1)
        } else {
          PointOnCurve(p~, c=line)
        },
        PointOnCurve(p~, c=circle),
        Tangent(a=line, b=circle),
        Radius(c=circle, value=5.0),
      ])
      |> ignore
      let rep = solved(sk, what~)
      assert_eq(rep.dof, if tied { 4 } else { 5 }, msg=what)
      assert_true(rep.redundant.is_empty(), msg=what)
      near(off_square(sk, line, circle, p), 0.0, 1.0e-8, what~)
    }
  }
}

///|
/// The line through the arc's centre and tangent to it: only a radius of 0
/// holds.
test "a tangent to a collapsed round curve fails" {
  let jt = joint(rough)
  guard! jt.sk.curves[jt.arc].kind is Arc(c~, ..)
  jt.sk.add_constraint(PointOnCurve(p=c, c=jt.line)) |> ignore
  let rep = jt.sk.solve()
  assert_eq(rep.status, Failed)
  assert_true(rep.failing.contains("k2"), msg=@debug.to_string(rep.failing))
}

///|
test "an infeasible tangent joint names the tangent too" {
  let jt = joint(rough)
  guard! jt.sk.curves[jt.arc].kind is Arc(c~, ..)
  hold_all(jt.sk, [
    Radius(c=jt.arc, value=5.0),
    PointLineDistance(p=c, l=jt.line, value=4.0),
  ])
  |> ignore
  let rep = jt.sk.solve()
  assert_eq(rep.status, Failed)
  assert_true(rep.failing.contains("k2"), msg=@debug.to_string(rep.failing))
}

///|
test "constraint residual still shows a violated tying constraint" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(-5.0, 3.0), v(5.0, 3.0))
  let c = sk.add_circle(v(0.0, 0.0), 5.0)
  let q = sk.add_point(v(0.0, 5.0))
  hold_all(sk, [
    PointOnCurve(p=q, c~),
    Coincident(p=ends(sk, l).1, q~),
    Tangent(a=l, b=c),
  ])
  |> ignore
  // The centre is 3 from the line, against a radius of 5.
  near(sk.constraint_residual(2).unwrap(), 2.0, 1.0e-12)
}

///|
test "a midpoint contact is tangent and counted the same from every start" {
  let rng = { state: 5UL, }
  for amp in [0.0, 0.05, 0.5] {
    let what = "amp \{amp}"
    let j = jitter(rng, 6, amp)
    let sk = @sketch.Sketch::new()
    let l = sk.add_line(v(-8.0 + j[0], 5.0 + j[1]), v(8.0 + j[2], 5.0 + j[3]))
    let c = sk.add_circle(v(j[4], j[5]), 5.0)
    let m = sk.add_point(v(0.0, 5.0))
    hold_all(sk, [Midpoint(p=m, l~), PointOnCurve(p=m, c~), Tangent(a=l, b=c)])
    |> ignore
    let rep = solved(sk, what~)
    assert_eq(rep.dof, 5, msg=what)
    assert_true(rep.redundant.is_empty(), msg=what)
    near(off_square(sk, l, c, m), 0.0, 1.0e-8, what~)
  }
}

///|
test "a tangent is never failing while the sketch is solved" {
  let rng = { state: 31UL, }
  for trial in 0..<60 {
    let jt = joint(jitter(rng, 10, [0.05, 0.4, 1.0][trial % 3]))
    let rep = jt.sk.solve()
    if rep.ok() {
      assert_true(rep.failing.is_empty(), msg="trial \{trial}")
    }
  }
}
