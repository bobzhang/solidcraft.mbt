// Which piece a body falls into has which name.

///|
test "pieces of one size are named by the middles of their faces" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/98","name":"p342","units":"mm","next_id":40,"params":[],"features":[{"type":"torus","center":["0","0","0"],"major":"8","minor":"2","operation":"new_body","body_names":["A"],"id":1,"name":"torus1","suppressed":false},{"type":"cylinder","base":["-15","0","0"],"axis":[1,0,0],"radius":"3","height":"30","operation":"cut","participants":["A"],"id":2,"name":"cylinder2","suppressed":false},{"type":"box","corner":["-20","-20","-1"],"length":"40","width":"40","height":"2","operation":"cut","participants":["A"],"id":3,"name":"box3","suppressed":false}]}
      ),
    ),
  )
  let expected = [
    ("A", 0.0, 6.179, 1.414),
    ("A (2)", 0.0, 6.179, -1.414),
    ("A (1)", 0.0, -6.289, 0.0),
  ]
  let shown = model.bodies()
  @debug.assert_eq(shown.length(), expected.length())
  for one in expected {
    let (name, x, y, z) = one
    guard! shown.filter(s => s.name == name) is [{ brep: Some(brep), .. }]
    let c = @tess.measure(brep).centre
    assert_true((c.x - x).abs() < 1.0e-2)
    assert_true((c.y - y).abs() < 1.0e-2)
    assert_true((c.z - z).abs() < 1.0e-2)
  }
}
