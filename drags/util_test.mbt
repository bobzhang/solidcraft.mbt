// Shared by the tests ported from `crates/engine/src/cmd/sketch_ux_tests.rs`. Where the
// original draws through its commands, what those add is added here by hand.

///|
extend @values.Vec2 with @geom.Vec2Geom::{angle, cross, dist, len, perp}

///|
const TAU : Double = 6.283185307179586

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn polar(angle : Double, r : Double) -> @values.Vec2 {
  v(@det.cos(angle) * r, @det.sin(angle) * r)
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
fn ends(sk : @sketch.Sketch, l : Int32) -> (Int32, Int32) {
  sk.curves[l].kind.ends().unwrap()
}

///|
fn at(sk : @sketch.Sketch, p : Int32) -> @values.Vec2 {
  sk.points[p].pos
}

///|
fn fix(sk : @sketch.Sketch, points : Array[Int32]) -> Unit {
  for p in points {
    sk.points[p].fixed = true
  }
}

///|
fn spots(sk : @sketch.Sketch) -> Array[@values.Vec2] {
  sk.points.map(p => p.pos)
}

///|
/// Drag, and see that what follows is solved.
fn pull(
  sk : @sketch.Sketch,
  grab : @drags.Grab,
  from : @values.Vec2,
  to : @values.Vec2,
) -> Double raise {
  let (d, report) = @drags.drag(sk, grab, from, to)
  assert_true(report is Some(r) && r.ok())
  d.reached
}

///|
/// The original's random numbers.
priv struct Lcg {
  mut seed : UInt64
}

///|
fn Lcg::next(self : Lcg) -> Double {
  self.seed = self.seed * 6364136223846793005UL + 1442695040888963407UL
  (self.seed >> 11).to_double() / 9007199254740992.0
}

///|
/// An arm of 30 and 20 from the fixed shoulder: its two lines, the shoulder, the elbow and the
/// hand.
fn arm(
  sk : @sketch.Sketch,
  shoulder : @values.Vec2,
  elbow : @values.Vec2,
  hand : @values.Vec2,
) -> (Int32, Int32, Int32) raise {
  let lines = chain(sk, [shoulder, elbow, hand])
  let (s, e) = ends(sk, lines[0])
  let h = ends(sk, lines[1]).1
  fix(sk, [s])
  sk.add_constraint(Length(l=lines[0], value=30)) |> ignore
  sk.add_constraint(Length(l=lines[1], value=20)) |> ignore
  (s, e, h)
}

///|
/// Which side of the line from `a` to `b` the point `p` is on.
fn side(sk : @sketch.Sketch, a : Int32, b : Int32, p : Int32) -> Bool {
  (at(sk, b) - at(sk, a)).cross(at(sk, p) - at(sk, a)) > 0.0
}
