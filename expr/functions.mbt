///|
/// Functions an expression may call (name, signature), for autocomplete and
/// help.
pub let functions : ReadOnlyArray[(String, String)] = [
  ("sin", "sin(angle)"),
  ("cos", "cos(angle)"),
  ("tan", "tan(angle)"),
  ("asin", "asin(x) → angle"),
  ("acos", "acos(x) → angle"),
  ("atan", "atan(x) → angle"),
  ("atan2", "atan2(y, x) → angle"),
  ("sqrt", "sqrt(x)"),
  ("abs", "abs(x)"),
  ("min", "min(a, b, …)"),
  ("max", "max(a, b, …)"),
  ("floor", "floor(x)"),
  ("ceil", "ceil(x)"),
  ("round", "round(x)"),
  (
    "if", "if(condition, then, else): `then` when the condition is not 0 (both branches are evaluated)",
  ),
  ("lt", "lt(a, b): 1 when a < b, else 0 (same units)"),
  ("le", "le(a, b): 1 when a <= b, else 0"),
  ("gt", "gt(a, b): 1 when a > b, else 0"),
  ("ge", "ge(a, b): 1 when a >= b, else 0"),
  ("eq", "eq(a, b): 1 when a equals b (relative tolerance 1e-9), else 0"),
  ("ne", "ne(a, b): 1 when a differs from b, else 0"),
  ("exp", "exp(x)"),
  ("sinh", "sinh(x)"),
  ("cosh", "cosh(x)"),
  ("tanh", "tanh(x)"),
  ("asinh", "asinh(x)"),
  ("acosh", "acosh(x), x ≥ 1"),
  ("atanh", "atanh(x), −1 < x < 1"),
  ("ln", "ln(x)"),
  ("log", "log(x) (base 10)"),
  ("log10", "log10(x)"),
  ("sign", "sign(x)"),
  ("hypot", "hypot(a, b)"),
  ("pow", "pow(x, n)"),
  ("trunc", "trunc(x)"),
  ("mod", "mod(a, b)"),
]

///|
/// A unit-less number next to a value with these powers, in that value's
/// default unit.
fn scale_bare(x : Value, dims : Dims, d : Defaults) -> Double {
  if x.unitless() && Kind::of_dims(dims) is Some(kind) {
    x.v * d.scale(kind)
  } else {
    x.v
  }
}

///|
fn add(
  a : Value,
  b : Value,
  d : Defaults,
  sub~ : Bool = false,
) -> Value raise ExprError {
  let dims = if a.unitless() {
    b.dims()
  } else if b.unitless() || a.same_dims(b) {
    a.dims()
  } else {
    let verb = if sub { "subtract" } else { "add" }
    raise ExprError("cannot \{verb} \{a.describe()} and \{b.describe()}")
  }
  let x = scale_bare(a, dims, d)
  let y = scale_bare(b, dims, d)
  Value::with_dims(if sub { x - y } else { x + y }, dims)
}

///|
/// A value with these unit powers, each of which must be within ±16.
fn checked(v : Double, dims : Dims) -> Value raise ExprError {
  let (len, ang, mass) = dims
  guard len is (-16..<=16) && ang is (-16..<=16) && mass is (-16..<=16) else {
    raise ExprError("unit powers too large")
  }
  { v, len, ang, mass, }
}

///|
fn mul(a : Value, b : Value) -> Value raise ExprError {
  checked(a.v * b.v, (a.len + b.len, a.ang + b.ang, a.mass + b.mass))
}

///|
fn div(a : Value, b : Value) -> Value raise ExprError {
  if b.v == 0.0 {
    raise ExprError("division by zero")
  }
  checked(a.v / b.v, (a.len - b.len, a.ang - b.ang, a.mass - b.mass))
}

///|
fn modulo(a : Value, b : Value, d : Defaults) -> Value raise ExprError {
  let dims = if a.unitless() { b.dims() } else { a.dims() }
  if !(a.unitless() || b.unitless() || a.same_dims(b)) {
    raise ExprError("cannot take \{a.describe()} modulo \{b.describe()}")
  }
  let x = scale_bare(a, dims, d)
  let y = scale_bare(b, dims, d)
  if y == 0.0 {
    raise ExprError("modulo by zero")
  }
  // Unit conversion leaves the quotient an ulp or two off a whole number
  // (`3 in % 1 in` divides 76.2 mm by 25.4 mm), and the exact remainder is then
  // almost a whole divisor instead of 0. A quotient that close to a whole
  // number is that number, so the remainder is 0. Past 1e12 the quotient has no
  // fraction left to judge, so the exact remainder stands.
  let r = if near_whole(x / y) is Some(_) { 0.0 } else { rem_euclid(x, y) }
  Value::with_dims(r, dims)
}

///|
/// The whole number `q` is up to rounding: within 4 ulps of it, not 0, and
/// below 1e12.
fn near_whole(q : Double) -> Double? {
  let n = @values.round_half_away(q)
  if n != 0.0 && n.abs() < 1.0e12 && (q - n).abs() <= 4.0 * epsilon * n.abs() {
    Some(n)
  } else {
    None
  }
}

///|
fn pow(base : Value, e : Value) -> Value raise ExprError {
  if !e.unitless() {
    raise ExprError(
      "an exponent must be a unit-less number, not \{e.describe()}",
    )
  }
  let n = e.v
  let whole = @values.round_half_away(n)
  let k = if (n - whole).abs() < 1.0e-12 && n.abs() < 16.0 {
    whole.to_int()
  } else {
    0
  }
  if !base.unitless() && k == 0 && n != 0.0 {
    raise ExprError("a value with units needs a small whole-number exponent")
  }
  checked(@det.powf(base.v, n), (base.len * k, base.ang * k, base.mass * k))
}

///|
/// Which of the four quarter turns (0 to 3) an angle in radians comes to, if it
/// is a whole number of them up to rounding: `90 deg` is stored as a rounded
/// pi/2, so its cosine came out 6.1e-17 instead of 0. Within 4 ulps of the
/// quarter-turn count and below 1e12 quarter turns, where an ulp is still far
/// smaller than a quarter turn; zero is not matched, as a tiny angle's sine is
/// the angle.
fn quarter_turns(a : Double) -> Int32? {
  match near_whole(a / (pi / 2.0)) {
    Some(n) => Some(rem_euclid(n, 4.0).to_int())
    None => None
  }
}

///|
/// `x`, or 1 or -1 when it is one of them up to rounding. A ratio of equal
/// lengths written in two units (`76.2 mm / 3 in`) comes out an ulp or two off
/// 1, and `asin` or `acos` of it was refused as outside -1 to 1, or gave an
/// angle of 1e-6 degrees for 0.
fn snap_to_one(x : Double) -> Double {
  if (x.abs() - 1.0).abs() <= 4.0 * epsilon {
    signum(x)
  } else {
    x
  }
}

///|
fn one_argument(f : String, args : Array[Value]) -> Value raise ExprError {
  guard args is [a] else { raise ExprError("`\{f}` takes one argument") }
  a
}

///|
fn two_arguments(
  f : String,
  args : Array[Value],
) -> (Value, Value) raise ExprError {
  guard args is [a, b] else { raise ExprError("`\{f}` takes two arguments") }
  (a, b)
}

///|
/// The only argument, as an angle in radians.
fn angle_argument(
  f : String,
  args : Array[Value],
  d : Defaults,
) -> Double raise ExprError {
  let a = one_argument(f, args)
  match a.kind() {
    Some(Angle) => a.v
    Some(Unitless) => a.v * d.ang
    _ => raise ExprError("`\{f}` needs an angle, not \{a.describe()}")
  }
}

///|
fn unitless_number(f : String, a : Value) -> Double raise ExprError {
  guard a.unitless() else {
    raise ExprError("`\{f}` needs a unit-less number, not \{a.describe()}")
  }
  a.v
}

///|
/// The only argument, as a unit-less number.
fn number_argument(f : String, args : Array[Value]) -> Double raise ExprError {
  unitless_number(f, one_argument(f, args))
}

///|
/// Both values in the same unit: a bare number is brought to the other's (as in
/// `a + b`).
fn same_units(
  a : Value,
  b : Value,
  d : Defaults,
) -> (Value, Value) raise ExprError {
  (add(a, { ..b, v: 0.0, }, d), add(b, { ..a, v: 0.0, }, d))
}

///|
fn call(f : String, args : Array[Value], d : Defaults) -> Value raise ExprError {
  match f {
    "sin" => {
      let a = angle_argument(f, args, d)
      let sin = match quarter_turns(a) {
        Some(1) => 1.0
        Some(3) => -1.0
        Some(_) => 0.0
        None => @det.sin(a)
      }
      Value::num(sin)
    }
    "cos" => {
      let a = angle_argument(f, args, d)
      let cos = match quarter_turns(a) {
        Some(0) => 1.0
        Some(2) => -1.0
        Some(_) => 0.0
        None => @det.cos(a)
      }
      Value::num(cos)
    }
    "tan" => {
      let a = angle_argument(f, args, d)
      // Only a half turn is exact: the tangent of an odd quarter turn is not a
      // number.
      let exact = quarter_turns(a) is Some(0 | 2)
      Value::num(if exact { 0.0 } else { @det.tan(a) })
    }
    "asin" | "acos" => {
      let x = snap_to_one(number_argument(f, args))
      guard x >= -1.0 && x <= 1.0 else {
        raise ExprError("`\{f}` needs a number between -1 and 1")
      }
      Value::angle(if f == "asin" { @det.asin(x) } else { @det.acos(x) })
    }
    "atan" => Value::angle(@det.atan(number_argument(f, args)))
    "atan2" => {
      let (y, x) = two_arguments(f, args)
      let (y, x) = same_units(y, x, d)
      guard y.same_dims(x) else {
        raise ExprError("`atan2` needs two values with the same units")
      }
      Value::angle(@det.atan2(y.v, x.v))
    }
    "sqrt" => {
      let a = one_argument(f, args)
      let { v, len, ang, mass, } = a
      if len % 2 != 0 || ang % 2 != 0 || mass % 2 != 0 {
        raise ExprError("sqrt of an odd power of a unit")
      }
      if v < 0.0 {
        raise ExprError("sqrt of a negative number")
      }
      { v: v.sqrt(), len: len / 2, ang: ang / 2, mass: mass / 2, }
    }
    "abs" => {
      let a = one_argument(f, args)
      { ..a, v: a.v.abs(), }
    }
    "sign" => {
      let x = one_argument(f, args).v
      // The sign of zero is 0, whatever its sign bit.
      Value::num(if x == 0.0 { 0.0 } else { signum(x) })
    }
    "floor" | "ceil" | "round" | "trunc" => {
      let a = one_argument(f, args)
      { ..a, v: round_to_whole(f, a, d), }
    }
    "exp" => Value::num(@det.exp(number_argument(f, args)))
    "sinh" => Value::num(@det.sinh(number_argument(f, args)))
    "cosh" => Value::num(@det.cosh(number_argument(f, args)))
    "tanh" => Value::num(@det.tanh(number_argument(f, args)))
    "asinh" => Value::num(@det.asinh(number_argument(f, args)))
    "acosh" => {
      let x = snap_to_one(number_argument(f, args))
      guard x >= 1.0 else {
        raise ExprError("`acosh` needs a number of at least 1")
      }
      Value::num(@det.acosh(x))
    }
    "atanh" => {
      let x = number_argument(f, args)
      guard x > -1.0 && x < 1.0 else {
        raise ExprError(
          "`atanh` needs a number between -1 and 1, both excluded",
        )
      }
      Value::num(@det.atanh(x))
    }
    "ln" | "log" | "log10" => {
      let x = number_argument(f, args)
      if x <= 0.0 {
        raise ExprError("`\{f}` needs a positive number")
      }
      Value::num(if f == "ln" { @det.ln(x) } else { @det.log10(x) })
    }
    "hypot" => {
      let (a, b) = two_arguments(f, args)
      let (a, b) = same_units(a, b, d)
      guard a.same_dims(b) else {
        raise ExprError("`hypot` needs two values with the same units")
      }
      { ..a, v: @det.hypot(a.v, b.v), }
    }
    "pow" => {
      let (a, b) = two_arguments(f, args)
      pow(a, b)
    }
    "mod" => {
      let (a, b) = two_arguments(f, args)
      modulo(a, b, d)
    }
    "if" => {
      guard args is [condition, yes, no] else {
        raise ExprError("`if` needs three values: if(condition, then, else)")
      }
      let condition = unitless_number(f, condition)
      let (yes, no) = same_units(yes, no, d)
      guard yes.same_dims(no) else {
        raise ExprError("`if` needs `then` and `else` with the same units")
      }
      if condition != 0.0 {
        yes
      } else {
        no
      }
    }
    "lt" | "le" | "gt" | "ge" | "eq" | "ne" => {
      let (a, b) = two_arguments(f, args)
      let (a, b) = same_units(a, b, d)
      guard a.same_dims(b) else {
        raise ExprError("`\{f}` needs two values with the same units")
      }
      // (A NaN is equal to nothing here whichever way `max` treats it.)
      let equal = (a.v - b.v).abs() <=
        1.0e-9 * a.v.abs().max(b.v.abs()).max(1.0)
      let yes = match f {
        "lt" => a.v < b.v && !equal
        "le" => a.v < b.v || equal
        "gt" => a.v > b.v && !equal
        "ge" => a.v > b.v || equal
        "eq" => equal
        _ => !equal
      }
      Value::num(if yes { 1.0 } else { 0.0 })
    }
    "min" | "max" => {
      guard args is [first, .. rest] else {
        raise ExprError("`\{f}` needs arguments")
      }
      let mut acc = first
      for a in rest {
        let (x, y) = same_units(a, acc, d)
        guard x.same_dims(y) else {
          raise ExprError("`\{f}` needs values with the same units")
        }
        let better = if f == "min" { x.v < y.v } else { x.v > y.v }
        acc = if better { x } else { y }
      }
      acc
    }
    _ => raise ExprError("unknown function `\{f}`")
  }
}

///|
/// `a` rounded by the function `f`, in the value's own default unit
/// (`round(2.4 in)` is 2 in for an inch parameter).
fn round_to_whole(f : String, a : Value, d : Defaults) -> Double {
  let scale = scale_bare(Value::num(1.0), a.dims(), d)
  let scale = if scale != 0.0 { scale } else { 1.0 }
  let x = a.v / scale
  // Unit conversions leave a rounding error of an ulp or two (`3 in / 1 in` is
  // 2.9999999999999996): a value that close to a whole number is that number,
  // so `floor` does not drop to 2. The tolerance is relative to the whole
  // number, so a tiny value never snaps to 0, and it stays under 1/8 so no real
  // fraction is absorbed.
  let nearest = @values.round_half_away(x)
  let tolerance = (4.0 * epsilon * nearest.abs()).min(0.125)
  let x = if (x - nearest).abs() <= tolerance { nearest } else { x }
  let whole = match f {
    "floor" => x.floor()
    "ceil" => x.ceil()
    "trunc" => x.trunc()
    _ => @values.round_half_away(x)
  }
  whole * scale
}
