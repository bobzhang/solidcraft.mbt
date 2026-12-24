// Sheets turned over: the original's own tests (reverse_faces_turns_the_thicken_side,
// a_turned_tube_wall_and_a_turned_holed_patch_keep_their_sides,
// turned_faces_of_revolution_offset_and_thicken_the_other_way,
// a_sheet_turned_in_part_keeps_each_faces_side and
// a_turned_wall_offsets_and_thickens_to_its_new_side in
// crates/kernel-solidcore/src/surfaces.rs).

///|
fn turned_over(body : @brep.Brep) -> @brep.Brep raise {
  let made = @surfaces.reverse_faces(body, false, _ => true)
  assert_eq(made.faces.length(), body.faces.length())
  made.body
}

///|
fn thick(body : @brep.Brep, t : Double) -> @brep.Brep raise {
  @surfaces.thicken(body, t, false).body
}

///|
fn volume_of(body : @brep.Brep) -> Double raise {
  @tess.measure(body).volume
}

///|
test "a turned patch thickens the other way, and a solid is not turned" {
  let s = @surfaces.patch(@values.plane_xy, rect(0.0, 0.0, 10.0, 10.0)).body
  let (lo, hi) = corners(thick(s, 2.0))
  let turned = turned_over(s)
  assert_eq(turned.faces.length(), 1)
  let (lo2, hi2) = corners(thick(turned, 2.0))
  assert_true(near(lo.z - lo2.z, 2.0) && near(hi.z - hi2.z, 2.0))
  let block = @primitives.make_box(p3(0.0, 0.0, 0.0), p3(1.0, 1.0, 1.0)).brep
  assert_eq(
    refusal(() => @surfaces.reverse_faces(block, true, _ => true)),
    "a solid's faces face out: unstitch it into surfaces first",
  )
}

///|
test "a turned tube wall and a turned holed patch keep their sides" {
  let pi = @values.TAU / 2.0
  let arc = @values.Seg2::Arc(
    center=v(0.0, 0.0),
    radius=5.0,
    start=0.0,
    sweep=pi,
  )
  let wall = @surfaces.extrude_sheet(@values.plane_xy, [[arc]], 0.0, 10.0).body
  assert_true(near(volume_of(thick(wall, 1.0)), pi / 2.0 * 11.0 * 10.0))
  let turned = turned_over(wall)
  let inward = pi / 2.0 * 9.0 * 10.0
  assert_true(near(volume_of(thick(turned, 1.0)), inward))
  let quarter = @surfaces.trim(
      turned,
      Plane(wall_plane(0.0)),
      Side(p3(4.0, 3.0, 5.0)),
    ).body
  assert_true((@tess.measure(quarter).area - 25.0 * pi).abs() < 1.0e-6 * 80.0)
  assert_true(near(volume_of(thick(quarter, 1.0)), inward / 2.0))
  let holed = region(rect(0.0, 0.0, 10.0, 10.0).outer, [
    @values.Loop2::polygon([v(4.0, 4.0), v(4.0, 6.0), v(6.0, 6.0), v(6.0, 4.0)]),
  ])
  let patch = @surfaces.patch(@values.plane_xy, holed).body
  let (lo, hi) = corners(thick(patch, 1.0))
  assert_true(near(lo.z, 0.0) && near(hi.z, 1.0))
  let turned = turned_over(patch)
  let half = @surfaces.trim(
      turned,
      Plane(wall_plane(5.0)),
      Side(p3(1.0, 1.0, 0.0)),
    ).body
  assert_true(near(@tess.measure(half).area, 48.0))
  for b in [turned, half] {
    let (lo, hi) = corners(thick(b, 1.0))
    assert_true(near(lo.z, -1.0) && near(hi.z, 0.0))
  }
}

///|
test "turned faces of revolution offset and thicken the other way" {
  let pi = @values.TAU / 2.0
  let xz : @values.Plane = {
    origin: p3(0.0, 0.0, 0.0),
    x: p3(1.0, 0.0, 0.0),
    y: p3(0.0, 0.0, 1.0),
  }
  let segs : Array[@values.Seg2] = [
    Line(a=v(2.0, 0.0), b=v(6.0, 8.0)),
    Arc(center=v(0.0, 0.0), radius=5.0, start=-1.0, sweep=2.0),
    Arc(center=v(10.0, 0.0), radius=2.0, start=0.0, sweep=2.0),
  ]
  for seg in segs {
    let s = @surfaces.revolve_sheet(
        xz,
        [[seg]],
        v(0.0, 0.0),
        v(0.0, 1.0),
        0.0,
        pi,
      ).body
    let all = Array::makei(s.faces.length(), i => i)
    let turned = turned_over(s)
    // The original trims all three; here none is covered by `trim`, turned or not.
    let cut = (b : @brep.Brep) => {
      refusal(() => {
        @surfaces.trim(b, Plane(wall_plane(0.5)), Side(p3(4.0, 0.1, 1.0)))
      })
    }
    assert_eq(cut(turned), cut(s))
    let area = (b : @brep.Brep, d : Double) => {
      @tess.measure(@surfaces.offset_surface(b, all, d).body).area
    }
    assert_true(near(area(turned, 0.5), area(s, -0.5)))
    assert_true(near(volume_of(thick(turned, 0.5)), volume_of(thick(s, -0.5))))
  }
}

///|
test "a sheet turned in part keeps each face's side" {
  let l : Array[@values.Seg2] = [
    Line(a=v(0.0, 0.0), b=v(30.0, 0.0)),
    Line(a=v(30.0, 0.0), b=v(30.0, 20.0)),
  ]
  let s = @surfaces.extrude_sheet(@values.plane_xy, [l], 0.0, 20.0).body
  // which way the body faces at each face, as its shells say
  let sides = (b : @brep.Brep) => {
    let out = b.faces.map(_ => true)
    for shell in b.shells {
      guard shell is Faces(faces~, ..) else { continue }
      for f in faces {
        out[f.face] = f.forward
      }
    }
    out
  }
  let before = sides(s)
  let first = @surfaces.face_on(s, p3(10.0, 0.0, 10.0)).unwrap()
  let m = @surfaces.reverse_faces(s, false, i => i == first).body
  assert_eq(sides(m), before.mapi((i, x) => (i == first) != x))
  let half = @surfaces.trim(
      m,
      Plane(wall_plane(10.0)),
      Side(p3(20.0, 0.0, 5.0)),
    ).body
  assert_eq(sides(half), sides(m))
  assert_eq(
    refusal(() => @surfaces.thicken(m, 2.0, false)),
    "not supported yet: thickening a sheet whose faces face different ways (faces 0 and 1): turn them to one side with Reverse Normal first",
  )
  assert_true(near(volume_of(thick(turned_over(s), 2.0)), 1920.0))
}

///|
test "a turned wall offsets and thickens to its new side" {
  let line = @values.Seg2::Line(a=v(0.0, 0.0), b=v(10.0, 0.0))
  let wall = @surfaces.extrude_sheet(@values.plane_xy, [[line]], 0.0, 10.0).body
  let turned = turned_over(wall)
  let moved = (b : @brep.Brep) => {
    corners(@surfaces.offset_surface(b, [0], 2.0).body).0.y
  }
  let side = if moved(wall) > 1.0 { 1.0 } else { -1.0 }
  assert_true(near(moved(wall), 2.0 * side))
  assert_true(near(moved(turned), -2.0 * side))
  let half = @surfaces.trim(
      turned,
      Plane(wall_plane(5.0)),
      Side(p3(1.0, 0.0, 5.0)),
    ).body
  assert_true(near(moved(half), -2.0 * side))
  let (low, high) = if side > 0.0 { (-1.0, 0.0) } else { (0.0, 1.0) }
  for b in [turned, half] {
    let (lo, hi) = corners(thick(b, 1.0))
    assert_true(near(lo.y, low) && near(hi.y, high))
  }
}

///|
/// `extended_corners_keep_faces_facing_different_ways_apart_saying_so` of
/// crates/kernel-solidcore/src/surface_offset.rs: an L of 40 x 50 and 40 x 80 with its first leg
/// turned over.
test "faces that face different ways move apart, with a note" {
  let l = l_sheet(v(0.0, 50.0))
  let leg = @surfaces.face_on(l, p3(0.0, 25.0, 20.0)).unwrap()
  let turned = @surfaces.reverse_faces(l, false, i => i == leg).body
  let m = @surfaces.offset_surface(turned, [0, 1], 5.0, corners=Extended)
  let apart = @surfaces.offset_surface(turned, [0, 1], 5.0)
  assert_eq(m.body, apart.body)
  assert_true(near(@tess.measure(m.body).area, 5200.0))
  assert_eq(m.body.edges.length(), 8)
  let shared = turned.edges.search_by(e => e.uses.length() == 2).unwrap()
  assert_eq(m.notes, [
    "faces 0, 1 kept apart: the faces either side of edge \{shared} face different ways, so their offsets cannot be joined there; Reverse Normal on one of them joins them",
  ])
  assert_eq(apart.notes, [])
}
