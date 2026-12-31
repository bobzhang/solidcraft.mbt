// Ported from untessellator-rs v0.4.0 (commit 5934bc11), mod.rs, as it is in SolidCraft's
// crates/feature-mesh-fit, and from SolidCraft's crates/doc/src/mesh_reconstruct.rs. MIT: see
// LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.

///|
/// A larger mesh is refused.
pub const MAX_TRIANGLES : Int32 = 200_000

///|
/// The solid that a mesh was made from, as far as its facets tell.
pub(all) struct Rebuilt {
  body : @brep.Brep
  /// The same solid as a STEP file.
  step : String
  /// Its faces on a plane, cylinder, cone, sphere or torus.
  fitted : Int32
  /// Its faces that are facets of the mesh, as no such surface holds them.
  facets : Int32
  /// How many of the mesh's faces on such a surface are among these, as their neighbours'
  /// surfaces don't meet them near the mesh.
  given_up : Int32
  /// The tolerance the surfaces were fitted to.
  tolerance : Double
  /// How far the mesh's corners are from the solid's faces at most.
  farthest : Double
  /// How far the middles of the mesh's facets and of their edges are from them at most.
  bulge : Double
  volume : Double
  /// What the mesh encloses.
  mesh_volume : Double
}

///|
fn figures(x : Double) -> String {
  if x == 0.0 {
    return "0"
  }
  let mut unit = 1.0
  while x.abs() < 100.0 * unit && unit > 1.0e-9 {
    unit = unit / 10.0
  }
  let n = (x / unit).round()
  // One division, so that no digits beyond the last show.
  if unit == 1.0 {
    n.to_string()
  } else {
    (n / (1.0 / unit).round()).to_string()
  }
}

///|
/// What to say of the solid: its faces, how far it is from the mesh, and how its volume differs.
pub fn Rebuilt::said(self : Rebuilt) -> String {
  let kinds = "planes, cylinders, cones, spheres or tori"
  let faces = match (self.fitted, self.facets) {
    (1, 0) => "One face, on a plane, cylinder, cone, sphere or torus."
    (n, 0) => "\{n} faces on \{kinds}."
    (n, m) =>
      "\{n} \{if n == 1 { "face" } else { "faces" }} on \{kinds}; \{m} \{if m == 1 { "face" } else { "faces" }} left as the mesh's facets, which none of these holds within \{figures(self.tolerance)} mm."
  }
  let distance = most(self.farthest, self.bulge)
  let off = (self.volume - self.mesh_volume) / self.mesh_volume * 100.0
  let volume = if off.abs() < 0.001 {
    "its volume is the mesh's"
  } else {
    "its volume is \{figures(off.abs())} % \{if off > 0.0 { "larger" } else { "smaller" }} than the mesh's"
  }
  let place = if distance < 1.0e-5 {
    "The solid lies on the mesh"
  } else {
    "The solid is up to \{figures(distance)} mm from the mesh"
  }
  "\{faces} \{place}, and \{volume}."
}

///|
/// The mesh painted, and its solid.
fn rebuild(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  tolerance : Double,
) -> (Mesh, Array[Group], Brep) raise Refused {
  if triangles.is_empty() {
    raise Refused("the mesh has no triangles")
  }
  if triangles.length() > MAX_TRIANGLES {
    raise Refused(
      "the mesh has \{triangles.length()} triangles, more than \{MAX_TRIANGLES}: reduce it first",
    )
  }
  if !(@values.is_finite(tolerance) && tolerance > 0.0) {
    raise Refused("the tolerance must be a positive length")
  }
  let corners = FixedArray::make(triangles.length() * 3, vec3_zero)
  for t, triangle in triangles {
    let ids : FixedArray[Int32] = [triangle.0, triangle.1, triangle.2]
    for k, i in ids {
      if i < 0 || i >= points.length() {
        raise Refused(
          "a triangle names vertex \{i}, past the mesh's \{points.length()}",
        )
      }
      if !is_finite_point(points[i]) {
        raise Refused("the mesh has a vertex that is not a finite point")
      }
      corners[3 * t + k] = points[i]
    }
  }
  let mesh = Mesh::new(corners)
  if !(@values.is_finite(mesh.diagonal) && mesh.diagonal > 0.0) {
    raise Refused("the mesh has no extent")
  }
  mesh.set_tolerance(least(tolerance, max_tol * mesh.diagonal))
  let groups = mesh.paint()
  (mesh, groups, mesh.brep(groups))
}

///|
/// Rebuilds the solid that a closed mesh of one body was made from, on planes, cylinders, cones,
/// spheres and tori within the tolerance. Facets that none of them holds stay flat faces.
pub fn reconstruct(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  tolerance : Double,
) -> Rebuilt raise Refused {
  let (mesh, _, solid) = rebuild(points, triangles, tolerance)
  if solid.bodies != 1 {
    raise Refused(
      "the mesh is \{solid.bodies} separate bodies: reconstruct rebuilds one",
    )
  }
  // Each surface holds its corners within the tolerance, so a corner further off is one that
  // the solid's edges missed.
  if !(solid.farthest <= 2.0 * mesh.exact()) {
    raise Refused(
      "a corner of the solid came out \{figures(solid.farthest)} mm from the mesh, more than the tolerance of \{figures(mesh.exact())} mm: try another tolerance",
    )
  }
  let text = solid.step_text()
  let read = @step.read(@utf8.encode(text)) catch {
    e => raise Refused("the solid's faces did not make a body: \{e.message()}")
  }
  guard read.parts is [part] && read.left_out.is_empty() else {
    let why = if read.left_out.is_empty() {
      read.notes.join("; ")
    } else {
      read.left_out.map(l => l.why.message()).join("; ")
    }
    raise Refused("the solid's faces did not make a body: \{why}")
  }
  let m = @tess.measure(part.body) catch {
    e => raise Refused("the solid's faces did not make a body: \{e.message()}")
  }
  let expected = solid.mesh_volume + solid.bulged
  if !((m.volume - expected).abs() <=
    0.25 * (solid.bulged_all + m.area * solid.farthest + 1.0e-9 * m.volume)) {
    raise Refused("the solid's faces did not make a body as large as the mesh")
  }
  let mut fitted = 0
  for f in solid.faces {
    if f.fitted {
      fitted += 1
    }
  }
  {
    body: part.body,
    step: text,
    fitted,
    facets: solid.faces.length() - fitted,
    given_up: solid.given_up,
    tolerance: mesh.exact(),
    farthest: solid.farthest,
    bulge: solid.bulge,
    volume: m.volume,
    mesh_volume: solid.mesh_volume,
  }
}
