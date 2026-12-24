// New in this port: damaged and hostile files end in an error, a note or a sound body, soon.

///|
priv struct Dice {
  mut state : UInt64
}

///|
fn Dice::roll(self : Dice, n : Int32) -> Int32 {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  ((self.state >> 33) % n.to_uint64()).to_int()
}

///|
/// What became of a file: 0 refused, 1 nothing read, 2 bodies read. Those are whole records
/// with finite measures.
fn outcome(text : Bytes) -> Int32 raise {
  let i = read(text) catch { _ => return 0 }
  for p in i.parts {
    let m = @tess.measure(p.body)
    assert_true(m.area > 0.0 && m.area < 1.0e30)
    assert_true(m.volume.abs() < 1.0e30)
    p.body.validate()
  }
  if i.parts.is_empty() {
    1
  } else {
    2
  }
}

///|
/// Replaces the digit, or whatever `is_` says, at or after `at`.
fn put(b : Array[Byte], at : Int32, is_ : (Byte) -> Bool, new : Byte) -> Unit {
  for i in at..<b.length() {
    if is_(b[i]) {
      b[i] = new
      break
    }
  }
}

///|
test "damaged files" {
  let dice = Dice::{ state: 12345UL, }
  let seen = [0, 0, 0]
  for c in [..regressions, ..known_parts] {
    let text = @utf8.encode((c.text)())
    for round in 0..<12 {
      let b = text.to_array()
      let kind = round % 6
      for _ in 0..<(1 + dice.roll(4)) {
        let at = 200 + dice.roll(b.length() - 200)
        match kind {
          0 => {
            b.truncate(at)
            break
          }
          1 => b[at] = dice.roll(128).to_byte()
          2 | 3 =>
            put(
              b,
              at,
              c => c >= b'0' && c <= b'9',
              (48 + dice.roll(10)).to_byte(),
            )
          4 => put(b, at, c => c == b'.', b"E+-0,"[dice.roll(5)])
          _ =>
            for i in at..<(b.length() - 2) {
              if b[i] == b'.' && b[i + 2] == b'.' {
                b[i + 1] = if b[i + 1] == b'T' { b'F' } else { b'T' }
                break
              }
            }
        }
      }
      seen[outcome(Bytes::from_array(b))] += 1
    }
  }
  // Every end is met.
  assert_true(seen.iter().all(n => n > 20))
}

///|
/// The text with each number after a `#`, or each real, given in turn to `f`.
fn each_replaced(
  text : String,
  reference : Bool,
  with_ : Array[String],
) -> Array[String] {
  let c = text.to_array()
  let out = []
  let mut start = 0
  let digit = (c : Char) => c >= '0' && c <= '9'
  let mut turn = 0
  while start < c.length() {
    let from = start
    let mut end = start + 1
    let found = if reference {
      c[from] == '#' &&
      ({
        while end < c.length() && digit(c[end]) {
          end += 1
        }
        end < c.length() && c[end] != '='
      })
    } else {
      from > 0 &&
      (c[from - 1] == '(' || c[from - 1] == ',') &&
      digit(c[from]) &&
      ({
        while end < c.length() && c[end] != ',' && c[end] != ')' {
          end += 1
        }
        true
      })
    }
    if found {
      let new = with_[turn % with_.length()]
      turn += 1
      out.push(String::from_array(c[:from]) + new + String::from_array(c[end:]))
    }
    start = end
  }
  out
}

///|
test "every reference and every number replaced" {
  let some = [..regressions, ..known_parts].filter(c => {
    [
      "cone_band_rims_same_winding", "cylinder_spline_rims", "cylinder_inch", "dome_nurbs",
      "ball_blind_hole", "elliptic_segment", "washer",
    ].contains(c.name)
  })
  inspect(some.length(), content="7")
  for c in some {
    let text = (c.text)()
    for t in each_replaced(text, true, ["#1", "#20", "#45", "#999999", "$"]) {
      outcome(@utf8.encode(t)) |> ignore
    }
    for
      t in each_replaced(text, false, [
        "1.E300", "0.", "-1.", "1.E999", "2147483647", "1.E-300", "9.E8",
      ]) {
      outcome(@utf8.encode(t)) |> ignore
    }
  }
}

///|
/// A file of these entities, with one sheet of the surface `#50` within a square.
fn one_face(entities : String) -> Bytes {
  @utf8.encode(
    section(
      entities +
      "#1=CARTESIAN_POINT('',(0.,0.,0.));#2=CARTESIAN_POINT('',(1.,0.,0.));#3=CARTESIAN_POINT('',(1.,1.,0.));" +
      "#5=POLY_LOOP('',(#1,#2,#3));#6=FACE_OUTER_BOUND('',#5,.T.);#7=ADVANCED_FACE('',(#6),#50,.T.);" +
      "#8=OPEN_SHELL('',(#7));#9=SHELL_BASED_SURFACE_MODEL('',(#8));#10=SHAPE_REPRESENTATION('',(#9),$);" +
      "#11=DIRECTION('',(0.,0.,1.));#12=AXIS2_PLACEMENT_3D('',#1,#11,$);#13=PLANE('',#12);" +
      "#14=VECTOR('',#11,1.);",
    ),
  )
}

///|
test "entities that hold themselves" {
  // (the face itself is read when its surface is a plane)
  inspect(outcome(one_face("#50=PLANE('',#12);")), content="2")
  for
    s in [
      "#50=RECTANGULAR_TRIMMED_SURFACE('',#50,0.,1.,0.,1.,.T.,.T.);", "#50=CURVE_BOUNDED_SURFACE('',#50,(),.T.);",
      "#50=OFFSET_SURFACE('',#50,1.,.F.);", "#50=SURFACE_OF_LINEAR_EXTRUSION('',#51,#14);#51=TRIMMED_CURVE('',#51,(#1),(#2),.T.,.CARTESIAN.);",
      "#50=SURFACE_OF_LINEAR_EXTRUSION('',#51,#14);#51=SURFACE_CURVE('',#51,(#51),.CURVE_3D.);",
      "#50=SURFACE_OF_LINEAR_EXTRUSION('',#51,#14);#51=COMPOSITE_CURVE('',(#52,#52),.F.);#52=COMPOSITE_CURVE_SEGMENT(.CONTINUOUS.,.T.,#51);",
      "#50=PLANE('',#50);", "#50=B_SPLINE_SURFACE_WITH_KNOTS('',1000000000,1,((#1,#2),(#3,#1)),.UNSPECIFIED.,.F.,.F.,.F.,(2,2),(2,2),(0.,1.),(0.,1.),.UNSPECIFIED.);",
      "#50=B_SPLINE_SURFACE_WITH_KNOTS('',1,1,((#1,#2),(#3,#1)),.UNSPECIFIED.,.F.,.F.,.F.,(2147483647,2147483647),(2,2),(0.,1.),(0.,1.),.UNSPECIFIED.);",
      "#50=B_SPLINE_SURFACE_WITH_KNOTS('',1,1,((#1,#2),(#3,#1)),.UNSPECIFIED.,.F.,.F.,.F.,(-1,5),(2,2),(1.,0.),(0.,1.),.UNSPECIFIED.);",
      "#50=B_SPLINE_SURFACE_WITH_KNOTS('',1,1,((#1,#2),(#3)),.UNSPECIFIED.,.F.,.F.,.F.,(2,2),(2,2),(0.,1.),(0.,1.),.UNSPECIFIED.);",
    ] {
    assert_true(outcome(one_face(s)) < 2)
  }
}

///|
/// `n` products, each with two of the next, the last with a triangle.
fn doubling(n : Int32, last : Int32) -> String {
  let out = StringBuilder()
  out.write_string(
    "#1=CARTESIAN_POINT('',(0.,0.,0.));#2=CARTESIAN_POINT('',(1.,0.,0.));#3=CARTESIAN_POINT('',(1.,1.,0.));" +
    "#5=POLY_LOOP('',(#1,#2,#3));#6=FACE_OUTER_BOUND('',#5,.T.);#7=ADVANCED_FACE('',(#6),#13,.T.);" +
    "#8=OPEN_SHELL('',(#7));#9=SHELL_BASED_SURFACE_MODEL('',(#8));" +
    "#11=DIRECTION('',(0.,0.,1.));#12=AXIS2_PLACEMENT_3D('',#1,#11,$);#13=PLANE('',#12);",
  )
  for i in 0..<n {
    let b = 100 + 10 * i
    let next = if i + 1 < n { b + 10 } else { last }
    out.write_string(
      "#\{b}=REPRESENTATION_MAP(#12,#\{b + 1});" +
      "#\{b + 1}=SHAPE_REPRESENTATION('',(#\{b + 2},#\{b + 3}),$);" +
      "#\{b + 2}=MAPPED_ITEM('',#\{next},#12);" +
      "#\{b + 3}=MAPPED_ITEM('',#\{next},#12);",
    )
  }
  out.write_string(
    "#50=REPRESENTATION_MAP(#12,#51);#51=SHAPE_REPRESENTATION('',(#9),$);" +
    "#60=SHAPE_REPRESENTATION('',(#61),$);#61=MAPPED_ITEM('',#100,#12);" +
    "#70=PRODUCT('P','P','',());#71=PRODUCT_DEFINITION_FORMATION('','',#70);" +
    "#72=PRODUCT_DEFINITION('','',#71,$);#73=PRODUCT_DEFINITION_SHAPE('','',#72);" +
    "#74=SHAPE_DEFINITION_REPRESENTATION(#73,#60);",
  )
  section(out.to_string())
}

///|
test "assemblies that hold themselves or double without end" {
  // Three levels of two: eight triangles.
  let i = read_text(doubling(3, 50))
  inspect(i.parts.length(), content="8")
  let alone = doubling(3, 50).replace(
    old="#74=SHAPE_DEF",
    new="#74=NO_SHAPE_DEF",
  )
  assert_true(!read_text(alone).notes.is_empty())
  // Forty levels are a million million of them: the reader stops at its limit.
  let i = read_text(doubling(40, 50)) catch {
    _ => { parts: [], notes: [""], left_out: [], lacking: [], }
  }
  assert_true(i.parts.length() <= MAX_BODIES && !i.notes.is_empty())
  // The last holds the first: no product comes to the triangle, which is read by itself.
  let i = read_text(doubling(4, 100)) catch {
    _ => { parts: [], notes: [""], left_out: [], lacking: [], }
  }
  inspect(i.parts.length(), content="1")
  assert_true(i.notes.contains("mapped items nested too deeply"))
}
