// New in this port: blends that run over a narrower face at an edge's end or meet where more than
// three faces do, by the app's own numbers for the same bodies, and what it refuses.

///|
fn beveled(
  size : @values.Vec3,
  steps : Array[(Double, Array[(Double, Double, Double)])],
) -> @brep.Brep raise Error {
  let mut b = @primitives.make_box(v3(0.0, 0.0, 0.0), size).brep
  for s in steps {
    b = chamfer(b, at_points(s.1), s.0).body
  }
  b
}

///|
test "blends over a narrower face at the end" {
  let b = beveled(v3(40.0, 42.0, 22.0), [(0.5, [(20.0, 0.0, 0.0)])])
  let made = chamfer(b, at_points([(40.0, 0.0, 11.25), (20.0, 0.0, 22.0)]), 1.0)
  measures(
    "two chamfers",
    made.body,
    36924.43750000001,
    6918.594191771034,
    1.0e-9,
  )
  let b = beveled(v3(35.0, 33.0, 27.0), [
    (1.0, [(17.5, 0.0, 27.0), (0.0, 33.0, 13.5), (35.0, 33.0, 13.5)]),
  ])
  let made = fillet(b, at_points([(35.0, 0.0, 13.0)]), 2.0)
  measures("a round", made.body, 31117.819320537965, 5902.781867756591, 1.0e-9)
  let b = beveled(v3(33.0, 23.0, 17.0), [(1.0, [(33.0, 11.5, 17.0)])])
  let made = chamfer(b, at_points([(16.0, 0.0, 17.0), (33.0, 0.0, 8.0)]), 3.0)
  measures("over a short edge", made.body, 12676.9166667, 3308.83483015, 1.0e-9)
}

///|
test "three chamfers at one corner" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(47.0, 31.0, 11.0)).brep
  let made = chamfer(
    b,
    at_points([(47.0, 15.5, 11.0), (23.5, 0.0, 11.0), (47.0, 0.0, 5.5)]),
    2.0,
  )
  measures("three", made.body, 15855, 4519.002092041053, 1.0e-9)
}

///|
test "rounds that turn a block inside out" {
  for c in [(40.0, 30.0, 41.0), (40.0, 30.0, 50.0), (30.0, 30.0, 31.0)] {
    let (w, d, r) = c
    let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(w, d, 20.0)).brep
    ignore(fillet(b, at_points([(w, 0.0, 10.0), (0.0, d, 10.0)]), r)) catch {
      Refused(why) => {
        assert_eq(why, INSIDE_OUT)
        continue
      }
      e => fail("\{r}: \{e}")
    }
    fail("\{r}: made a body")
  }
}

///|
test "blends that leave nothing of a face, or break through one" {
  // the original: "the chamfer's contact line leaves the face it runs along"
  let b = beveled(v3(34.0, 48.0, 30.0), [
    (
      0.5,
      [
        (34.0, 48.0, 15.0),
        (17.0, 0.0, 30.0),
        (34.0, 0.0, 15.0),
        (17.0, 0.0, 0.0),
      ],
    ),
  ])
  ignore(chamfer(b, at_points([(17.0, 0.5, 0.0)]), 5.0)) catch {
    NotCovered(_) | Refused(_) => return
    e => raise e
  }
  fail("made a body")
}

///|
/// A bevel of 1 at the end of a post of radius 20 and at a bore's of radius 10: the app's
/// numbers for blends of 5 of its two rims.
test "blends over a narrow bevel round a rim" {
  let post = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      20.0,
      30.0,
    ).brep
  let post = chamfer(post, at_points([(20.0, 0.0, 30.0)]), 1.0).body
  let (top, side) = ([(19.0, 0.0, 30.0)], [(20.0, 0.0, 29.0)])
  measures(
    "chamfer, top",
    chamfer(post, at_points(top), 5.0).body,
    36855.8757387,
    6023.67955566,
    1.0e-9,
  )
  measures(
    "chamfer, side",
    chamfer(post, at_points(side), 5.0).body,
    36800.9917083,
    6001.69609704,
    1.0e-9,
  )
  measures(
    "round, top",
    fillet(post, at_points(top), 5.0).body,
    37574.6302494,
    6179.27970019,
    1.0e-9,
  )
  measures(
    "round, side",
    fillet(post, at_points(side), 5.0).body,
    37571.7782918,
    6176.42090696,
    1.0e-9,
  )
  ignore(chamfer(post, at_points([..top, ..side]), 2.0)) catch {
    NotCovered(_) => return
    e => raise e
  }
  fail("both rims: made a body")
}

///|
fn not_made(
  what : String,
  make : () -> Dressed raise DressError,
) -> Unit raise Error {
  ignore(make()) catch {
    NotCovered(_) => return
    e => fail("\{what}: \{e}")
  }
  fail("\{what}: made a body")
}

///|
/// A chamfer that runs past an edge at its end is the original's cut of last resort, which asks
/// more of all the step's chamfers. Each size here is just within what the app builds, and the
/// next past it.
test "chamfers past an edge at the end, up to what the original cuts" {
  // four faces meet at the other end: the largest that fits is 2.828
  let four = beveled(v3(25.0, 47.0, 18.0), [
    (3.0, [(12.5, 0.0, 0.0), (25.0, 0.0, 9.0)]),
    (2.0, [(23.5, 1.5, 18.0)]),
  ])
  let at_ = at_points([(25.0, 3.0, 8.0)])
  measures(
    "beside a corner of four",
    chamfer(four, at_, 2.7).body,
    20912.1487483,
    4834.2834017,
    1.0e-9,
  )
  not_made("beside a corner of four", () => chamfer(four, at_, 2.9))
  // a mitre too short for its own band: the largest that fits is 1.633
  let short = beveled(v3(59.0, 31.0, 26.0), [
    (2.0, [(29.5, 0.0, 26.0)]),
    (2.0, [(59.0, 0.0, 12.0)]),
    (2.0, [(28.5, 0.0, 24.0)]),
  ])
  let t = 1.0 - 0.5.sqrt()
  let at_ = at_points([(59.0 - t, 2.0 - t, 26.0 - t)])
  measures(
    "a short mitre",
    chamfer(short, at_, 1.6).body,
    47302.7512376,
    8211.04305078,
    1.0e-9,
  )
  not_made("a short mitre", () => chamfer(short, at_, 1.7))
  // one chamfer's band inside another's, which the app builds
  let turns = beveled(v3(46.0, 48.0, 30.0), [
    (2.0, [(23.0, 48.0, 0.0), (0.0, 0.0, 15.0), (23.0, 48.0, 30.0)]),
    (3.0, [(46.0, 23.0, 30.0), (46.0, 47.0, 29.0)]),
    (
      3.0,
      [(46.0, 48.0, 12.878679656440356), (44.5, 0.0, 28.5), (46.0, 23.0, 0.0)],
    ),
  ])
  measures("in turns", turns, 65427.96937230266, 9653.52813742386, 1.0e-9)
}

///|
/// The app: "the chamfer's offset does not fit a face it runs along; the largest distance that
/// fits is 4.763 mm", 11.5 tan(22.5°).
test "a chamfer round a post whose ball is past the axis" {
  let post = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      11.5,
      18.0,
    ).brep
  let b = chamfer(post, at_points([(11.5, 0.0, 18.0)]), 2.0).body
  let rim = at_points([(11.5, 0.0, 16.0)])
  ignore(chamfer(b, rim, 4.7))
  not_made("5 at a radius of 11.5", () => chamfer(b, rim, 5.0))
}

///|
/// The app's numbers for a hollow box opened again at the hollow's far wall: the rim there is a
/// lip round the hollow, that faces into the box.
test "a shell opened at the wall of a hollow" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(36.0, 44.0, 15.0)).brep
  let thick = shell(b, FacePicks::at([v3(24.0, 0.0, 10.0)]), 3.0).body
  let thin = shell(thick, FacePicks::at([v3(13.0, 41.0, 6.0)]), 1.0).body
  measures("twice", thin, 8206.0, 16498.0, 1.0e-9)
  assert_eq(
    (thin.faces.length(), thin.edges.length(), thin.vertices.length()),
    (21, 48, 32),
  )
  // the lip faces into the wall, away from the hollow it was opened from
  let read = Draft::of(thin)
  let mut lips = 0
  for i, f in read.faces {
    if f.loops.length() == 2 {
      let (o, n) = read.flat_face(i)
      if (o.y - 41.0).abs() < 1.0e-9 {
        assert_true(n.y > 0.999)
        lips += 1
      }
    }
  }
  assert_eq(lips, 1)
}

///|
test "a face whose loops run against its sense is not passed" {
  let good = Draft::of(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(3.0, 4.0, 5.0)).brep,
  )
  let (v, _) = good.measure(facing=true)
  let faces = good.faces.copy()
  let f = faces[2]
  faces[2] = {
    ..f,
    forward: !f.forward,
    loops: f.loops.map(l => l.rev().map(q => { ..q, forward: !q.forward, })),
  }
  let bad = { ..good, faces, }
  // neither the joints nor the volume show it
  bad.check_joined()
  assert_true((bad.measure().0 - v).abs() < 1.0e-12)
  ignore(bad.measure(facing=true)) catch {
    Broken(why) => {
      assert_eq(why, "a face inside out")
      return
    }
    e => raise e
  }
  fail("passed")
}

///|
/// The app's numbers for a box opened at the side of a notch: the notch's other wall moves out
/// past the opened face, the front in. The end of that wall is a face of its own.
test "a shell opened beside a wall that moves the other way" {
  let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(39.0, 46.0, 19.0)).brep
  let notch = @primitives.make_box(v3(14.0, -4.0, 0.0), v3(10.0, 17.5, 23.0)).brep
  let (b, _) = combined(box, notch, Difference)
  let made = shell(b, FacePicks::at([v3(24.0, 9.0, 6.0)]), 1.5).body
  measures("a notch", made, 9237.0, 12422.5, 1.0e-9)
  assert_eq(
    (made.faces.length(), made.edges.length(), made.vertices.length()),
    (20, 52, 34),
  )
}

///|
/// With the app's numbers.
test "a pocket whose floor's wall comes to lie on the bottom's" {
  let cut = (
    size : (Double, Double, Double),
    at : (Double, Double, Double),
    pocket : (Double, Double, Double),
    open : (Double, Double, Double),
    t : Double,
  ) => {
    let v = (p : (Double, Double, Double)) => v3(p.0, p.1, p.2)
    let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v(size)).brep
    let hole = @primitives.make_box(v(at), v(pocket)).brep
    shell(combined(box, hole, Difference).0, FacePicks::at([v(open)]), t).body
  }
  // opened at the side
  let made = cut(
    (48.0, 45.0, 26.0),
    (10.0, 24.0, 6.0),
    (10.0, 11.0, 32.0),
    (48.0, 43.8, 16.3),
    3.0,
  )
  measures("side", made, 24300.0, 16082.0, 1.0e-9)
  assert_eq(made.faces.length(), 20)
  // and at the pocket's wall
  let made = cut(
    (44.0, 50.0, 12.0),
    (25.0, 9.0, 4.0),
    (7.0, 11.0, 18.0),
    (32.0, 14.7, 8.3),
    2.0,
  )
  measures("pocket", made, 12144.0, 11982.0, 1.0e-9)
  assert_eq(made.faces.length(), 21)
  // opened beside a wall that the hollow runs close by only past the opening
  let made = cut(
    (34.0, 47.0, 17.0),
    (10.0, 9.0, -2.0),
    (12.0, 12.0, 21.0),
    (16.0, 9.0, 5.666666666666667),
    1.5,
  )
  measures("beside", made, 8457.0, 11363.0, 1.0e-9)
}
