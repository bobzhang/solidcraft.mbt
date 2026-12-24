///|
test "if picks a branch and comparisons give one or zero" {
  assert_eq(ev("if(1, 5, 7)", Unitless), 5.0)
  assert_eq(ev("if(0, 5, 7)", Unitless), 7.0)
  assert_eq(ev("if(gt(width, 30 mm), 1 mm, 2 mm)", Length), 1.0)
  assert_eq(ev("if(lt(width, 30 mm), 1 mm, 2 mm)", Length), 2.0)
  assert_eq(
    ev(
      "lt(1 cm, 11 mm) + ge(10 mm, 1 cm) + eq(0.1 + 0.2, 0.3) + ne(1, 2)",
      Unitless,
    ),
    4.0,
  )
  assert_eq(ev("le(2, 2) + gt(2, 2)", Unitless), 1.0)
  for
    bad in [
      "if(1, 2)", "if(1 mm, 2, 3)", "lt(1 mm, 2 deg)", "lt(1)", "eq(1, 2, 3)",
    ] {
    assert_true(ev_ok(bad, Unitless) is None, msg=bad)
  }
}

///|
/// A comma between digits is a decimal comma where it cannot separate arguments.
test "a decimal comma outside parentheses" {
  assert_eq(ev("2,5", Unitless), 2.5)
  assert_eq(ev("2,5 mm", Length), 2.5)
  assert_eq(ev("12,75mm + 0,25", Length), 13.0)
  assert_eq(ev("width / 2,5", Length), 16.0)
  assert_true(near(ev("1,5e3 mm", Length), 1500.0, 1.0e-9))
  assert_true(near(ev("22,5 deg", Angle), radians(22.5), 1.0e-12))
  // Inside parentheses a comma still separates a function's arguments.
  assert_eq(ev("max(1,2)", Unitless), 2.0)
  assert_eq(ev("max(1 mm, 3, 2)", Length), 3.0)
  // Plain parentheses have no arguments to separate, also inside a call.
  assert_eq(ev("(2,5)", Unitless), 2.5)
  assert_eq(ev("-(width-0,5)/2", Length), -19.75)
  assert_eq(ev("(,5)", Unitless), 0.5)
  assert_eq(ev("(2 1/8,5)", Unitless), 2.0 / 8.5)
  assert_eq(ev("max((1,5), 1)", Unitless), 1.5)
  assert_eq(ev("(max(1,2))", Unitless), 2.0)
  // Not between two digits, or a second comma: still an error.
  for
    bad in [
      "2,", "2 ,5", "2, 5", "1,5,3", "1.5,3", ",5,3", ",5.3", "width ,5", "(1) ,5",
    ] {
    assert_true(ev_ok(bad, Unitless) is None, msg=bad)
  }
}

///|
/// `,5` is 0,5 where `.5` would be a number: at the start or after an operator.
test "a leading decimal comma is a number" {
  assert_eq(ev(",5", Unitless), 0.5)
  assert_eq(ev(",5 mm", Length), 0.5)
  assert_eq(ev("-,5", Unitless), -0.5)
  assert_eq(ev("2*,5", Unitless), 1.0)
  assert_eq(ev("width - ,25", Length), 39.75)
  // Function arguments are still separated by commas.
  assert_eq(ev("max(1,5)", Unitless), 5.0)
  assert_eq(
    ev_ok("max(,5; 2)", Unitless),
    None,
    msg="inside parentheses a comma is a separator",
  )
}

///|
/// Japanese, Chinese and Korean input methods type full-width digits and
/// symbols.
test "full-width digits and operators read as ascii" {
  assert_eq(ev("５", Unitless), 5.0)
  assert_eq(ev("１２．５ mm", Length), 12.5)
  assert_eq(ev("１２，５ mm", Length), 12.5)
  assert_eq(ev("（１＋２）＊３", Unitless), 9.0)
  assert_eq(ev("width／２－１", Length), 19.0)
  assert_eq(ev("２＾３ ％ ５", Unitless), 3.0)
  assert_eq(ev("max（１，２）", Unitless), 2.0)
  assert_eq(ev("２　１／８ in", Length), 2.125 * 25.4)
  assert_true(near(ev("１e３ mm", Length), 1000.0, 1.0e-9))
  assert_true(@expr.is_bare_number("－１２．５"))
  assert_true(@expr.is_literal("１２．５ mm"))
  // Names and units keep their rules: full-width letters are no unit, and a
  // full-width digit in a name stays the name's, kept as typed when the
  // expression is renamed.
  assert_true(ev_ok("５ ｍｍ", Length) is None)
  assert_eq(@expr.references("w１＋１"), ["w１"])
  assert_eq(
    @expr.rename_reference("width＋１．５", "width", "w"),
    "w＋１．５",
  )
}

///|
/// `1"` in a millimetre design is an inch, `2'` two feet, straight or as primes.
test "inch and foot marks" {
  assert_eq(ev("1\"", Length), 25.4)
  assert_eq(ev("1″", Length), 25.4)
  assert_eq(ev("2'", Length), 609.6)
  assert_eq(ev("2′", Length), 609.6)
  assert_eq(ev("1/2\"", Length), 12.7)
  assert_eq(ev("width + 1\"", Length), 65.4)
  assert_eq(ev("2' + 3\"", Length), 685.8)
  // A mark alone is its unit alone, as `in` is.
  assert_eq(ev_ok("\"", Length), ev_ok("in", Length))
}

///|
/// `2 1/8"` is 2.125 in, as imperial sizes are written, not 2 × 1/8 in.
test "mixed numbers" {
  assert_eq(ev("2 1/8\"", Length), 2.125 * 25.4)
  assert_eq(ev("2 1/8 in", Length), 2.125 * 25.4)
  assert_eq(ev("3 7/16\"", Length), 3.4375 * 25.4)
  assert_eq(ev("10 1/2mm", Length), 10.5)
  assert_eq(ev("width + 1 1/2", Length), 41.5)
  assert_eq(ev("max(2 1/8, 3)", Unitless), 3.0)
  // Inside parentheses a comma after the fraction separates arguments; outside,
  // a comma between digits is a decimal comma, which continues the number.
  assert_eq(ev("max(2 1/8,1)", Unitless), 2.125)
  assert_eq(ev("2 1/8,5", Unitless), 2.0 / 8.5)
  // Long numerators and denominators are compared as digits, not as rounded
  // floats.
  assert_true(
    near(ev("2 9007199254740992/9007199254740993", Unitless), 3.0, 1.0e-12),
  )
  assert_eq(ev("2 007/8", Unitless), 2.875)
  assert_eq(ev("-2 1/4", Unitless), -2.25)
  // Not a proper fraction of whole numbers after a whole number: a product.
  for
    s, v in {
      "2 3/2": Some(3.0),
      "2.5 1/2": Some(1.25),
      "2 1/8.5": Some(2.0 / 8.5),
      "2 1 / 8": Some(0.25),
      "2 1/0": None,
      "1/8": Some(0.125),
    } {
    assert_eq(ev_ok(s, Unitless), v, msg=s)
  }
}

///|
/// `10 mm / 2 mm` divides by 2 mm; it is not `(10 mm / 2) mm`, a value in mm².
test "a number and its unit are one quantity" {
  assert_eq(ev("10 mm / 2 mm", Unitless), 5.0)
  assert_eq(ev("10mm/2mm", Unitless), 5.0)
  assert_eq(ev("width / 4 mm", Unitless), 10.0)
  assert_eq(ev("6 mm / 2 mm * 3", Unitless), 9.0)
  assert_true(near(ev("90 deg / 1 rad", Unitless), pi / 2.0, 1.0e-12))
  assert_true(
    near(
      ev("(ang - 30 deg) / 1 rad * width", Length),
      40.0 * radians(60.0),
      1.0e-12,
    ),
  )
  assert_eq(ev("1 in / 1 mm", Unitless), 25.4)
  assert_eq(ev("2 1/2 in / 1 in", Unitless), 2.5)
  assert_eq(ev("1\" / 1 mm", Unitless), 25.4)
  assert_eq(ev("-10 mm / 2 mm", Unitless), -5.0)
  // A fraction of numbers right before a unit stays one value: half an inch.
  assert_eq(ev("1/2 in", Length), 12.7)
  assert_eq(ev("width + 3/4\"", Length), 40.0 + 0.75 * 25.4)
  assert_eq(ev("1 in / 1/2 in", Unitless), 2.0)
  assert_eq(ev("10 / 2 mm", Length), 5.0)
  // After a division, a spaced-out `/` divides again: (width / 10) / 2 mm.
  assert_eq(ev("width / 10 / 2 mm", Unitless), 2.0)
  assert_eq(ev("width / -10 / 2 mm", Unitless), -2.0)
  assert_eq(ev("width / 10/2 mm", Unitless), 8.0)
  // The unit keeps its own power, and an exponent stays a plain number.
  assert_eq(ev("sqrt(9 mm^2)", Length), 3.0)
  assert_eq(ev("8 mm^3 / 2 mm^2", Length), 4.0)
  assert_eq(ev("2^3 mm", Length), 8.0)
  // A number next to a name that is not a unit is a product.
  assert_eq(ev("2 width", Length), 80.0)
  // A unit alone, and a unit after a parenthesis.
  assert_eq(ev("width / mm", Unitless), 40.0)
  assert_eq(ev("(10 / 2) mm", Length), 5.0)
}

///|
test "a zero exponent cancels every unit" {
  let lookup = (n : String) => {
    match n {
      "width" => @expr.Value::length(40.0)
      "count" => @expr.Value::num(3.0)
      _ => raise @expr.ExprError("unknown \{n}")
    }
  }
  for
    expression in [
      "(2 mm)^0", "(2 deg)^0", "(2 kg)^0", "(2 mm^2)^0", "(2 mm^3)^0", "(2 kg / (1 mm)^3)^0",
      "pow(2 mm, 0)", "pow(2 kg, -0)", "width^(count - 3)", "2 mm^0",
    ] {
    let expected = if expression == "2 mm^0" { 2.0 } else { 1.0 }
    assert_eq(
      @expr.eval_with(expression, lookup),
      @expr.Value::num(expected),
      msg=expression,
    )
  }
  for
    expression in [
      "width^0.5", "width^1e-13", "width^-1e-13", "width^16", "width^-16", "width^(1/0)",
    ] {
    ignore(refusal(() => @expr.eval_with(expression, lookup)))
  }
}

///|
test "arithmetic and units" {
  let is_near = (s : String, k : @expr.Kind, want : Double) => {
    assert_true(near(ev(s, k), want, 1.0e-12), msg=s)
  }
  assert_eq(ev("10", Length), 10.0)
  is_near("90 deg", Angle, pi / 2.0)
  assert_eq(ev("10 mm", Length), 10.0)
  assert_eq(ev("1 in", Length), 25.4)
  assert_eq(ev("2 cm + 5", Length), 25.0)
  assert_eq(ev("width / 2 + 1", Length), 21.0)
  assert_eq(ev("width * count", Length), 120.0)
  assert_eq(ev("-(2+3)*2^2", Unitless), -20.0)
  is_near("45", Angle, pi / 4.0)
  is_near("ang / 2", Angle, pi / 4.0)
  is_near("ang + 90", Angle, pi)
  is_near("sqrt((3 mm) ^ 2 + (4 mm) ^ 2)", Length, 5.0)
  is_near("sin(30)", Unitless, 0.5)
  is_near("2*pi", Unitless, 2.0 * pi)
  assert_eq(ev("max(1 mm, 3, 2)", Length), 3.0)
  assert_eq(ev("min(1 in, 30 mm)", Length), 25.4)
  assert_eq(ev("1e-3 m", Length), 1.0)
  assert_eq(ev("1 ft - 1 in", Length), 304.8 - 25.4)
  is_near("atan2(1 mm, 1 mm)", Angle, pi / 4.0)
  is_near("atan2(1; 1)", Angle, pi / 4.0)
  is_near("exp(ln(5))", Unitless, 5.0)
  is_near("log(1000)", Unitless, 3.0)
  // Hyperbolic functions: their definitions in exp, identities and inverses.
  is_near("cosh(1.5) - (exp(1.5) + exp(-1.5)) / 2", Unitless, 0.0)
  is_near("sinh(1.5) - (exp(1.5) - exp(-1.5)) / 2", Unitless, 0.0)
  is_near("tanh(0.7) - sinh(0.7) / cosh(0.7)", Unitless, 0.0)
  is_near("cosh(2) ^ 2 - sinh(2) ^ 2", Unitless, 1.0)
  is_near("asinh(sinh(1.25))", Unitless, 1.25)
  is_near("acosh(cosh(1.25))", Unitless, 1.25)
  is_near("atanh(tanh(0.5))", Unitless, 0.5)
  assert_eq(
    ev("cosh(0) + sinh(0) + tanh(0) + asinh(0) + acosh(1) + atanh(0)", Unitless),
    1.0,
  )
  assert_eq(ev("floor(2.7) + ceil(0.2) + round(1.5) + abs(-1)", Unitless), 6.0)
  is_near("1 rad", Angle, 1.0)
  is_near("acos(0)", Angle, pi / 2.0)
  assert_eq(ev("2 × 3 ÷ 4 − 1", Unitless), 0.5)
  assert_eq(ev("hypot(3 mm, 4 mm)", Length), 5.0)
  assert_eq(ev("7 % 4", Unitless), 3.0)
  assert_eq(ev("width^2 / width", Length), 40.0)
}

///|
/// The hyperbolic functions take a unit-less number, and the inverses refuse
/// what lies outside their domain, as `asin` and `ln` do.
test "hyperbolic functions refuse units and numbers outside their domain" {
  for
    e, says in {
      "cosh(2 mm)": "`cosh` needs a unit-less number",
      "tanh(30 deg)": "`tanh` needs a unit-less number",
      "acosh(0.5)": "`acosh` needs a number of at least 1",
      "atanh(1)": "`atanh` needs a number between -1 and 1",
      "atanh(-1.5)": "`atanh` needs a number between -1 and 1",
    } {
    let err = ev_refusal(e, Unitless)
    assert_true(err.contains(says), msg="\{e}: \{err}")
  }
}

///|
test "sign of zero is zero" {
  for
    e, want in {
      "sign(0)": 0.0,
      "sign(-0)": 0.0,
      "sign(0 mm)": 0.0,
      "sign(5)": 1.0,
      "sign(-2 mm)": -1.0,
      "sign(width - 40)": 0.0,
    } {
    assert_eq(ev(e, Unitless), want, msg=e)
  }
}

///|
/// `floor`, `ceil`, `trunc` and `round` work on the number a person typed, not
/// on float noise: `3 in / 1 in` is 2.9999999999999996 in floats, and `floor` of
/// it must still be 3.
test "rounding functions ignore float noise" {
  for
    e, want in {
      "floor(3 in / 1 in)": 3.0,
      "ceil(3 in / 1 in)": 3.0,
      "trunc(3 in / 1 in)": 3.0,
      "floor(-3 in / 1 in)": -3.0,
    } {
    assert_eq(ev(e, Unitless), want, msg=e)
  }
  let d = { ..@expr.Defaults::default(), len: 25.4, ang: pi / 180.0, }
  for e in ["floor(3 in)", "ceil(3 in)", "trunc(3 in)", "round(3 in)"] {
    let got = @expr.eval_with(e, no_names, defaults=d).to_kind(
      Length,
      defaults=d,
    )
    assert_true(near(got, 76.2, 1.0e-9), msg="\{e} gave \{got}")
  }
  let got = @expr.eval_with("floor(30 deg)", no_names).to_kind(Angle)
  assert_true(near(got, radians(30.0), 1.0e-9), msg="floor(30 deg) gave \{got}")
  // A real fraction still rounds the way its name says, however small, and
  // large values keep working.
  for
    e, want in {
      "floor(2.9999)": 2.0,
      "ceil(3.0001)": 4.0,
      "floor(100.99999995)": 100.0,
      "ceil(100.00000005)": 101.0,
      "floor(1000000000.7)": 1000000000.0,
      "ceil(1000000000.7)": 1000000001.0,
      "trunc(1000000000.7)": 1000000000.0,
      "round(1000000000.7)": 1000000001.0,
      "ceil(1e-16)": 1.0,
      "floor(-1e-16)": -1.0,
      "trunc(1e-16)": 0.0,
      "trunc(-1e-16)": 0.0,
      "round(1e-16)": 0.0,
      "round(-1e-16)": 0.0,
      "floor(1000000000000000.5)": 1000000000000000.0,
    } {
    assert_eq(ev(e, Unitless), want, msg=e)
  }
}

///|
/// A count from a length (`(L - 20) / 210`, the 210 read as unit-less) names the
/// fix.
test "a length where a count is expected says to divide by a length" {
  let e = ev_refusal("width / 2", Unitless)
  assert_true(
    e.contains("expected a unit-less number, got a length") &&
    e.contains("divide by a length"),
    msg=e,
  )
  assert_eq(ev("floor(width / (6 mm))", Unitless), 6.0)
  let e = ev_refusal("45 deg", Unitless)
  assert_true(!e.contains("divide"), msg=e)
}

///|
/// A squared or higher-dimension length where a length is expected names the
/// fix.
test "a squared length where a length is expected says to divide by a length" {
  let e = ev_refusal("width * width", Length)
  assert_true(
    e.contains("expected a length, got an area") &&
    e.contains(
      "divide by a length, e.g. `(L * L) / (1 mm)`, or set the parameter's Unit to none in Parameters",
    ),
    msg=e,
  )
  let e = ev_refusal("width ^ 3", Length)
  assert_true(
    e.contains("expected a length, got a volume") &&
    e.contains("divide by a length"),
    msg=e,
  )
  let e = ev_refusal("45 deg", Length)
  assert_true(!e.contains("divide"), msg=e)
}

///|
test "errors" {
  let refused = (s : String, k : @expr.Kind) => {
    assert_true(ev_ok(s, k) is None, msg=s)
  }
  refused("width + ang", Length)
  let e = ev_refusal("10 mm + 5 deg", Length)
  assert_true(e.contains("cannot add a length and an angle"), msg=e)
  assert_true(ev_refusal("width * width", Length).contains("expected a length"))
  refused("nope", Length)
  refused("(1", Length)
  refused("1 / 0", Length)
  refused("", Length)
  refused("1 $ 2", Length)
  refused("sqrt(-1)", Unitless)
  refused("asin(2)", Angle)
  refused("ln(0)", Unitless)
  refused("sin(1 mm)", Unitless)
  refused("atan2(1 mm, 1 deg)", Angle)
  refused("10 ^ 400", Unitless)
  refused("width ^ 1.5", Unitless)
  refused("max()", Unitless)
  refused("frob(1)", Unitless)
  refused("(".repeat(500) + "1" + ")".repeat(500), Length)
  refused("-".repeat(500), Length)
  refused("+".repeat(500), Length)
  refused("width*".repeat(100), Length)
  refused("2^".repeat(200) + "2", Unitless)
  // A power of 16 times -8 is -128, whose `abs` overflows a byte: refused.
  refused("((1 mm)^15 * 1 mm) ^ -8", Unitless)
  refused("((1 mm)^15 * 1 mm) ^ 8", Unitless)
}

///|
/// A value's mass power is carried through arithmetic and checked like the
/// others: a mass beside a length is refused wherever two values must have the
/// same units.
test "a mass power is carried and checked" {
  let mass = @expr.Value::mass
  let num = @expr.Value::num
  let look = (n : String) => {
    match n {
      "mass" => @expr.Value::mass(50.0)
      "w" => @expr.Value::length(10.0)
      _ => raise @expr.ExprError("unknown \{n}")
    }
  }
  let ev = (s : String) => @expr.eval_with(s, look)
  assert_eq(ev("mass * 2 + mass"), mass(150.0))
  assert_eq(ev("max(mass, 2 * mass)"), mass(100.0))
  assert_eq(ev("abs(-mass)"), mass(50.0))
  assert_eq(ev("(mass + mass / 5) % mass"), mass(10.0))
  assert_eq(ev("sqrt(mass * mass)"), mass(50.0))
  assert_eq(ev("mass / mass"), num(1.0))
  assert_eq(ev("mass / w^3"), { v: 0.05, len: -3, ang: 0, mass: 1, })
  assert_eq(ev("mass / w^3").describe(), "a value in length^-3·mass")
  assert_eq(ev("mass * w").describe(), "a value in length·mass")
  // Every operation that needs matching units refuses a mass beside a length.
  for
    bad in [
      "mass + w", "w - mass", "mass % w", "mod(w, mass)", "atan2(mass, w)", "hypot(w, mass)",
      "min(mass, w)", "max(w, mass)", "sin(mass)", "cos(mass)", "tan(mass)", "asin(mass)",
      "acos(mass)", "atan(mass)", "exp(mass)", "ln(mass)", "log(mass)", "log10(mass)",
      "sqrt(mass)", "sqrt(mass * w * w)", "mass ^ 0.5", "2 ^ mass", "pow(w, mass)",
    ] {
    ignore(refusal(() => ev(bad)))
  }
  for k in ([Length, Angle, Unitless] : Array[@expr.Kind]) {
    let word = @expr.Value::of_kind(k, 1.0).describe()
    let e = refusal(() => ev("mass").to_kind(k))
    assert_true(e.contains("expected \{word}"), msg=e)
  }
  // A mass's power stays within ±16, as the others do.
  assert_eq(ev("mass ^ 15 / mass ^ 15"), num(1.0))
  ignore(refusal(() => ev("mass ^ 15 * mass * mass")))
  ignore(refusal(() => ev("1 / mass ^ 15 / mass / mass")))
}

///|
/// Mass, volume and area are kinds: a length³ is a volume and a length² an area.
/// A value converts only to its own kind, and a bare number beside one of them,
/// or as one, is read in the parameter's unit for that kind.
test "mass volume and area are kinds" {
  let look = (n : String) => {
    match n {
      "mass" => @expr.Value::mass(50.0)
      "w" => @expr.Value::length(10.0)
      _ => raise @expr.ExprError("unknown \{n}")
    }
  }
  let ev = (s : String, k : @expr.Kind) => @expr.eval_with(s, look).to_kind(k)
  assert_eq(ev("mass", Mass), 50.0)
  assert_eq(ev("w^3", Volume), 1000.0)
  assert_eq(ev("w * w * 2", Area), 200.0)
  assert_eq(ev("w^3 / w", Area), 100.0)
  assert_eq(ev("sqrt(w^2 * 4)", Length), 20.0)
  assert_eq(
    ev("(2 mm)^3 + 5", Volume),
    13.0,
    msg="a bare number beside a volume is mm³",
  )
  assert_eq(ev("w^2 + 5", Area), 105.0)
  // A bare mass is in kilograms, the unit a mass shows in.
  assert_eq(ev("3", Mass), 3000.0)
  assert_eq(ev("mass + 1", Mass), 1050.0)
  assert_eq(ev("mass % 0.03125", Mass), 18.75)
  assert_eq(
    ev("round(mass * 30)", Mass),
    2000.0,
    msg="rounded in kilograms: 1.5 kg to 2 kg",
  )
  // Each converts only to its own kind, and the error says what it got.
  let conversions : Array[(String, @expr.Kind, String)] = [
    ("mass", Length, "a mass"),
    ("w^3", Length, "a volume"),
    ("w^2", Volume, "an area"),
    ("w", Area, "a length"),
    ("w^3", Unitless, "a volume"),
    ("mass * w", Mass, "a value in length·mass"),
  ]
  for conversion in conversions {
    let (s, k, got) = conversion
    let e = refusal(() => ev(s, k))
    let word = @expr.Value::of_kind(k, 1.0).describe()
    assert_true(e.contains("expected \{word}, got \{got}"), msg="\{s}: \{e}")
  }
  for k in @expr.all_kinds {
    assert_eq(@expr.Value::of_kind(k, 1.5).kind(), Some(k))
    assert_eq(@expr.Value::of_kind(k, 1.5).to_kind(k), 1.5)
  }
  // In a gram parameter (and cm³, cm²), bare numbers are in its unit.
  let d = { ..@expr.Defaults::default(), mass: 1.0, vol: 1000.0, area: 100.0, }
  let in_d = (s : String, k : @expr.Kind) => {
    @expr.eval_with(s, look, defaults=d).to_kind(k, defaults=d)
  }
  assert_eq(in_d("2", Mass), 2.0)
  assert_eq(in_d("mass + 1", Mass), 51.0)
  assert_eq(in_d("max(mass, 60)", Mass), 60.0)
  assert_eq(in_d("round(mass / 3)", Mass), 17.0, msg="rounded in grams")
  assert_eq(in_d("w^3 + 2", Volume), 3000.0)
  assert_eq(in_d("w^2 + 2", Area), 300.0)
  assert_eq(in_d("w + 1", Length), 11.0, msg="a length keeps its own")
  // A value is shown in a unit of its own kind only.
  assert_eq(@expr.value_in_unit(@expr.Value::mass(500.0), "deg"), 500.0)
  assert_eq(@expr.value_in_unit(@expr.Value::length(500.0), "cm"), 50.0)
}

///|
/// Mass, volume and area units, with superscripts for the powers (`cm^3` works
/// too).
test "mass volume and area units" {
  let near = (s : String, k : @expr.Kind, want : Double) => {
    let got = ev(s, k)
    assert_true(
      (got - want).abs() <= 1.0e-12 * want.abs().max(1.0),
      msg="\{s}: \{got}, not \{want}",
    )
  }
  near("50 g", Mass, 50.0)
  near("0.5 kg", Mass, 500.0)
  near("1 lb", Mass, 453.59237)
  near("1 kg + 500 g", Mass, 1500.0)
  near("max(1 kg, 900 g)", Mass, 1000.0)
  near("min(1 lb, 500 g)", Mass, 453.59237)
  near("2 * 1,5 kg", Mass, 3000.0)
  near("500 ml", Volume, 500000.0)
  near("1 ml - 1 cm³", Volume, 0.0)
  near("2 cm³", Volume, 2000.0)
  near("2 cm^3", Volume, 2000.0)
  near("1 m³", Volume, 1.0e9)
  near("3 mm³ + 2", Volume, 5.0)
  near("10 cm * 10 cm * 10 cm", Volume, 1.0e6)
  near("1.5 m²", Area, 1.5e6)
  near("3 cm²", Area, 300.0)
  near("2mm²", Area, 2.0)
  near("1 m² / 1 m", Length, 1000.0)
  near("sqrt(4 cm²)", Length, 20.0)
  near("1 m³ / 1 m²", Length, 1000.0)
  // A density times a volume is a mass: steel, 7.85 g/cm³, in a 10 mm cube.
  near("7.85 g/cm^3 * (10 mm)^3", Mass, 7.85)
  near("7.85 g/cm³ * 1 cm³", Mass, 7.85)
  assert_eq(
    @expr.eval_with("7.85 g/cm³", no_names).describe(),
    "a value in length^-3·mass",
  )
  assert_true(
    @expr.is_literal("50 g") &&
    @expr.is_literal("-2 m²") &&
    !@expr.is_bare_number("50 g"),
  )
  assert_eq(@expr.references("2 g + kg * lb + g2"), ["g2"])
  // Shown in a unit of their kind.
  let shown = @expr.value_in_unit
  assert_true((shown(@expr.Value::mass(500.0), "kg") - 0.5).abs() < 1.0e-12)
  assert_true((shown(@expr.Value::mass(453.59237), "lb") - 1.0).abs() < 1.0e-12)
  assert_eq(shown(@expr.Value::of_kind(Volume, 2.0e9), "m³"), 2.0)
  assert_eq(shown(@expr.Value::of_kind(Area, 300.0), "cm²"), 3.0)
  assert_eq(shown(@expr.Value::mass(500.0), "mm³"), 500.0)
  assert_eq(@expr.unit_info("kg"), Some((Mass, 1000.0)))
  assert_eq(@expr.Kind::from_unit("m²"), Area)
  assert_eq(@expr.Kind::default_unit(Mass), "kg")
  assert_eq(@expr.Kind::default_unit(Volume), "mm³")
  assert_eq(@expr.Kind::default_unit(Area), "mm²")
  // A kind's default unit is one of its own, and a bare number of that kind is
  // read in it: what a value shows as and what a bare number means agree (`3`
  // for a mass is 3 kg).
  for k in @expr.all_kinds {
    let one = @expr.Value::num(1.0).to_kind(k)
    assert_eq(@expr.unit_info(k.default_unit()), Some((k, one)))
  }
  // An unknown unit is refused naming every unit there is.
  assert_eq(@expr.unit_problem("kg"), None)
  assert_eq(@expr.unit_problem(""), None)
  assert_eq(@expr.unit_problem("degrees"), None)
  let why = @expr.unit_problem("m3").unwrap()
  assert_true(
    why.has_prefix("unknown unit `m3` (") && why.has_suffix(" or none)"),
    msg=why,
  )
  let words = why
    .replace_all(old="(", new=" ")
    .replace_all(old=",", new=" ")
    .replace_all(old=")", new=" ")
    .split(" ")
    .to_array()
  for unit in @expr.units {
    assert_true(words.any(word => word == unit.0), msg=unit.0)
  }
}

///|
/// A mass, volume or area unit is refused wherever its value would meet a value
/// of another kind, operation by operation.
test "mass volume and area units refuse other kinds" {
  for
    bad in [
      "1 g + 1 mm", "1 g - 1 mm", "1 g % 1 mm", "mod(1 g, 1 mm)", "atan2(1 g, 1 mm)",
      "hypot(1 g, 1 mm)", "min(1 g, 1 mm)", "max(1 mm, 1 kg)", "1 g + 1 deg", "1 ml + 1 mm²",
      "1 mm² + 1 mm", "1 m³ + 1 kg", "sin(1 g)", "cos(1 ml)", "tan(1 m²)", "asin(1 g)",
      "acos(1 g)", "atan(1 g)", "exp(1 g)", "ln(1 kg)", "log(1 lb)", "log10(1 g)",
      "sqrt(1 g)", "sqrt(1 ml)", "1 g ^ 0.5", "2 ^ (1 g)", "pow(2, 1 ml)", "(1 kg)^9 * (1 kg)^8",
    ] {
    ignore(refusal(() => @expr.eval_with(bad, no_names)))
  }
  let conversions : Array[(String, @expr.Kind, String)] = [
    ("1 g", Length, "a mass"),
    ("1 g * 1 mm", Length, "a value in length·mass"),
    ("1 ml", Length, "a volume"),
    ("1 mm²", Volume, "an area"),
    ("1 m²", Length, "an area"),
    ("1 kg", Angle, "a mass"),
    ("1 kg", Unitless, "a mass"),
    ("1 mm", Mass, "a length"),
  ]
  for conversion in conversions {
    let (s, k, got) = conversion
    let e = ev_refusal(s, k)
    let word = @expr.Value::of_kind(k, 1.0).describe()
    assert_true(e.contains("expected \{word}, got \{got}"), msg="\{s}: \{e}")
  }
}

///|
/// A count takes none of the new kinds, and says which it was given.
test "a count refuses a mass a volume and an area" {
  let vals = {
    "weight": @expr.Value::mass(50.0),
    "copies": @expr.Value::num(3.0),
  }
  assert_eq(@expr.eval_count("copies * 2", vals), 6.0)
  for
    s, says in {
      "weight": "`weight` is a mass (kg); set its Unit to none",
      "2 kg": "this expression is a mass (kg)",
      "(2 mm)^3": "this expression is a volume (mm³)",
      "2 mm * 2 mm": "this expression is an area (mm²)",
    } {
    let e = refusal(() => @expr.eval_count(s, vals))
    assert_true(e.contains(says), msg="\{s}: \{e}")
  }
}

///|
/// Hostile input never panics: random strings over the expression alphabet.
test "fuzz never panics" {
  let alphabet = "0123456789.eE+-*/^(),;% abcdmnpitrsgxwkl_°×÷−µ²³\u{0}\u{7f}é\"'".to_array()
  let words = [
    "width", "sin(", "atan2(", "mm", "deg", "pi", "1e308", "1e-400", "(", ")", "^",
    "max(", "in", "count", ",", "g", "kg", "lb", "ml", "cm³", "m²", "mm³",
  ]
  let mut seed = 0x9e3779b97f4a7c15UL
  let rnd = (n : Int32) => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    (seed % n.to_uint64()).to_int()
  }
  for _ in 0..<20000 {
    let out = StringBuilder()
    for _ in 0..<rnd(40) {
      if rnd(4) == 0 {
        out.write_string(words[rnd(words.length())])
      } else {
        out.write_char(alphabet[rnd(alphabet.length())])
      }
    }
    let s = out.to_string()
    for k in @expr.all_kinds {
      ignore(ev_ok(s, k))
    }
    ignore(@expr.references(s))
    ignore(@expr.rename_reference(s, "width", "w2"))
    ignore(@expr.rename_word(s, "mm", "mm_param"))
    ignore(@expr.is_literal(s))
  }
}

///|
/// A micrometre typed with the Greek letter mu (U+03BC) is the same unit as with
/// the micro sign (U+00B5): both spell `um`.
test "a micrometre is the same with either mu" {
  for
    e, want in {
      "5 \u{3bc}m": 0.005,
      "5 \u{b5}m": 0.005,
      "5\u{3bc}m + 1 um": 0.006,
      "1 mm / 1 \u{3bc}m": 1000.0,
    } {
    let v = @expr.eval_with(e, no_names)
    let got = if v.kind() is Some(Length) { v.v } else { v.to_kind(Unitless) }
    assert_true(near(got, want, 1.0e-12), msg="\{e}: \{got}")
  }
  assert_eq(@expr.unit_info("\u{3bc}m"), @expr.unit_info("um"))
  assert_eq(@expr.reserved_kind("\u{3bc}m"), Some("unit"))
}

///|
/// The part of the original's test that the package can check itself: the
/// sentence naming the kind is `Document::param_name_problem`'s.
test "a reserved name is refused by its kind" {
  assert_eq(@expr.reserved_kind("mm"), Some("unit"))
  assert_eq(@expr.reserved_kind("deg"), Some("unit"))
  assert_eq(@expr.reserved_kind("pi"), Some("constant"))
  assert_eq(@expr.reserved_kind("sin"), Some("function"))
  assert_eq(@expr.reserved_kind("width"), None)
  // Every unit is reserved, its superscripts too; the words left out on purpose
  // stay free for parameters.
  for unit in @expr.units {
    assert_eq(@expr.reserved_kind(unit.0), Some("unit"), msg=unit.0)
  }
  assert_true(!@expr.is_name_shaped("2w"))
  for
    free in [
      "l", "L", "t", "m2", "m3", "cm3", "oz", "cl", "mg", "cc", "tonne", "G", "KG",
      "g_param", "mm³_param",
    ] {
    assert_eq(@expr.reserved_kind(free), None, msg=free)
    assert_true(@expr.is_name_shaped(free), msg=free)
  }
}

///|
/// Reported numbers are the shortest decimals that read back after rounding off
/// the last few bits (12 significant digits); stored values keep full precision.
test "round_reported reads as a person would" {
  for
    noisy in [
      (degrees(radians(30.0)), 30.0),
      (0.1 + 0.2, 0.3),
      (3.0 * 25.4, 76.2),
      (1.2 * 25.4, 30.48),
      (29.999999999999996, 30.0),
      (0.30000000000000004, 0.3),
      (-0.1 - 0.2, -0.3),
    ] {
    assert_eq(@expr.round_reported(noisy.0), noisy.1)
  }
  // A number with real digits of its own keeps them up to 12 significant digits.
  assert_eq(@expr.round_reported(1.234567890123), 1.23456789012)
  assert_eq(@expr.round_reported(1.0000000000001), 1.0)
  // Zero and non-finite values pass through.
  assert_eq(@expr.round_reported(0.0), 0.0)
  assert_true(@expr.round_reported(@double.infinity).is_inf())
  assert_true(@expr.round_reported(@double.not_a_number).is_nan())
}

///|
/// `value` means millimetres and degrees in every reply.
test "reported_value is mm and degrees" {
  assert_eq(@expr.reported_value(@expr.Value::length(50.8)), 50.8)
  assert_eq(
    @expr.round_reported(
      @expr.reported_value(@expr.Value::angle(radians(30.0))),
    ),
    30.0,
  )
  assert_eq(@expr.reported_value(@expr.Value::num(4.0)), 4.0)
}

///|
test "inverse trig of a ratio that is one up to rounding is the edge" {
  let deg = (e : String) => degrees(@expr.eval_with(e, no_names).v)
  // 3 in is 76.19999999999999 mm: each ratio is an ulp or two off 1.
  for
    e, want in {
      "asin(76.2 mm / 3 in)": 90.0,
      "asin(3 in / 76.2 mm)": 90.0,
      "asin(-76.2 mm / 3 in)": -90.0,
      "acos(76.2 mm / 3 in)": 0.0,
      "acos(3 in / 76.2 mm)": 0.0,
      "acos(-76.2 mm / 3 in)": 180.0,
    } {
    assert_true(near(deg(e), want, 1.0e-9), msg="\{e} gave \{deg(e)} degrees")
  }
  assert_eq(@expr.eval_with("acosh(3 in / 76.2 mm)", no_names).v, 0.0)
  // A real step outside, or a small one inside, is still what it was.
  for e in ["asin(1.000000001)", "acos(-1.000000001)", "acosh(0.999999999)"] {
    ignore(refusal(() => @expr.eval_with(e, no_names)))
  }
  assert_true(deg("acos(0.999999)") > 0.0)
}

///|
/// `sin`, `cos` and `tan` at a whole number of quarter turns are exact: a
/// quarter turn as radians is a rounded pi/2, so `cos(90 deg)` was 6.1e-17 and
/// `sin(180 deg)` 1.2e-16, and `ceil` of either was 1.
test "trig at a quarter turn is exact" {
  let val = (e : String) => @expr.eval_with(e, no_names).v
  for
    e, want in {
      "sin(0 deg)": 0.0,
      "sin(90 deg)": 1.0,
      "sin(180 deg)": 0.0,
      "sin(180°)": 0.0,
      "sin(270 deg)": -1.0,
      "sin(360 deg)": 0.0,
      "sin(-90 deg)": -1.0,
      "sin(-180 deg)": 0.0,
      "sin(180)": 0.0,
      "sin(1 rad * pi)": 0.0,
      "cos(0 deg)": 1.0,
      "cos(90 deg)": 0.0,
      "cos(180 deg)": -1.0,
      "cos(270 deg)": 0.0,
      "cos(360 deg)": 1.0,
      "cos(-90 deg)": 0.0,
      "cos(pi / 2 * 1 rad)": 0.0,
      "cos(1 rad * pi)": -1.0,
      "sin(720 deg)": 0.0,
      "sin(450 deg)": 1.0,
      "sin(36000 deg)": 0.0,
      "tan(0 deg)": 0.0,
      "tan(180 deg)": 0.0,
      "tan(-360 deg)": 0.0,
      "ceil(sin(180 deg))": 0.0,
      "ceil(cos(90 deg))": 0.0,
      "floor(sin(-180 deg))": 0.0,
    } {
    assert_eq(val(e), want, msg=e)
  }
  // Any other angle keeps the library result, including one a hair off a
  // quarter turn and an angle too large for a quarter turn to be told from its
  // neighbours.
  for
    e, x in {
      "sin(30 deg)": @det.sin(radians(30.0)),
      "cos(60 deg)": @det.cos(radians(60.0)),
      "tan(45 deg)": @det.tan(radians(45.0)),
      "sin(180.0000001 deg)": @det.sin(radians(180.0000001)),
      "cos(89.9999 deg)": @det.cos(radians(89.9999)),
      "sin(1e-20 deg)": @det.sin(radians(1.0e-20)),
      "tan(90 deg)": @det.tan(radians(90.0)),
      "tan(270 deg)": @det.tan(radians(270.0)),
      "sin(1e15 deg)": @det.sin(radians(1.0e15)),
    } {
    assert_eq(val(e), x, msg=e)
  }
}

///|
/// `mod` of a value by a whole-number fraction of itself is 0 even when unit
/// conversion leaves the quotient an ulp or two off: `3 in % 1 in` is
/// 25.39999999999999 mm without that.
test "mod ignores float noise in the quotient" {
  let rem = (e : String) => @expr.eval_with(e, no_names).v
  for
    e in [
      "3 in % 1 in", "mod(3 in, 0.5 in)", "mod(-3 in, 1 in)", "mod(76.2 mm, 1 in)",
      "mod(0.3, 0.1)", "mod(1, 0.1)", "mod(7 mm, 0.7 mm)", "mod(0.9 rad, 0.3 rad)",
      "mod(3 in, -1 in)",
    ] {
    assert_eq(rem(e), 0.0, msg=e)
  }
  // A real remainder is untouched, including a tiny one and one against a huge
  // quotient.
  for
    e, want in {
      "mod(7, 3)": 1.0,
      "mod(-1, 3)": 2.0,
      "mod(5, -3)": 2.0,
      "mod(3.0000001, 1)": 3.0000001 % 1.0,
      "mod(1e20, 3)": 1.0e20 % 3.0,
      "mod(2.5 in, 1 in)": 12.7,
      "mod(1e-9, 3)": 1.0e-9,
    } {
    assert_true(
      near(rem(e), want, 1.0e-9 * want.abs().max(1.0)),
      msg="\{e} gave \{rem(e)}",
    )
  }
}

///|
/// `5'3"` is 5 ft 3 in, as such sizes are written; it used to multiply the two
/// lengths.
test "feet and inches written together are one length" {
  let inch = 25.4
  for
    s, inches in {
      "5'3\"": 63.0,
      "5' 3\"": 63.0,
      "5 ft 3 in": 63.0,
      "5 ft 3 inch": 63.0,
      "5 ft 3 1/2 inch": 63.5,
      "5 ft 1/2 inch": 60.5,
      "5′3″": 63.0,
      "5' 3 1/2\"": 63.5,
      "5' 1/2\"": 60.5,
      "-5'3\"": -63.0,
      "2 * 5'3\"": 126.0,
      "5'3\" + 1\"": 64.0,
      "1 1/2' 6\"": 24.0,
    } {
    let v = ev(s, Length)
    assert_true(near(v, inches * inch, 1.0e-9), msg="\{s} is \{v}")
  }
  assert_true(near(ev("5'3\" / 1\"", Unitless), 63.0, 1.0e-9))
  // A sign between them subtracts, a bare number or another unit after the feet
  // multiplies, and inches with a power are an area.
  assert_true(near(ev("5' - 3\"", Length), 57.0 * inch, 1.0e-9))
  assert_eq(ev("5' 3", Length), 5.0 * 304.8 * 3.0)
  assert_eq(ev_ok("5' 3 mm", Length), None)
  assert_eq(@expr.eval_with("5' 3\"^2", no_names).len, 3)
}
