///|
/// In a mass, volume or area parameter, bare numbers are in its unit.
test "parameters in mass volume and area units" {
  let (v, e) = @expr.eval_params(
    [
      def("mass", "2", "kg"),
      def("half", "mass / 2 + 1", "kg"),
      def("r", "round(2.4 kg)", "kg"),
      def("grams", "mass", "g"),
      def("v", "5", "cm³"),
      def("box", "(1 cm)^3 + 1", "cm³"),
      def("a", "2", "m²"),
      def("pounds", "1", "lb"),
      def("bad", "mass + 1 mm", "kg"),
      def("wrong", "1 kg", "mm"),
    ],
    1.0,
  )
  assert_eq(v["mass"], @expr.Value::mass(2000.0))
  assert_eq(v["half"], @expr.Value::mass(2000.0), msg="1 kg + 1 kg")
  assert_eq(v["r"], @expr.Value::mass(2000.0), msg="rounded in kilograms")
  assert_eq(v["grams"], @expr.Value::mass(2000.0))
  assert_eq(v["v"], @expr.Value::of_kind(Volume, 5000.0))
  assert_eq(v["box"], @expr.Value::of_kind(Volume, 2000.0))
  assert_eq(v["a"], @expr.Value::of_kind(Area, 2.0e6))
  assert_eq(v["pounds"], @expr.Value::mass(453.59237))
  assert_true(e["bad"].contains("cannot add a mass and a length"), msg=e["bad"])
  assert_true(
    e["wrong"].contains("expected a length, got a mass"),
    msg=e["wrong"],
  )
  assert_eq(@expr.value_in_unit(v["half"], "kg"), 2.0)
}

///|
test "params in order with cycles" {
  let (v, e) = @expr.eval_params(
    [
      def("b", "a * 2", "mm"),
      def("a", "10 mm", "mm"),
      def("x", "y", "mm"),
      def("y", "z + 1", "mm"),
      def("z", "x", "mm"),
    ],
    1.0,
  )
  assert_eq(v["b"].v, 20.0)
  assert_true(e.contains("x") && e.contains("y") && e.contains("z"))
  assert_true(
    e["x"].contains("circular reference: x → y → z → x"),
    msg=e["x"],
  )
  assert_eq(@expr.references("2*width + sin(ang) + 3 mm + pi"), ["width", "ang"])
  let (_, e) = @expr.eval_params([def("s", "s", "mm")], 1.0)
  assert_true(e["s"].contains("s → s"))
}

///|
/// A parameter that reads one with an error quotes that error, and so on down a
/// chain. A long chain's errors name the nearest parameters and the last one,
/// not every parameter between.
test "a long chain behind an error names its nearest parameters and the last" {
  let chain = (n : Int32) => {
    Array::makei(n, i => {
      def("p\{i}", if i == 0 { "nosuch" } else { "p\{i - 1}" }, "mm")
    })
  }
  let cause = "`p0` has an error: unknown parameter `nosuch`"
  let quoted = (from : Int32, to : Int32) => {
    Array::makei(from - to + 1, i => "`p\{from - i}` has an error: ").join("")
  }
  let (_, errors) = @expr.eval_params(chain(9), 1.0)
  assert_eq(errors["p0"], "unknown parameter `nosuch`")
  assert_eq(errors["p3"], "\{quoted(2, 1)}\{cause}")
  assert_eq(
    errors["p8"],
    "\{quoted(7, 1)}\{cause}",
    msg="eight parameters are quoted whole",
  )
  let (values, errors) = @expr.eval_params(chain(4000), 1.0)
  assert_true(values.is_empty())
  assert_eq(errors["p9"], "\{quoted(8, 2)}… \{cause}")
  assert_eq(errors["p3999"], "\{quoted(3998, 3992)}… \{cause}")
  assert_true(errors.values().all(e => @utf8.encode(e).length() < 250))
}

///|
/// A chain of parameters comes to the same values whichever end of it is listed
/// first, however long it is. A loop that long says so in a short message.
test "a long chain of parameters evaluates whichever end is listed first" {
  let n = 20000
  let chain = Array::makei(n, i => {
    def("p\{i}", if i + 1 < n { "p\{i + 1} + 1 mm" } else { "1 mm" }, "mm")
  })
  let (values, errors) = @expr.eval_params(chain, 1.0)
  assert_true(errors.is_empty())
  assert_eq(values["p0"].v, n.to_double())
  let (values_, errors_) = @expr.eval_params(chain.rev(), 1.0)
  assert_true(values_ == values && errors_ == errors)
  let looped = chain.copy()
  looped[n - 1] = { ..looped[n - 1], expr: "p0", }
  let (values, errors) = @expr.eval_params(looped, 1.0)
  assert_true(values.is_empty())
  assert_eq(errors.length(), looped.length())
  assert_eq(
    errors["p7"],
    "circular reference: p0 → p1 → p2 → … → p0 (\{n} parameters)",
  )
  // A loop as long as the old depth still names every parameter of it.
  let short = Array::makei(513, i => def("q\{i}", "q\{(i + 1) % 513}", "mm"))
  let (_, errors) = @expr.eval_params(short, 1.0)
  let path = Array::makei(514, i => "q\{i % 513}")
  assert_eq(errors["q9"], "circular reference: \{path.join(" → ")}")
}

///|
test "parameter units" {
  let (v, e) = @expr.eval_params(
    [
      def("a", "2", "in"),
      def("b", "a + 1", "in"),
      def("c", "b", "mm"),
      def("t", "0.5", "rad"),
      def("u", "t + 1", "rad"),
      def("k", "3", ""),
      def("bad", "a + t", "mm"),
      def("mixed", "1 in + 2", "mm"),
    ],
    1.0,
  )
  assert_true(near(v["a"].v, 50.8, 1.0e-9))
  assert_true(near(v["b"].v, 76.2, 1.0e-9))
  assert_true(near(v["c"].v, 76.2, 1.0e-9))
  assert_true(near(v["u"].v, 1.5, 1.0e-12))
  assert_eq(v["k"], @expr.Value::num(3.0))
  assert_true(e["bad"].contains("cannot add"))
  assert_true(near(v["mixed"].v, 27.4, 1.0e-9))
  assert_true(near(@expr.value_in_unit(v["b"], "in"), 3.0, 1.0e-12))
  assert_true(
    near(@expr.value_in_unit(@expr.Value::angle(pi), "deg"), 180.0, 1.0e-9),
  )
}

///|
/// An edited expression, unit or design length unit gives its own values. (The
/// original also compares its kept results with fresh ones; here nothing is
/// kept, so each case is checked by value.)
test "parameter values follow every change" {
  assert_eq(@expr.references("width * 2 + 3 mm"), ["width"])
  assert_eq(@expr.references("width * 2 + 3 mm"), ["width"])
  assert_true(@expr.references("10 mm").is_empty())
  let defs = [
    def("a", "10 mm", "mm"),
    def("b", "a * 2", "mm"),
    def("c", "5", "mm"),
  ]
  let values = () => @expr.eval_params(defs, 1.0).0
  let first = values()
  assert_eq(first["a"].v, 10.0)
  assert_eq(first["b"].v, 20.0)
  assert_eq(first["c"].v, 5.0)
  defs[0] = def("a", "12 mm", "mm")
  assert_eq(values()["a"].v, 12.0)
  assert_eq(values()["b"].v, 24.0)
  defs[0] = def("a", "10 mm", "mm")
  assert_true(values() == first, msg="back as it was")
  let cases = [
    ("mm", "5", 25.4, @expr.Value::length(5.0)),
    ("", "5", 25.4, @expr.Value::num(5.0)),
    ("in", "5", 1.0, @expr.Value::length(5.0 * 25.4)),
    ("deg", "5", 1.0, @expr.Value::angle(radians(5.0))),
    ("", "5", 1.0, @expr.Value::num(5.0)),
  ]
  for case in cases {
    let (unit, expr, len, want) = case
    defs[2] = def("c", expr, unit)
    let (v, e) = @expr.eval_params(defs, len)
    assert_true(e.is_empty())
    assert_eq(v["c"], want, msg="\{unit} \{expr} \{len}")
    assert_eq(v["b"].v, 20.0)
  }
  defs[2] = def("c", "bad +", "")
  assert_true(@expr.eval_params(defs, 1.0).1.contains("c"))
}
