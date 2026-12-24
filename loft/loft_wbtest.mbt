// New in this port: lofts of SolidCraft's own test designs against the bodies its app saved
// and measured.

///|
fn through(
  sketches : String,
  ids : Array[Int32],
  whole~ : Bool = true,
) -> Array[Profile] raise {
  let all = unpacked(sketches)
  let out = []
  for id in ids {
    out.push(drawn(all, id, whole~))
  }
  out
}

///|
/// The body of `made` is the saved one, face by face and number by number.
fn same_as(
  made : Solid,
  saved : String,
  within~ : Double = 1.0e-9,
) -> Unit raise {
  let (d, path) = record_apart(made.brep.to_json(), unpacked(saved), "")
  guard d <= within else { fail("\{path} is \{d} off") }
}

///|
test "circles" {
  let made = loft(through(curved_sketches, [1, 2, 3]))
  checked(made, 206394.978847, 18433.0935569, (3, 3, 2))
  same_as(made, circles_body)
}

///|
test "circles with a tangent and a curvature end" {
  let made = loft(through(curved_sketches, [1, 2, 3]), continuity=(G1, G2))
  checked(made, 158281.747831, 16266.1736067, (6, 12, 8))
  same_as(made, circles_tangent_body)
}

///|
test "circles leaving at an angle" {
  let made = loft(
    through(curved_sketches, [1, 2, 3]),
    leave=({ angle: 10.0, strength: 1.2, }, Leave::default()),
  )
  checked(made, 208233.748921, 18545.4701466, (6, 12, 8))
  same_as(made, circles_angled_body)
}

///|
test "ellipses" {
  let made = loft(through(curved_sketches, [7, 8, 9]))
  checked(made, 146593.730784, 15160.9986222, (3, 3, 2))
  same_as(made, ellipses_body)
}

///|
test "higher circles" {
  checked(
    loft(through(curved_sketches, [4, 5, 6])),
    206039.165318,
    18634.2561006,
    (3, 3, 2),
  )
}

///|
test "arcs" {
  let made = loft(through(curved_sketches, [10, 11, 12]))
  checked(made, 74697.4123746, 12901.2070013, (4, 6, 4))
  same_as(made, arcs_body)
}

///|
// The two lofts of conics and the one with holes are the app's by their measures and counts,
// not number by number: the app stores one cap's edge as a curve fitted to 37 points in the
// cap's plane where this port has the exact one, and some edges whose weights are 1 within
// rounding without weights.
test "conics and rings" {
  let conics = through(curved_sketches, [13, 14, 15])
  checked(loft(conics), 62341.523866, 12055.4487629, (4, 6, 4))
  checked(
    loft(conics, continuity=(G2, G2)),
    54009.3940687,
    11176.0609135,
    (4, 6, 4),
  )
  checked(
    loft(through(curved_sketches, [16, 17, 18], whole=false)),
    176588.919332,
    25206.4372943,
    (4, 6, 4),
  )
}

///|
test "shifted sections" {
  let made = loft(through(shifted_sketches, [2, 4, 6]))
  checked(made, 378.038784878, 473.321280936, (6, 12, 8))
  same_as(made, shifted_body)
}

///|
test "a mitred bar" {
  let made = loft(through(mitred_sketches, [1, 2]))
  checked(made, 5760.0, 2223.88551188, (6, 12, 8))
  same_as(made, bar_body)
}

///|
test "walls that cross are refused in the app's words" {
  let _ = loft(through(cross_sketches, [1, 2, 3])) catch {
    e => {
      assert_true(
        "\{e}".contains(
          "loft walls cross between sections: widen the narrow section or add an intermediate section to keep the walls apart",
        ),
      )
      return
    }
  }
  fail("built")
}

///|
test "sections to a point" {
  // the tip of the design loft-point-three-sections
  checked(
    loft_to_point(
      [
        profile_on(up(0.0), ring_at(0.0, 0.0, 15.0)),
        profile_on(up(20.0), ring_at(0.0, 0.0, 10.0)),
      ],
      v3(0.0, 0.0, 30.0),
    ),
    13001.3313435,
    2962.33880077,
    (2, 2, 2),
  )
}
