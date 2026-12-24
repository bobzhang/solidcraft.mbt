// Shells of bodies with rounds all along their rims, opened there, and with pockets in them:
// what the web app 0.70.0 gave for the same bodies, and what is refused.

///|
/// A block with its upright edges rounded, then its bottom rim.
fn tray(
  size : @values.Vec3,
  upright : Double,
  rim : Double,
  tools : Array[@brep.Brep],
) -> @brep.Brep raise Error {
  let corners = [(0.0, 0.0), (size.x, 0.0), (0.0, size.y), (size.x, size.y)]
  let b = fillet(
      box(size.x, size.y, size.z),
      at_points(corners.map(c => (c.0, c.1, 0.5 * size.z))),
      upright,
    ).body
  let b = if rim > 0.0 {
    fillet(b, at_points([(0.5 * size.x, 0.0, 0.0)]), rim, tangent_chain=true).body
  } else {
    b
  }
  cut_by(b, tools)
}

///|
test "a rounded rim opened below" {
  let b = tray(v3(40.0, 39.0, 14.0), 9.0, 3.0, [])
  let made = shell(b, FacePicks::at([v3(20.0, 19.5, 0.0)]), 1.5).body
  between_as("a-r9b", made, 4905.13368735, 6737.50789002, (42, 88, 48))
}

///|
test "a rim whose corners are wider than their rings, opened below" {
  let b = tray(v3(50.0, 36.0, 17.0), 6.0, 3.5, [])
  let made = shell(b, FacePicks::at([v3(25.0, 18.0, 0.0)]), 1.2).body
  between_as("b-r6b", made, 5281.96207839, 8978.45950894, (42, 88, 48))
}

///|
test "a rounded rim opened below and above" {
  let b = tray(v3(40.0, 39.0, 14.0), 9.0, 3.0, [])
  let made = shell(
      b,
      FacePicks::at([v3(20.0, 19.5, 0.0), v3(20.0, 19.0, 14.0)]),
      1.5,
    ).body
  between_as("e-r9b", made, 2979.56180721, 4369.7645512, (41, 88, 48))
}

///|
test "a pocket over an opened bottom with a rounded rim" {
  let b = tray(v3(40.0, 39.0, 14.0), 9.0, 3.0, [
    @primitives.make_box(v3(11.33, 14.0, 7.55), v3(12.0, 10.0, 9.45)).brep,
  ])
  let made = shell(b, FacePicks::at([v3(20.0, 19.5, 0.0)]), 1.5).body
  between_as("d-r9b", made, 5388.88368735, 7382.50789002, (52, 112, 64))
}

///|
test "a notch in a closed tray" {
  let b = tray(v3(40.0, 39.0, 14.0), 9.0, 3.0, [
    @primitives.make_box(v3(11.33, -3.0, 7.55), v3(12.0, 10.0, 9.45)).brep,
  ])
  let made = shell(b, FacePicks::at([]), 1.5).body
  between_as("f-r9b", made, 6677.22969065, 8914.75389332, (44, 104, 64))
}

///|
test "a notch in a tray opened above" {
  let b = tray(v3(40.0, 39.0, 14.0), 9.0, 3.0, [
    @primitives.make_box(v3(11.33, -3.0, 7.55), v3(12.0, 10.0, 9.45)).brep,
  ])
  let made = shell(b, FacePicks::at([v3(9.3, 38.5, 14.0)]), 1.5).body
  between_as("g-r9b", made, 4909.1578105, 6778.01055449, (43, 104, 64))
}

///|
test "a tray whose slot's floor passes the inside round" {
  // shell-slot-floor-past-round-0.69.0.sc: built here with the volume of the closed form in the
  // original's test (robustness.rs), but the app's body has two loose edges more
  let b = tray(v3(60.0, 40.0, 12.0), 8.0, 3.5, [
    @primitives.make_box(v3(22.5, -4.0, 5.5), v3(15.0, 12.0, 7.0)).brep,
  ])
  let draft = Draft::of(b)
  let top = resolve_faces(draft, FacePicks::at([v3(50.0, 30.0, 12.0)]), [])
  ignore(draft.hollowed_filled(b, top, 2.008)) catch {
    NotCovered(m) => {
      assert_eq(m, "a pocket whose wall passes where a round begins")
      return
    }
    e => fail("\{e}")
  }
  fail("built, not refused")
}

///|
test "an edge between a notch and a round that closes to nothing" {
  // the app: "an edge of the wall closes to nothing, where the wall is as thick as the part"
  let b = tray(v3(60.0, 46.0, 23.0), 6.0, 0.0, [
    @primitives.make_box(v3(7.96, -3.0, 18.63), v3(12.0, 13.0, 7.37)).brep,
  ])
  not_covered(
    b,
    [v3(6.3, 45.5, 23.0)],
    2.008,
    "walls that leave no room for an edge between them",
  )
}

///|
test "an opened face with a round wall beside it" {
  let b = fillet(box(48.0, 39.0, 13.0), at_points([(48.0, 39.0, 6.5)]), 5.0).body
  let b = fillet(b, at_points([(24.0, 0.0, 0.0)]), 4.0, tangent_chain=true).body
  let made = shell(b, FacePicks::at([v3(24.0, 19.5, 0.0)]), 2.9).body
  between_as("v062", made, 10106.070772, 7458.09092445, (16, 40, 26))
}
