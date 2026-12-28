// Ported from crates/io/src/airfoil.rs and the tests of `sketch.insert_airfoil`
// (crates/engine/src/cmd/sketch_import.rs).

///|
/// A NACA 00xx section by the public four-digit formula, `n` points a side.
fn naca(
  thickness : Double,
  n : Int32,
  closed~ : Bool = false,
) -> Array[@values.Vec2] {
  let k4 = if closed { 0.1036 } else { 0.1015 }
  let half = (x : Double) => {
    5.0 *
    thickness *
    (
      0.2969 * x.sqrt() -
      0.1260 * x -
      0.3516 * x * x +
      0.2843 * x * x * x -
      k4 * x * x * x * x
    )
  }
  let xs = Array::makei(n + 1, i => {
    0.5 * (1.0 - @det.cos(3.141592653589793 * i.to_double() / n.to_double()))
  })
  Array::makei(2 * n + 1, i => {
    if i <= n {
      @values.vec2(xs[n - i], half(xs[n - i]))
    } else {
      @values.vec2(xs[i - n], -half(xs[i - n]))
    }
  })
}

///|
fn lines_of(points : ArrayView[@values.Vec2], end~ : String = "\n") -> String {
  // Seven places, as such files have.
  let places = (v : Double) => (v * 1.0e7).round() / 1.0e7
  points.map(p => "\{places(p.x)} \{places(p.y)}\{end}").join("")
}

///|
fn lednicer(points : Array[@values.Vec2], n : Int32) -> String {
  let upper = Array::makei(n + 1, i => points[n - i])
  let lines = lines_of(upper, end="\r\n") +
    "  \r\n# lower\r\n" +
    lines_of(points[n:], end="\r\n")
  "# from a database\r\nNACA 0012 (Lednicer)\r\n   \r\n      \{n + 1}.0      \{n + 1}.\r\n\r\n" +
  lines
}

///|
fn refusal(text : String, layout? : @sketchfile.AirfoilLayout) -> String {
  try {
    ignore(@sketchfile.read_airfoil(text, layout?))
    ""
  } catch {
    @sketchfile.Refused(why) => why
  }
}

///|
test "a section is read in order with its name" {
  let points = naca(0.12, 20)
  let a = @sketchfile.read_airfoil("NACA 0012\n" + lines_of(points))
  assert_eq((a.name, a.layout, a.points.length()), ("NACA 0012", Selig, 41))
  assert_eq(a.leading_edge, 20)
  assert_true(a.points[0].x == 1.0 && a.points[0].y > 0.0)
  let b = @sketchfile.read_airfoil(lednicer(points, 20))
  assert_eq((b.name, b.layout), ("NACA 0012 (Lednicer)", Lednicer))
  assert_eq(b.points, a.points)
  assert_eq(b.leading_edge, 20)
  assert_eq(
    refusal(lednicer(points, 20), layout=Selig),
    "line 4: x = 21 is outside 0..1",
  )
  assert_eq(
    refusal("x\n" + lines_of(points), layout=Lednicer),
    "line 2: a Lednicer file starts with the two point counts",
  )
}

///|
test "coordinates are taken in the file's own chord" {
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let wanted = [
    v(1.0, 0.0),
    v(0.5, 0.125),
    v(0.0, 0.0),
    v(0.5, -0.125),
    v(0.9, 0.0),
  ]
  for
    text in [
      "Scaled\n1.5 0\n0.875 0.15625\n0.25 0\n0.875 -0.15625\n1.375 0\n", "Scaled\n3. 3.\n0.25 0\n0.875 0.15625\n1.5 0\n0.25 0\n0.875 -0.15625\n1.375 0\n",
    ] {
    let a = @sketchfile.read_airfoil(text)
    assert_eq((a.points, a.leading_edge), (wanted, 2))
  }
  let tiny = @sketchfile.read_airfoil(
    "Tiny\n1e-10 0\n5e-11 1.25e-11\n0 0\n5e-11 -1.25e-11\n1e-10 0\n",
  )
  assert_eq((tiny.points.length(), tiny.points[1]), (5, v(0.5, 0.125)))
}

///|
test "the leading edge is the least x" {
  let a = @sketchfile.read_airfoil(
    "Reflexed\n1 0.0\n0.8 -0.01\n0.5 0.05\n0.2 0.06\n0.00044 0.002\n0.2 -0.03\n0.5 -0.02\n0.8 -0.012\n1 -0.001\n",
  )
  assert_eq(a.leading_edge, 4)
}

///|
test "what real files have is read, and what can't be is refused by its line" {
  let points = naca(0.1, 12)
  let rest = lines_of(points[1:])
  let a = @sketchfile.read_airfoil(
    "Quirky\nx y\n1.00001, +.00105\n1.00001, .00105\n" + rest,
  )
  assert_eq((a.name, a.points.length()), ("Quirky", 25))
  assert_eq(a.points[0].y, 0.00105 / 1.00001)
  let bare = @sketchfile.read_airfoil("\u{feff}" + lines_of(points))
  assert_eq((bare.name, bare.points.length()), ("", 25))
  for
    one in [
      ("", "the file is empty"),
      ("\u{feff}\n # x\n", "the file is empty"),
      ("Only a name\n", "no coordinates"),
      ("Name\n......\n0 0\n", "line 2: expected two numbers, found 1: `......`"),
      ("Name\n0.5 ...... \n", "line 2: not a number: `......`"),
      ("Name\n0.5 (0.1)\n", "line 2: not a number: `(0.1)`"),
      (
        "Name\n0.5 0.1 0.2\n", "line 2: expected two numbers, found 3: `0.5 0.1 0.2`",
      ),
      (
        "Name\n1 0\n0.5 0.1\n100 0\n0 0\n0.5 -0.1\n1 0\n", "line 4: x = 100 is outside 0..1",
      ),
      (
        "Name\n1 0\n0.5 0.1\n0 0\n0.5 -2\n1 0\n", "line 5: y = -2 is outside -1..1",
      ),
      ("Name\n0.5 nan\n", "line 2: not a number: `nan`"),
      ("Name\n0.5 1e999\n", "line 2: not a number: `1e999`"),
      ("Name\n0.5 1_0\n", "line 2: not a number: `1_0`"),
      ("Name\n1 0\n0 0\n1 0\n", "3 points; an airfoil needs at least four"),
      (
        "Name\n0 0\n0.5 0.1\n1 0\n0.5 -0.1\n", "the leading edge is at an end of the points: not a loop from the trailing edge and back",
      ),
      ("x".repeat(1048577), "the airfoil file is too large"),
      ("Name\n" + "0.5 0\n".repeat(20001), "more than 20000 points"),
    ] {
    assert_eq(refusal(one.0), one.1)
  }
  let whole = naca(0.12, 20)
  let upper = Array::makei(20, i => whole[19 - i])
  let short = "NACA 0012\n21. 21.\n" + lines_of(upper) + lines_of(whole[20:])
  assert_eq(
    refusal(short, layout=Lednicer),
    "line 2: Lednicer counts say 21+21, found 20+21",
  )
  assert_eq(refusal(short), "line 2: x = 21 is outside 0..1")
}

///|
test "sections that are no sections are refused" {
  for
    text in [
      "a\n1.5 0\n1.6 0.1\n0.25 0\n0.875 -0.1\n1.375 0\n", "a\n0 0\n0 0.1\n0 0\n0 -0.1\n0 0\n",
      "a\n1e308 0\n0 1\n-1e308 0\n0 -1\n1e308 0\n", "a\n1e-320 0\n5e-321 1\n0 0\n5e-321 -1\n1e-320 0\n",
      "#", "x y", "1 1", "2 2\n", "3 3\n0 0\n0 0\n0 0\n0 0\n0 0\n0 0", "a\n1e308 1e308",
      "a\n-0 -0\n-0 -0\n-0 -0\n-0 -0", "a\n+ -\n", "a\n. .\n", "a\ne e\n", "a\n1e 1e\n",
      "a\n,\n",
    ] {
    for layout in [None, Some(@sketchfile.AirfoilLayout::Selig), Some(Lednicer)] {
      assert_true(refusal(text, layout?) != "")
    }
  }
}

///|
let usual_placing : @sketchfile.AirfoilPlacing = {
  chord: 100.0,
  pivot: 0.0,
  at: @values.vec2(0.0, 0.0),
  angle: 0.0,
  flip: false,
  tolerance: 0.0,
}

///|
test "a section is a spline with a line across an open trailing edge" {
  let sk = @sketch.Sketch::new()
  let own = sk.points.length()
  let a = @sketchfile.read_airfoil("NACA 0012\n" + lines_of(naca(0.12, 60)))
  let made = @sketchfile.insert_airfoil(sk, a, usual_placing)
  assert_eq((made.curves.length(), made.merged, made.closed), (2, 0, false))
  assert_true((made.gap - 0.252).abs() < 1.0e-6 && made.deviation == 0.0)
  assert_true(made.bulge > 0.0 && made.bulge < 0.05)
  assert_eq((sk.curves.length(), sk.points.length() - own), (2, 121))
}

///|
test "a section is held by its pivot, turned and flipped" {
  let sk = @sketch.Sketch::new()
  let a = @sketchfile.read_airfoil(lednicer(naca(0.12, 60, closed=true), 60))
  let made = @sketchfile.insert_airfoil(sk, a, {
    ..usual_placing,
    pivot: 0.25,
    at: @values.vec2(10.0, 5.0),
    angle: 3.141592653589793 / 2.0,
    flip: true,
  })
  assert_eq((made.curves.length(), made.closed, made.gap), (1, true, 0.0))
  let has = (x : Double, y : Double) => {
    sk.points.any(p => {
      (p.pos.x - x).abs() < 1.0e-9 && (p.pos.y - y).abs() < 1.0e-9
    })
  }
  assert_true(has(10.0, -20.0) && has(10.0, 80.0))
  let mut widest = sk.points[0].pos
  for p in sk.points {
    if p.pos.x > widest.x {
      widest = p.pos
    }
  }
  assert_true((widest.x - 16.0).abs() < 0.005)
  assert_true((widest.y - 9.66).abs() < 0.05)
}

///|
test "points within the tolerance become one" {
  let a = @sketchfile.read_airfoil(
    "Tiny\n1 0.001\n0.5 0.05\n0.5000005 0.0500005\n0 0\n0.5 -0.05\n1 -0.001\n",
  )
  let insert = (tolerance : Double) => {
    @sketchfile.insert_airfoil(@sketch.Sketch::new(), a, {
      ..usual_placing,
      tolerance,
    })
  }
  let usual = insert(0.0)
  assert_eq((usual.merged, usual.curves.length()), (1, 2))
  assert_true((usual.gap - 0.2).abs() < 1.0e-9)
  assert_true(usual.deviation > 0.0 && usual.deviation <= 1.0e-4)
  let fine = insert(1.0e-6)
  assert_eq((fine.merged, fine.deviation), (0, 0.0))
  let coarse = insert(0.5)
  assert_eq((coarse.closed, coarse.curves.length()), (true, 1))
  assert_true(coarse.deviation > 0.05)
}

///|
test "a refused section leaves the sketch as it was" {
  let sk = @sketch.Sketch::new()
  let own = sk.points.length()
  let why = (n : Int32, placing : @sketchfile.AirfoilPlacing) => {
    try {
      let a = @sketchfile.read_airfoil(lines_of(naca(0.12, n)))
      ignore(@sketchfile.insert_airfoil(sk, a, placing))
      ""
    } catch {
      @sketchfile.Refused(why) => why
    }
  }
  assert_eq(why(300, usual_placing), "601 points; a spline takes at most 500")
  assert_eq(
    why(20, { ..usual_placing, chord: 0.0, }),
    "`chord` must be a positive number (mm)",
  )
  assert_true(
    why(20, { ..usual_placing, chord: 10.0, tolerance: 1000.0, }).contains(
      "points left within a tolerance of 10 mm; an airfoil needs at least four",
    ),
  )
  assert_true(why(20, { ..usual_placing, chord: 1.0e+300, }) != "")
  assert_true(why(20, { ..usual_placing, pivot: 0.0 / 0.0, }) != "")
  assert_eq((sk.points.length(), sk.curves.length()), (own, 0))
}
