// The original's tests of its Part 21 parser, from solidcore/crates/solidcore-record/src/step/p21.rs.

///|
/// A DATA section holding `data`, with no header.
fn section(data : String) -> String {
  "ISO-10303-21;DATA;\{data}ENDSEC;END-ISO-10303-21;"
}

///|
fn parsed(text : String) -> Exchange raise StepError {
  parse(@utf8.encode(text))
}

///|
/// Why a text is refused, or nothing.
fn refused(text : String) -> String {
  try {
    parsed(text) |> ignore
    ""
  } catch {
    e => e.message()
  }
}

///|
fn text_at(ex : Exchange, id : Int64, k : Int32) -> String {
  match ex.get(id) {
    Some(e) => if e.at(k) is Text(s) { s } else { "no text" }
    None => "no entity"
  }
}

///|
fn name_of(ex : Exchange, id : Int64) -> String {
  ex.get(id).map_or("", e => e.name())
}

///|
test "simple and complex entities" {
  let ex = parsed(
    (
      #|ISO-10303-21;
      #|HEADER;FILE_DESCRIPTION((''),'2;1');
      #|FILE_NAME('a','',(''),(''),'pre','sys','');
      #|FILE_SCHEMA(('AUTOMOTIVE_DESIGN'));ENDSEC;
      #|DATA;
      #|#1=CARTESIAN_POINT('p',(0.,1.5E1,-2.));
      #|#2=(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.));
      #|#3 = X('it''s','\X\E9',$,#1,1E-3,"0F",T(2.)); /* a comment */
      #|ENDSEC;
      #|END-ISO-10303-21;
    ),
  )
  inspect(ex.preprocessor, content="pre")
  inspect(name_of(ex, 1L), content="CARTESIAN_POINT")
  guard! ex.get(1L) is Some(p) && p.at(1) is List(xyz)
  assert_true(xyz.map(v => v.number()) == [Some(0.0), Some(15.0), Some(-2.0)])
  guard! ex.get(2L) is Some(u)
  assert_true(u.is_complex() && u.has("SI_UNIT"))
  assert_true(u.record("SI_UNIT") is Some([Enum("MILLI"), Enum("METRE")]))
  guard! ex.get(3L) is Some(x)
  inspect(text_at(ex, 3L, 0), content="it's")
  inspect(text_at(ex, 3L, 1), content="é")
  assert_true(x.at(2) is Null && x.at(3) is Ref(1L) && x.at(5) is Null)
  assert_true(x.at(4).number() == Some(1.0e-3))
  assert_true(x.at(6).number() == Some(2.0))
  // Past the last parameter there is nothing.
  assert_true(x.at(7) is Null && x.at(-1) is Null)
}

///|
test "a fill area style without its name" {
  let ex = parsed(section("#1=FILL_AREA_STYLE(/* unnamed */, (#2,#3));"))
  assert_true(
    ex.get(1L) is Some(e) && e.params() is [Text(""), List([Ref(2L), Ref(3L)])],
  )
  for
    s in [
      "#1=CARTESIAN_POINT(,(0.,0.,0.));", "#1=FILL_AREA_STYLE(,);", "#1=FILL_AREA_STYLE(,#2);",
      "#1=FILL_AREA_STYLE(,(,#2));",
    ] {
    assert_true(refused(section(s)) != "")
  }
}

///|
test "other sections are passed over to their own end" {
  let ex = parsed(
    "ISO-10303-21;" +
    "ANCHOR;<name>=('it''s ENDSEC; inside a string');" +
    "/* ENDSEC; in a comment */ ENDSEC /* gap */ ;" +
    "REFERENCE;#2=<https://example.invalid/ENDSEC;resource>;endsec ;" +
    "DATA;#1=A();ENDSEC;END-ISO-10303-21;",
  )
  inspect(ex.order.length(), content="1")
  inspect(name_of(ex, 1L), content="A")
  for
    s in [
      "ISO-10303-21;ANCHOR;<name>='ENDSEC;';", "ISO-10303-21;REFERENCE;#1=<ENDSEC;>;",
      "ISO-10303-21;ANCHOR;/* ENDSEC; */", "ISO-10303-21;ANCHOR;NOT_ENDSEC;",
    ] {
    assert_true(refused(s) != "")
  }
}

///|
test "a damaged header record is passed over" {
  let ex = parsed(
    (
      #|ISO-10303-21;
      #|HEADER;
      #|FILE_DESCRIPTION((''), '2;1');1');
      #|
      #|FILE_NAME('','',(''),(''),'pre','sys','');
      #|
      #|FILE_SCHEMA (('AUTOMOTIVE_DESIGN'));
      #|ENDSEC;
      #|DATA;
      #|#1=CARTESIAN_POINT('p',(0.,1.,2.));
      #|ENDSEC;
      #|END-ISO-10303-21;
    ),
  )
  inspect(ex.preprocessor, content="pre")
  inspect(name_of(ex, 1L), content="CARTESIAN_POINT")
  assert_true(
    refused(
      "ISO-10303-21;\nHEADER;\nFILE_NAME('a');junk').;ENDSEC;DATA;ENDSEC;END-ISO-10303-21;",
    ) !=
    "",
  )
  // Without its ENDSEC the header does not swallow the data.
  for data in ["DATA;", "DATA('d', ('AUTOMOTIVE_DESIGN'));"] {
    let why = refused(
      "ISO-10303-21;\nHEADER;\nBAD;\n\{data}\n#1=A();\nENDSEC;\nEND-ISO-10303-21;\n",
    )
    assert_true(why.contains("line 4"))
  }
  let bad = "BAD;\n".repeat(20_000)
  let why = refused(
    "ISO-10303-21;\nHEADER;\n\{bad}DATA;\n#1=A();\nENDSEC;\nEND-ISO-10303-21;\n",
  )
  assert_true(why.contains("line 20003"))
}

///|
test "short names are read as the long ones" {
  let ex = parsed(
    section(
      "#1=CRTPNT('',(0.,1.,2.));#2=PLYLP('',(#1));#3=SOME_SHRT('');#4=VRTPNT('',#1);#5=FCBND('',#2,.T.);" +
      "#6=CYLSRF('',#4,5.);#7=(GMRPCN(3)GUAC((#5))RPRCNT('',''));",
    ),
  )
  debug_inspect(
    [1L, 2L, 3L, 4L, 5L, 6L].map(i => name_of(ex, i)),
    content=(
      #|[
      #|  "CARTESIAN_POINT",
      #|  "POLY_LOOP",
      #|  "SOME_SHRT",
      #|  "VERTEX_POINT",
      #|  "FACE_BOUND",
      #|  "CYLINDRICAL_SURFACE",
      #|]
    ),
  )
  guard! ex.get(7L) is Some(c)
  assert_true(
    c.has("GEOMETRIC_REPRESENTATION_CONTEXT") &&
    c.has("GLOBAL_UNIT_ASSIGNED_CONTEXT") &&
    c.has("REPRESENTATION_CONTEXT"),
  )
}

///|
test "an apostrophe that was not doubled stays in the text" {
  let ex = parsed(
    (
      #|ISO-10303-21;HEADER;
      #|FILE_NAME('Brut d'usinage.STEP','',(''),(''),'','','');
      #|ENDSEC;DATA;
      #|#1=PRODUCT('Brut d'usinage','l' atelier','',(#3));
      #|#2=A('d''usinage','it''s' , 'x' /* c */ ,'q''');
      #|#3=B('a'b'c' );
      #|#4=DOCUMENT_FILE('D\X2\00e9\X0\faut_Brut d'usinage_.STEP','',$);
      #|ENDSEC;END-ISO-10303-21;
    ),
  )
  inspect(text_at(ex, 1L, 0), content="Brut d'usinage")
  inspect(text_at(ex, 1L, 1), content="l' atelier")
  inspect(text_at(ex, 1L, 2), content="")
  inspect(text_at(ex, 2L, 0), content="d'usinage")
  inspect(text_at(ex, 2L, 1), content="it's")
  inspect(text_at(ex, 2L, 2), content="x")
  inspect(text_at(ex, 2L, 3), content="q'")
  inspect(text_at(ex, 3L, 0), content="a'b'c")
  inspect(text_at(ex, 4L, 0), content="Défaut_Brut d'usinage_.STEP")
  assert_true(ex.get(4L) is Some(e) && e.params().length() == 3)
}

///|
test "text that is no STEP is refused" {
  for
    s in [
      "",
      "garbage",
      "ISO-10303-21;",
      "ISO-10303-21;DATA;#1=A(",
      "ISO-10303-21;DATA;#1=A('x",
      "ISO-10303-21;DATA;#1=A(/*",
      section("#=A();"),
      section("#99999999999999999999999=A();"),
      section("#1=A(1e999999.);"),
      section("#1=A(.);"),
      section("#1=A(+.);"),
      section("#1=A(-.E3);"),
      section("#1=A(99999999999999999999);"),
      section("#1=A(\{"(".repeat(10_000)}\{")".repeat(10_000)});"),
      section("#1=(\{"A()".repeat(100)});"),
    ] {
    assert_true(refused(s) != "")
  }
  // A real past the largest is no number where it is used.
  let ex = parsed(section("#1=A(1.E999999);"))
  assert_true(ex.get(1L) is Some(e) && e.at(0).number() is None)
  // A byte order mark is passed over; the first of two entities of one number is kept.
  let ex = parsed("\u{feff}" + section("#1=A(1);#1=B();"))
  inspect(name_of(ex, 1L), content="A")
  inspect(ex.repeated, content="1")
}

///|
test "characters written in ASCII" {
  let is_ = (raw : Bytes, s : String) => assert_eq(decoded(raw), s)
  is_(b"\\X\\E9", "é")
  is_(b"a\\X2\\00E900E8\\X0\\b", "aéèb")
  is_(b"\\", "\\")
  is_(b"\\X2\\5706\\X0\\\\X2\\89D2\\X0\\20", "圆角20")
  is_(b"\\X4\\0001F600\\X0\\\\X2\\00E9\\X0\\\\S\\a", "\u{1f600}éá")
  is_(@utf8.encode("\\S\\é"), "\\S\\é")
  // A run without its end is kept as written, and is looked for once.
  let tags = "\\X2\\ ".repeat(50_000)
  assert_true(decoded(@utf8.encode(tags)) == tags)
  let runs = "\\X2\\00E9\\X0\\".repeat(50_000)
  assert_true(decoded(@utf8.encode(runs)) == "é".repeat(50_000))
}
