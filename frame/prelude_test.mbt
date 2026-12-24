// Shared by the tests of this package.

///|
fn close(got : Double, want : Double, what : String) -> Unit raise {
  let tol = 1.0e-9 * (1.0 + want.abs())
  assert_true(
    (got - want).abs() <= tol,
    msg="\{what}: got \{got}, want \{want}",
  )
}

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
const PI : Double = 3.141592653589793

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, dist, normalized}

///|
extend @values.Loop2 with @profile.Loop2Geom::{signed_area}

///|
fn seg(
  id : String,
  a : (Double, Double),
  b : (Double, Double),
) -> @frame.Member {
  { id, a: v3(a.0, a.1, 0.0), b: v3(b.0, b.1, 0.0), }
}

///|
fn message(f : () -> Unit raise) -> String {
  try f() catch {
    @frame.FrameError::Invalid(s) => s
    e => "another error: \{e}"
  } noraise {
    _ => "no error"
  }
}

///|
extend @values.Vec2 with @geom.Vec2Geom::{len2}
