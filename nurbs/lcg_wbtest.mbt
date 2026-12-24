///|
/// A small deterministic generator for test data.
priv struct Lcg {
  mut state : UInt64
}

///|
fn Lcg::unit(self : Lcg) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 11).to_double() / 9007199254740992.0
}

///|
/// Three numbers of the generator, times `scale`.
fn Lcg::vec3(self : Lcg, scale : Double) -> @values.Vec3 {
  let x = self.unit()
  let y = self.unit()
  let z = self.unit()
  @values.vec3(x, y, z).scale(scale)
}

///|
/// Whether `f` raises.
fn[T] refused(f : () -> T raise) -> Bool {
  try {
    f() |> ignore
    false
  } catch {
    _ => true
  }
}

///|
fn length3(v : @values.Vec3) -> Double {
  v.dist(@values.vec3_zero)
}

///|
let test_knots : Array[Double] = [
  0.0, 0.0, 0.0, 0.0, 0.3, 0.3, 0.5, 0.9, 1.0, 1.0, 1.0, 1.0,
]

///|
fn samples() -> Array[Double] {
  Array::makei(201, k => k.to_double() / 200.0)
}
