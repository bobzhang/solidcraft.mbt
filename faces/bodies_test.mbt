// New in this port: the bodies the tests edit, and what is asked of a result.

///|
const PI : Double = 3.141592653589793

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len}

///|
fn at3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
let up : @values.Vec3 = @values.vec3(0.0, 0.0, 1.0)

///|
let ground : @values.Plane = {
  origin: @values.vec3(0.0, 0.0, 0.0),
  x: @values.vec3(1.0, 0.0, 0.0),
  y: @values.vec3(0.0, 1.0, 0.0),
}

///|
/// A block from corner to corner.
fn block(
  a : (Double, Double, Double),
  b : (Double, Double, Double),
) -> @brep.Brep raise {
  @primitives.make_box(at3(a.0, a.1, a.2), at3(b.0 - a.0, b.1 - a.1, b.2 - a.2)).brep
}

///|
fn rod(
  base : (Double, Double, Double),
  axis : (Double, Double, Double),
  r : Double,
  h : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(
    at3(base.0, base.1, base.2),
    at3(axis.0, axis.1, axis.2),
    r,
    h,
  ).brep
}

///|
fn ball(c : (Double, Double, Double), r : Double) -> @brep.Brep raise {
  @primitives.make_sphere(at3(c.0, c.1, c.2), r).brep
}

///|
fn combined(
  a : @brep.Brep,
  b : @brep.Brep,
  op : @boolean.Op,
) -> @brep.Brep raise {
  match @boolean.boolean(a, b, op).body {
    Some(b) => b
    None => fail("nothing left")
  }
}

///|
fn cut(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise {
  combined(a, b, Difference)
}

///|
fn join(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise {
  combined(a, b, Union)
}

///|
/// A closed outline of straight lines swept up from z `lo` to `hi`.
fn prism(
  points : Array[(Double, Double)],
  lo : Double,
  hi : Double,
) -> @brep.Brep raise {
  @extrude.extrude_region(
    ground,
    {
      outer: @values.Loop2::polygon(points.map(p => @values.vec2(p.0, p.1))),
      holes: [],
    },
    lo,
    hi,
  ).brep
}

///|
/// An outline in x and z swept along y.
fn slab(
  points : Array[(Double, Double)],
  lo : Double,
  hi : Double,
) -> @brep.Brep raise {
  // x east, z north: the normal is −y
  let front : @values.Plane = { origin: ground.origin, x: ground.x, y: up, }
  @extrude.extrude_region(
    front,
    {
      outer: @values.Loop2::polygon(points.map(p => @values.vec2(p.0, p.1))),
      holes: [],
    },
    -hi,
    -lo,
  ).brep
}

///|
/// An outline in distance from z and height, turned all round z.
fn turned(segs : Array[@values.Seg2]) -> @brep.Brep raise {
  let front : @values.Plane = { origin: ground.origin, x: ground.x, y: up, }
  @primitives.revolve_region(
    front,
    { outer: { segs, }, holes: [], },
    @values.vec2(0.0, 0.0),
    @values.vec2(0.0, 1.0),
    2.0 * PI,
  ).brep
}

///|
fn line2(a : (Double, Double), b : (Double, Double)) -> @values.Seg2 {
  Line(a=@values.vec2(a.0, a.1), b=@values.vec2(b.0, b.1))
}

///|
fn rounded(
  b : @brep.Brep,
  points : Array[@values.Vec3],
  r : Double,
) -> @brep.Brep raise {
  @dress.fillet(b, @dress.EdgePicks::at(points), r).body
}

///|
fn bevelled(
  b : @brep.Brep,
  points : Array[@values.Vec3],
  d : Double,
) -> @brep.Brep raise {
  @dress.chamfer(b, @dress.EdgePicks::at(points), d).body
}

///|
/// The face nearest a point, by the body's own mesh.
fn pick(b : @brep.Brep, x : Double, y : Double, z : Double) -> Int32 raise {
  let p = at3(x, y, z)
  let mesh = @tess.tessellate(b, Display(Fine))
  let mut best = 1.0e300
  let mut face = -1
  for k, t in mesh.triangles {
    let a = mesh.positions[t.0]
    let d = triangle_gap(a, mesh.positions[t.1], mesh.positions[t.2], p)
    if d < best {
      best = d
      face = mesh.face_of_triangle[k]
    }
  }
  face
}

///|
/// The distance from a point to a triangle.
fn triangle_gap(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  p : @values.Vec3,
) -> Double {
  let n = (b - a).cross(c - a)
  let l = n.len()
  let mut inside = l > 0.0
  let mut near = 1.0e300
  for e in [(a, b), (b, c), (c, a)] {
    let d = e.1 - e.0
    let v = p - e.0
    if d.cross(v).dot(n) < 0.0 {
      inside = false
    }
    let q = d.dot(d)
    let t = if q > 0.0 { v.dot(d) / q } else { 0.0 }
    let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
    let g = (v - d.scale(t)).len()
    if g < near {
      near = g
    }
  }
  if inside {
    ((p - a).dot(n) / l).abs()
  } else {
    near
  }
}

///|
fn close_to(a : Double, b : Double, name : String) -> Unit raise {
  // the measure's own accuracy on curved faces
  if !((a - b).abs() <= 1.0e-8 * larger(b.abs(), 1.0e-9)) {
    fail("\{name} \{a}, not \{b}")
  }
}

///|
fn larger(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The body is valid, closed, and of this volume, area (where given) and merged counts
/// (faces, edges, vertices; where given).
fn check(
  r : @faces.Edited,
  volume : Double,
  area? : Double,
  counts? : (Int32, Int32, Int32),
  faces? : Int32,
) -> Unit raise {
  r.body.validate()
  guard r.faces.length() == r.body.faces.length() else { fail("the map") }
  let m = @tess.measure(r.body)
  close_to(m.volume, volume, "volume")
  if area is Some(a) {
    close_to(m.area, a, "area")
  }
  let c = @counts.merged(r.body)
  if counts is Some(n) {
    assert_eq((c.faces, c.edges, c.vertices), n)
  }
  if faces is Some(n) {
    assert_eq(c.faces, n)
  }
}

///|
/// The words of a refusal; a failed check of the package's own is no refusal.
fn refusal(f : () -> @faces.Edited raise) -> String raise {
  let r = f() catch {
    @faces.FacesError::Broken(s) => fail("broken: \{s}")
    @faces.FacesError::Refused(_) as e => return e.to_string()
    @faces.FacesError::Unsupported(_) as e => return e.to_string()
    e => raise e
  }
  fail("built \{@tess.measure(r.body).volume}")
}

///|
fn deleted(
  b : @brep.Brep,
  picks : Array[(Double, Double, Double)],
  grow~ : Bool = false,
) -> @faces.Edited raise {
  let list = []
  for p in picks {
    let f = pick(b, p.0, p.1, p.2)
    if !list.contains(f) {
      list.push(f)
    }
  }
  @faces.delete_faces(b, list, grow~)
}

///|
fn not_deleted(
  b : @brep.Brep,
  picks : Array[(Double, Double, Double)],
) -> String raise {
  let list = picks.map(p => pick(b, p.0, p.1, p.2))
  refusal(() => @faces.delete_faces(b, list))
}
