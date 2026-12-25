// Drill points under counterbores and countersinks, and the clearance over a countersunk head.

///|
/// The volume a hole of this kind takes off a plate 40 by 32 by 20, and how many faces it leaves.
fn drilled_off(kind : String, depth : String) -> (Double, Int32) raise {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":9,"params":[],"features":[
        #|{"id":1,"name":"B","type":"box","corner":[0,0,0],"length":"40","width":"32","height":"20","operation":"new_body","body_names":["A"],"suppressed":false},
        #|{"id":3,"name":"H","type":"hole","position":[20,16,20],"direction":[0,0,-1],"diameter":"6","hole":KIND,DEPTH"suppressed":false}]}
      )
      .replace(old="KIND", new=kind)
      .replace(old="DEPTH", new=depth),
    ),
  )
  guard! model.features()[1].reason() is None
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  (25600.0 - @tess.measure(brep).volume, brep.faces.length())
}

///|
const HALF_TURN : Double = 3.141592653589793

///|
fn cylinder_of(r : Double, h : Double) -> Double {
  HALF_TURN * r * r * h
}

///|
/// A cone's frustum.
fn frustum_of(a : Double, b : Double, h : Double) -> Double {
  HALF_TURN * h / 3.0 * (a * a + a * b + b * b)
}

///|
test "a drill point under a counterbore" {
  let (off, faces) = drilled_off(
    "{\"type\":\"counterbore\",\"cb_diameter\":\"10\",\"cb_depth\":\"3\",\"tip_angle\":\"90 deg\"}",
    "\"depth\":\"12\",",
  )
  assert_true(
    (off -
    (cylinder_of(5.0, 3.0) + cylinder_of(3.0, 9.0) + frustum_of(3.0, 0.0, 3.0))).abs() <
    1.0e-6,
  )
  // the plate's six, the counterbore's wall and floor, the bore's wall and its point
  assert_eq(faces, 10)
}

///|
test "a drill point under a countersink" {
  let (off, faces) = drilled_off(
    "{\"type\":\"countersink\",\"cs_diameter\":\"10\",\"cs_angle\":\"90 deg\",\"tip_angle\":\"90 deg\"}",
    "\"depth\":\"12\",",
  )
  assert_true(
    (off -
    (
      frustum_of(5.0, 3.0, 2.0) +
      cylinder_of(3.0, 10.0) +
      frustum_of(3.0, 0.0, 3.0)
    )).abs() <
    1.0e-6,
  )
  assert_eq(faces, 9)
}

///|
test "a countersink under a head clearance" {
  let kind = "{\"type\":\"countersink\",\"cs_diameter\":\"10\",\"cs_angle\":\"90 deg\",\"head_clearance\":\"2\"}"
  let above = cylinder_of(5.0, 2.0) + frustum_of(5.0, 3.0, 2.0)
  let (off, faces) = drilled_off(kind, "\"depth\":\"12\",")
  assert_true((off - (above + cylinder_of(3.0, 8.0))).abs() < 1.0e-6)
  assert_eq(faces, 10)
  let (off, faces) = drilled_off(kind, "")
  assert_true((off - (above + cylinder_of(3.0, 16.0))).abs() < 1.0e-6)
  assert_eq(faces, 9)
}

///|
test "a through hole has no drill point" {
  let (off, faces) = drilled_off(
    "{\"type\":\"counterbore\",\"cb_diameter\":\"10\",\"cb_depth\":\"3\",\"tip_angle\":\"90 deg\"}",
    "",
  )
  assert_true(
    (off - (cylinder_of(5.0, 3.0) + cylinder_of(3.0, 17.0))).abs() < 1.0e-6,
  )
  assert_eq(faces, 9)
}
