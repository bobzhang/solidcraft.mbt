// Ported from untessellator-rs v0.4.0 (commit 5934bc11), tests.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.

///|
type Facet = (Vec3, Vec3, Vec3)

///|
/// A closed cylinder along z of `n` facets round.
fn cylinder_mesh(
  radius : Double,
  height : Double,
  n : Int32,
) -> (Array[Vec3], Array[(Int32, Int32, Int32)]) {
  let points = []
  for z in [0.0, height] {
    for i in 0..<n {
      let a = 2.0 * PI * i.to_double() / n.to_double()
      points.push(vec3(radius * @det.cos(a), radius * @det.sin(a), z))
    }
  }
  points.push(vec3_zero)
  points.push(vec3(0.0, 0.0, height))
  let triangles = []
  for i in 0..<n {
    let j = (i + 1) % n
    triangles.push((i, j, n + j))
    triangles.push((i, n + j, n + i))
    triangles.push((2 * n, j, i))
    triangles.push((2 * n + 1, n + i, n + j))
  }
  (points, triangles)
}

///|
fn Brep::counts(self : Brep) -> (Int32, Int32) {
  let fitted = self.faces.filter(f => f.fitted).length()
  (fitted, self.faces.length() - fitted)
}

///|
test "a tessellated cylinder is a cylinder and two planes" {
  let (points, triangles) = cylinder_mesh(10.0, 20.0, 64)
  let (_, _, solid) = rebuild(points, triangles, 0.01)
  let radii = solid.faces.filter_map(f => {
    if f.surface is Cylinder(radius~, ..) {
      Some(radius)
    } else {
      None
    }
  })
  let planes = solid.faces.filter(f => f.surface is Plane(..)).length()
  debug_inspect(
    (radii.length(), planes, solid.faces.length()),
    content="(1, 2, 3)",
  )
  assert_true((radii[0] - 10.0).abs() < 1.0e-3)
  debug_inspect((solid.counts(), solid.bodies), content="((3, 0), 1)")
  let made = reconstruct(points, triangles, 0.01)
  debug_inspect(
    (made.fitted, made.facets, made.body.faces.length()),
    content="(3, 0, 3)",
  )
  assert_true(made.farthest < 1.0e-9)
}

///|
/// The solid of facets painted on surfaces, at 0.05 mm.
fn build_on(parts : Array[(Array[Facet], Surface)]) -> Brep raise {
  let corners = []
  let groups = []
  for part in parts {
    let (facets, surface) = part
    let first = corners.length() / 3
    for f in facets {
      corners.push(f.0)
      corners.push(f.1)
      corners.push(f.2)
    }
    let g = Group::bare(Array::makei(facets.length(), i => first + i))
    g.fit = Some(Fit::start(surface))
    g.max_deviation = 0.0
    groups.push(g)
  }
  let mesh = Mesh::new(FixedArray::from_array(corners))
  mesh.set_tolerance(0.05)
  mesh.brep(groups)
}

///|
fn Brep::gaps(self : Brep) -> Array[Double] {
  self.edges
  .filter(e => e.start != e.end)
  .map(e => norm(self.vertices[e.start] - self.vertices[e.end]))
}

///|
let e : Double = 1.0e-4

///|
let c00 : Vec3 = vec3(10.0, 0.0, 0.0)

///|
let c10 : Vec3 = vec3(10.0, 10.0, 0.0)

///|
let c01 : Vec3 = vec3(10.0, 0.0, 10.0)

///|
let c11 : Vec3 = vec3(10.0, 10.0, 10.0)

///|
let f00 : Vec3 = vec3_zero

///|
let f01 : Vec3 = vec3(0.0, 10.0, 0.0)

///|
let t00 : Vec3 = vec3(0.0, 0.0, 10.0)

///|
let t01 : Vec3 = vec3(0.0, 10.0, 10.0)

///|
/// A box of 10 mm whose side x = 10 has a needle on a plane turned a little from it.
fn box_with_needle(
  side : Array[Facet],
  needle : Facet,
  floor : Array[Facet],
) -> Brep raise {
  let turned = vec3(@det.cos(e), @det.sin(e), 0.0)
  build_on([
    (side, Plane(origin=c00, normal=vec3_x)),
    ([needle], Plane(origin=needle.2, normal=turned)),
    (floor, Plane(origin=f00, normal=-vec3_z)),
    ([(t00, c01, c11), (t00, c11, t01)], Plane(origin=t00, normal=vec3_z)),
    ([(f00, t00, t01), (f00, t01, f01)], Plane(origin=f00, normal=-vec3_x)),
    ([(f00, c00, c01), (f00, c01, t00)], Plane(origin=f00, normal=-vec3_y)),
    ([(f01, t01, c11), (f01, c11, c10)], Plane(origin=f01, normal=vec3_y)),
  ])
}

///|
test "a sliver whose corners its surfaces pin together becomes a facet" {
  let b1 = vec3(10.0, 5.0, 0.0)
  let b2 = vec3(10.0, 5.02, 0.0)
  let apex = vec3(10.0, 5.01, 1.5)
  let b = box_with_needle(
    [
      (c00, b1, apex),
      (c00, apex, c01),
      (b2, c10, apex),
      (apex, c10, c11),
      (apex, c11, c01),
    ],
    (b1, b2, apex),
    [(f00, b1, c00), (f00, b2, b1), (f00, f01, b2), (f01, c10, b2)],
  )
  assert_true(b.gaps().all(g => g >= 1.0e-6))
  assert_true(b.gaps().any(g => (g - 0.02).abs() < 1.0e-9))
  debug_inspect((b.counts(), b.given_up), content="((6, 1), 1)")
}

///|
test "a sliver whose surfaces press its boundary flat becomes a facet" {
  let p = vec3(10.0, 5.0, 4.0)
  let q = vec3(10.0, 5.02, 4.0)
  let apex = vec3(10.0, 5.01, 5.5)
  let b = box_with_needle(
    [
      (c00, c10, q),
      (c00, q, p),
      (c10, c11, apex),
      (c10, apex, q),
      (c11, c01, apex),
      (c01, c00, p),
      (c01, p, apex),
    ],
    (p, q, apex),
    [(f00, f01, c10), (f00, c10, c00)],
  )
  debug_inspect((b.counts(), b.given_up), content="((6, 1), 1)")
  assert_true(b.gaps().any(g => (g - 0.02).abs() < 1.0e-9))
  let side = (1.5 * 1.5 + 0.01 * 0.01).sqrt()
  let sides = b.gaps().filter(g => (g - side).abs() < 1.0e-9).length()
  debug_inspect(sides, content="2")
}

///|
test "a face narrower than the tolerance whose corners stay apart keeps its surface" {
  let w = 0.02
  let s0 = vec3(10.0, 0.0, 10.0 - w)
  let u0 = vec3(10.0 - w, 0.0, 10.0)
  let s1 = vec3(10.0, 10.0, 10.0 - w)
  let u1 = vec3(10.0 - w, 10.0, 10.0)
  let h = 0.5.sqrt()
  let b = build_on([
    ([(c00, c10, s1), (c00, s1, s0)], Plane(origin=c00, normal=vec3_x)),
    ([(s0, s1, u1), (s0, u1, u0)], Plane(origin=s0, normal=vec3(h, 0.0, h))),
    ([(t00, u0, u1), (t00, u1, t01)], Plane(origin=t00, normal=vec3_z)),
    ([(f00, f01, c10), (f00, c10, c00)], Plane(origin=f00, normal=-vec3_z)),
    ([(f00, t00, t01), (f00, t01, f01)], Plane(origin=f00, normal=-vec3_x)),
    (
      [(f00, c00, s0), (f00, s0, u0), (f00, u0, t00)],
      Plane(origin=f00, normal=-vec3_y),
    ),
    (
      [(f01, t01, u1), (f01, u1, s1), (f01, s1, c10)],
      Plane(origin=f01, normal=vec3_y),
    ),
  ])
  debug_inspect((b.counts(), b.given_up), content="((7, 0), 0)")
  let across = b.gaps().filter(g => (g - w * 2.0.sqrt()).abs() < 1.0e-9)
  debug_inspect(across.length(), content="2")
}

///|
fn refusal(
  points : Array[Vec3],
  triangles : Array[(Int32, Int32, Int32)],
  tolerance : Double,
) -> String {
  try reconstruct(points, triangles, tolerance) catch {
    Refused(why) => why
  } noraise {
    _ => "made"
  }
}

///|
test "hostile meshes are refused" {
  let (points, triangles) = cylinder_mesh(1.0, 1.0, 8)
  let nan = @double.not_a_number
  let bad = points.copy()
  bad[0] = vec3(nan, 0.0, 0.0)
  let open = []
  for i, t in triangles {
    if i % 4 != 3 {
      open.push(t)
    }
  }
  let one = vec3(1.0, 1.0, 1.0)
  debug_inspect(
    [
      refusal(points, [], 0.01),
      refusal(points, [(0, 1, 99)], 0.01),
      refusal(points, [(0, 1, -1)], 0.01),
      refusal(points, triangles, nan),
      refusal(points, triangles, 0.0),
      refusal(bad, triangles, 0.01),
      refusal(points, open, 0.01),
      refusal([one, one, one], [(0, 1, 2)], 0.01),
    ],
    content=(
      #|[
      #|  "the mesh has no triangles",
      #|  "a triangle names vertex 99, past the mesh's 18",
      #|  "a triangle names vertex -1, past the mesh's 18",
      #|  "the tolerance must be a positive length",
      #|  "the tolerance must be a positive length",
      #|  "the mesh has a vertex that is not a finite point",
      #|  "the mesh is not closed: 8 edges have one facet (holes, or T-junctions where facets meet mid-edge)",
      #|  "the mesh has no extent",
      #|]
    ),
  )
}

///|
test "a rim as small as the tolerance keeps its faces" {
  let radius = 0.051
  let (points, triangles) = cylinder_mesh(radius, 10.0, 8)
  let facets = (rests : Array[Int32]) => {
    let out = []
    for i, t in triangles {
      if rests.contains(i % 4) {
        out.push((points[t.0], points[t.1], points[t.2]))
      }
    }
    out
  }
  let b = build_on([
    (facets([0, 1]), Cylinder(axis=vec3_z, point=vec3_zero, radius~)),
    (facets([2]), Plane(origin=vec3_zero, normal=-vec3_z)),
    (facets([3]), Plane(origin=vec3(0.0, 0.0, 10.0), normal=vec3_z)),
  ])
  debug_inspect((b.counts(), b.bodies), content="((3, 0), 1)")
}

///|
/// A flat face with its corners on the cylinder beside it is taken for a part of that: the solid
/// then lies far from the mesh there, and that is said.
test "what is said of a solid" {
  let of = (facets, farthest, bulge, volume) => {
    let made : Rebuilt = {
      body: {
        version: 0,
        tolerance: 0.0,
        regions: [],
        shells: [],
        faces: [],
        edges: [],
        vertices: [],
      },
      step: "",
      fitted: 7,
      facets,
      given_up: 0,
      tolerance: 0.05,
      farthest,
      bulge,
      volume,
      mesh_volume: 2000.0,
    }
    made.said()
  }
  inspect(
    [
      of(0, 1.0e-7, 0.0, 2000.0),
      of(0, 1.0e-7, 4.14159, 1466.0),
      of(283, 3.4, 0.05, 2000.3),
    ].join("\n"),
    content=(
      #|7 faces on planes, cylinders, cones, spheres or tori. The solid lies on the mesh, and its volume is the mesh's.
      #|7 faces on planes, cylinders, cones, spheres or tori. The solid is up to 4.14 mm from the mesh, and its volume is 26.7 % smaller than the mesh's.
      #|7 faces on planes, cylinders, cones, spheres or tori; 283 faces left as the mesh's facets, which none of these holds within 0.05 mm. The solid is up to 3.4 mm from the mesh, and its volume is 0.015 % larger than the mesh's.
    ),
  )
}
