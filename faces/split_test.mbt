// Split Face. The cases are the original's (crates/kernel-solidcore/src/splitface.rs), with
// their closed forms.

///|
fn tops(b : @brep.Brep, z : Double) -> Array[Int32] {
  let out : Array[Int32] = []
  for i, f in b.faces {
    if f.surface is (Plane(..) | PlaneThrough(..)) {
      let mut on = true
      for l in f.loops {
        if l is Edges(edges~) {
          for u in edges {
            let ends = b.edges[u.edge].vertices
            for v in [ends.0, ends.1] {
              on = on && (b.vertices[v].point.z - z).abs() < 1.0e-9
            }
          }
        }
      }
      if on {
        out.push(i)
      }
    }
  }
  out
}

///|
/// The volume under the split pieces: each moved alone by 1 shows its own area.
fn piece_areas(s : @faces.Split, of : Int32) -> Array[Double] raise {
  let was = @tess.measure(s.body).volume
  let all = Array::makei(s.body.faces.length(), i => i)
  let out = []
  for i, from in s.faces {
    if from == of {
      let r = @faces.offset_faces(s.body, [i], 1.0, apart=all)
      out.push(@tess.measure(r.body).volume - was)
    }
  }
  out.sort_by(Double::compare)
  out
}

///|
/// The split changes neither the volume nor the area, and the map names every face.
fn whole(b : @brep.Brep, s : @faces.Split, faces : Int32) -> Unit raise {
  s.body.validate()
  let (x, y) = (@tess.measure(b), @tess.measure(s.body))
  close_to(y.volume, x.volume, "volume")
  close_to(y.area, x.area, "area")
  assert_eq(s.body.faces.length(), faces)
  assert_eq(s.faces.length(), faces)
  assert_eq(s.sides.length(), faces)
  assert_eq(@counts.merged(s.body, keep=s.lines).faces, faces)
}

///|
fn refused_split(f : () -> @faces.Split raise) -> String raise {
  let s = f() catch {
    @faces.FacesError::Broken(s) => fail("broken: \{s}")
    @faces.FacesError::Refused(_) as e => return e.to_string()
    @faces.FacesError::Unsupported(_) as e => return e.to_string()
    e => raise e
  }
  fail("split into \{s.body.faces.length()}")
}

///|
fn across(x : Double) -> @faces.SplitTool {
  Plane({ origin: at3(x, 0.0, 0.0), x: ground.y, y: up, })
}

///|
test "a plane splits a box's top, another splits the pieces" {
  let b = block((0.0, 0.0, 0.0), (10.0, 20.0, 30.0))
  let top = tops(b, 30.0)
  let s = @faces.split_faces(b, top, across(4.0))
  whole(b, s, 7)
  let areas = piece_areas(s, top[0])
  close_to(areas[0], 80.0, "the smaller")
  close_to(areas[1], 120.0, "the larger")
  // the plane's normal is +x
  let seen = []
  for i, side in s.sides {
    if s.faces[i] == top[0] {
      seen.push(side)
    } else {
      assert_true(side.is_empty())
    }
  }
  seen.sort()
  assert_eq(seen, [[-1], [1]])
  // unsaid lines are joined again
  assert_eq(@counts.merged(s.body).faces, 6)
  let t = @faces.split_faces(
    s.body,
    tops(s.body, 30.0),
    Plane({ origin: at3(0.0, 12.0, 0.0), x: ground.x, y: up, }),
  )
  t.body.validate()
  assert_eq(t.body.faces.length(), 9)
  assert_eq(@counts.merged(t.body, keep=[..s.lines, ..t.lines]).faces, 9)
  // a hole through the split top
  let pin = rod((5.0, 10.0, -1.0), (0.0, 0.0, 1.0), 2.0, 40.0)
  close_to(@tess.measure(cut(s.body, pin)).volume, 6000.0 - 120.0 * PI, "holed")
}

///|
test "a line splits a cylinder's side, a cylinder its top" {
  let c = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 20.0)
  let side = pick(c, 10.0, 0.0, 10.0)
  let front : @values.Plane = {
    origin: at3(0.0, 0.0, 0.0),
    x: ground.x,
    y: up,
  }
  let s = @faces.split_faces(
    c,
    [side],
    Curves(front, [[line2((-20.0, 5.0), (20.0, 5.0))]], None),
  )
  whole(c, s, 4)
  // pulled out by 1 each piece takes a ring as high as itself
  let areas = piece_areas(s, side)
  close_to(areas[0], 105.0 * PI, "the lower quarter")
  close_to(areas[1], 315.0 * PI, "the rest")
  let pin = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 4.0, 40.0)
  let top = tops(c, 20.0)
  let s = @faces.split_faces(c, top, Face(pin, pick(pin, 4.0, 0.0, 10.0)))
  whole(c, s, 4)
  let areas = piece_areas(s, top[0])
  close_to(areas[0], 16.0 * PI, "the disc")
  close_to(areas[1], 84.0 * PI, "the ring")
}

///|
test "a plane along a cylinder and one aslant" {
  let c = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 20.0)
  let side = pick(c, 10.0, 0.0, 10.0)
  let s = @faces.split_faces(c, [side], across(6.0))
  whole(c, s, 4)
  let s = @faces.split_faces(
    c,
    [side],
    Plane({ origin: at3(0.0, 0.0, 10.0), x: at3(1.0, 0.0, 0.5), y: ground.y, }),
  )
  whole(c, s, 4)
}

///|
test "a plane through a hole's middle splits the face in halves" {
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
    rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 5.0, 12.0),
  )
  let top = tops(b, 10.0)
  let s = @faces.split_faces(b, top, across(20.0))
  whole(b, s, 8)
  let half = (1200.0 - 25.0 * PI) / 2.0
  for a in piece_areas(s, top[0]) {
    close_to(a, half, "a half")
  }
}

///|
test "an arc splits a corner off, and a face missed is named" {
  let b = block((0.0, 0.0, 0.0), (10.0, 20.0, 30.0))
  let top = tops(b, 30.0)
  let arc : @values.Seg2 = Arc(
    center=@values.vec2(0.0, 0.0),
    radius=6.0,
    start=0.0,
    sweep=PI / 2.0,
  )
  let s = @faces.split_faces(
    b,
    top,
    Curves({ ..ground, origin: at3(0.0, 0.0, 30.0), }, [[arc]], None),
  )
  whole(b, s, 7)
  assert_eq(s.faces.filter(f => f == top[0]).length(), 2)
  let areas = piece_areas(s, top[0])
  close_to(areas[0], 9.0 * PI, "the quarter")
  close_to(areas[1], 200.0 - 9.0 * PI, "the rest")
  assert_true(s.body.edges.any(e => e.curve is Circle(..)))
  let level : @faces.SplitTool = Plane({
    ..ground,
    origin: at3(0.0, 0.0, 10.0),
  })
  let side = pick(b, 10.0, 10.0, 15.0)
  let s = @faces.split_faces(b, [side], level)
  whole(b, s, 7)
  assert_eq(s.missed, [])
  let s = @faces.split_faces(b, [side, top[0]], level)
  assert_eq(s.missed, top)
  assert_eq(s.body.faces.length(), 7)
}

///|
test "a line in an oblique sketch plane" {
  // seen along the plane's normal, x = z: the front is cut from corner to corner
  let b = block((0.0, 0.0, 0.0), (20.0, 20.0, 20.0))
  let plane : @values.Plane = {
    origin: at3(0.0, 0.0, 0.0),
    x: at3(0.5.sqrt(), 0.0, 0.5.sqrt()),
    y: at3(0.0, -1.0, 0.0),
  }
  let front = pick(b, 10.0, 0.0, 5.0)
  let s = @faces.split_faces(
    b,
    [front],
    Curves(plane, [[line2((16.0, -5.0), (16.0, 5.0))]], None),
  )
  whole(b, s, 7)
}

///|
test "splits that make no sense are refused" {
  let b = block((0.0, 0.0, 0.0), (10.0, 20.0, 30.0))
  let bad = @double.not_a_number
  for
    c in [
      ([0], across(50.0)),
      ([99], across(5.0)),
      ([-1], across(5.0)),
      ([0, 0], across(5.0)),
      ([], across(5.0)),
      ([0], across(bad)),
      ([0], Plane({ ..ground, x: ground.y, })),
      ([0], Curves(ground, [], None)),
      ([0], Curves(ground, [[line2((bad, 0.0), (1.0, 0.0))]], None)),
      ([0], Curves(ground, [[line2((0.0, 0.0), (1.0, 0.0))]], Some(ground.x))),
      ([0], Face(b, 17)),
    ] {
    let (faces, tool) : (Array[Int32], @faces.SplitTool) = c
    ignore(refused_split(() => @faces.split_faces(b, faces, tool)))
  }
  // a plane along an edge of the face
  ignore(
    refused_split(() => @faces.split_faces(b, tops(b, 30.0), across(10.0))),
  )
}

///|
test "a round wall in two halves is split as one" {
  // a slot of a box and two bores: the second bore's wall has a seam in it
  let slot = cut(
    cut(
      cut(
        block((0.0, 0.0, 0.0), (60.0, 40.0, 20.0)),
        block((20.0, 14.0, 8.0), (40.0, 26.0, 28.0)),
      ),
      rod((20.0, 20.0, 8.0), (0.0, 0.0, 1.0), 6.0, 20.0),
    ),
    rod((40.0, 20.0, 8.0), (0.0, 0.0, 1.0), 6.0, 20.0),
  )
  let wall = pick(slot, 46.0, 20.0, 14.0)
  let halves = @faces.same_surface(slot, [wall])
  assert_eq(halves.length(), 2)
  let level : @values.Plane = { ..ground, origin: at3(0.0, 0.0, 14.0), }
  let r = @faces.split_faces(slot, [wall], Plane(level))
  assert_eq(r.missed, [])
  assert_eq(r.faces.filter(f => halves.contains(f)).length(), 4)
  assert_eq(r.body.faces.length(), slot.faces.length() + 2)
  // set apart, a half is on its own
  let r = @faces.split_faces(slot, [wall], Plane(level), apart=halves)
  assert_eq(r.body.faces.length(), slot.faces.length() + 1)
}

///|
/// The app's faces, edges and corners (0.70.0): both pieces of a split top offset are one face
/// after, one of them alone keeps its line.
test "pieces of a face moved together are one face after" {
  let b = block((0.0, 0.0, 0.0), (30.0, 20.0, 10.0))
  let all = Array::makei(8, i => i)
  let s = @faces.split_faces(b, tops(b, 10.0), across(12.0))
  let one = @faces.offset_faces(s.body, [tops(s.body, 10.0)[0]], 1.0, apart=all)
  assert_eq(one.body.faces.length(), 8)
  for d in [1.0, -1.0] {
    let r = @faces.offset_faces(s.body, tops(s.body, 10.0), d, apart=all)
    r.body.validate()
    let made = @tess.measure(r.body)
    close_to(made.volume, 6000.0 + 600.0 * d, "volume")
    let n = @counts.merged(r.body)
    assert_eq((n.faces, n.edges, n.vertices), (6, 12, 8))
    assert_eq(r.body.faces.length(), 6)
    assert_eq(r.faces.length(), 6)
    // the top is of both its pieces, every other face of itself
    let top = tops(r.body, 10.0 + d)
    assert_eq(r.faces[top[0]], tops(s.body, 10.0))
    assert_eq(r.faces.filter(l => l.length() == 1).length(), 5)
  }
}

///|
/// So are the pieces of a rod's wall, whose two halves for the kernel stay.
test "a rod's wall parted across and offset whole" {
  let b = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 8.0, 10.0)
  let wall = @faces.same_surface(b, [pick(b, 8.0, 0.0, 5.0)])
  let level : @values.Plane = {
    origin: at3(0.0, 0.0, 5.0),
    x: ground.x,
    y: ground.y,
  }
  let s = @faces.split_faces(b, wall, Plane(level))
  let all = Array::makei(s.body.faces.length(), i => i)
  let pieces = all.filter(i => wall.contains(s.faces[i]))
  assert_eq(pieces.length(), 2 * wall.length())
  let r = @faces.offset_faces(s.body, pieces, 2.0, apart=all)
  r.body.validate()
  close_to(@tess.measure(r.body).volume, @values.TAU * 0.5 * 1000.0, "volume")
  assert_eq(r.body.faces.length(), b.faces.length())
  let n = @counts.merged(r.body)
  assert_eq((n.faces, n.edges, n.vertices), (3, 3, 2))
}
