// New in this port: parts a file places by a transformation operator, moved, mirrored, scaled
// and stretched.

///|
/// The file `text` of one part, and another part in it: the first where the operator with the
/// attributes `operator` puts it. #90000 to #90003 are the axes x, y, z and -x, #90004 the
/// point (100, 0, 0).
fn mapped(text : String, operator : String) -> String {
  guard text.find("=ADVANCED_BREP_SHAPE_REPRESENTATION(") is Some(shape) &&
    text[:shape].rev_find("#") is Some(hash) else {
    abort("no body")
  }
  let own = text[hash:shape].to_owned()
  let line = text[hash:].to_owned()
  let line = line[:line.find(";").unwrap()].to_owned()
  let context = line[line.rev_find("#").unwrap():line.length() - 1].to_owned()
  let direction = (id : Int32, v : String) => "#\{id}=DIRECTION('',(\{v}));\n"
  let added = [
    direction(90000, "1.0,0.0,0.0"),
    direction(90001, "0.0,1.0,0.0"),
    direction(90002, "0.0,0.0,1.0"),
    direction(90003, "-1.0,0.0,0.0"),
    "#90004=CARTESIAN_POINT('',(100.0,0.0,0.0));\n",
    "#90005=CARTESIAN_POINT('',(0.0,0.0,0.0));\n",
    "#90006=AXIS2_PLACEMENT_3D('',#90005,#90002,#90000);\n",
    "#90007=REPRESENTATION_MAP(#90006,\{own});\n",
    "#90008=\{operator};\n",
    "#90009=MAPPED_ITEM('',#90007,#90008);\n",
    "#90010=SHAPE_REPRESENTATION('Image',(#90009),\{context});\n",
    "#90011=PRODUCT_DEFINITION('','',$,$);\n",
    "#90012=PRODUCT_DEFINITION_SHAPE('','',#90011);\n",
    "#90013=SHAPE_DEFINITION_REPRESENTATION(#90012,#90010);\n",
  ].join("")
  text.replace(old="ENDSEC;\nEND-ISO", new=added + "ENDSEC;\nEND-ISO")
}

///|
/// A body that is its own image in no plane, with a face of its own colour.
fn wedge() -> @brep.Brep raise {
  cube(v3(1.0, 2.0, 3.0), v3(5.0, 8.0, 14.0))
}

///|
/// The boxes `text` holds, as their least and greatest corners.
fn corners(text : String) -> Array[(Vec3, Vec3)] raise {
  let read = read_text(text)
  debug_inspect(read.notes, content="[]")
  read.parts.map(p => {
    let m = @tess.measure(p.body)
    let whole = (v : Vec3) => {
      v3((v.x * 1.0e6).round(), (v.y * 1.0e6).round(), (v.z * 1.0e6).round()).scale(
        1.0e-6,
      )
    }
    (whole(m.min), whole(m.max))
  })
}

///|
test "an operator without its third axis takes +z, and is a mirror where the two say so" {
  let text = write([Part::new("Wedge", wedge())])
  let image = (operator : String) => {
    let all = corners(mapped(text, operator))
    assert_eq(all.length(), 2)
    all[1]
  }
  // axis1 is y and axis2 is x: (x, y, z) to (100 + y, x, z), whether +z is written or not
  let across = (v3(102.0, 1.0, 3.0), v3(110.0, 6.0, 17.0))
  let operator = "CARTESIAN_TRANSFORMATION_OPERATOR_3D"
  let plain = image("\{operator}('','',#90001,#90000,#90004,1.0,#90002)")
  let short = image("\{operator}('','',#90001,#90000,#90004,$,$)")
  // without a description too
  let bare = image("\{operator}('',#90001,#90000,#90004,$,$)")
  for found in [plain, short, bare] {
    assert_true((found.0 - across.0).len() < 1.0e-9)
    assert_true((found.1 - across.1).len() < 1.0e-9)
  }
  // no axis at all is a shift
  let shift = image("\{operator}('','',$,$,#90004,$,$)")
  assert_true((shift.0 - v3(101.0, 2.0, 3.0)).len() < 1.0e-9)
  // turned about z, twice as large
  let double = image("\{operator}('','',#90001,#90003,#90004,2.0,#90002)")
  assert_true((double.0 - v3(80.0, 2.0, 6.0)).len() < 1.0e-9)
  assert_true((double.1 - v3(96.0, 12.0, 34.0)).len() < 1.0e-9)
  // three scales, the last left out
  let stretched = image(
    "\{operator}_NON_UNIFORM('','',#90000,#90001,#90004,2.0,#90002,3.0,$)",
  )
  assert_true((stretched.0 - v3(102.0, 6.0, 6.0)).len() < 1.0e-9)
  assert_true((stretched.1 - v3(112.0, 30.0, 34.0)).len() < 1.0e-9)
}

///|
test "the mirror image of every body a file may hold" {
  let wrong = []
  for entry in every_body() {
    let (name, b) = entry
    let own = @tess.measure(b)
    let text = mapped(
      alone(b),
      "CARTESIAN_TRANSFORMATION_OPERATOR_3D('','',#90003,#90001,#90004,1.0,#90002)",
    )
    let i = read_text(text)
    guard i.parts is [_, image] else {
      wrong.push("\{name}: \{i.parts.length()} bodies, \{i.notes.join("; ")}")
      continue
    }
    let m = @tess.measure(image.body)
    let size = (own.max - own.min).len()
    let there = (p : Vec3) => v3(100.0 - p.x, p.y, p.z)
    if !near(m.volume, own.volume, 1.0e-9) ||
      !near(m.area, own.area, 1.0e-9) ||
      (m.centre - there(own.centre)).len() > 1.0e-7 * size ||
      (m.min - v3(100.0 - own.max.x, own.min.y, own.min.z)).len() >
      1.0e-5 * size ||
      (m.max - v3(100.0 - own.min.x, own.max.y, own.max.z)).len() >
      1.0e-5 * size {
      wrong.push(
        "\{name}: volume \{m.volume} for \{own.volume}, area \{m.area} for \{own.area}",
      )
    }
  }
  debug_inspect(wrong, content="[]")
}

///|
test "a mirrored part keeps the colours of its faces" {
  let red = Color::rgb(1.0, 0.0, 0.0)
  // The box's face at its least x.
  let b = wedge()
  let at_x = (b : @brep.Brep, x : Double) => {
    b.faces.search_by(f => {
      match f.surface {
        Plane(origin~, u_axis~, v_axis~) =>
          u_axis.cross(v_axis).x.abs() > 0.5 && (origin.x - x).abs() < 1.0e-9
        PlaneThrough(origin~, u_point~, v_point~) =>
          [origin, u_point, v_point].all(p => (p.x - x).abs() < 1.0e-9)
        _ => false
      }
    })
  }
  guard at_x(b, 1.0) is Some(face) else { fail("no such face") }
  let text = write([Part::new("Wedge", b, faces=[(face, red)])])
  let read = read_text(
    mapped(
      text, "CARTESIAN_TRANSFORMATION_OPERATOR_3D('','',#90003,#90001,#90004,1.0,#90002)",
    ),
  )
  guard read.parts is [own, image] else { fail("two bodies") }
  debug_inspect(
    own.faces.map(f => f.0) == [at_x(own.body, 1.0).unwrap()],
    content="true",
  )
  debug_inspect(
    image.faces.map(f => f.0) == [at_x(image.body, 99.0).unwrap()],
    content="true",
  )
}
