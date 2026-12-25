// Not a port (see error.mbt): surfaces that miss touching, or being equal, by next to nothing.
// Such a pair may be refused; what is built has to be right.

///|
/// `a op b` when the engine builds it: the volume, after checking the shape against itself.
fn built(a : Body, b : Body, op : @boolean.Op) -> Double? raise {
  let r = @boolean.boolean(a.brep, b.brep, op) catch { _ => return None }
  match r.body {
    None => Some(0.0)
    Some(s) => {
      assert_true(agree(s))
      Some(@boolean.measure(s).0)
    }
  }
}

///|
/// Checks what the three operations build of a pair against each other, and tells how many did.
fn balanced(
  a : Body,
  b : Body,
  common : Double,
  within : Double,
) -> Int32 raise {
  let v = @boolean.measure(a.brep).0
  let w = @boolean.measure(b.brep).0
  let mut n = 0
  for
    pair in [
      (@boolean.Op::Union, v + w - common),
      (Difference, v - common),
      (Intersection, common),
    ] {
    if built(a, b, pair.0) is Some(x) {
      assert_near(x, pair.1, within)
      n += 1
    }
  }
  n
}

///|
test "a rod that all but touches a wall" {
  let wall = block(at(-20.0, 3.0, 0.0), at(40.0, 10.0, 10.0))
  let got = []
  for gap in [1.0e-3, 1.0e-4, 1.0e-5, 1.0e-6, 1.0e-7, 1.0e-9, 0.0] {
    for side in [1.0, -1.0] {
      // over the wall by `gap` for side 1, short of it for -1
      let pipe = rod(at(0.0, gap * side, -2.0), still.z, 3.0, 14.0)
      let common = if side > 0.0 {
        // the sliver: 4/3 √(2r) gap^1.5, times the height
        4.0 / 3.0 * (6.0 * gap).sqrt() * gap * 10.0
      } else {
        0.0
      }
      got.push(balanced(pipe, wall, common, 1.0e-5 + common * 1.0e-3))
    }
  }
  inspect(
    got.map(n => n.to_string()).join(" "),
    content="3 3 3 3 3 3 3 3 3 3 3 3 3 3",
  )
}

///|
test "crossing pipes of all but equal width" {
  let a = rod(at(0.0, 0.0, -10.0), still.z, 3.0, 20.0)
  // two equal pipes at right angles share 16/3 r³
  let share = 16.0 / 3.0 * 27.0
  let got = []
  for more in [1.0e-3, 1.0e-4, 1.0e-5, 1.0e-6, 1.0e-7, 1.0e-9, 0.0] {
    let b = rod(at(-10.0, 0.0, 0.0), still.x, 3.0 + more, 20.0)
    // the share grows by no more than the wider pipe's skin
    got.push(balanced(a, b, share, 1.0e-6 + 100.0 * more))
  }
  // (the third, a hundred-thousandth wider, was refused while surfaces twice that far apart
  // still were one)
  inspect(got.map(n => n.to_string()).join(" "), content="3 3 3 3 3 3 3")
}

///|
/// A box about the z axis through its corner, turned by `deg`.
fn turned_box(deg : Double, w : Double, d : Double, h : Double) -> Body raise {
  let (s, c) = @det.sin_cos(deg * PI / 180.0)
  let b = block(at(0.0, 0.0, 0.0), at(w, d, h))
  b.moved({
    x: @values.vec3(c, s, 0.0),
    y: @values.vec3(-s, c, 0.0),
    z: still.z,
    at: at(0.0, 0.0, 0.0),
  })
}

///|
/// Two boxes that share a corner line, one turned away from flush by next to nothing: they have
/// a wedge in common that the engine once lost without a word, in all three results.
test "a wedge between two boxes is there or the pair is refused" {
  let wide = 100.0
  let high = 50.0
  let got = []
  for
    deg in [
      0.01, 0.02, 0.03, 0.035, 0.037, 0.04, 0.045, 0.05, 0.051, 0.052, 0.055, 0.06,
      0.1, 1.0,
    ] {
    let a = turned_box(-deg, wide, 4.0, high)
    let b = block(at(0.0, -10.0, 0.0), at(wide, 10.0, high))
    // two right-angled triangles on the boxes' long sides
    let (s, c) = @det.sin_cos(deg * PI / 180.0)
    let share = wide * wide * (s / (1.0 + c)) * high
    got.push(balanced(a, b, share, 2.0e-5 * wide * high))
  }
  // (more were refused while surfaces 0.00002 apart still were one)
  inspect(
    got.map(n => n.to_string()).join(" "),
    content="0 0 0 2 3 3 3 3 3 3 3 3 3 3",
  )
}

///|
/// Two boxes side by side, one turned by next to nothing about the middle of the edge they
/// share: their long sides agree along the short edge between them and part by more than the
/// tolerance farther on. Joined to one flat face, its far edges would lie beside it.
test "sides that part farther on stay two faces" {
  let low = block(at(0.0, 0.0, 0.0), at(37.1, 57.2, 4.5))
  let got = []
  for lean in [2.0e-5, 2.73e-5, 5.0e-5] {
    let (s, c) = @det.sin_cos(-lean)
    let beside = block(at(-46.5, -28.6, 0.0), at(46.5, 57.2, 4.5)).moved({
      x: still.x,
      y: @values.vec3(0.0, c, s),
      z: @values.vec3(0.0, -s, c),
      at: at(0.0, 28.6, 4.5),
    })
    let r = @boolean.boolean(low.brep, beside.brep, Union) catch {
      _ => {
        got.push("refused")
        continue
      }
    }
    guard r.body is Some(b) else { fail("nothing left") }
    // read again, as the next step would
    let (v, _) = @boolean.measure(b)
    assert_near(v, (37.1 + 46.5) * 57.2 * 4.5, 1.0e-6)
    got.push(counts(b))
  }
  debug_inspect(
    got,
    content=(
      #|["12 27 17 1 1", "12 27 17 1 1", "12 27 17 1 1"]
    ),
  )
}

///|
/// A block and a boss that stands this far behind or before its front: up to a
/// hundred-thousandth they are flush, further apart a step stays, as in the app (10 24 16,
/// 11 24 16 and 12 30 20 in its kernel).
test "a hairline step is kept, a hair's breadth is not" {
  let plate = block(at(0.0, 0.0, 0.0), at(40.0, 30.0, 20.0))
  let got = []
  for d in [9.0e-6, 1.1e-5, 1.5e-5, 1.0e-4, -9.0e-6, -1.1e-5, -1.5e-5, -1.0e-4] {
    let boss = block(at(8.0, d, 6.0), at(24.0, 15.0 + d, 26.0))
    let r = run(plate, boss, Union)
    got.push("\{r.faces.length()} \{r.edges.length()} \{r.vertices.length()}")
  }
  debug_inspect(
    got,
    content=(
      #|[
      #|  "10 24 16",
      #|  "11 24 16",
      #|  "11 24 16",
      #|  "11 24 16",
      #|  "10 24 16",
      #|  "12 30 20",
      #|  "12 30 20",
      #|  "12 30 20",
      #|]
    ),
  )
}

///|
/// The original's `a_join_of_a_tilted_pin_refused_by_0_69_0_builds_when_its_design_is_opened`:
/// 11 faces, for the pin keeps a strip out of the block's side though it is nowhere further
/// out than 9e-6. It isn't to be taken for a pin that only touches the side, which has 10.
test "a pin that leans past a side by a hair" {
  let wall = block(at(0.0, 0.0, 0.0), at(31.0, 29.0, 10.0))
  let faces = (tilt : Double) => {
    let pin = rod(at(15.0, 26.0000001, -1.0), at(0.0, tilt, 1.0), 3.0, 12.0)
    let r = @boolean.boolean(wall.brep, pin.brep, Union) catch {
      _ => return 11
    }
    r.body.map(b => @counts.merged(b).faces).unwrap_or(0)
  }
  assert_eq(faces(8.7e-7), 11)
  assert_eq(faces(3.0e-6), 11)
  assert_eq(faces(0.0), 10)
}
