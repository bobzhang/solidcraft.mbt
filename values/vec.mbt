///|
/// 2D vector / point (sketch space). Saved as `[x, y]`.
#derive(Eq, Debug)
pub(all) struct Vec2 {
  x : Double
  y : Double
}

///|
/// 3D vector / point (model space, Z up). Saved as `[x, y, z]`.
#derive(Eq, Debug)
pub(all) struct Vec3 {
  x : Double
  y : Double
  z : Double
}

///|
pub fn vec2(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
pub fn vec3(x : Double, y : Double, z : Double) -> Vec3 {
  { x, y, z, }
}

///|
pub let vec2_zero : Vec2 = { x: 0.0, y: 0.0, }

///|
pub let vec2_x : Vec2 = { x: 1.0, y: 0.0, }

///|
pub let vec2_y : Vec2 = { x: 0.0, y: 1.0, }

///|
pub let vec3_zero : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }

///|
pub let vec3_x : Vec3 = { x: 1.0, y: 0.0, z: 0.0, }

///|
pub let vec3_y : Vec3 = { x: 0.0, y: 1.0, z: 0.0, }

///|
pub let vec3_z : Vec3 = { x: 0.0, y: 0.0, z: 1.0, }

///|
pub fn is_finite(x : Double) -> Bool {
  !(x.is_nan() || x.is_inf())
}

///|
/// Both components finite.
pub fn Vec2::is_finite(self : Vec2) -> Bool {
  is_finite(self.x) && is_finite(self.y)
}

///|
/// Every component finite.
pub fn Vec3::is_finite(self : Vec3) -> Bool {
  is_finite(self.x) && is_finite(self.y) && is_finite(self.z)
}

///|
/// `(x, y, z)` (`extend` in the original, a reserved word here).
pub fn Vec2::with_z(self : Vec2, z : Double) -> Vec3 {
  { x: self.x, y: self.y, z, }
}

///|
/// The components in single precision (for drawing).
pub fn Vec3::to_floats(self : Vec3) -> (Float, Float, Float) {
  (
    Float::from_double(self.x),
    Float::from_double(self.y),
    Float::from_double(self.z),
  )
}

///|
pub impl Default for Vec2 with fn default() {
  vec2_zero
}

///|
pub impl Default for Vec3 with fn default() {
  vec3_zero
}

///|
pub impl Add for Vec2 with fn add(self, o) {
  { x: self.x + o.x, y: self.y + o.y, }
}

///|
pub impl Sub for Vec2 with fn sub(self, o) {
  { x: self.x - o.x, y: self.y - o.y, }
}

///|
pub impl Neg for Vec2 with fn neg(self) {
  { x: -self.x, y: -self.y, }
}

///|
pub impl Add for Vec3 with fn add(self, o) {
  { x: self.x + o.x, y: self.y + o.y, z: self.z + o.z, }
}

///|
pub impl Sub for Vec3 with fn sub(self, o) {
  { x: self.x - o.x, y: self.y - o.y, z: self.z - o.z, }
}

///|
pub impl Neg for Vec3 with fn neg(self) {
  { x: -self.x, y: -self.y, z: -self.z, }
}

///|
/// `self * k` (MoonBit's `*` takes two values of one type).
pub fn Vec2::scale(self : Vec2, k : Double) -> Vec2 {
  { x: self.x * k, y: self.y * k, }
}

///|
/// `self / k`, component by component (not `scale(1.0 / k)`: that rounds twice).
pub fn Vec2::over(self : Vec2, k : Double) -> Vec2 {
  { x: self.x / k, y: self.y / k, }
}

///|
/// `self * k`.
pub fn Vec3::scale(self : Vec3, k : Double) -> Vec3 {
  { x: self.x * k, y: self.y * k, z: self.z * k, }
}

///|
/// `self / k`, component by component.
pub fn Vec3::over(self : Vec3, k : Double) -> Vec3 {
  { x: self.x / k, y: self.y / k, z: self.z / k, }
}

///|
/// Half away from zero, as Rust's `f64::round` (JavaScript's and MoonBit's
/// `round` send halves up).
pub fn round_half_away(x : Double) -> Double {
  let t = x.trunc()
  if (x - t).abs() >= 0.5 {
    t + (if x < 0.0 { -1.0 } else { 1.0 })
  } else {
    t
  }
}

///|
/// A number as Rust's `{}` prints it: whole values without `.0`.
fn plain(x : Double) -> String {
  let s = x.to_string()
  match s.strip_suffix(".0") {
    Some(v) => v.to_owned()
    None => s
  }
}

///|
/// A point or vector as a message shows it: `[x, y, z]`, each coordinate to a
/// thousandth of a millimetre (`-0` shown as `0`).
pub impl Show for Vec3 with fn output(self, logger) {
  let c = (x : Double) => plain(round_half_away(x * 1000.0) / 1000.0 + 0.0)
  logger.write_string("[\{c(self.x)}, \{c(self.y)}, \{c(self.z)}]")
}

///|
pub impl ToJson for Vec2 with fn to_json(self) {
  [self.x, self.y]
}

///|
pub impl ToJson for Vec3 with fn to_json(self) {
  [self.x, self.y, self.z]
}

///|
pub impl @json.FromJson for Vec2 with fn from_json(json, path) {
  match json {
    [Number(x, ..), Number(y, ..)] => { x, y, }
    _ => raise @json.JsonDecodeError((path, "expected [x, y]"))
  }
}

///|
pub impl @json.FromJson for Vec3 with fn from_json(json, path) {
  match json {
    [Number(x, ..), Number(y, ..), Number(z, ..)] => { x, y, z, }
    _ => raise @json.JsonDecodeError((path, "expected [x, y, z]"))
  }
}
