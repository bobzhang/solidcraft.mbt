// The body of a finished Form. Ported from `convert` of `crates/doc/src/forms.rs`.

///|
/// How a Form's body was made.
pub struct Conversion {
  body : @brep.Brep
  /// How far the patches are from the true surface, measured at points between those they were
  /// fitted at.
  sampled_deviation : Double
  subdivision_level : Int32
  /// The patches fitted to the surface.
  root_surfaces : Int32
  /// The face of the cage that each face of the body belongs to.
  roots : Array[Int32]
  /// It is closed, and wasn't asked to be a surface.
  solid : Bool
  /// Its faces are parts of the patches of the base cage of a Form that is refined in places.
  trimmed_roots : Bool
}

///|
/// Whether a finished Form can be what its result says: a solid needs a closed cage.
pub fn check_result(
  definition : @forms.Definition,
) -> Unit raise @forms.FormError {
  if definition.result is Some(Solid) && !definition.is_closed() {
    no(
      "a solid Form needs a closed cage: fill its openings, or set Result to Surface",
    )
  }
}

///|
/// The body of a Form, its patches within `tolerance` of the surface at the points measured: a solid
/// when the cage is closed, unless the result is a surface.
pub fn convert(
  definition : @forms.Definition,
  tolerance : Double,
  stars~ : @forms.StarFit = Independent,
) -> Conversion raise @forms.FormError {
  definition.validate()
  if definition.hierarchy is Some(h) && h.has_quad_cap() {
    ignore(h.validated_quad_caps())
    no("a new face over an opening of a refined Form isn't built here yet")
  }
  let placed = patch => {
    if definition.placement.is_identity() {
      patch
    } else {
      moved(patch, p => definition.placement.point(p))
    }
  }
  let trimmed = match definition.hierarchy {
    Some(hierarchy) => root_sheets(hierarchy, tolerance, placed)
    None => None
  }
  let closed = definition.is_closed()
  let (fit, made, roots) = match trimmed {
    Some((fit, sheets, owners)) => {
      let (body, roots) = stitched(sheets, owners)
      (fit, body, roots)
    }
    None => {
      let fit = match definition.hierarchy {
        Some(hierarchy) => hierarchy.fit(definition.cage, tolerance, stars~)
        None => definition.cage.fit_patches(tolerance, stars~)
      }
      let patches = fit.patches.map(placed)
      let (body, roots) = match joined(patches, fit.corners) {
        Some((body, order)) => (body, order.map(i => fit.patch_roots[i]))
        None => sewn(patches, fit.corners, fit.patch_roots)
      }
      (fit, body, roots)
    }
  }
  if closed && made.regions.length() < 2 {
    no("Forms CAD patches did not sew into a closed solid")
  }
  let solid = closed && !(definition.result is Some(Surface))
  {
    body: if closed && !solid {
      opened(made)
    } else {
      made
    },
    sampled_deviation: fit.sampled_deviation,
    subdivision_level: fit.subdivision_level,
    root_surfaces: fit.patches.length(),
    roots,
    solid,
    trimmed_roots: trimmed is Some(_),
  }
}

///|
/// The patches sewn where their sides run together, and the owner of each face. Those that are one
/// face each are joined by their corners first.
fn sewn(
  patches : Array[@nurbs.NurbsSurface],
  corners : Array[Array[Int32]],
  owners : Array[Int32],
) -> (@brep.Brep, Array[Int32]) raise @forms.FormError {
  let bodies = []
  let owner = []
  let whole = []
  let parted = []
  for i, patch in patches {
    let sheets = patch_sheets(patch)
    if sheets.length() == 1 && corners.length() == patches.length() {
      whole.push(i)
    } else {
      parted.push((sheets, owners[i]))
    }
  }
  if !whole.is_empty() {
    match joined(whole.map(i => patches[i]), whole.map(i => corners[i])) {
      Some((body, order)) => {
        bodies.push(body)
        owner.push(order.map(i => owners[whole[i]]))
      }
      None =>
        for i in whole {
          parted.push((patch_sheets(patches[i]), owners[i]))
        }
    }
  }
  for part in parted {
    for sheet in part.0 {
      bodies.push(sheet)
      owner.push([part.1])
    }
  }
  stitched(bodies, owner)
}

///|
/// The sheets sewn into one body, and the owner of each of its faces: `owner` has those of the
/// faces of each sheet.
fn stitched(
  sheets : Array[@brep.Brep],
  owner : Array[Array[Int32]],
) -> (@brep.Brep, Array[Int32]) raise @forms.FormError {
  let made = @surfaces.stitch(sheets, SEAM) catch {
    e => no("Forms CAD patches did not sew: \{e}")
  }
  let roots = []
  for face in made.faces {
    guard face.origins is [Face(operand~, face~), ..] else {
      no("Form CAD face lost its logical source")
    }
    roots.push(owner[operand][face])
  }
  (made.body, roots)
}

///|
/// A patch with its points moved.
fn moved(
  patch : @nurbs.NurbsSurface,
  place : (@values.Vec3) -> @values.Vec3,
) -> @nurbs.NurbsSurface raise @forms.FormError {
  let points = []
  let weights = []
  for h in patch.homogeneous() {
    guard h.project() is Some(p) else { no("a patch with a point at no place") }
    points.push(place(p))
    weights.push(h.w)
  }
  @nurbs.NurbsSurface::new(patch.degree(), patch.knots(), points, weights) catch {
    e => no(e.to_string())
  }
}

///|
/// The same faces round no material.
fn opened(body : @brep.Brep) -> @brep.Brep {
  {
    ..body,
    regions: [
      { shells: Array::makei(body.shells.length(), i => i), void_: false, },
    ],
  }
}
