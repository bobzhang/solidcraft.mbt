// Shared by the tests ported from `crates/sketch/src/tests.rs` and its
// neighbours. The original repeats every solve without its constructive seed; the
// tests that turn the seed off are in `seed_switch_wbtest.mbt`.

///|
const PI : Double = 3.141592653589793

///|
const HALF_PI : Double = 1.5707963267948966

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn dot(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn perp(a : @values.Vec2) -> @values.Vec2 {
  v(-a.y, a.x)
}

///|
fn len(a : @values.Vec2) -> Double {
  @det.hypot(a.x, a.y)
}

///|
fn dist(a : @values.Vec2, b : @values.Vec2) -> Double {
  len(a - b)
}

///|
fn angle(a : @values.Vec2) -> Double {
  @det.atan2(a.y, a.x)
}

///|
fn from_angle(a : Double) -> @values.Vec2 {
  v(@det.cos(a), @det.sin(a))
}

///|
fn deg(d : Double) -> Double {
  d * (PI / 180.0)
}

///|
/// The original's pseudo-random numbers.
priv struct Lcg {
  mut state : UInt64
}

///|
fn Lcg::next(self : Lcg) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 11).to_double() / 9007199254740992.0
}

///|
fn Lcg::range(self : Lcg, lo : Double, hi : Double) -> Double {
  lo + self.next() * (hi - lo)
}

///|
/// Rough rectangle from four lines sharing corner points.
fn rect(
  sk : @sketch.Sketch,
  p : FixedArray[@values.Vec2],
) -> FixedArray[Int32] raise {
  let a = sk.add_point(p[0])
  let b = sk.add_point(p[1])
  let c = sk.add_point(p[2])
  let d = sk.add_point(p[3])
  [
    sk.add_line_pts(a, b),
    sk.add_line_pts(b, c),
    sk.add_line_pts(c, d),
    sk.add_line_pts(d, a),
  ]
}

///|
/// The two ends of an open curve, as point indices.
fn ends(sk : @sketch.Sketch, c : Int32) -> (Int32, Int32) raise {
  match sk.curves[c].kind.ends() {
    Some(e) => e
    None => fail("curve \{c} has no ends")
  }
}

///|
fn line_pts(
  sk : @sketch.Sketch,
  l : Int32,
) -> (@values.Vec2, @values.Vec2) raise {
  let (a, b) = ends(sk, l)
  (at(sk, a), at(sk, b))
}

///|
fn at(sk : @sketch.Sketch, p : Int32) -> @values.Vec2 {
  sk.points[p].pos
}

///|
fn center(sk : @sketch.Sketch, c : Int32) -> @values.Vec2 raise {
  sk.center(c).unwrap_or_error(Failure("curve \{c} has no centre"))
}

///|
fn radius(sk : @sketch.Sketch, c : Int32) -> Double raise {
  sk.radius(c).unwrap_or_error(Failure("curve \{c} has no radius"))
}

///|
/// Add several constraints; their ids.
fn hold_all(
  sk : @sketch.Sketch,
  kinds : Array[@sketch.ConstraintKind],
) -> Array[String] raise {
  let ids = []
  for k in kinds {
    ids.push(sk.add_constraint(k))
  }
  ids
}

///|
/// The distance `x − want` is within `tol`; NaN is not.
fn near(
  x : Double,
  want : Double,
  tol : Double,
  what~ : String = "",
) -> Unit raise {
  assert_true((x - want).abs() < tol, msg="\{what}: \{x} should be \{want}")
}

///|
fn near2(
  p : @values.Vec2,
  want : @values.Vec2,
  tol : Double,
  what~ : String = "",
) -> Unit raise {
  assert_true(
    dist(p, want) < tol,
    msg="\{what}: (\{p.x}, \{p.y}) should be (\{want.x}, \{want.y})",
  )
}

///|
fn solved(
  sk : @sketch.Sketch,
  what~ : String = "",
) -> @sketch.SolveReport raise {
  let rep = sk.solve()
  assert_true(rep.ok(), msg="\{what}: \{@debug.to_string(rep)}")
  rep
}

///|
fn positions(sk : @sketch.Sketch) -> Array[@values.Vec2] {
  sk.points.map(p => p.pos)
}

///|
fn refused(sk : @sketch.Sketch, kind : @sketch.ConstraintKind) -> Unit raise {
  let before = sk.constraints.length()
  let id = sk.add_constraint(kind) catch {
    _ => {
      assert_eq(sk.constraints.length(), before)
      return
    }
  }
  fail("\{@debug.to_string(kind)} was accepted as \{id}")
}

///|
/// Why adding something was refused; `None` when it was not.
fn refusal(add : () -> Int32 raise @sketch.SketchError) -> @sketch.SketchError? {
  try add() |> ignore catch {
    e => Some(e)
  } noraise {
    _ => None
  }
}
