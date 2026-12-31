///|
let tetrahedron : String =
  #|solid t
  #|facet normal 0 0 0
  #|outer loop
  #|vertex 0 0 0
  #|vertex 0 10 0
  #|vertex 10 0 0
  #|endloop
  #|endfacet
  #|facet normal 0 0 0
  #|outer loop
  #|vertex 0 0 0
  #|vertex 10 0 0
  #|vertex 0 0 10
  #|endloop
  #|endfacet
  #|facet normal 0 0 0
  #|outer loop
  #|vertex 0 0 0
  #|vertex 0 0 10
  #|vertex 0 10 0
  #|endloop
  #|endfacet
  #|facet normal 0 0 0
  #|outer loop
  #|vertex 10 0 0
  #|vertex 0 10 0
  #|vertex 0 0 10
  #|endloop
  #|endfacet
  #|endsolid t

///|
fn refused(work : () -> Unit raise) -> String {
  try {
    work()
    "allowed"
  } catch {
    @meshstep.Refused(why) => why
    _ => "another error"
  }
}

///|
test "an STL file becomes a STEP file" {
  let stl = @utf8.encode(tetrahedron)
  let made = @meshstep.stl_to_step(stl, "dir/Tip.STL")
  assert_eq((made.name, made.triangles, made.faces), ("Tip", 4, 4))
  assert_true((made.volume - 1000.0 / 6).abs() < 1.0e-9)
  let back = @step.read(@utf8.encode(made.step))
  assert_eq(back.parts.length(), 1)
  assert_eq(back.parts[0].name, "Tip")
  assert_eq(back.parts[0].body.faces.length(), 4)
  let inches = @meshstep.stl_to_step(stl, "Tip.stl", unit="in")
  assert_true((inches.volume / made.volume - 25.4 * 25.4 * 25.4).abs() < 1.0e-6)
}

///|
test "what can't be converted says why" {
  let stl = @utf8.encode(tetrahedron)
  assert_eq(
    refused(() => @meshstep.stl_to_step(stl, "a.obj") |> ignore),
    "`input` must be an STL (.stl) file",
  )
  assert_not_eq(
    refused(() => @meshstep.stl_to_step(b"", "a.stl") |> ignore),
    "another error",
  )
  // Without its last triangle it is open; with mending that is filled.
  let at = tetrahedron.rev_find("facet normal").unwrap()
  let open = @utf8.encode("\{tetrahedron[:at]}\nendsolid t")
  let why = refused(() => @meshstep.stl_to_step(open, "a.stl") |> ignore)
  assert_not_eq(why, "allowed")
  assert_not_eq(why, "another error")
  let made = @meshstep.stl_to_step(open, "a.stl", repair=true)
  assert_true((made.volume - 1000.0 / 6).abs() < 1.0e-9)
}
