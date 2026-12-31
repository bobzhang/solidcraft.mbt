// The original's `crates/weld-curved/tests/synthetic.rs`: beads on joints made here from plain
// solids: a post on a plate, a leaning brace on a plate, a web, and a post coped over a tube with
// rounded corners, where a leg crosses from the flat onto the corner and on down the side.

///|
using @values {type Vec3, vec3}

///|
extend Vec3 with @geom.Vec3Geom::{cross, dot, len}

///|
const PI : Double = 3.141592653589793

///|
/// Where the joints stand.
let at : Vec3 = vec3(212.0, -137.5, 418.25)

///|
let along_z : Vec3 = vec3(0.0, 0.0, 1.0)

///|
let along_x : Vec3 = vec3(1.0, 0.0, 0.0)

///|
fn block(lo : Vec3, hi : Vec3) -> @brep.Brep raise {
  @primitives.make_box(at + lo, hi - lo).brep
}

///|
fn rod(
  from : Vec3,
  axis : Vec3,
  radius : Double,
  height : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(at + from, axis, radius, height).brep
}

///|
fn both(a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) -> @brep.Brep raise {
  guard @boolean.boolean(a, b, op).body is Some(body) else {
    fail("no solid left")
  }
  body
}

///|
fn middle_of(body : @brep.Brep, edge : Int32) -> Vec3 raise {
  guard @curvedbead.Body::new(body).edge_middle(edge) is Some(p) else {
    fail("no curve")
  }
  p
}

///|
/// The face of `body` that `p` lies on.
fn face_at(body : @brep.Brep, p : Vec3) -> Int32? raise {
  let caster = @boolean.Caster::new(body)
  for f in 0..<body.faces.length() {
    if caster.on_face(f, p, 1.0e-3) {
      return Some(f)
    }
  }
  None
}

///|
/// The roots of `wall` on `seat`: each edge of `wall` round a cylinder face of `radius` whose
/// middle lies on `seat`, with the face of `seat` under it.
fn roots(
  wall : @brep.Brep,
  radius : Double,
  seat : @brep.Brep,
) -> Array[(Int32, Int32, Int32)] raise {
  let out = []
  for i, edge in wall.edges {
    let found = edge.uses.filter(u => {
      wall.faces[u.face].surface is Cylinder(radius=r, ..) &&
      (r - radius).abs() < 1.0e-6
    })
    guard found is [u, ..] && face_at(seat, middle_of(wall, i)) is Some(face) else {
      continue
    }
    out.push((i, u.face, face))
  }
  out
}

///|
/// Every root of `wall` on `seat` welded on its own.
fn weld(
  wall : @brep.Brep,
  radius : Double,
  seat : @brep.Brep,
  size : @curvedbead.Size,
  others~ : Array[@curvedbead.Cover] = [],
) -> Array[@curvedbead.Bead] raise {
  let a = @curvedbead.Body::new(wall)
  let b = @curvedbead.Body::new(seat)
  let out = []
  for root in roots(wall, radius, seat) {
    let (edge, wall_face, seat_face) = root
    out.push(
      @curvedbead.fillet(
        { wall: a, wall_face, edge, seat: b, seat_face, others, },
        size,
      ),
    )
  }
  out
}

///|
/// Each solid is one sound lump; their volume in all.
fn sound(beads : Array[@curvedbead.Bead]) -> Double raise {
  assert_true(!beads.is_empty())
  let mut total = 0.0
  for bead in beads {
    for body in bead.bodies {
      assert_eq(@boolean.lumps(body).length(), 1)
      total += @boolean.measure(body).0
    }
  }
  total
}

///|
fn inside(beads : Array[@curvedbead.Bead], p : Vec3) -> Bool raise {
  for bead in beads {
    for body in bead.bodies {
      if @boolean.contains(body, [at + p])[0] {
        return true
      }
    }
  }
  false
}

///|
fn post_on_plate() -> (@brep.Brep, @brep.Brep) raise {
  let plate = block(vec3(-60.0, -60.0, -12.0), vec3(60.0, 60.0, 0.0))
  (rod(vec3(0.0, 0.0, 0.0), along_z, 19.0, 50.0), plate)
}

///|
/// A flat fillet round a post on a plate is a ring of triangle section: its volume is the
/// triangle's area times the way its centre goes round.
test "a post on a plate gets its ring" {
  let (post, plate) = post_on_plate()
  let beads = weld(post, 19.0, plate, { legs: (4.0, 4.0), finish: Flat, })
  let total = sound(beads)
  let want = 2.0 * PI * (19.0 + 4.0 / 3.0) * 8.0
  assert_true((total - want).abs() < 1.0e-6 * want)
  assert_true(beads.all(b => b.notices.is_empty() && b.stats.faces <= 60))
  // The bead is in the corner outside the post, not in the post.
  assert_true(inside(beads, vec3(20.0, 0.0, 1.0)))
  assert_true(inside(beads, vec3(0.0, -20.5, 0.5)))
  assert_true(!inside(beads, vec3(18.5, 0.0, 1.0)))
  assert_true(!inside(beads, vec3(20.0, 0.0, -0.5)))
  assert_true(!inside(beads, vec3(22.5, 0.0, 2.5)))
}

///|
/// A 40 mm tube with a 3 mm wall laid across the ring cuts it off at its outer skin: the bead
/// under its wall goes, and so does the bead in its hollow. Two stretches are left.
test "a tube across the ring cuts it at its outer skin" {
  let (post, plate) = post_on_plate()
  let outer = rod(vec3(-60.0, 1.3, 18.0), along_x, 20.0, 120.0)
  let bore = rod(vec3(-70.0, 1.3, 18.0), along_x, 17.0, 140.0)
  let tube = both(outer, bore, Difference)
  let cover = @curvedbead.Cover::new(@curvedbead.Body::new(tube))
  let size : @curvedbead.Size = { legs: (4.0, 4.0), finish: Flat, }
  let beads = weld(post, 19.0, plate, size, others=[cover])
  let volume = sound(beads)
  let whole = 2.0 * PI * (19.0 + 4.0 / 3.0) * 8.0
  assert_true(volume > 0.4 * whole && volume < 0.8 * whole)
  assert_true(!cover.left_open())
  // Away from the tube the ring is whole; in the tube's hollow and under its wall there is none.
  assert_true(inside(beads, vec3(0.0, 20.0, 1.0)))
  assert_true(inside(beads, vec3(0.0, -20.0, 1.0)))
  assert_true(!inside(beads, vec3(20.0, 1.3, 2.5)))
  assert_true(!inside(beads, vec3(-20.0, 1.3, 2.5)))
  assert_true(!inside(beads, vec3(19.5, 1.3, 0.3)))
}

///|
/// The same ring with a concave face (throat 3, dipped 1): about two thirds of the flat ring of
/// the same legs, in a few strips.
test "a concave ring is strips between its toes" {
  let (post, plate) = post_on_plate()
  let leg = 4.0 * 2.0.sqrt()
  let beads = weld(post, 19.0, plate, {
    legs: (leg, leg),
    finish: Concave(1.0),
  })
  let total = sound(beads)
  let flat = 2.0 * PI * (19.0 + leg / 3.0) * 0.5 * leg * leg
  assert_true(total > 0.62 * flat && total < 0.70 * flat)
  // The face's middle is dipped: a point between the flat face and the concave one is outside.
  let half = 0.5 * leg
  assert_true(inside(beads, vec3(19.0 + 0.5 * half, 0.0, 0.5 * half)))
  assert_true(!inside(beads, vec3(19.0 + half - 0.2, 0.0, half - 0.2)))
}

///|
/// A brace leaning 30 degrees on a plate: its root is an ellipse, its wall leg runs along
/// ellipse arcs on the brace's own cylinder, and the two faces open from 60 to 120 degrees.
test "a leaning brace on a plate gets its bead" {
  let plate = block(vec3(-80.0, -60.0, -12.0), vec3(80.0, 60.0, 0.0))
  let axis = vec3(0.5, 0.0, 0.75.sqrt())
  let brace = both(
    rod(axis.scale(-40.0), axis, 19.0, 120.0),
    block(vec3(-200.0, -200.0, -200.0), vec3(200.0, 200.0, 0.0)),
    Difference,
  )
  let beads = weld(brace, 19.0, plate, { legs: (4.0, 4.0), finish: Flat, })
  let total = sound(beads)
  assert_true(total > 850.0 && total < 1200.0)
  let mut least = 180.0
  let mut most = 0.0
  for b in beads {
    least = least.min(b.stats.open.0)
    most = most.max(b.stats.open.1)
    assert_true(b.stats.covered > 0.999 * b.stats.length)
  }
  assert_true((least - 60.0).abs() < 2.0 && (most - 120.0).abs() < 2.0)
}

///|
/// A 40 mm web on a plate, legs 4: its bead with square, tapered and rounded ends. A rounded end
/// is 1.4 legs long, a tapered one four and a half, and both are 0.3 mm high at the tip, so the
/// volumes are known: the triangle's area (8 mm2) times the length, with the mean square of the
/// end's share over each end.
test "free ends are tapered and rounded" {
  let plate = block(vec3(-60.0, -60.0, -12.0), vec3(60.0, 60.0, 0.0))
  let web = block(vec3(-20.0, -4.0, 0.0), vec3(20.0, 4.0, 30.0))
  let toe = at + vec3(0.0, -4.0, 0.0)
  let mut edge = -1
  for i in 0..<web.edges.length() {
    if (middle_of(web, i) - toe).len() < 1.0e-6 {
      edge = i
    }
  }
  let caster = @boolean.Caster::new(web)
  let mut wall_face = -1
  for u in web.edges[edge].uses {
    if caster.outward(u.face, toe).z.abs() < 0.5 {
      wall_face = u.face
    }
  }
  guard face_at(plate, toe) is Some(seat_face) else { fail("no seat") }
  let joint : @curvedbead.Joint = {
    wall: @curvedbead.Body::new(web),
    wall_face,
    edge,
    seat: @curvedbead.Body::new(plate),
    seat_face,
    others: [],
  }
  let floor = 0.3 / 4.0
  let rest = 1.0 - floor
  let cases : Array[(@curvedbead.End, Double)] = [
    (Square, 40.0),
    // the mean square of floor + rest * sin, over a quarter turn
    (
      Taper,
      4.0 + 36.0 * (floor * floor + 4.0 * floor * rest / PI + 0.5 * rest * rest),
    ),
    (Round, 28.8 + 11.2 * (1.0 - (1.0 - floor * floor) / 3.0)),
  ]
  for one in cases {
    let (end, length) = one
    let sewn = @curvedbead.fillet_sewn(
      joint,
      { legs: (4.0, 4.0), finish: Flat, },
      @curvedbead.Ends::both(end),
    )
    let total = sound([sewn.bead])
    assert_true((total - 8.0 * length).abs() < 1.0)
  }
}

///|
/// A 40 mm tube with 6 mm corners along x, its top at z = 0: two blocks and four rods joined.
fn rounded_tube() -> @brep.Brep raise {
  let mut tube = both(
    block(vec3(-80.0, -20.0, -34.0), vec3(80.0, 20.0, -6.0)),
    block(vec3(-80.0, -14.0, -40.0), vec3(80.0, 14.0, 0.0)),
    Union,
  )
  for y in [14.0, -14.0] {
    for z in [-6.0, -34.0] {
      tube = both(tube, rod(vec3(-80.0, y, z), along_x, 6.0, 160.0), Union)
    }
  }
  tube
}

///|
/// A 38 mm post coped over that tube: its foot runs over the flat and down both rounded
/// corners, so the legs on the tube cross from the flat onto a corner and from a corner onto the
/// side. Each root builds on its own.
test "a post coped over a rounded tube gets its beads" {
  let tube = rounded_tube()
  let post = both(
    rod(vec3(0.0, 0.0, -20.0), along_z, 19.0, 70.0),
    tube,
    Difference,
  )
  let beads = weld(post, 19.0, tube, { legs: (4.0, 4.0), finish: Flat, })
  let total = sound(beads)
  assert_true(total > 600.0 && total < 1500.0)
  let mut covered = 0.0
  let mut length = 0.0
  for b in beads {
    covered += b.stats.covered
    length += b.stats.length
  }
  // The foot is as long as the post is round, to within its dips over the corners.
  assert_true(length > 2.0 * PI * 19.0 && length < 2.0 * PI * 19.0 + 12.0)
  assert_true(covered > 0.98 * length)
  let leg = 4.0 * 2.0.sqrt()
  let size : @curvedbead.Size = { legs: (leg, leg), finish: Concave(1.0), }
  sound(weld(post, 19.0, tube, size)) |> ignore
}
