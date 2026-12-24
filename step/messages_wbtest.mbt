// What reading a file says and leaves out, in the words of SolidCraft 0.70.0, which was asked to
// open the same files.

///|
/// `cone-wall-side-edge-bulging-into-its-gap.step` of `solidcore-step`'s fixtures: a drafted wall
/// round 285 degrees of a cone whose side edge bulges 3 degrees past its ends.
fn cone_wall_side_edge_step() -> String {
  (
    #|ISO-10303-21;
    #|HEADER;
    #|FILE_DESCRIPTION(('synthetic'),'2;1');
    #|FILE_NAME('x.step','2026-12-02',(''),(''),'','','');
    #|FILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));
    #|ENDSEC;
    #|DATA;
    #|#1=CARTESIAN_POINT('',(-6.20541752604,1.34732821819,11.734899063));
    #|#2=VERTEX_POINT('',#1);
    #|#3=CARTESIAN_POINT('',(-0.193919558882,6.34703830181,11.734899063));
    #|#4=VERTEX_POINT('',#3);
    #|#5=CARTESIAN_POINT('',(-7.42995274482,1.04421176056,-10.265100937));
    #|#6=VERTEX_POINT('',#5);
    #|#7=CARTESIAN_POINT('',(0.392675169496,7.49268858304,-10.265100937));
    #|#8=VERTEX_POINT('',#7);
    #|#9=CARTESIAN_POINT('',(0.,0.,11.734899063));
    #|#10=DIRECTION('',(0.,0.,-1.));
    #|#11=DIRECTION('',(1.,0.,0.));
    #|#12=AXIS2_PLACEMENT_3D('',#9,#10,#11);
    #|#13=CIRCLE('',#12,6.35);
    #|#14=EDGE_CURVE('',#4,#2,#13,.T.);
    #|#15=CARTESIAN_POINT('',(0.,0.,-10.265100937));
    #|#16=DIRECTION('',(0.,0.,1.));
    #|#17=DIRECTION('',(1.,0.,0.));
    #|#18=AXIS2_PLACEMENT_3D('',#15,#16,#17);
    #|#19=CIRCLE('',#18,7.50297114423);
    #|#20=EDGE_CURVE('',#6,#8,#19,.T.);
    #|#21=CARTESIAN_POINT('',(-6.20541752604,1.34732821819,11.734899063));
    #|#22=CARTESIAN_POINT('',(-6.28719481467,1.33295080529,10.2682323963));
    #|#23=CARTESIAN_POINT('',(-6.45077806081,1.30186831519,7.33489906295));
    #|#24=CARTESIAN_POINT('',(-6.69608557169,1.24825120922,2.93489906295));
    #|#25=CARTESIAN_POINT('',(-6.94117209688,1.18763316872,-1.46510093705));
    #|#26=CARTESIAN_POINT('',(-7.18588377692,1.12000969122,-5.86510093705));
    #|#27=CARTESIAN_POINT('',(-7.34867231287,1.07025612423,-8.79843427038));
    #|#28=CARTESIAN_POINT('',(-7.42995274482,1.04421176056,-10.265100937));
    #|#29=B_SPLINE_CURVE_WITH_KNOTS('',3,(#21,#22,#23,#24,#25,#26,#27,#28),.UNSPECIFIED.,.F.,.F.,(4,1,1,1,1,4),(0.,0.2,0.4,0.6,0.8,1.),.UNSPECIFIED.);
    #|#30=EDGE_CURVE('',#2,#6,#29,.T.);
    #|#31=CARTESIAN_POINT('',(-0.193919558882,6.34703830181,11.734899063));
    #|#32=CARTESIAN_POINT('',(-0.230771398711,6.42283980098,10.2682323963));
    #|#33=CARTESIAN_POINT('',(-0.307145760042,6.573536733,7.33489906295));
    #|#34=CARTESIAN_POINT('',(-0.344698664449,6.80241898014,2.93489906295));
    #|#35=CARTESIAN_POINT('',(-0.241423281075,7.03844391003,-1.46510093705));
    #|#36=CARTESIAN_POINT('',(0.0177821703296,7.27472394579,-5.86510093705));
    #|#37=CARTESIAN_POINT('',(0.264988001718,7.42249181006,-8.79843427038));
    #|#38=CARTESIAN_POINT('',(0.392675169496,7.49268858304,-10.265100937));
    #|#39=B_SPLINE_CURVE_WITH_KNOTS('',3,(#31,#32,#33,#34,#35,#36,#37,#38),.UNSPECIFIED.,.F.,.F.,(4,1,1,1,1,4),(0.,0.2,0.4,0.6,0.8,1.),.UNSPECIFIED.);
    #|#40=EDGE_CURVE('',#4,#8,#39,.T.);
    #|#41=CARTESIAN_POINT('',(-6.20541752604,1.34732821819,11.734899063));
    #|#42=DIRECTION('',(0.768841832073,0.639439001981,0.));
    #|#43=VECTOR('',#42,7.81890073664);
    #|#44=LINE('',#41,#43);
    #|#45=EDGE_CURVE('',#2,#4,#44,.T.);
    #|#46=CARTESIAN_POINT('',(-7.42995274482,1.04421176056,-10.265100937));
    #|#47=DIRECTION('',(0.771624583388,0.636078220278,0.));
    #|#48=VECTOR('',#47,10.1378676661);
    #|#49=LINE('',#46,#48);
    #|#50=EDGE_CURVE('',#6,#8,#49,.T.);
    #|#51=CARTESIAN_POINT('',(0.,0.,0.));
    #|#52=DIRECTION('',(0.,0.,-1.));
    #|#53=DIRECTION('',(1.,0.,0.));
    #|#54=AXIS2_PLACEMENT_3D('',#51,#52,#53);
    #|#55=CONICAL_SURFACE('',#54,6.965,0.0523598775598);
    #|#56=ORIENTED_EDGE('',*,*,#14,.T.);
    #|#57=ORIENTED_EDGE('',*,*,#30,.T.);
    #|#58=ORIENTED_EDGE('',*,*,#20,.T.);
    #|#59=ORIENTED_EDGE('',*,*,#40,.F.);
    #|#60=EDGE_LOOP('',(#56,#57,#58,#59));
    #|#61=FACE_OUTER_BOUND('',#60,.T.);
    #|#62=ADVANCED_FACE('',(#61),#55,.T.);
    #|#63=ORIENTED_EDGE('',*,*,#14,.F.);
    #|#64=ORIENTED_EDGE('',*,*,#45,.F.);
    #|#65=CARTESIAN_POINT('',(0.,0.,11.734899063));
    #|#66=DIRECTION('',(0.,0.,1.));
    #|#67=DIRECTION('',(1.,0.,0.));
    #|#68=AXIS2_PLACEMENT_3D('',#65,#66,#67);
    #|#69=PLANE('',#68);
    #|#70=EDGE_LOOP('',(#63,#64));
    #|#71=FACE_OUTER_BOUND('',#70,.T.);
    #|#72=ADVANCED_FACE('',(#71),#69,.T.);
    #|#73=ORIENTED_EDGE('',*,*,#20,.F.);
    #|#74=ORIENTED_EDGE('',*,*,#50,.T.);
    #|#75=CARTESIAN_POINT('',(0.,0.,-10.265100937));
    #|#76=DIRECTION('',(0.,0.,-1.));
    #|#77=DIRECTION('',(1.,0.,0.));
    #|#78=AXIS2_PLACEMENT_3D('',#75,#76,#77);
    #|#79=PLANE('',#78);
    #|#80=EDGE_LOOP('',(#73,#74));
    #|#81=FACE_OUTER_BOUND('',#80,.T.);
    #|#82=ADVANCED_FACE('',(#81),#79,.T.);
    #|#83=CARTESIAN_POINT('',(-6.20541752604,1.34732821819,11.734899063));
    #|#84=CARTESIAN_POINT('',(-0.193919558882,6.34703830181,11.734899063));
    #|#85=CARTESIAN_POINT('',(-6.28719481467,1.33295080529,10.2682323963));
    #|#86=CARTESIAN_POINT('',(-0.230771398711,6.42283980098,10.2682323963));
    #|#87=CARTESIAN_POINT('',(-6.45077806081,1.30186831519,7.33489906295));
    #|#88=CARTESIAN_POINT('',(-0.307145760042,6.573536733,7.33489906295));
    #|#89=CARTESIAN_POINT('',(-6.69608557169,1.24825120922,2.93489906295));
    #|#90=CARTESIAN_POINT('',(-0.344698664449,6.80241898014,2.93489906295));
    #|#91=CARTESIAN_POINT('',(-6.94117209688,1.18763316872,-1.46510093705));
    #|#92=CARTESIAN_POINT('',(-0.241423281075,7.03844391003,-1.46510093705));
    #|#93=CARTESIAN_POINT('',(-7.18588377692,1.12000969122,-5.86510093705));
    #|#94=CARTESIAN_POINT('',(0.0177821703296,7.27472394579,-5.86510093705));
    #|#95=CARTESIAN_POINT('',(-7.34867231287,1.07025612423,-8.79843427038));
    #|#96=CARTESIAN_POINT('',(0.264988001718,7.42249181006,-8.79843427038));
    #|#97=CARTESIAN_POINT('',(-7.42995274482,1.04421176056,-10.265100937));
    #|#98=CARTESIAN_POINT('',(0.392675169496,7.49268858304,-10.265100937));
    #|#99=B_SPLINE_SURFACE_WITH_KNOTS('',3,1,((#83,#84),(#85,#86),(#87,#88),(#89,#90),(#91,#92),(#93,#94),(#95,#96),(#97,#98)),.UNSPECIFIED.,.F.,.F.,.F.,(4,1,1,1,1,4),(2,2),(0.,0.2,0.4,0.6,0.8,1.),(0.,1.),.UNSPECIFIED.);
    #|#100=ORIENTED_EDGE('',*,*,#40,.T.);
    #|#101=ORIENTED_EDGE('',*,*,#50,.F.);
    #|#102=ORIENTED_EDGE('',*,*,#30,.F.);
    #|#103=ORIENTED_EDGE('',*,*,#45,.T.);
    #|#104=EDGE_LOOP('',(#100,#101,#102,#103));
    #|#105=FACE_OUTER_BOUND('',#104,.T.);
    #|#106=ADVANCED_FACE('',(#105),#99,.F.);
    #|#107=CLOSED_SHELL('',(#62,#72,#82,#106));
    #|#108=MANIFOLD_SOLID_BREP('part',#107);
    #|#109=( GEOMETRIC_REPRESENTATION_CONTEXT(3) GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT((#110)) GLOBAL_UNIT_ASSIGNED_CONTEXT((#111,#112,#113)) REPRESENTATION_CONTEXT('ctx','3D') );
    #|#110=UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(1.E-06),#111,'distance_accuracy_value','');
    #|#111=( LENGTH_UNIT() NAMED_UNIT(*) SI_UNIT(.MILLI.,.METRE.) );
    #|#112=( NAMED_UNIT(*) PLANE_ANGLE_UNIT() SI_UNIT($,.RADIAN.) );
    #|#113=( NAMED_UNIT(*) SI_UNIT($,.STERADIAN.) SOLID_ANGLE_UNIT() );
    #|#114=CARTESIAN_POINT('',(0.,0.,0.));
    #|#115=DIRECTION('',(0.,0.,1.));
    #|#116=DIRECTION('',(1.,0.,0.));
    #|#117=AXIS2_PLACEMENT_3D('',#114,#115,#116);
    #|#118=ADVANCED_BREP_SHAPE_REPRESENTATION('part',(#108,#117),#109);
    #|#119=APPLICATION_CONTEXT('core data for automotive mechanical design processes');
    #|#120=APPLICATION_PROTOCOL_DEFINITION('international standard','automotive_design',2000,#119);
    #|#121=PRODUCT_CONTEXT('',#119,'mechanical');
    #|#122=PRODUCT('part','part','',(#121));
    #|#123=PRODUCT_DEFINITION_FORMATION('','',#122);
    #|#124=PRODUCT_DEFINITION_CONTEXT('part definition',#119,'design');
    #|#125=PRODUCT_DEFINITION('design','',#123,#124);
    #|#126=PRODUCT_DEFINITION_SHAPE('','',#125);
    #|#127=SHAPE_DEFINITION_REPRESENTATION(#126,#118);
    #|ENDSEC;
    #|END-ISO-10303-21;
  )
}

///|
fn notes_of(text : String) -> Array[String] raise StepError {
  read_text(text).notes
}

///|
/// The number of the first entity of a kind.
fn first_of(text : String, kind : String) -> String {
  let at = text.find("=\{kind}(").unwrap()
  let line = text[:at].rev_find("#").unwrap()
  text[line:at].to_owned()
}

///|
/// The file with its first entity of a kind made one that refers to nothing.
fn without_first(text : String, kind : String) -> String {
  let id = first_of(text, kind)
  let at = text.find("\{id}=\{kind}(").unwrap()
  let end = text[at:].find(";").unwrap() + at
  "\{text[:at]}\{id}=\{kind}('',#999999)\{text[end:]}"
}

///|
test "a wall whose edge leaves its chart is measured whole" {
  let i = read_text(cone_wall_side_edge_step())
  // By quadrature of the cone between its two edges, and of its flat faces.
  assert_true(near(@tess.measure(i.parts[0].body).area, 1225.0453829, 2.0e-8))
}

///|
test "what was put right is said" {
  assert_eq(notes_of(ball_blind_hole_step()), [
    "The file names no unit of length: read as millimetres", "solid 'Ball': 1 faces on a sphere or torus that are the outside of their loops given the surface's seams",
    "solid 'Ball': 1 seam edges added to faces that wind around their surface",
  ])
  assert_eq(notes_of(torus_patch_and_rest_revolved_step()), [
    "solid 'T': 1 faces on a sphere or torus that are the outside of their loops given the surface's seams",
  ])
  assert_eq(notes_of(tube_windows_covering_every_angle_step()), [
    "solid #380: 2 seam edges added to faces that wind around their surface",
  ])
  let notes = notes_of(block_edge_off_its_face_step())
  assert_eq(notes.length(), 1)
  assert_true(
    notes[0].has_prefix(
      "solid 'Bloco': 2 edges lie off their faces' surfaces by more than 0.000001 mm: their tolerances are the gaps they have (up to ",
    ),
  )
}

///|
/// A ball's edges are few: its axis goes through the hole, so that no seam from pole to pole is
/// needed.
test "a ball with a hole has three edges" {
  let b = read_text(ball_blind_hole_step()).parts[0].body
  assert_eq(
    (b.faces.length(), b.edges.length(), b.vertices.length()),
    (3, 4, 3),
  )
}

///|
test "a body with a damaged face is a surface of the others" {
  let text = write([Part::new("Block", cube(v3(0, 0, 0), v3(10, 20, 30)))])
  let face = first_of(text, "ADVANCED_FACE")
  let i = read_text(without_first(text, "ADVANCED_FACE"))
  assert_eq(i.lacking, [0])
  assert_eq(i.left_out, [])
  assert_eq(i.parts[0].body.faces.length(), 5)
  assert_eq(i.parts[0].body.regions.length(), 1)
  assert_eq(i.notes.length(), 3)
  assert_eq(
    i.notes[0],
    "solid 'Block': face \{face} not imported: excluded while recovering the remaining faces",
  )
  assert_true(i.notes[1].has_prefix("solid 'Block': imported as surfaces: "))
  assert_true(i.notes[2].has_prefix("solid 'Block': left out: face \{face}: "))
}

///|
test "a body that can't be read keeps its place" {
  let one = cube(v3(0, 0, 0), v3(1, 2, 3))
  let text = write([Part::new("A", one), Part::new("B", one)])
  let i = read_text(without_first(text, "MANIFOLD_SOLID_BREP"))
  assert_eq(i.parts.map(p => p.name), ["B"])
  assert_eq(i.left_out, [
    { at: 0, name: "Part", why: Refused("missing entity #999999"), },
  ])
  assert_eq(i.lacking, [])
}

///|
test "the schema a file declares" {
  let ap242 = "AP242_MANAGED_MODEL_BASED_3D_ENGINEERING_MIM_LF"
  for
    known in [
      ["config_control_design"],
      ["AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }"],
      ["?", "  automotive_design_cc2  "],
      ["\{ap242} { 1 0 10303 442 1 1 4 }"],
      ["\{ap242}{1 0  10303\t442 7 1 4}"],
    ] {
    assert_eq(schema_warning(known), None)
  }
  let said = (names : Array[String]) => schema_warning(names).unwrap_or("")
  assert_eq(
    said([]),
    "the file declares no schema; it is read as far as it goes",
  )
  assert_eq(
    said([ap242]),
    "the file declares AP242 without its edition; it is read as AP242",
  )
  for id in ["1 0 10303 442 9 1 4", "1 0 10303 442 1 1", ""] {
    assert_eq(
      said(["\{ap242} { \{id} }"]),
      "the file declares AP242 with the identifier { \{id} }, which names no edition known here; it is read as AP242",
    )
  }
  assert_eq(
    said(["IFC4".repeat(30)]),
    "the file's schema \{"IFC4".repeat(20)}… is not AP203, AP214 or AP242; it is read as far as it goes",
  )
}

///|
test "numbers in notes" {
  assert_eq([0.00202, 0.9, 12.3456, 0.0099996].map(in_powers), [
    "2.020e-3", "9.000e-1", "1.235e1", "1.000e-2",
  ])
  assert_eq([1.0e-7, 0.00001, 0.001, 2.5e-8].map(in_digits), [
    "0.0000001", "0.00001", "0.001", "0.000000025",
  ])
}
