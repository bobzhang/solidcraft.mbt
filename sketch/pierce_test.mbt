// The tests of `crates/sketch/src/pierce.rs`, and those of the constraint in
// `crates/sketch/src/tests.rs`.

///|
/// The curve given on the XZ plane crosses the XY plane first at `want`, or not.
fn pierces(
  curve : Array[@values.Vec2],
  want : @values.Vec2?,
  plane~ : @values.Plane = @values.plane_xy,
  on~ : @values.Plane = @values.plane_xz,
) -> Unit raise {
  match (@sketch.pierce_point(plane, on, curve), want) {
    (Some(p), Some(want)) => near2(p, want, 1.0e-9)
    (None, None) => ()
    (p, _) => fail("pierces at \{@debug.to_string(p)}")
  }
}

///|
fn level_plane(x : Double, y : Double, z : Double) -> @values.Plane {
  { origin: @values.vec3(x, y, z), x: @values.vec3_x, y: @values.vec3_y, }
}

///|
test "a line of another sketch pierces this plane" {
  pierces([v(5.0, -5.0), v(5.0, 5.0)], Some(v(5.0, 0.0)))
}

///|
test "a curve that already touches the plane pierces there" {
  pierces([v(5.0, -5.0), v(5.0, 0.0)], Some(v(5.0, 0.0)))
}

///|
test "a curve touching the plane at a vertex pierces once" {
  let (xy, xz) = (@values.plane_xy, @values.plane_xz)
  let pts = @sketch.pierce_points(xy, xz, [v(5.0, -5.0), v(5.0, 5.0)])
  assert_eq(pts.length(), 1)
  near2(pts[0], v(5.0, 0.0), 1.0e-9)
  let bent = [v(5.0, -5.0), v(5.0, 0.0), v(5.0, 5.0)]
  assert_eq(@sketch.pierce_points(xy, xz, bent).length(), 1)
  pierces(bent, Some(v(5.0, 0.0)))
}

///|
test "a curve that never reaches the plane does not pierce" {
  pierces([v(5.0, 1.0), v(5.0, 5.0)], None)
  pierces([v(5.0, -5.0), v(5.0, 5.0)], None, on=level_plane(0.0, 0.0, 10.0))
}

///|
test "a curve in the same plane has no single crossing" {
  let xy = @values.plane_xy
  pierces([v(0.0, 0.0), v(5.0, 5.0)], None, on=xy)
  assert_true(
    @sketch.pierce_points(xy, xy, [v(0.0, 0.0), v(5.0, 5.0)]).is_empty(),
  )
}

///|
test "a curve that crosses twice gives both crossings" {
  let u = [v(0.0, 1.0), v(0.0, -1.0), v(2.0, -1.0), v(2.0, 1.0)]
  let pts = @sketch.pierce_points(@values.plane_xy, @values.plane_xz, u)
  assert_eq(pts.length(), 2)
  near2(pts[0], v(0.0, 0.0), 1.0e-9)
  near2(pts[1], v(2.0, 0.0), 1.0e-9)
  pierces(u, Some(v(0.0, 0.0)))
}

///|
test "a point within tolerance of the plane counts as on it" {
  pierces([v(5.0, -5.0), v(5.0, -1.0e-10)], Some(v(5.0, 0.0)))
  pierces([v(5.0, -5.0), v(5.0, -1.0e-3)], None)
}

///|
test "the crossing is in this sketch's coordinates" {
  pierces(
    [v(5.0, -5.0), v(5.0, 5.0)],
    Some(v(3.0, -3.0)),
    plane=level_plane(2.0, 3.0, 0.0),
  )
}

///|
test "a curve with no length does not pierce" {
  pierces([], None)
  pierces([v(5.0, 0.0)], None)
}

///|
test "a world curve pierces the plane" {
  let world = [@values.vec3(5.0, 0.0, 5.0), @values.vec3(5.0, 0.0, -5.0)]
  guard! @sketch.pierce_point_world(@values.plane_xy, world) is Some(p)
  near2(p, v(5.0, 0.0), 1.0e-9)
  assert_eq(@sketch.pierce_points_world(@values.plane_xy, world).length(), 1)
}

///|
/// A pierce of point `p` by a vertical line at `x` from height `z0` to `z1`.
fn pierce_at(
  p : Int32,
  x : Double,
  z0 : Double,
  z1 : Double,
) -> @sketch.ConstraintKind {
  Pierce(p~, sketch=7, curve="l1", plane=@values.plane_xy, world=[
    @values.vec3(x, 0.0, z0),
    @values.vec3(x, 0.0, z1),
  ])
}

///|
test "a pierced point sits where the other sketch's curve crosses, and follows" {
  let sk = @sketch.Sketch::new()
  let p = sk.add_point(v(20.0, 20.0))
  sk.add_constraint(pierce_at(p, 5.0, -5.0, 5.0)) |> ignore
  solved(sk) |> ignore
  near2(at(sk, p), v(5.0, 0.0), 1.0e-9)
  sk.constraints[0].kind = pierce_at(p, 7.0, -5.0, 5.0)
  solved(sk) |> ignore
  near2(at(sk, p), v(7.0, 0.0), 1.0e-9)
}

///|
test "a pierce whose curve never crosses the plane is refused" {
  let sk = @sketch.Sketch::new()
  let p = sk.add_point(v(20.0, 20.0))
  let why = try sk.add_constraint(pierce_at(p, 5.0, 1.0, 5.0)) catch {
    Invalid(s) => s
    e => fail("refused as \{@debug.to_string(e)}")
  } noraise {
    _ => fail("was accepted")
  }
  assert_true(why.contains("cross"), msg=why)
}

///|
test "a pierce remaps its point" {
  let kind : @sketch.ConstraintKind = Pierce(
    p=3,
    sketch=7,
    curve="l1",
    plane=@values.plane_xy,
    world=[],
  )
  assert_true(
    kind.remap(i => Some(i + 1), _ => Some(0)) is Some(Pierce(p=4, ..)),
  )
  assert_true(kind.remap(_ => None, _ => Some(0)) is None)
}
