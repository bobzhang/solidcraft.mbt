///|
/// A value's powers of length, angle and mass, in that order (`(-3, 0, 1)` is a
/// density).
type Dims = (Int32, Int32, Int32)

///|
/// A dimensioned value: a number in mm, radians and grams (and their powers)
/// and its powers of length, angle and mass.
#derive(Eq, Debug)
pub(all) struct Value {
  v : Double
  len : Int32
  ang : Int32
  mass : Int32
}

///|
/// `x` (in mm, radians, grams, mm³ or mm²) as a value of this kind.
pub fn Value::of_kind(kind : Kind, x : Double) -> Value {
  Value::with_dims(x, kind.dims())
}

///|
/// A unit-less number.
pub fn Value::num(v : Double) -> Value {
  Value::of_kind(Unitless, v)
}

///|
/// A length in millimetres.
pub fn Value::length(mm : Double) -> Value {
  Value::of_kind(Length, mm)
}

///|
/// An angle in radians.
pub fn Value::angle(rad : Double) -> Value {
  Value::of_kind(Angle, rad)
}

///|
/// A mass in grams.
pub fn Value::mass(g : Double) -> Value {
  Value::of_kind(Mass, g)
}

///|
/// The value's powers. Units are compared through these alone.
fn Value::dims(self : Value) -> Dims {
  (self.len, self.ang, self.mass)
}

///|
fn Value::same_dims(self : Value, other : Value) -> Bool {
  self.dims() == other.dims()
}

///|
/// A number with these powers.
fn Value::with_dims(v : Double, dims : Dims) -> Value {
  { v, len: dims.0, ang: dims.1, mass: dims.2, }
}

///|
pub fn Value::unitless(self : Value) -> Bool {
  self.dims() == (0, 0, 0)
}

///|
/// The value's kind, if it is a plain length, angle, mass, volume, area or
/// number (a density is none of them).
pub fn Value::kind(self : Value) -> Kind? {
  Kind::of_dims(self.dims())
}

///|
/// Convert to the expected kind (mm, radians, grams, mm³ or mm²), reading a
/// unit-less result in the given defaults.
pub fn Value::to_kind(
  self : Value,
  kind : Kind,
  defaults~ : Defaults = Defaults::default(),
) -> Double raise ExprError {
  let out = if self.kind() is Some(k) && k == kind {
    self.v
  } else if self.unitless() {
    self.v * defaults.scale(kind)
  } else {
    let hint = if kind is Unitless && self.kind() is Some(Length) {
      " (a count needs a unit-less value: divide by a length, e.g. `floor(L / (210 mm))`)"
    } else if kind is Length && self.len > 1 && self.ang == 0 && self.mass == 0 {
      " (a length needs a 1D value: divide by a length, e.g. `(L * L) / (1 mm)`, or set the parameter's Unit to none in Parameters)"
    } else {
      ""
    }
    raise ExprError("expected \{kind.word()}, got \{self.describe()}\{hint}")
  }
  guard is_finite(out) else { raise ExprError("result is not a finite number") }
  out
}

///|
/// "a length", "an angle", "a value in length^-3·mass"…
pub fn Value::describe(self : Value) -> String {
  if self.kind() is Some(kind) {
    return kind.word()
  }
  let parts : Array[String] = []
  for part in [("length", self.len), ("angle", self.ang), ("mass", self.mass)] {
    match part {
      (_, 0) => ()
      (name, 1) => parts.push(name)
      (name, n) => parts.push("\{name}^\{n}")
    }
  }
  "a value in \{parts.join("·")}"
}

///|
/// A number in the given unit (50.8 mm in `in` is 2, 500 g in `kg` 0.5); a unit
/// of another kind than the value's, or an unknown one, leaves it as is.
pub fn value_in_unit(value : Value, unit : String) -> Double {
  if unit_info(unit) is Some((kind, size)) &&
    value.kind() is Some(k) &&
    k == kind &&
    size != 0.0 {
    value.v / size
  } else {
    value.v
  }
}

///|
/// The number a reply reports for a value: millimetres for a length, degrees
/// for an angle, grams for a mass, mm³ for a volume, mm² for an area, as-is for
/// a unit-less or compound value.
pub fn reported_value(value : Value) -> Double {
  if value.kind() is Some(Angle) {
    value.v * (180.0 / pi)
  } else {
    value.v
  }
}

///|
/// The number a person would read for `x`: the shortest decimal that reads back
/// after rounding off the last few bits (12 significant digits), so `30 deg`
/// stored as 29.999999999999996 reports 30 and `0.1 + 0.2` reports 0.3. Only
/// what is *reported* is rounded; stored values and evaluation keep full
/// precision.
pub fn round_reported(x : Double) -> Double {
  if !is_finite(x) || x == 0.0 {
    return x
  }
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  // `x` is `mantissa` × 2^`power`, exactly.
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | (1UL << 52), exponent - 1075)
  }
  let top = @bigint.BigInt::from_uint64(mantissa) <<
    (if power > 0 { power } else { 0 })
  let bottom = 1N << (if power < 0 { -power } else { 0 })
  // Finds the `shift` for which `x` × 10^`shift` has 12 digits before the
  // point: about right from the number of bits, then corrected.
  let scaled = (shift : Int32) => {
    if shift >= 0 {
      (top * 10N.pow(@bigint.BigInt::from_int(shift)), bottom)
    } else {
      (top, bottom * 10N.pow(@bigint.BigInt::from_int(-shift)))
    }
  }
  let magnitude = (top.bit_length() - bottom.bit_length()).to_double() *
    0.3010299956639812
  let mut shift = 11 - magnitude.floor().to_int()
  let mut ratio = scaled(shift)
  while ratio.0 < 100000000000N * ratio.1 {
    shift += 1
    ratio = scaled(shift)
  }
  while ratio.0 >= 1000000000000N * ratio.1 {
    shift -= 1
    ratio = scaled(shift)
  }
  // The nearest whole number, a tie to the even one, as Rust's `{:.11e}`.
  let (n, d) = ratio
  let digits = n / d
  let twice = n % d * 2N
  let up = twice > d || (twice == d && digits % 2N == 1N)
  let digits = if up { digits + 1N } else { digits }
  let read = parse_number("\{digits}e\{-shift}").unwrap_or(x)
  if x < 0.0 {
    -read
  } else {
    read
  }
}
