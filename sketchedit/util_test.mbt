// Shared by the tests ported from `crates/engine/src/cmd/sketch_modify_tests.rs` and its
// neighbours. Where the original draws through its commands, the constraints those add
// (`infer`, `connect`) are added here by hand.

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dist, dot, len}

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
const PI : Double = 3.141592653589793

///|
fn near(a : @values.Vec2, b : @values.Vec2) -> Bool {
  a.dist(b) < 1.0e-6
}

///|
fn close(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-6
}

///|
fn line(sk : @sketch.Sketch, a : @values.Vec2, b : @values.Vec2) -> Int32 raise {
  sk.add_line(a, b)
}

///|
/// The lines through `points`, sharing their corners.
fn chain(
  sk : @sketch.Sketch,
  points : Array[@values.Vec2],
  closed~ : Bool = false,
) -> Array[Int32] raise {
  let ps = []
  for p in points {
    ps.push(sk.add_point(p))
  }
  let out = []
  for i in 1..<ps.length() {
    out.push(sk.add_line_pts(ps[i - 1], ps[i]))
  }
  if closed {
    out.push(sk.add_line_pts(ps[ps.length() - 1], ps[0]))
  }
  out
}

///|
fn hold(sk : @sketch.Sketch, kind : @sketch.ConstraintKind) -> String raise {
  sk.add_constraint(kind)
}

///|
/// A rectangle as the original's 2-Point Rectangle leaves it: from the lower left corner
/// round, its sides horizontal and vertical.
fn rectangle(
  sk : @sketch.Sketch,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Array[Int32] raise {
  let sides = chain(sk, [a, v(b.x, a.y), b, v(a.x, b.y)], closed=true)
  for i, l in sides {
    ignore(hold(sk, if i % 2 == 0 { Horizontal(l~) } else { Vertical(l~) }))
  }
  sides
}

///|
/// A Center Rectangle: with both diagonals, the centre at the middle of the first.
fn center_rectangle(
  sk : @sketch.Sketch,
  c : @values.Vec2,
  corner : @values.Vec2,
) -> (Array[Int32], Array[Int32], Int32) raise {
  let sides = rectangle(sk, c - (corner - c), corner)
  let p = i => ends(sk, sides[i]).0
  let diagonals = [sk.add_line_pts(p(0), p(2)), sk.add_line_pts(p(1), p(3))]
  for d in diagonals {
    sk.curves[d].construction = true
  }
  let centre = sk.add_point(c)
  ignore(hold(sk, Midpoint(p=centre, l=diagonals[0])))
  (sides, diagonals, centre)
}

///|
fn ends(sk : @sketch.Sketch, ci : Int32) -> (Int32, Int32) {
  sk.curves[ci].kind.ends().unwrap_or((-1, -1))
}

///|
/// Where the ends of a curve are.
fn places(sk : @sketch.Sketch, ci : Int32) -> (@values.Vec2, @values.Vec2) {
  let (a, b) = ends(sk, ci)
  (at(sk, a), at(sk, b))
}

///|
fn at(sk : @sketch.Sketch, p : Int32) -> @values.Vec2 {
  sk.point(p).unwrap_or(v(1.0e9, 1.0e9))
}

///|
fn named(sk : @sketch.Sketch, id : String) -> @values.Vec2 {
  at(sk, sk.resolve_point(id).unwrap_or(-1))
}

///|
fn index(sk : @sketch.Sketch, id : String) -> Int32 {
  sk.curve_index(id).unwrap_or(-1)
}

///|
fn shape(sk : @sketch.Sketch, ci : Int32) -> @sketch.Shape {
  guard! @sketch.shape_of(sk, ci) is Some(shape)
  shape
}

///|
fn dof(sk : @sketch.Sketch) -> Int32 {
  sk.copy().solve().dof
}

///|
fn count_at(sk : @sketch.Sketch, q : @values.Vec2) -> Int32 {
  sk.points.filter(p => p.pos.dist(q) < 1.0e-7).length()
}

///|
fn areas(sk : @sketch.Sketch) -> Array[Double] {
  let out = @regions.find_profiles(sk).map(p => p.area)
  out.sort()
  out
}

///|
/// Pull a point to a place, as a drag does at its end.
fn pull(sk : @sketch.Sketch, p : Int32, to : @values.Vec2) -> Unit raise {
  sk.points[p].pos = to
  let report = sk.solve_with(hold={ points: [p], radii: [], })
  assert_true(report.ok())
}

///|
/// The reason a call is refused with; the sketch stays as it was.
fn why(
  sk : @sketch.Sketch,
  f : (@sketch.Sketch) -> Unit raise @sketchedit.Refused,
) -> String raise {
  let before = sk.copy()
  ignore(@sketchedit.edit(sk, f)) catch {
    Refused(why) => {
      assert_true(sk == before)
      return why
    }
  }
  fail("not refused")
}

///|
fn trim(sk : @sketch.Sketch, ci : Int32, p : @values.Vec2) -> Bool raise {
  let (out, report) = @sketchedit.edit(sk, sk => @sketchedit.trim(sk, ci, p))
  assert_true(report.ok())
  out.deleted
}

///|
fn split(
  sk : @sketch.Sketch,
  ci : Int32,
  p : @values.Vec2,
) -> Array[Int32] raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.break_around(sk, ci, p)
  })
  assert_true(report.ok())
  out.map(id => index(sk, id))
}

///|
fn split_at(
  sk : @sketch.Sketch,
  ci : Int32,
  points : Array[@values.Vec2],
) -> Array[Int32] raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.break_at(sk, ci, points)
  })
  assert_true(report.ok())
  out.map(id => index(sk, id))
}

///|
/// How many ends of drawn curves no other end meets.
fn loose_ends(sk : @sketch.Sketch) -> Int32 {
  let all = []
  for i, c in sk.curves {
    if !c.construction && c.kind.ends() is Some(_) {
      let (a, b) = places(sk, i)
      all.append([a, b])
    }
  }
  all.filter(p => all.filter(q => near(p, q)).length() < 2).length()
}
