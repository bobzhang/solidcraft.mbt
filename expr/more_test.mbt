// Cases beyond the original's tests: limits, text units and the functions its
// tests leave to the rest of the program.

///|
/// The limit is 4096 bytes of UTF-8, not of UTF-16 units.
test "the longest expression is counted in UTF-8 bytes" {
  assert_eq(ev("1" + " ".repeat(4095), Unitless), 1.0)
  assert_eq(
    ev_refusal("1" + " ".repeat(4096), Unitless),
    "expression: expression too long",
  )
  // An ideographic space is one UTF-16 unit and three bytes.
  assert_eq(ev("1" + "\u{3000}".repeat(1365), Unitless), 1.0)
  assert_eq(
    ev_refusal("1" + "\u{3000}".repeat(1366), Unitless),
    "expression: expression too long",
  )
  // Characters of two units take four bytes.
  let name = "\u{20000}".repeat(1024)
  assert_eq(@expr.references(name), [name])
  assert_true(@expr.references(name + "a").is_empty())
}

///|
test "depth and arguments are limited" {
  let nested = (n : Int32) => "(".repeat(n) + "1" + ")".repeat(n)
  assert_eq(ev(nested(63), Unitless), 1.0)
  assert_eq(
    ev_refusal(nested(64), Unitless),
    "expression: expression nested too deeply",
  )
  assert_eq(ev("-".repeat(63) + "1", Unitless), -1.0)
  assert_eq(
    ev_refusal("-".repeat(64) + "1", Unitless),
    "expression: expression nested too deeply",
  )
  let maximum = (n : Int32) => "max(\{Array::make(n, "1").join(",")})"
  assert_eq(ev(maximum(64), Unitless), 1.0)
  assert_eq(
    ev_refusal(maximum(65), Unitless),
    "expression: too many arguments to `max`",
  )
}

///|
/// Offsets count UTF-16 units, so text after a character of two units is still
/// cut in the right place; half of one is refused.
test "characters beyond the basic plane" {
  let s = "\u{20000}w + 2 * x"
  assert_eq(@expr.references(s), ["\u{20000}w", "x"])
  assert_eq(
    @expr.rename_reference(s, "x", "\u{1D49C}"),
    "\u{20000}w + 2 * \u{1D49C}",
  )
  assert_eq(@expr.rename_reference(s, "\u{20000}w", "w"), "w + 2 * x")
  assert_eq(
    ev_refusal("1 \u{1F600}", Unitless),
    "expression: unexpected `\u{1F600}`",
  )
  let half = "\u{1F600}".unsafe_substring(start=0, end=1)
  assert_eq(
    ev_refusal("1 \{half}", Unitless),
    "expression: unexpected `\u{FFFD}`",
  )
  assert_true(!@expr.is_name_shaped(half) && !@expr.is_name_shaped("w\{half}"))
  assert_eq(@expr.definition("w = \{half}"), Some(("w", half)))
  assert_eq(@expr.definition("\{half} = 1"), None)
  assert_eq(@expr.halved_definition("(w = \{half}) / 2"), Some(("w", half)))
  assert_true(ev_ok("(w = \{half}) / 2", Unitless) is None)
  assert_eq(@expr.without_formula_marker("=\{half}"), half)
  assert_true(@expr.unit_info(half) is None)
  assert_eq(@expr.rename_reference("w\{half}w", "w", "x"), "w\{half}w")
}

///|
test "whole messages" {
  for
    s, says in {
      "": "empty expression",
      "1..2": "bad number `1..2`",
      "1 $ 2": "unexpected `$`",
      "(1": "missing `)`",
      "max(1": "missing `)` after the arguments of `max`",
      "1 +": "unexpected end of expression",
      "1)": "unexpected input in `1)`",
      "* 2": "unexpected `*`",
      "1e308 * 10": "`1e308 * 10` is not a finite number",
      "1 mm - 1 deg": "cannot subtract a length and an angle",
      "1 mm % 1 deg": "cannot take a length modulo an angle",
      "1 % 0": "modulo by zero",
      "1 / 0": "division by zero",
      "2 ^ (1 mm)": "an exponent must be a unit-less number, not a length",
      "(1 mm) ^ 0.5": "a value with units needs a small whole-number exponent",
      "(1 mm) ^ 15 * 1 mm^2": "unit powers too large",
      "sin(1 mm)": "`sin` needs an angle, not a length",
      "sin(1, 2)": "`sin` takes one argument",
      "pow(1)": "`pow` takes two arguments",
      "min()": "`min` needs arguments",
      "frob(1)": "unknown function `frob`",
      "p.x": "a point's coordinate is only available in a sketch point's expression",
      "2 mm": "expected a unit-less number, got a length (a count needs a unit-less value: divide by a length, e.g. `floor(L / (210 mm))`)",
    } {
    assert_eq(ev_refusal(s, Unitless), "expression: \{says}")
  }
  let e = @expr.ExprError("empty expression")
  assert_eq(e.message(), "empty expression")
}

///|
test "a count must be whole" {
  let values = Map([("a_b", @expr.Value::num(2.5))])
  let count = (s : String) => @expr.eval_count(s, values)
  assert_eq(count(" 10 / 3 * 3 "), 10.0)
  assert_eq(count("-2"), -2.0)
  assert_eq(
    refusal(() => count("a_b")),
    "expression: a count must be a whole number; `a_b` is 2.5",
  )
  assert_eq(
    refusal(() => count("1.5e-7")),
    "expression: a count must be a whole number; `1.5e-7` is 0.00000015",
  )
  assert_eq(refusal(() => count("n")), "expression: unknown parameter `n`")
}

///|
test "vars and members" {
  let vars = [("step", @expr.Value::num(3.0)), ("t", @expr.Value::length(2.0))]
  let value = @expr.eval_with_vars("step * t + w", vars, name => {
    guard name == "w" else { raise @expr.ExprError("no \{name}") }
    @expr.Value::length(1.0)
  })
  assert_eq(value, @expr.Value::length(7.0))
  let members = (point : String, coordinate : String) => {
    match (point, coordinate) {
      ("p1" | "pi" | "line.start", "x") => @expr.Value::length(4.0)
      ("p1", "y") => @expr.Value::length(5.0)
      _ => raise @expr.ExprError("no \{point}, \{coordinate}")
    }
  }
  let ev = (s : String) => @expr.eval_with(s, no_names, members~).v
  assert_eq(ev("p1.x + 2 * p1.y"), 14.0)
  assert_eq(ev("pi.x + line.start.x"), 8.0)
  assert_eq(refusal(() => ev("a.b.y")), "expression: no a.b, y")
}

///|
test "a bare length is one that the design's unit changes" {
  let look = (name : String) => {
    guard name == "w" else { raise @expr.ExprError("no \{name}") }
    @expr.Value::length(40.0)
  }
  let reads = (s : String) => @expr.reads_bare_length(s, look)
  assert_true(reads("w - 0.15") && reads("max(w, 60)"))
  assert_true(
    !reads("0.5 * w") && !reads("20") && !reads("") && !reads("w + 1 mm"),
  )
  let with_unit = (s : String) => {
    @expr.with_unit_on_added_numbers(s, "mm", 1.0, look)
  }
  assert_eq(with_unit("w + 1"), Some("w + 1 mm"))
  assert_eq(with_unit("(1,5 - w) * -2 + 3"), Some("(1,5 mm - w) * -2 + 3 mm"))
  assert_eq(with_unit("w + 1 in - 2"), Some("w + 1 in - 2 mm"))
  assert_eq(with_unit("w * -2"), None)
  assert_eq(with_unit("max(w, 1)"), None)
  assert_eq(with_unit("w / w + 1"), None, msg="not a length of its own")
  assert_eq(
    @expr.with_unit_on_added_numbers("w + 1", "in", 1.0, look),
    None,
    msg="another length than it was",
  )
}

///|
test "a shared formula has no name of the user's" {
  let share = (s : String) => @expr.share_formula(s, _ => "p")
  assert_eq(share("2 * width + sin(ang) + 3 mm"), Some("2 * p + sin(p) + 3 mm"))
  assert_eq(share("=szerokość/2"), Some("=p/2"))
  for s in ["w = 2", "(w = 2) / 2", "p1.x + 1", "secret(1)", "1 $"] {
    assert_eq(share(s), None, msg=s)
  }
}

///|
/// Values and errors of names worked out before are part of the result, which is
/// in name order.
test "driven and unavailable names" {
  let (values, errors) = @expr.eval_params(
    [
      def("b", "d1 * 2", "mm"),
      def("aa", "d2", "mm"),
      def("d1", "99", "mm"),
      def("c", "b", "mm"),
    ],
    1.0,
    driven={ "z": @expr.Value::num(1.0), "d1": @expr.Value::length(5.0) },
    unavailable={ "d2": "not solved yet" },
  )
  assert_eq(values.keys().to_array(), ["b", "c", "d1", "z"])
  assert_eq(values["c"], @expr.Value::length(10.0))
  assert_eq(values["d1"], @expr.Value::length(5.0))
  assert_eq(errors.to_array(), [
    ("aa", "`d2` has an error: not solved yet"),
    ("d2", "not solved yet"),
  ])
  assert_eq(@expr.param_edges([def("a", "b + c * b", ""), def("b", "1", "")]), [
    ("a", "b"),
    ("a", "c"),
  ])
}

///|
/// A name given twice is worth its last definition.
test "the last definition of a name counts" {
  let (values, _) = @expr.eval_params(
    [def("a", "1", ""), def("b", "a", ""), def("a", "2", "")],
    1.0,
  )
  assert_eq(values["b"].v, 2.0)
}

///|
test "a value shows in the design's unit" {
  let unit = @expr.unit_for_design
  assert_eq(unit(Length, " in "), "in")
  assert_eq(unit(Area, "in"), "in²")
  assert_eq(unit(Volume, "ft"), "ft³")
  assert_eq(unit(Area, "yd"), "mm²", msg="no yd² in the table")
  assert_eq(unit(Mass, "in"), "kg")
  assert_eq(unit(Angle, "in"), "deg")
  assert_eq(@expr.without_formula_marker(" =w / 2"), "w / 2")
  assert_eq(@expr.without_formula_marker(" w"), " w")
  assert_true(@expr.parameter_path("a.b1") && !@expr.parameter_path("a.x"))
}

///|
/// A tie at the twelfth digit goes to the even one, as in Rust's `{:.11e}`.
test "round_reported at ties and at the ends of the range" {
  let round = @expr.round_reported
  assert_eq(round(1234567890.125), 1234567890.12)
  assert_eq(round(1234567890.375), 1234567890.38)
  assert_eq(round(-1234567890.125), -1234567890.12)
  assert_eq(round(999999999999.5), 1.0e12)
  assert_eq(round(1.7976931348623157e308), 1.79769313486e308)
  assert_eq(round(4.9e-324), 4.9e-324)
  assert_eq(round(2.2250738585072014e-308), 2.22507385851e-308)
  assert_eq(round(123456789012345680000.0), 123456789012000000000.0)
}

///|
test "saved forms" {
  let e : @expr.Expr = Expr("2 * width")
  json_inspect(e, content="2 * width")
  let back : @expr.Expr = @json.from_json("2 * width")
  assert_eq(back, e)
  assert_eq(e.to_string(), "2 * width")
  assert_true(@expr.Expr("ab") < @expr.Expr("b"))
  json_inspect(@expr.all_kinds.iter().to_array(), content=[
    "length", "angle", "unitless", "mass", "volume", "area",
  ])
  let kind : @expr.Kind = @json.from_json("unitless")
  assert_eq(kind, Unitless)
}
