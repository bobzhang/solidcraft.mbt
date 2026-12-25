// The numbers wanted are those of the silhouette tests of crates/engine/src/tests.rs.

///|
/// The meshes of blocks between two X, from Y 0 to 10 and from Z 0 up.
fn blocks(
  list : Array[(Double, Double, Double)],
) -> Array[@tess.BodyMesh] raise {
  let s = steps()
  for i, b in list {
    s.block("B\{i}", [b.1 - b.0, 10.0, b.2], [b.0, 0.0, 0.0])
  }
  s
  .model()
  .bodies()
  .map(b => {
    guard b.brep is Some(brep) else { fail("no shape") }
    @tess.tessellate(brep, Display(Normal))
  })
}

///|
fn seen(
  meshes : Array[@tess.BodyMesh],
  view : String,
) -> @inspect.Silhouette raise {
  @inspect.silhouette(meshes, @inspect.Eye::named(view).unwrap(), rows=60)
}

///|
fn box_is(
  s : @inspect.Silhouette,
  lo : (Double, Double),
  hi : (Double, Double),
) -> Unit raise {
  close(s.lo.0, lo.0, by=5.0e-5)
  close(s.lo.1, lo.1, by=5.0e-5)
  close(s.hi.0, hi.0, by=5.0e-5)
  close(s.hi.1, hi.1, by=5.0e-5)
}

///|
test "a box from the front, the right and the top" {
  let block = blocks([(0.0, 20.0, 30.0)])
  let front = seen(block, "front")
  box_is(front, (0.0, 0.0), (20.0, 30.0))
  close(front.mm_per_px, 0.5)
  assert_eq((front.width, front.height), (40, 60))
  assert_eq(front.rows, Array::make(60, [(0, 40)]))
  let right = seen(block, "Right")
  box_is(right, (0.0, 0.0), (10.0, 30.0))
  assert_eq((right.width, right.height), (20, 60))
  let top = seen(block, "top")
  box_is(top, (0.0, 0.0), (20.0, 10.0))
  assert_eq((top.width, top.height), (120, 60))
  assert_true(@inspect.Eye::named("sideways") is None)
}

///|
test "the front and the back mirror each other" {
  let two = blocks([(0.0, 10.0, 30.0), (30.0, 40.0, 10.0)])
  let (front, back) = (seen(two, "front"), seen(two, "back"))
  assert_eq(front.rows[0], [(0, 20)])
  assert_eq(back.rows[0], [(60, 80)])
  assert_eq(front.rows[59], [(0, 20), (60, 80)])
  close(front.right.x, 1.0)
  close(back.right.x, -1.0)
}

///|
test "near things are larger to an eye with an angle of view" {
  let block = blocks([(0.0, 20.0, 30.0)])
  let eye : @inspect.Eye = {
    target: @values.vec3(10.0, 5.0, 15.0),
    yaw: 0.0,
    pitch: 0.0,
    distance: 100.0,
    fov: 0.6,
  }
  let near = @inspect.silhouette(block, eye, rows=60)
  assert_true(near.perspective)
  box_is(near, (-0.5263, -0.7895), (20.5263, 30.7895))
  let flat = @inspect.silhouette(block, { ..eye, fov: 0.0, }, rows=60)
  assert_false(flat.perspective)
  box_is(flat, (0.0, 0.0), (20.0, 30.0))
}

///|
test "what can't be outlined is refused" {
  let block = blocks([(0.0, 20.0, 30.0)])
  let eye = @inspect.Eye::named("front").unwrap()
  let refused = (meshes : Array[@tess.BodyMesh], eye : @inspect.Eye) => {
    let r : Result[@inspect.Silhouette, Error] = Ok(
      @inspect.silhouette(meshes, eye),
    ) catch {
      e => Err(e)
    }
    match r {
      Err(@inspect.Refused(why)) => why
      _ => "not refused"
    }
  }
  let inside = {
    ..eye,
    target: @values.vec3(10.0, 5.0, 15.0),
    distance: 1.0,
    fov: 0.6,
  }
  assert_true(refused(block, inside).contains("behind the camera"))
  assert_true(refused(block, { ..eye, distance: 0.0, }).contains("distance"))
  assert_true(refused(block, { ..eye, fov: 3.2, }).contains("angle of view"))
  assert_true(refused(block, { ..eye, yaw: 0.0 / 0.0, }).contains("finite"))
  assert_true(refused([], eye).contains("nothing"))
}
