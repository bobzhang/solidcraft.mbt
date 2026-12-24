// Bodies against the records SolidCraft itself wrote for them. Each expected digest is taken from
// the app's file, never from this package: it covers every number's bits (a zero's sign too), every
// link and every order.

///|
/// FNV-1a over the record's own binary form, with nothing beside the record in it.
fn digest(brep : @brep.Brep) -> String raise @brep.NativeError {
  let saved : @brep.Saved = {
    solid: brep,
    metadata: @brep.Metadata::new(),
    runtime: { size: 0, coarse_missing: None, },
  }
  let mut hash = 0xcbf29ce484222325UL
  for byte in @brep.encode(saved) {
    hash = (hash ^ byte.to_uint64()) * 0x100000001b3UL
  }
  let counts = "\{brep.faces.length()} \{brep.edges.length()} \{brep.vertices.length()}"
  "\{counts} \{hash.to_string(radix=16)}"
}

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
}

///|
let pi : Double = 3.141592653589793

///|
fn polygon(points : Array[(Double, Double)]) -> @values.Loop2 {
  let segs : Array[@values.Seg2] = []
  for i, p in points {
    guard points.get((i + 1) % points.length()) is Some(q) else { continue }
    segs.push(Line(a={ x: p.0, y: p.1, }, b={ x: q.0, y: q.1, }))
  }
  { segs, }
}

///|
fn circle(x : Double, y : Double, radius : Double) -> @values.Loop2 {
  { segs: [Arc(center={ x, y, }, radius~, start=0, sweep=2.0 * pi)], }
}

///|
/// The plane that the app's xz sketches lie in.
let xz : @values.Plane = {
  origin: { x: 0, y: 0, z: 0, },
  x: { x: 1, y: 0, z: 0, },
  y: { x: 0, y: 0, z: -1, },
}

///|
/// A profile turned about its plane's own y axis, the angle in degrees as a design holds it.
fn turned(
  plane : @values.Plane,
  outer : @values.Loop2,
  degrees : Double,
) -> @primitives.Solid raise {
  @primitives.revolve_region(
    plane,
    { outer, holes: [], },
    { x: 0, y: 0, },
    { x: 0, y: 1, },
    degrees * (pi / 180.0),
  )
}

///|
fn check_digest(
  name : String,
  solid : @primitives.Solid,
  want : String,
) -> Unit raise {
  solid.brep.validate_built()
  assert_eq(solid.origins.length(), solid.brep.faces.length(), msg=name)
  assert_eq("\{name} \{digest(solid.brep)}", "\{name} \{want}")
}

///|
test "boxes are the app's" {
  let make = @primitives.make_box
  check_digest(
    "box",
    make(at(0, 0, 0), at(30, 20, 10)),
    "6 12 8 6af586bacc8f42fe",
  )
  check_digest(
    "box2",
    make(at(-5, 2.5, 100), at(3.3, 7.7, 11.1)),
    "6 12 8 346ed8239c2ae39d",
  )
  check_digest(
    "boxc",
    make(at(1.0 - 15.0, 2.0 - 10.0, 3.0 - 5.0), at(30, 20, 10)),
    "6 12 8 49ca7d1ce6010efc",
  )
}

///|
test "cylinders are the app's" {
  let make = @primitives.make_cylinder
  let third = 0.3333333333333333
  let slant = @geom.directed_unit(at(0.4226182617406995, 0, 0.90630778703665)).unwrap()
  check_digest(
    "cylz",
    make(at(0, 0, 0), at(0, 0, 1), 5, 20),
    "3 3 2 eeff2f29e7f38e43",
  )
  check_digest(
    "cylx",
    make(at(3, 4, 5), at(1, 0, 0), 1.5, 12),
    "3 3 2 afb38e1e4a7e06f6",
  )
  check_digest(
    "cyly",
    make(at(3, 4, 5), at(0, 1, 0), 2, 7),
    "3 3 2 8ee3bc74965e672b",
  )
  check_digest(
    "cylt",
    make(at(1, 2, 3), at(third, 0.6666666666666666, 0.6666666666666666), 4, 9),
    "3 3 2 859aa0563cc2875c",
  )
  check_digest(
    "chamfer-slanted-rim-width",
    make(at(0, 0, 0), slant, 8, 60),
    "3 3 2 e9700cad49474bd0",
  )
}

///|
test "cones, spheres and tori are the app's" {
  let o = at(0, 0, 0)
  check_digest(
    "cone",
    @primitives.make_cone(o, at(0, 0, 1), 10, 0, 15),
    "2 2 2 16b1003a9f115e99",
  )
  check_digest(
    "frustum",
    @primitives.make_cone(at(2, 3, 4), at(1, 0, 0), 10, 4, 15),
    "3 3 2 e5172cf6443643c7",
  )
  check_digest(
    "sphere",
    @primitives.make_sphere(at(330, 60, 9), 9),
    "1 1 2 725b447e02f6f000",
  )
  check_digest(
    "torus",
    @primitives.make_torus(at(1, 2, 3), 20, 5),
    "1 2 1 13bf4b10ebefc953",
  )
  check_digest(
    "torus-swept-along-a-line",
    @primitives.make_torus(o, 3, 1),
    "1 2 1 4b30c986219678c9",
  )
}

///|
test "whole turns are the app's" {
  let step = polygon([(0, 0), (8, 0), (8, 4), (5, 6), (5, 12), (0, 12)])
  check_digest(
    "full",
    turned(xz, polygon([(0, 0), (9, 0), (9, 12), (0, 12)]), 360),
    "3 3 2 2fdb5684c647f7f6",
  )
  check_digest(
    "tube",
    turned(xz, polygon([(5, 0), (9, 0), (9, 12), (5, 12)]), 360),
    "4 6 4 47b4e3da98e9acf3",
  )
  check_digest(
    "cone",
    turned(xz, polygon([(0, 0), (8, 0), (0, 15)]), 360),
    "2 2 2 dc52a8ec3bc37ff6",
  )
  check_digest("step", turned(xz, step, 360), "5 7 4 5bad4de7a3ed28cd")
  check_digest(
    "ring",
    turned(xz, circle(12, 3, 2), 360),
    "1 2 1 f12661eaa6c639a6",
  )
  // About a line that is not the plane's y axis, and against it.
  let xy = { ..xz, y: at(0, 1, 0), }
  let whole = 360.0 * (pi / 180.0)
  let standing = @primitives.revolve_region(
    xy,
    { outer: circle(0, 3, 1), holes: [], },
    { x: 0, y: 0, },
    { x: 1, y: 0, },
    whole,
  )
  check_digest("standing-ring", standing, "1 2 1 b5cefb37cf2697c")
  let bored = @primitives.revolve_region(
    xz,
    { outer: polygon([(20, 0), (10, 0), (10, -5), (20, -5)]), holes: [], },
    { x: 0, y: 0, },
    { x: 0, y: -1, },
    whole,
  )
  check_digest("ring-bored-shell", bored, "4 6 4 64db89b1480d51ce")
}

///|
test "parts of a turn are the app's" {
  let kink = polygon([(3, 0), (8, 0), (8, 4), (5, 6), (3, 6)])
  check_digest(
    "q",
    turned(xz, polygon([(5, 0), (9, 0), (9, 12), (5, 12)]), 90),
    "6 12 8 74b3eb3a150a488b",
  )
  check_digest("120", turned(xz, kink, 120), "7 15 10 71eba7a5057d9fb2")
  let bend = @primitives.revolve_region(
    xz,
    { outer: circle(40, 0, 12), holes: [], },
    { x: 0, y: 0, },
    { x: 0, y: -1, },
    90.0 * (pi / 180.0),
  )
  check_digest("mirrored-bend", bend, "3 3 2 ef2ed54313405767")
}

///|
/// The pulley sample's revolve: sixteen walls, named in the app's saved history by the profile's
/// segments in this order.
test "the pulley sample's turned body" {
  let outer = polygon([
    (6, 0),
    (15, 0),
    (15, 12),
    (29, 12),
    (29, 6),
    (40, 6),
    (40, 8),
    (34, 14),
    (34, 18),
    (40, 24),
    (40, 26),
    (29, 26),
    (29, 20),
    (15, 20),
    (15, 32),
    (6, 32),
  ])
  let pulley = turned(
    { origin: at(0, 0, 0), x: at(0, 1, 0), y: at(0, 0, 1), },
    outer,
    360,
  )
  check_digest("pulley", pulley, "16 26 16 34540f84bd00a04a")
  let names = [11, 13, 12, 5, 3, 4, 1, 15, 0, 2, 14, 6, 7, 8, 10, 9]
  assert_true(pulley.origins == names.map(i => Segment(loop_=0, segments=[i])))
}

///|
fn shift(x : Double, y : Double, z : Double) -> @geom.Matrix raise {
  @primitives.motion(at(x, y, z), at(0, 0, 0), at(0, 0, 1), 0)
}

///|
/// SELENE's moved bodies: the moves in a row are one matrix, applied once.
test "moved, tipped and patterned bodies are the app's" {
  let tip = shift(0, 140, -158)
    .then(
      @primitives.motion(
        at(0, 0, 0),
        at(0, 0, 0),
        at(1, 0, 0),
        -20.0 * (pi / 180.0),
      ),
    )
    .then(shift(0, -140, 158))
  let move_ = @primitives.transform
  let deck = @primitives.make_box(at(-80, -252, 158), at(160, 112, 4))
  check_digest("0783-0", move_(deck, tip), "6 12 8 94b65bd81557b4b1")
  let screw = @primitives.make_cylinder(at(-76, -250, 156), at(0, 0, 1), 1, 6)
  check_digest("0824-0", move_(screw, tip), "3 3 2 f51f567863cbad8d")
  let lug = @primitives.make_box(at(-93, -98, 77.5), at(6, 24, 2.5))
  let copy = (i : Double) => {
    @geom.Matrix::rotation(at(-90, 0, 40), at(0, 1, 0), 2.0 * pi / 20.0 * i)
  }
  check_digest("0022-0", move_(lug, copy(1)), "6 12 8 abfde1cd689c8188")
  check_digest("0027-0", move_(lug, copy(6)), "6 12 8 8f150d75f717a885")
  let drum = @primitives.make_cylinder(at(0, 0, 0), at(0, 0, 1), 100, 100)
  let spin = @primitives.motion(
    at(0, 0, 0),
    at(0, 0, 0),
    at(0, 0, 1),
    217.0 * (pi / 180.0),
  )
  check_digest(
    "chamfer-on-a-slanted-flat/1",
    move_(drum, spin),
    "3 3 2 1225350b3a7afca3",
  )
}

///|
/// SELENE's lamp reflector: a thin dish turned, then carried through four moves.
test "the reflector is the app's" {
  let outer = polygon([
    (0, -1.5),
    (7, -1.0625),
    (14, 0.25),
    (21, 2.4375),
    (28, 5.5),
    (35, 9.4375),
    (42, 14.25),
    (42, 15.75),
    (35, 10.9375),
    (28, 7),
    (21, 3.9375),
    (14, 1.75),
    (7, 0.4375),
    (0, 0),
  ])
  let dish = turned(
    { origin: at(-190, 0, 184), x: at(1, 0, 0), y: at(-0.0, 0, 1), },
    outer,
    360,
  )
  let moves = shift(190, 0, -170)
    .then(
      @primitives.motion(
        at(0, 0, 0),
        at(0, 0, 0),
        at(0, 1, 0),
        25.0 * (pi / 180.0),
      ),
    )
    .then(shift(-190, 0, 170))
    .then(shift(13, 0, 21))
  check_digest(
    "1141-0",
    @primitives.transform(dish, moves),
    "13 25 14 8aed2baa7120a305",
  )
}

///|
/// The mirror in the plane through `origin` across the unit direction `normal`.
fn mirror(origin : @values.Vec3, normal : @values.Vec3) -> @geom.Matrix {
  let n = normal
  let d = origin.x * n.x + origin.y * n.y + origin.z * n.z
  let row = (unit : @values.Vec3, along : Double) => {
    let k = 2.0 * along
    at(unit.x - k * n.x, unit.y - k * n.y, unit.z - k * n.z)
  }
  @geom.Matrix::of_axes(
    row(at(1, 0, 0), n.x),
    row(at(0, 1, 0), n.y),
    row(at(0, 0, 1), n.z),
    at(2.0 * d * n.x, 2.0 * d * n.y, 2.0 * d * n.z),
  )
}

///|
test "a mirrored block is the app's" {
  let seed = @primitives.make_box(at(5, 0, 0), at(10, 10, 10))
  let across = mirror(at(0, 0, 0), at(1, 0, 0))
  let copy = @primitives.transform(
    seed,
    @geom.Matrix::translation(at(20, 0, 0)),
  )
  check_digest("nested-mirror/1", copy, "6 12 8 fa602e3d297651f0")
  check_digest(
    "nested-mirror/2",
    @primitives.transform(seed, across),
    "6 12 8 f055fbbdd2d64108",
  )
  check_digest(
    "nested-mirror/3",
    @primitives.transform(copy, across),
    "6 12 8 b9eb3c80c60504c6",
  )
}
